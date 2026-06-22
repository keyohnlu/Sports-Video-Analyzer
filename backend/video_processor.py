"""
Video frame extraction for water polo game analysis.

Uses FFmpeg (via ffmpeg-python) to sample still frames at a fixed interval
without wiring into Flask routes.
"""

from __future__ import annotations

import os
import re
import shutil
import sys
from pathlib import Path

import ffmpeg


# Directory name fixed for this feature (relative to this package file).
FRAMES_DIR_NAME = "frames_temp"

# Batching: extraction uses one frame every 3 seconds; 10 frames ≈ 30 seconds of timeline.
FRAMES_PER_BATCH = 10
EXTRACTION_INTERVAL_SECONDS = 3

# ffmpeg-python subprocess name must be ``ffmpeg`` / ``ffmpeg.exe`` — imageio ships
# a differently named binary, so we mirror it here once.
_FFMPEG_SHIM_DIR = Path(__file__).resolve().parent / ".ffmpeg_bin"


class VideoProcessingError(Exception):
    """Raised when input validation fails or FFmpeg cannot complete extraction."""


def resolve_ffmpeg_executable() -> str | None:
    """
    Return an FFmpeg binary path if one can be found.

    Checks PATH, the imageio-ffmpeg wheel (pip), then common Windows install dirs.
    """
    found = shutil.which("ffmpeg")
    if found:
        return found

    try:
        import imageio_ffmpeg

        bundled = imageio_ffmpeg.get_ffmpeg_exe()
        if bundled and Path(bundled).is_file():
            return bundled
    except Exception:
        pass

    if sys.platform == "win32":
        program_files = os.environ.get("ProgramFiles", r"C:\Program Files")
        local_app = os.environ.get("LOCALAPPDATA", "")
        for candidate in (
            Path(r"C:\ffmpeg\bin\ffmpeg.exe"),
            Path(program_files) / "ffmpeg" / "bin" / "ffmpeg.exe",
            Path(local_app) / "Microsoft" / "WinGet" / "Links" / "ffmpeg.exe",
        ):
            if candidate.is_file():
                return str(candidate)

    return None


def _system_ffmpeg_on_path() -> str | None:
    """Return ``ffmpeg`` from PATH only (not the imageio bundle path)."""
    return shutil.which("ffmpeg") or shutil.which("ffmpeg.exe")


def _ensure_ffmpeg_shim() -> Path | None:
    """
    Ensure ``backend/.ffmpeg_bin/ffmpeg.exe`` exists for ffmpeg-python.

    imageio-ffmpeg installs ``ffmpeg-win-x86_64-v7.1.exe``; copying it to a
    predictable name lets ``ffmpeg.run(..., cmd=...)`` work on Windows.
    """
    system = _system_ffmpeg_on_path()
    if system:
        return Path(system)

    source = resolve_ffmpeg_executable()
    if source is None:
        return None

    _FFMPEG_SHIM_DIR.mkdir(parents=True, exist_ok=True)
    shim_name = "ffmpeg.exe" if sys.platform == "win32" else "ffmpeg"
    shim = _FFMPEG_SHIM_DIR / shim_name
    source_path = Path(source)
    if not shim.is_file() or shim.stat().st_size != source_path.stat().st_size:
        shutil.copy2(source_path, shim)
    return shim


def ffmpeg_command() -> str:
    """Executable path/name passed to ``ffmpeg.run``."""
    system = _system_ffmpeg_on_path()
    if system:
        return system
    shim = _ensure_ffmpeg_shim()
    if shim is not None:
        return str(shim)
    return "ffmpeg"


def ensure_ffmpeg_on_path() -> None:
    """Warm up FFmpeg resolution (builds shim if needed)."""
    _ensure_ffmpeg_shim()


def _require_ffmpeg() -> str:
    cmd = ffmpeg_command()
    if not Path(cmd).is_file() and _system_ffmpeg_on_path() is None:
        raise VideoProcessingError(
            "FFmpeg executable not found. The analysis server needs FFmpeg to read your video.\n"
            "In the backend folder run: pip install imageio-ffmpeg\n"
            "Then stop the server (Ctrl+C) and run: python app.py\n"
            "Or install system FFmpeg: winget install Gyan.FFmpeg"
        )
    return cmd


def _frames_output_dir() -> Path:
    """Absolute path to `frames_temp/` next to this module."""
    return Path(__file__).resolve().parent / FRAMES_DIR_NAME


