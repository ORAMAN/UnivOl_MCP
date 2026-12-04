"""Token-protected HTTP upload endpoint for media files sent by OLLamaLETA."""
from __future__ import annotations

import hmac
import json
import logging
import os
import re
import tempfile
import threading
import time
import uuid
from datetime import UTC, datetime, timedelta
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path
from urllib.parse import urlparse

log = logging.getLogger("web-search-mcp.media-upload")

ALLOWED_EXTENSIONS = {
    ".mp4", ".mov", ".mkv", ".avi", ".webm", ".m4v",
    ".mp3", ".wav", ".m4a", ".flac", ".aac", ".ogg", ".opus", ".wma",
}


def _upload_directory() -> Path:
    configured = os.getenv("MEDIA_UPLOAD_DIR", "").strip()
    path = Path(configured).expanduser() if configured else (
        Path(tempfile.gettempdir()) / "UnivOl_MCP_Media"
    )
    path.mkdir(parents=True, exist_ok=True)
    return path.resolve()


def _cleanup_old_uploads(directory: Path, retention_hours: int = 24) -> None:
    cutoff = datetime.now(UTC) - timedelta(hours=retention_hours)
    for item in directory.iterdir():
        try:
            if item.is_file() and datetime.fromtimestamp(item.stat().st_mtime, UTC) < cutoff:
                item.unlink(missing_ok=True)
        except OSError:
            log.warning("Could not remove expired media upload: %s", item)


def start_media_upload_server() -> ThreadingHTTPServer | None:
    """Start the upload endpoint only when a non-empty bearer token is configured."""
    token = os.getenv("MEDIA_UPLOAD_TOKEN", "").strip()
    if len(token) < 20:
        log.warning(
            "Media upload is disabled: set MEDIA_UPLOAD_TOKEN to a random value "
            "of at least 20 characters."
        )
        return None

    host = os.getenv("MEDIA_UPLOAD_HOST", "0.0.0.0").strip() or "0.0.0.0"
    try:
        port = int(os.getenv("MEDIA_UPLOAD_PORT", "8766"))
        max_bytes = int(float(os.getenv("MEDIA_UPLOAD_MAX_MB", "512")) * 1024 * 1024)
        retention_hours = max(1, int(os.getenv("MEDIA_UPLOAD_RETENTION_HOURS", "24")))
    except ValueError as exc:
        raise SystemExit(f"Invalid media upload server setting: {exc}") from exc

    if not 1 <= port <= 65535 or max_bytes <= 0:
        raise SystemExit("MEDIA_UPLOAD_PORT and MEDIA_UPLOAD_MAX_MB must be positive valid values")

    directory = _upload_directory()
    _cleanup_old_uploads(directory, retention_hours)

    class UploadHandler(BaseHTTPRequestHandler):
        server_version = "UnivOlMediaUpload/1.0"

        def _send(self, status: int, payload: dict[str, object]) -> None:
            body = json.dumps(payload, ensure_ascii=False).encode("utf-8")
            self.send_response(status)
            self.send_header("Content-Type", "application/json; charset=utf-8")
            self.send_header("Content-Length", str(len(body)))
            self.send_header("Cache-Control", "no-store")
            self.end_headers()
            self.wfile.write(body)

        def do_GET(self) -> None:
            if urlparse(self.path).path == "/health":
                self._send(200, {"status": "ok", "max_upload_bytes": max_bytes})
            else:
                self._send(404, {"error": "Not found"})

        def do_POST(self) -> None:
            if urlparse(self.path).path != "/upload":
                self._send(404, {"error": "Not found"})
                return

            supplied = self.headers.get("Authorization", "")
            expected = f"Bearer {token}"
            if not hmac.compare_digest(supplied, expected):
                self._send(401, {"error": "Unauthorized"})
                return

            try:
                length = int(self.headers.get("Content-Length", "0"))
            except ValueError:
                length = 0
            if length <= 0:
                self._send(411, {"error": "Content-Length is required"})
                return
            if length > max_bytes:
                self._send(413, {"error": f"File exceeds upload limit ({max_bytes} bytes)"})
                return

            original = self.headers.get("X-Filename", "media.bin")
            original = original.replace("\\", "/").split("/")[-1].strip()
            original = re.sub(r"[^A-Za-z0-9А-Яа-яЁё._ -]", "_", original)[:160] or "media"
            suffix = Path(original).suffix.lower()
            if suffix not in ALLOWED_EXTENSIONS:
                self._send(415, {"error": f"Unsupported media extension: {suffix or '(none)'}"})
                return

            target = directory / f"{uuid.uuid4().hex}{suffix}"
            remaining = length
            try:
                with target.open("xb") as stream:
                    while remaining:
                        chunk = self.rfile.read(min(1024 * 1024, remaining))
                        if not chunk:
                            raise OSError("Upload ended before Content-Length bytes were received")
                        stream.write(chunk)
                        remaining -= len(chunk)
            except OSError as exc:
                target.unlink(missing_ok=True)
                self._send(400, {"error": f"Upload failed: {exc}"})
                return

            self._send(200, {
                "file_path": str(target),
                "original_name": original,
                "size": length,
            })

        def log_message(self, fmt: str, *args: object) -> None:
            log.info("Media upload client %s - %s", self.client_address[0], fmt % args)

    httpd = ThreadingHTTPServer((host, port), UploadHandler)
    httpd.daemon_threads = True
    thread = threading.Thread(
        target=httpd.serve_forever,
        name="media-upload-http",
        daemon=True,
    )
    thread.start()

    def cleanup_loop() -> None:
        while True:
            time.sleep(3600)
            _cleanup_old_uploads(directory, retention_hours)

    threading.Thread(
        target=cleanup_loop,
        name="media-upload-cleanup",
        daemon=True,
    ).start()
    log.info(
        "Media upload endpoint: http://%s:%s/upload (max %.0f MB)",
        host,
        port,
        max_bytes / 1024 / 1024,
    )
    return httpd
