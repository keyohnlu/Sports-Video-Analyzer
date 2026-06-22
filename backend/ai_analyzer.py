"""
Vision analysis and full-game synthesis for water polo (OpenAI only).

Uses GPT-4o vision for each frame batch, then chunked GPT-4o text calls to
aggregate segment write-ups into a structured report (long games are summarized
in parts so requests stay within OpenAI token limits).
"""

from __future__ import annotations

import base64
import logging
import os
import time
from collections.abc import Callable
from pathlib import Path

from dotenv import load_dotenv
from openai import APIConnectionError as OpenAIAPIConnectionError
from openai import APIError as OpenAIAPIError
from openai import AuthenticationError as OpenAIAuthenticationError
from openai import OpenAI, OpenAIError, RateLimitError as OpenAIRateLimitError

from video_processor import EXTRACTION_INTERVAL_SECONDS, FRAMES_PER_BATCH

load_dotenv()

logger = logging.getLogger(__name__)

VISION_MODEL = "gpt-4o"
AGGREGATE_MODEL = "gpt-4o"

# Must match :func:`video_processor.batch_frames` labeling (10 frames × 3 s).
_SECONDS_PER_BATCH = FRAMES_PER_BATCH * EXTRACTION_INTERVAL_SECONDS

# ~12 × 30s segments per intermediate summary keeps requests under TPM limits.
SEGMENTS_PER_CHUNK = 12
_OPENAI_MAX_RETRIES = 5

AGGREGATE_PROMPT = """You are a water polo coaching assistant. Below is a time-segmented analysis of a full water polo game, broken into 30-second intervals.
Synthesize this into a structured game report with the following sections:
- Game Summary (overall flow and result if visible)
- Key Moments Timeline (notable events with timestamps)
- Offensive Patterns (recurring attacking plays observed)
- Defensive Patterns (recurring defensive structures observed)
- Areas for Improvement (based on what was observed)
Be specific, use the timestamps provided, and avoid repeating the same point multiple times."""

CHUNK_SUMMARY_PROMPT = """You are a water polo coaching assistant. Below are consecutive 30-second segment analyses from one portion of a game.
Write a concise summary (under 500 words) for this portion only. Include:
- The time range covered
- Key moments with timestamps
- Notable offensive and defensive patterns in this portion
Do not repeat the same point twice."""

FINAL_FROM_SECTIONS_PROMPT = """You are a water polo coaching assistant. Below are section summaries from different portions of the same full game (in chronological order).
Synthesize them into one structured game report with the following sections:
- Game Summary (overall flow and result if visible)
- Key Moments Timeline (notable events with timestamps)
- Offensive Patterns (recurring attacking plays observed)
- Defensive Patterns (recurring defensive structures observed)
- Areas for Improvement (based on what was observed)
Be specific, use the timestamps provided, and avoid repeating the same point multiple times."""

SYSTEM_PROMPT = (
    "You are an expert water polo analyst. Analyze the provided frames carefully "
    "and return a structured analysis."
)

AGGREGATE_SYSTEM_PROMPT = (
    "You are an expert water polo coaching assistant. Synthesize detailed "
    "segment analyses into one clear, structured game report."
)

CHUNK_SYSTEM_PROMPT = (
    "You are an expert water polo coaching assistant. Condense detailed segment "
    "notes into a clear summary for one portion of a game."
)

USER_PROMPT_TEMPLATE = """These frames are from a water polo game, covering the time range: {time_range}.
For this segment, identify and describe:
- Player positions and formations (attack vs defense)
- Ball location and movement
- Play type (e.g. power play, counter attack, set play, transition)
- Any notable events (e.g. shot on goal, turnover, foul, goal scored)
Be specific and detailed. Avoid generic statements."""


class BatchAnalysisError(Exception):
    """Raised when batch input is invalid or an OpenAI request fails."""


ProgressCallback = Callable[[str, float], None]


def _require_openai_key() -> str:
    api_key = os.getenv("OPENAI_API_KEY", "").strip()
    if not api_key or api_key.startswith("REPLACE_"):
        raise BatchAnalysisError(
            "OPENAI_API_KEY is not set. Add it to your environment or `.env` file."
        )
    return api_key