def extract_frames_every_three_seconds(video_path: str) -> list[str]:
    """
    Extract one JPEG frame every 3 seconds from the given video.

    Frames are written to ``backend/frames_temp/`` as ``frame_0001.jpg``,
    ``frame_0002.jpg``, … in chronological order.

    Args:
        video_path: Filesystem path to a readable video file.

    Returns:
        Ordered list of absolute paths to each extracted JPEG.

    Raises:
        VideoProcessingError: Missing file, not a file, FFmpeg missing, or
            FFmpeg reported an error while processing.
    """
    # --- Validate input path before touching FFmpeg ---
    path = Path(video_path).expanduser()
    if not path.exists():
        raise VideoProcessingError(f"Video path does not exist: {path}")
    if not path.is_file():
        raise VideoProcessingError(f"Video path is not a file: {path}")

    ffmpeg_cmd = _require_ffmpeg()

    # --- Prepare output directory (clear prior JPEGs to avoid mixed runs) ---
    out_dir = _frames_output_dir()
    out_dir.mkdir(parents=True, exist_ok=True)
    for old in out_dir.glob("frame_*.jpg"):
        try:
            old.unlink()
        except OSError as exc:
            raise VideoProcessingError(
                f"Could not remove stale frame file: {old}: {exc}"
            ) from exc

    # FFmpeg image2 pattern: one path with printf-style serial number.
    output_pattern = str(out_dir / "frame_%04d.jpg")

    # --- Build FFmpeg graph: fps filter = 1 frame every 3 seconds ---
    # ``fps=1/3`` is the standard way to express "one third of a frame per
    # second", i.e. one frame every three seconds, independent of source fps.
    inp = ffmpeg.input(str(path.resolve()))
    video = inp.video.filter("fps", fps="1/3")
    # image2 muxer = numbered still sequence; MJPEG + q:v for reasonable JPEG size.
    out = ffmpeg.output(
        video,
        output_pattern,
        f="image2",
        vcodec="mjpeg",
        **{"q:v": "2"},
    )

    # overwrite_output() avoids prompts if files somehow already exist.
    try:
        ffmpeg.run(
            out.overwrite_output(),
            cmd=ffmpeg_cmd,
            capture_stdout=True,
            capture_stderr=True,
            quiet=True,
        )
    except FileNotFoundError as exc:
        # FFmpeg binary not on PATH (common misconfiguration).
        raise VideoProcessingError(
            "FFmpeg executable not found. Install FFmpeg and ensure it is on your PATH."
        ) from exc
    except ffmpeg.Error as exc:
        stderr = (
            exc.stderr.decode(errors="replace")
            if getattr(exc, "stderr", None)
            else str(exc)
        )
        raise VideoProcessingError(
            f"FFmpeg failed while extracting frames. stderr:\n{stderr.strip()}"
        ) from exc

    # --- Collect outputs in numeric order (not lexicographic: frame_10000 before frame_9999) ---
    def _frame_index(path: Path) -> int:
        match = re.search(r"(\d+)", path.stem)
        return int(match.group(1)) if match else 0

    frames = sorted(out_dir.glob("frame_*.jpg"), key=_frame_index)
    if not frames:
        raise VideoProcessingError(
            "FFmpeg finished but no JPEG frames were produced. "
            "The file may be unreadable, empty, or not a supported video container."
        )

    return [str(p.resolve()) for p in frames]


def batch_frames(frame_paths: list[str]) -> list[dict]:
    """
    Group ordered frame paths into fixed-size batches for downstream analysis.

    Each batch holds up to ``FRAMES_PER_BATCH`` frames. With a 3-second extraction
    step, that is ``10 * 3 == 30`` seconds of video timeline per batch label.

    Args:
        frame_paths: Paths from :func:`extract_frames_every_three_seconds`, in
            chronological order (oldest segment of the video first).

    Returns:
        A list of dicts, each with ``batch_index`` (1-based), ``time_range``
        (e.g. ``"0s–30s"`` using an en dash), and ``frames`` (paths in order).
        Empty input yields an empty list.
    """
    if not frame_paths:
        return []

    # Seconds of timeline covered by one full batch: 10 frames × 3 s spacing.
    seconds_per_batch = FRAMES_PER_BATCH * EXTRACTION_INTERVAL_SECONDS

    batches: list[dict] = []
    # Walk the ordered list in chunks of 10; batch_index is 1-based for display.
    for batch_index, start in enumerate(
        range(0, len(frame_paths), FRAMES_PER_BATCH),
        start=1,
    ):
        chunk = frame_paths[start : start + FRAMES_PER_BATCH]

        # Label uses fixed 30-second windows aligned to the batch slot, not the
        # timestamp of the last frame in the chunk (e.g. batch 1 is always 0–30s).
        # A short final batch still gets the same window label for that slot
        # (e.g. only 3 frames in "60s–90s" if the video ended there).
        range_start_sec = (batch_index - 1) * seconds_per_batch
        range_end_sec = batch_index * seconds_per_batch
        time_range = f"{range_start_sec}s–{range_end_sec}s"

        batches.append(
            {
                "batch_index": batch_index,
                "time_range": time_range,
                "frames": chunk,
            }
        )

    return batches


def _demo_cli() -> int:
    """
    Minimal CLI for manual testing: ``python video_processor.py <video.mp4>``.
    """
    if len(sys.argv) != 2:
        print("Usage: python video_processor.py <path-to-video>", file=sys.stderr)
        return 2
    try:
        paths = extract_frames_every_three_seconds(sys.argv[1])
    except VideoProcessingError as exc:
        print(f"Error: {exc}", file=sys.stderr)
        return 1
    print(f"Extracted {len(paths)} frame(s) into {_frames_output_dir()}:")
    for p in paths:
        print(f"  {p}")
    return 0


if __name__ == "__main__":
    raise SystemExit(_demo_cli())
