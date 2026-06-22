"""
Shared logging setup for the analysis backend.

Logs go to the console and to ``backend/logs/analysis.log``.
"""

from __future__ import annotations

import logging
from pathlib import Path

_BACKEND_DIR = Path(__file__).resolve().parent
LOG_DIR = _BACKEND_DIR / "logs"
LOG_FILE = LOG_DIR / "analysis.log"

_CONFIGURED = False


def setup_logging() -> None:
    global _CONFIGURED
    if _CONFIGURED:
        return

    LOG_DIR.mkdir(parents=True, exist_ok=True)

    formatter = logging.Formatter(
        "%(asctime)s [%(levelname)s] %(name)s: %(message)s",
        datefmt="%Y-%m-%d %H:%M:%S",
    )

    root = logging.getLogger()
    root.setLevel(logging.INFO)

    console = logging.StreamHandler()
    console.setFormatter(formatter)
    root.addHandler(console)

    file_handler = logging.FileHandler(LOG_FILE, encoding="utf-8")
    file_handler.setFormatter(formatter)
    root.addHandler(file_handler)

    _CONFIGURED = True


def log_file_path() -> str:
    """Absolute path to the analysis log file (for API responses / docs)."""
    return str(LOG_FILE.resolve())
