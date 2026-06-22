"""
In-memory job progress for async video analysis (polled by the Flutter app).
"""

from __future__ import annotations

import threading
from dataclasses import dataclass, field
from typing import Any

_lock = threading.Lock()
_jobs: dict[str, "JobState"] = {}


@dataclass
class JobState:
    job_id: str
    filename: str = ""
    status: str = "queued"  # queued | extracting | analyzing | aggregating | complete | error
    message: str = "Queued"
    progress: float = 0.0  # 0–100
    batch_current: int = 0
    batch_total: int = 0
    frame_count: int = 0
    report: str | None = None
    error: str | None = None
    log: list[str] = field(default_factory=list)

    def to_dict(self) -> dict[str, Any]:
        return {
            "job_id": self.job_id,
            "filename": self.filename,
            "status": self.status,
            "message": self.message,
            "progress": round(self.progress, 1),
            "batch_current": self.batch_current,
            "batch_total": self.batch_total,
            "frame_count": self.frame_count,
            "report": self.report,
            "error": self.error,
            "log": list(self.log),
            "done": self.status in ("complete", "error"),
        }


def create_job(job_id: str, filename: str) -> JobState:
    job = JobState(job_id=job_id, filename=filename, message="Video received")
    with _lock:
        _jobs[job_id] = job
    return job


def get_job(job_id: str) -> JobState | None:
    with _lock:
        return _jobs.get(job_id)


def update_job(job_id: str, **kwargs: Any) -> None:
    with _lock:
        job = _jobs.get(job_id)
        if job is None:
            return
        for key, value in kwargs.items():
            if key == "log_line" and isinstance(value, str):
                job.log.append(value)
                if len(job.log) > 80:
                    job.log = job.log[-80:]
            elif hasattr(job, key):
                setattr(job, key, value)


def append_log(job_id: str, line: str) -> None:
    update_job(job_id, log_line=line)


def remove_job(job_id: str) -> None:
    with _lock:
        _jobs.pop(job_id, None)
