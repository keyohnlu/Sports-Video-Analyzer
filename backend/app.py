"""
Flask application entrypoint for the water polo analysis backend.
"""

from __future__ import annotations

from flask import Flask

from analysis_routes import bp as analysis_bp
from logging_config import log_file_path, setup_logging
from video_processor import ffmpeg_command, ensure_ffmpeg_on_path


def create_app() -> Flask:
    setup_logging()
    ensure_ffmpeg_on_path()
    app = Flask(__name__)
    app.register_blueprint(analysis_bp)

    @app.get("/api/ffmpeg-status")
    def ffmpeg_status():
        cmd = ffmpeg_command()
        from pathlib import Path

        ok = Path(cmd).is_file() or __import__("shutil").which(cmd) is not None
        return {"ok": ok, "path": cmd}

    return app


app = create_app()


if __name__ == "__main__":
    setup_logging()
    import logging

    logging.getLogger(__name__).info("Analysis log file: %s", log_file_path())
    app.run(host="0.0.0.0", port=5000, debug=True)