def _jpeg_base64_data_url(frame_path: str) -> str:
    """Read a JPEG file from disk and return a data URL suitable for the vision API."""
    path = Path(frame_path)
    if not path.is_file():
        raise BatchAnalysisError(f"Frame file not found or not a file: {path}")
    raw = path.read_bytes()
    b64 = base64.b64encode(raw).decode("ascii")
    return f"data:image/jpeg;base64,{b64}"


def _rate_limit_message(exc: OpenAIRateLimitError) -> str:
    detail = str(exc).lower()
    if "too large" in detail or "tokens per min" in detail:
        return (
            "OpenAI rejected the request because it exceeded your account's token "
            "limit for a single request. Long videos are summarized in smaller "
            "parts automatically — restart the backend and try again."
        )
    return (
        "OpenAI rate limit reached (too many requests). Wait a minute and try again, "
        "or use a shorter video."
    )


def _openai_completion_text(
    client: OpenAI,
    *,
    model: str,
    messages: list[dict],
    label: str,
) -> str:
    last_exc: Exception | None = None
    for attempt in range(_OPENAI_MAX_RETRIES):
        try:
            response = client.chat.completions.create(
                model=model,
                messages=messages,
            )
            choices = response.choices
            if not choices:
                raise BatchAnalysisError(
                    f"OpenAI returned no completion choices ({label})."
                )

            text = choices[0].message.content
            if text is None or not str(text).strip():
                raise BatchAnalysisError(f"OpenAI returned empty text ({label}).")

            return str(text).strip()
        except OpenAIAuthenticationError as exc:
            raise BatchAnalysisError(
                "OpenAI authentication failed. Verify OPENAI_API_KEY is valid."
            ) from exc
        except OpenAIRateLimitError as exc:
            last_exc = exc
            detail = str(exc).lower()
            # Token-size limits will not succeed on retry.
            if "too large" in detail or "tokens per min" in detail:
                raise BatchAnalysisError(_rate_limit_message(exc)) from exc
            if attempt < _OPENAI_MAX_RETRIES - 1:
                wait = min(30.0, 2.0 ** attempt + 1.0)
                logger.warning(
                    "%s: rate limited, retry %d/%d in %.1fs",
                    label,
                    attempt + 1,
                    _OPENAI_MAX_RETRIES,
                    wait,
                )
                time.sleep(wait)
                continue
            raise BatchAnalysisError(_rate_limit_message(exc)) from exc
        except OpenAIAPIConnectionError as exc:
            raise BatchAnalysisError(
                "Could not reach the OpenAI API. Check your network connection."
            ) from exc
        except OpenAIAPIError as exc:
            raise BatchAnalysisError(f"OpenAI API error ({label}): {exc}") from exc
        except OpenAIError as exc:
            raise BatchAnalysisError(f"OpenAI client error ({label}): {exc}") from exc

    if last_exc is not None:
        raise BatchAnalysisError(_rate_limit_message(last_exc)) from last_exc
    raise BatchAnalysisError(f"OpenAI request failed ({label}).")


def analyze_batch(batch: dict) -> str:
    """
    Analyze one batch of frames with GPT-4o vision in a single API call.

    Expects ``batch`` shaped like :func:`video_processor.batch_frames` output:
    ``batch_index``, ``time_range``, and ``frames`` (ordered list of JPEG paths).

    Returns:
        The model's analysis as a plain string (assistant message content).

    Raises:
        BatchAnalysisError: Invalid batch, missing API key, unreadable frames,
            or an OpenAI / network error.
    """
    required_keys = {"batch_index", "time_range", "frames"}
    missing = required_keys - set(batch.keys())
    if missing:
        raise BatchAnalysisError(f"Batch dict missing keys: {sorted(missing)}")

    time_range = batch["time_range"]
    batch_index = batch.get("batch_index", "?")
    frames = batch["frames"]
    if not isinstance(frames, list) or not all(isinstance(p, str) for p in frames):
        raise BatchAnalysisError("`frames` must be a list of file path strings.")
    if not frames:
        raise BatchAnalysisError("Batch has no frames to analyze.")

    api_key = _require_openai_key()

    user_text = USER_PROMPT_TEMPLATE.format(time_range=time_range)
    user_content: list[dict] = [{"type": "text", "text": user_text}]
    for path in frames:
        url = _jpeg_base64_data_url(path)
        user_content.append(
            {
                "type": "image_url",
                "image_url": {"url": url, "detail": "auto"},
            }
        )

    logger.info(
        "OpenAI vision: batch %s (%s), %d frame(s), model=%s",
        batch_index,
        time_range,
        len(frames),
        VISION_MODEL,
    )

    client = OpenAI(api_key=api_key)
    return _openai_completion_text(
        client,
        model=VISION_MODEL,
        messages=[
            {"role": "system", "content": SYSTEM_PROMPT},
            {"role": "user", "content": user_content},
        ],
        label=f"vision batch {batch_index}",
    )


