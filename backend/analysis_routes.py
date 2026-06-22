"""
Flask blueprint: full video analysis pipeline (extract → batch → vision → aggregate).
"""

from __future__ import annotations

import logging
import threading
import uuid
from pathlib import Path

from flask import Blueprint, jsonify, request
from werkzeug.utils import secure_filename

from ai_analyzer import BatchAnalysisError, aggregate_analysis, analyze_batch
from job_progress import append_log, create_job, get_job, update_job
from logging_config import log_file_path
from video_processor import FRAMES_DIR_NAME, VideoProcessingError, batch_frames, extract_frames_every_three_seconds

logger = logging.getLogger(__name__)

_BACKEND_DIR = Path(__file__).resolve().parent
UPLOAD_DIR = _BACKEND_DIR / "uploads"
FRAMES_DIR = _BACKEND_DIR / FRAMES_DIR_NAME

bp = Blueprint("analysis", __name__, url_prefix="/api")


def _clear_temp_analysis_files(upload_path: Path | None) -> None:
    """Remove uploaded video and any JPEG frames produced for this run."""
    if upload_path is not None:
        try:
            upload_path.unlink(missing_ok=True)
        except OSError:
            pass
    try:
        for frame in FRAMES_DIR.glob("frame_*.jpg"):
            frame.unlink(missing_ok=True)
    except OSError:
        pass


def _error_response(message: str, status: int = 500):
    return jsonify({"success": False, "error": message}), status


def _run_analysis_pipeline(job_id: str, upload_path: Path) -> None:
    """Background worker: FFmpeg → vision batches → aggregate report."""
    try:
        update_job(
            job_id,
            status="extracting",
            message="Extracting frames with FFmpeg…",
            progress=12.0,
        )
        append_log(job_id, "Extracting frames (every 3 seconds)…")
        logger.info("[%s] Extracting frames (every 3s) with FFmpeg…", job_id)

        frame_paths = extract_frames_every_three_seconds(str(upload_path))
        batches = batch_frames(frame_paths)

        update_job(
            job_id,
            status="extracting",
            message=f"Extracted {len(frame_paths)} frame(s), {len(batches)} batch(es)",
            progress=22.0,
            frame_count=len(frame_paths),
            batch_total=len(batches),
        )
        append_log(job_id, f"Extracted {len(frame_paths)} frames → {len(batches)} batches")
        logger.info("[%s] Extracted %d frame(s), %d batch(es)", job_id, len(frame_paths), len(batches))

        per_batch_texts: list[str] = []
        batch_span = 58.0  # analyzing occupies ~22% → 80%
        for i, batch in enumerate(batches, start=1):
            time_range = batch.get("time_range", "?")
            pct = 22.0 + (batch_span * (i - 1) / max(len(batches), 1))
            update_job(
                job_id,
                status="analyzing",
                message=f"OpenAI vision batch {i}/{len(batches)} ({time_range})…",
                progress=pct,
                batch_current=i,
            )
            append_log(job_id, f"Vision batch {i}/{len(batches)} ({time_range})")
            logger.info(
                "[%s] Vision batch %d/%d (%s) — calling OpenAI…",
                job_id,
                i,
                len(batches),
                time_range,
            )
            per_batch_texts.append(analyze_batch(batch))
            done_pct = 22.0 + (batch_span * i / max(len(batches), 1))
            update_job(job_id, progress=done_pct)
            append_log(job_id, f"Vision batch {i}/{len(batches)} complete")
            logger.info("[%s] Vision batch %d/%d complete", job_id, i, len(batches))

        update_job(
            job_id,
            status="aggregating",
            message="Writing final game report with OpenAI…",
            progress=85.0,
        )
        append_log(job_id, "Aggregating segments into final report…")
        logger.info("[%s] Aggregating %d segment(s) into final report…", job_id, len(per_batch_texts))

        def on_aggregate_progress(message: str, pct: float) -> None:
            update_job(
                job_id,
                status="aggregating",
                message=message,
                progress=pct,
            )
            append_log(job_id, message)

        report = aggregate_analysis(
            per_batch_texts,
            progress_callback=on_aggregate_progress,
        )

        update_job(
            job_id,
            status="complete",
            message="Analysis complete",
            progress=100.0,
            report=report,
        )
        append_log(job_id, f"Done — report is {len(report)} characters")
        logger.info("[%s] Analysis complete (%d characters)", job_id, len(report))

    except VideoProcessingError as exc:
        msg = f"Video processing failed: {exc}"
        logger.exception("[%s] Video processing failed", job_id)
        update_job(job_id, status="error", message=msg, error=msg, progress=0.0)
        append_log(job_id, f"Error: {msg}")
    except BatchAnalysisError as exc:
        msg = f"Analysis failed: {exc}"
        logger.exception("[%s] AI analysis failed", job_id)
        update_job(job_id, status="error", message=msg, error=msg, progress=0.0)
        append_log(job_id, f"Error: {msg}")
    except OSError as exc:
        msg = f"File system error: {exc}"
        logger.exception("[%s] File system error", job_id)
        update_job(job_id, status="error", message=msg, error=msg, progress=0.0)
        append_log(job_id, f"Error: {msg}")
    except Exception as exc:
        msg = f"Unexpected error: {exc}"
        logger.exception("[%s] Unexpected error", job_id)
        update_job(job_id, status="error", message=msg, error=msg, progress=0.0)
        append_log(job_id, f"Error: {msg}")
    finally:
        logger.info("[%s] Cleaning temporary upload and frames", job_id)
        _clear_temp_analysis_files(upload_path)