def _time_range_for_batch_index(batch_index: int) -> str:
    """Same 30-second window labels as :func:`video_processor.batch_frames` (1-based index)."""
    t0 = (batch_index - 1) * _SECONDS_PER_BATCH
    t1 = batch_index * _SECONDS_PER_BATCH
    return f"{t0}s–{t1}s"


def _build_numbered_segment_document(
    per_batch_analyses: list[str],
    *,
    start_index: int = 1,
) -> str:
    parts: list[str] = []
    for offset, analysis in enumerate(per_batch_analyses):
        batch_num = start_index + offset
        time_range = _time_range_for_batch_index(batch_num)
        parts.append(f"{batch_num}. [{time_range}]\n{analysis.strip()}")
    return "\n\n".join(parts)


def _chunk_segments(
    client: OpenAI,
    segments: list[str],
    start_index: int,
    label: str,
) -> str:
    segment_doc = _build_numbered_segment_document(segments, start_index=start_index)
    user_content = f"{CHUNK_SUMMARY_PROMPT}\n\n{segment_doc}"
    return _openai_completion_text(
        client,
        model=AGGREGATE_MODEL,
        messages=[
            {"role": "system", "content": CHUNK_SYSTEM_PROMPT},
            {"role": "user", "content": user_content},
        ],
        label=label,
    )


def _chunk_section_summaries(
    client: OpenAI,
    sections: list[str],
    label: str,
) -> str:
    doc = "\n\n".join(
        f"### Section {i + 1}\n{section.strip()}" for i, section in enumerate(sections)
    )
    user_content = (
        "Condense these consecutive game-section summaries into one shorter summary "
        "(under 500 words), keeping timestamps and key patterns.\n\n" + doc
    )
    return _openai_completion_text(
        client,
        model=AGGREGATE_MODEL,
        messages=[
            {"role": "system", "content": CHUNK_SYSTEM_PROMPT},
            {"role": "user", "content": user_content},
        ],
        label=label,
    )


def _final_report_from_segments(client: OpenAI, segments: list[str], start_index: int) -> str:
    segment_doc = _build_numbered_segment_document(segments, start_index=start_index)
    user_content = f"{AGGREGATE_PROMPT}\n\n{segment_doc}"
    return _openai_completion_text(
        client,
        model=AGGREGATE_MODEL,
        messages=[
            {"role": "system", "content": AGGREGATE_SYSTEM_PROMPT},
            {"role": "user", "content": user_content},
        ],
        label="aggregate report",
    )


def _final_report_from_sections(client: OpenAI, sections: list[str]) -> str:
    doc = "\n\n".join(
        f"### Section {i + 1}\n{section.strip()}" for i, section in enumerate(sections)
    )
    user_content = f"{FINAL_FROM_SECTIONS_PROMPT}\n\n{doc}"
    return _openai_completion_text(
        client,
        model=AGGREGATE_MODEL,
        messages=[
            {"role": "system", "content": AGGREGATE_SYSTEM_PROMPT},
            {"role": "user", "content": user_content},
        ],
        label="final report from sections",
    )