@bp.route("/health", methods=["GET"])
def health():
    """Lightweight check used by the Flutter app before uploading a video."""
    return jsonify({"ok": True, "log_file": log_file_path()})


@bp.route("/analysis-status/<job_id>", methods=["GET"])
def analysis_status(job_id: str):
    """Poll analysis progress while the background worker runs."""
    job = get_job(job_id)
    if job is None:
        return jsonify({"success": False, "error": "Unknown job id"}), 404
    payload = job.to_dict()
    payload["success"] = True
    return jsonify(payload)


@bp.route("/upload-video", methods=["POST"])
def upload_video():
    """
    Accept multipart ``video``, save to disk, start analysis in a background
    thread, and return ``job_id`` immediately for progress polling.
    """
    video = request.files.get("video")
    if video is None or video.filename is None or not str(video.filename).strip():
        return _error_response(
            "Missing or empty multipart file field 'video'. "
            "Send the file as form-data with field name 'video'.",
            status=400,
        )

    job_id = uuid.uuid4().hex[:8]
    safe = secure_filename(video.filename) or "video"
    unique = uuid.uuid4().hex
    upload_path = UPLOAD_DIR / f"{unique}_{safe}"

    try:
        UPLOAD_DIR.mkdir(parents=True, exist_ok=True)
        logger.info("[%s] Saving upload: %s", job_id, safe)
        video.save(str(upload_path))
        size_mb = upload_path.stat().st_size / (1024 * 1024)
        logger.info("[%s] Upload saved (%.1f MB)", job_id, size_mb)

        create_job(job_id, safe)
        update_job(
            job_id,
            status="queued",
            message="Upload received — starting analysis…",
            progress=8.0,
        )
        append_log(job_id, f"Upload saved ({size_mb:.1f} MB)")

        thread = threading.Thread(
            target=_run_analysis_pipeline,
            args=(job_id, upload_path),
            daemon=True,
            name=f"analysis-{job_id}",
        )
        thread.start()

        return jsonify(
            {
                "success": True,
                "job_id": job_id,
                "filename": safe,
                "size_mb": round(size_mb, 2),
            }
        )
    except OSError as exc:
        logger.exception("[%s] Could not save upload", job_id)
        _clear_temp_analysis_files(upload_path)
        return _error_response(f"File system error: {exc}")


@bp.route("/analyze-video", methods=["POST"])
def analyze_video():
    """
    Legacy synchronous endpoint — saves upload, runs full pipeline, returns report.
    Prefer ``POST /api/upload-video`` + ``GET /api/analysis-status/<job_id>``.
    """
    upload_path: Path | None = None
    job_id = uuid.uuid4().hex[:8]

    try:
        video = request.files.get("video")
        if video is None or video.filename is None or not str(video.filename).strip():
            return _error_response(
                "Missing or empty multipart file field 'video'. "
                "Send the file as form-data with field name 'video'.",
                status=400,
            )

        UPLOAD_DIR.mkdir(parents=True, exist_ok=True)
        safe = secure_filename(video.filename) or "video"
        unique = uuid.uuid4().hex
        upload_path = UPLOAD_DIR / f"{unique}_{safe}"

        logger.info("[%s] Saving upload (sync): %s", job_id, safe)
        video.save(str(upload_path))

        create_job(job_id, safe)
        _run_analysis_pipeline(job_id, upload_path)
        upload_path = None  # worker already cleaned up

        job = get_job(job_id)
        if job is None or job.status == "error":
            err = job.error if job else "Analysis failed"
            return _error_response(err or "Analysis failed")

        return jsonify(
            {
                "success": True,
                "report": job.report,
                "batch_count": job.batch_total,
                "frame_count": job.frame_count,
                "job_id": job_id,
            }
        )

    except Exception as exc:
        logger.exception("[%s] Sync analyze failed", job_id)
        return _error_response(f"Unexpected error: {exc}")
    finally:
        if upload_path is not None:
            _clear_temp_analysis_files(upload_path)