def _aggregate_segment_level(
    client: OpenAI,
    segments: list[str],
    *,
    start_index: int,
    progress_callback: ProgressCallback | None,
    depth: int,
) -> str:
    n = len(segments)
    if n <= SEGMENTS_PER_CHUNK:
        if progress_callback:
            progress_callback("Writing final game report…", 90.0 + depth)
        return _final_report_from_segments(client, segments, start_index)

    chunk_count = (n + SEGMENTS_PER_CHUNK - 1) // SEGMENTS_PER_CHUNK
    summaries: list[str] = []
    for chunk_idx in range(chunk_count):
        offset = chunk_idx * SEGMENTS_PER_CHUNK
        chunk = segments[offset : offset + SEGMENTS_PER_CHUNK]
        chunk_start = start_index + offset
        if progress_callback:
            pct = 82.0 + (10.0 * chunk_idx / max(chunk_count, 1))
            progress_callback(
                f"Summarizing game portion {chunk_idx + 1}/{chunk_count}…",
                pct,
            )
        logger.info(
            "OpenAI chunk summary: segments %d–%d (%d/%d)",
            chunk_start,
            chunk_start + len(chunk) - 1,
            chunk_idx + 1,
            chunk_count,
        )
        summary = _chunk_segments(
            client,
            chunk,
            chunk_start,
            label=f"chunk summary {chunk_idx + 1}/{chunk_count}",
        )
        t0 = _time_range_for_batch_index(chunk_start).split("–")[0]
        t1 = _time_range_for_batch_index(chunk_start + len(chunk) - 1).split("–")[1]
        summaries.append(f"[{t0}–{t1}]\n{summary}")

    return _aggregate_section_level(
        client,
        summaries,
        progress_callback=progress_callback,
        depth=depth + 1,
    )


def _aggregate_section_level(
    client: OpenAI,
    sections: list[str],
    *,
    progress_callback: ProgressCallback | None,
    depth: int,
) -> str:
    n = len(sections)
    if n <= SEGMENTS_PER_CHUNK:
        if progress_callback:
            progress_callback("Writing final game report…", 92.0)
        return _final_report_from_sections(client, sections)

    chunk_count = (n + SEGMENTS_PER_CHUNK - 1) // SEGMENTS_PER_CHUNK
    condensed: list[str] = []
    for chunk_idx in range(chunk_count):
        offset = chunk_idx * SEGMENTS_PER_CHUNK
        chunk = sections[offset : offset + SEGMENTS_PER_CHUNK]
        if progress_callback:
            pct = 88.0 + (6.0 * chunk_idx / max(chunk_count, 1))
            progress_callback(
                f"Condensing report sections {chunk_idx + 1}/{chunk_count}…",
                pct,
            )
        condensed.append(
            _chunk_section_summaries(
                client,
                chunk,
                label=f"section condense {chunk_idx + 1}/{chunk_count}",
            )
        )

    return _aggregate_section_level(
        client,
        condensed,
        progress_callback=progress_callback,
        depth=depth + 1,
    )


def aggregate_analysis(
    per_batch_analyses: list[str],
    *,
    progress_callback: ProgressCallback | None = None,
) -> str:
    """
    Turn ordered per-batch analyses into one structured game report via OpenAI.

    Long games are summarized in chunks first so each API request stays within
    OpenAI token limits.

    Args:
        per_batch_analyses: Each string should be the return value of
            :func:`analyze_batch` for successive batches (same order as
            :func:`video_processor.batch_frames`).
        progress_callback: Optional ``(message, progress_percent)`` updates.

    Returns:
        Final report as a plain string.

    Raises:
        BatchAnalysisError: Empty input, missing ``OPENAI_API_KEY``, or OpenAI errors.
    """
    if not per_batch_analyses:
        raise BatchAnalysisError("No per-batch analyses to aggregate.")
    if not all(isinstance(s, str) for s in per_batch_analyses):
        raise BatchAnalysisError("per_batch_analyses must contain only strings.")

    api_key = _require_openai_key()
    client = OpenAI(api_key=api_key)

    logger.info(
        "OpenAI aggregate: %d segment(s), chunked=%s, model=%s",
        len(per_batch_analyses),
        len(per_batch_analyses) > SEGMENTS_PER_CHUNK,
        AGGREGATE_MODEL,
    )

    if progress_callback:
        progress_callback("Starting final report…", 82.0)

    return _aggregate_segment_level(
        client,
        per_batch_analyses,
        start_index=1,
        progress_callback=progress_callback,
        depth=0,
    )
