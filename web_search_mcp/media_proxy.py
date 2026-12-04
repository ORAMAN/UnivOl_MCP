"""Proxy tools from the local mov-transcriber-mcp service into UnivOl_MCP."""
from __future__ import annotations

import json
import logging
import math
import os
import tempfile
from pathlib import Path
from typing import Any

from mcp import ClientSession

log = logging.getLogger("web-search-mcp.media")

try:
    from mcp.client.streamable_http import streamablehttp_client as _http_client
    _MCP_SDK_V2 = False
except ImportError:
    from mcp.client.streamable_http import streamable_http_client as _http_client
    _MCP_SDK_V2 = True


def _serialise_result(result: Any) -> str:
    """Preserve text and image blocks in a JSON envelope understood by OLLamaLETA."""
    text_parts: list[str] = []
    images: list[dict[str, str]] = []
    max_image_bytes = max(256_000, int(os.getenv("MEDIA_MAX_IMAGE_BYTES", "24000000")))
    used_image_bytes = 0

    for item in getattr(result, "content", []) or []:
        kind = getattr(item, "type", "")
        if kind == "text":
            text_parts.append(str(getattr(item, "text", "")))
        elif kind == "image":
            data = getattr(item, "data", None)
            mime_type = getattr(item, "mimeType", None) or getattr(item, "mime_type", None)
            if not data or not mime_type:
                continue
            estimated_bytes = (len(data) * 3) // 4
            if used_image_bytes + estimated_bytes > max_image_bytes:
                text_parts.append(
                    "[Часть кадров не передана модели: превышен лимит размера изображений.]"
                )
                break
            images.append({"data": str(data), "mimeType": str(mime_type)})
            used_image_bytes += estimated_bytes
        else:
            text_parts.append(str(item))

    structured = getattr(result, "structuredContent", None)
    if structured is None:
        structured = getattr(result, "structured_content", None)
    if structured is not None and not text_parts:
        text_parts.append(json.dumps(structured, ensure_ascii=False, default=str))

    payload: dict[str, Any] = {
        "_media_mcp_result": True,
        "text": "\n".join(part for part in text_parts if part).strip()
        or "(mov-transcriber-mcp не вернул текст)",
        "images": images,
    }
    if bool(getattr(result, "isError", False) or getattr(result, "is_error", False)):
        payload["error"] = True
    return json.dumps(payload, ensure_ascii=False)


def _media_max_sse_event_size() -> int:
    """Return a bounded SSE event limit for the trusted local media backend."""
    default = 64 * 1024 * 1024
    raw = os.getenv("MEDIA_MAX_SSE_EVENT_SIZE", str(default)).strip()
    try:
        value = int(raw)
    except ValueError:
        log.warning("Invalid MEDIA_MAX_SSE_EVENT_SIZE=%r; using %d bytes", raw, default)
        return default

    minimum = 1024 * 1024
    maximum = 256 * 1024 * 1024
    if not minimum <= value <= maximum:
        log.warning(
            "MEDIA_MAX_SSE_EVENT_SIZE must be between %d and %d bytes; using %d",
            minimum,
            maximum,
            default,
        )
        return default
    return value


def _media_streamable_http_options() -> dict[str, int]:
    """Raise the per-event limit only for the local media Streamable HTTP client."""
    if _MCP_SDK_V2:
        return {"max_sse_event_size": _media_max_sse_event_size()}
    return {}


def _format_exception(exc: Exception) -> str:
    """Include leaf exceptions hidden inside AnyIO/asyncio ExceptionGroup."""
    nested = getattr(exc, "exceptions", None)
    if nested:
        details = "; ".join(_format_exception(item) for item in nested)
        return f"{type(exc).__name__}: {exc} [вложенные ошибки: {details}]"
    return f"{type(exc).__name__}: {exc}"


def _validate_media_path(value: str) -> str:
    """Restrict upstream file access to explicitly allowed media directories."""
    candidate = Path(value).expanduser().resolve(strict=True)
    if not candidate.is_file():
        raise ValueError("Медиафайл не является обычным файлом.")

    configured = os.getenv("MEDIA_ALLOWED_DIRS", "").strip()
    if configured:
        roots = [
            Path(item.strip()).expanduser().resolve()
            for item in configured.split(os.pathsep)
            if item.strip()
        ]
    else:
        upload_dir = os.getenv("MEDIA_UPLOAD_DIR", "").strip()
        default_dir = Path(upload_dir).expanduser() if upload_dir else (
            Path(tempfile.gettempdir()) / "UnivOl_MCP_Media"
        )
        roots = [default_dir.resolve()]

    for root in roots:
        try:
            candidate.relative_to(root)
            return str(candidate)
        except ValueError:
            continue
    raise PermissionError(
        "Доступ к этому пути запрещён. Добавьте каталог в MEDIA_ALLOWED_DIRS "
        "или используйте файл, загруженный через защищённый media upload endpoint."
    )


async def call_media_tool(tool_name: str, arguments: dict[str, Any]) -> str:
    """Call one tool on the local mov-transcriber-mcp Streamable HTTP endpoint."""
    url = os.getenv("MEDIA_MCP_URL", "http://127.0.0.1:3100/mcp").strip()
    if not url.startswith(("http://", "https://")):
        return json.dumps(
            {
                "_media_mcp_result": True,
                "text": "Некорректный MEDIA_MCP_URL.",
                "images": [],
                "error": True,
            },
            ensure_ascii=False,
        )

    if "file_path" in arguments:
        try:
            arguments = dict(arguments)
            arguments["file_path"] = _validate_media_path(str(arguments["file_path"]))
        except Exception as exc:
            return json.dumps(
                {
                    "_media_mcp_result": True,
                    "text": f"Недопустимый путь к медиафайлу: {exc}",
                    "images": [],
                    "error": True,
                },
                ensure_ascii=False,
            )

    headers: dict[str, str] = {}
    token = os.getenv("MEDIA_MCP_HEADERS", "").strip()
    if token:
        try:
            parsed = json.loads(token)
            if isinstance(parsed, dict):
                headers = {str(key): str(value) for key, value in parsed.items()}
        except json.JSONDecodeError:
            log.warning("MEDIA_MCP_HEADERS must be a JSON object; ignoring it")

    try:
        if _MCP_SDK_V2:
            import httpx2

            async with httpx2.AsyncClient(
                headers=headers,
                timeout=httpx2.Timeout(30, read=900),
            ) as http:
                async with _http_client(
                    url=url,
                    http_client=http,
                    **_media_streamable_http_options(),
                ) as streams:
                    if len(streams) < 2:
                        raise RuntimeError("Streamable HTTP transport returned invalid streams")
                    async with ClientSession(streams[0], streams[1]) as session:
                        await session.initialize()
                        result = await session.call_tool(tool_name, arguments)
        else:
            async with _http_client(url, headers=headers) as streams:
                if len(streams) < 2:
                    raise RuntimeError("Streamable HTTP transport returned invalid streams")
                async with ClientSession(streams[0], streams[1]) as session:
                    await session.initialize()
                    result = await session.call_tool(tool_name, arguments)
        return _serialise_result(result)
    except Exception as exc:
        log.exception("mov-transcriber-mcp call failed: %s", tool_name)
        error_details = _format_exception(exc)
        return json.dumps(
            {
                "_media_mcp_result": True,
                "text": (
                    f"Ошибка подключения к mov-transcriber-mcp: {error_details}. "
                    "Проверьте, что start_media.bat запущен, отвечает на /health "
                    "по адресу MEDIA_MCP_URL и использует тот же порт."
                ),
                "images": [],
                "error": True,
            },
            ensure_ascii=False,
        )


def _media_error(message: str) -> str:
    return json.dumps(
        {
            "_media_mcp_result": True,
            "text": message,
            "images": [],
            "error": True,
        },
        ensure_ascii=False,
    )


async def _extract_video_frames(
    file_path: str,
    count: int = 4,
    timestamps: list[float] | None = None,
) -> str:
    """Extract any requested frame count, bypassing the upstream count<=20 schema via timestamps."""
    args: dict[str, Any] = {"file_path": file_path}

    if timestamps is not None:
        args["timestamps"] = timestamps
    elif count > 20:
        metadata_raw = await call_media_tool(
            "get_video_metadata", {"file_path": file_path}
        )
        try:
            metadata_payload = json.loads(metadata_raw)
            if not isinstance(metadata_payload, dict):
                raise ValueError("metadata response is not an object")
            if metadata_payload.get("error"):
                return _media_error(
                    "Не удалось получить метаданные видео для извлечения кадров: "
                    + str(metadata_payload.get("text", "ошибка media MCP"))
                )
            metadata = json.loads(str(metadata_payload.get("text", "")))
            duration = float(metadata["durationSeconds"])
            if not math.isfinite(duration) or duration <= 0:
                raise ValueError("invalid video duration")
        except (json.JSONDecodeError, KeyError, TypeError, ValueError) as exc:
            return _media_error(
                "Не удалось определить длительность видео для извлечения "
                f"{count} кадров: {exc}"
            )

        interval = duration / (count + 1)
        args["timestamps"] = [interval * (index + 1) for index in range(count)]
    else:
        args["count"] = count

    return await call_media_tool("extract_video_frames", args)


def register_media_tools(server: Any) -> None:
    """Register a curated set of media tools on the UnivOl MCP server."""

    @server.tool()
    async def media_check_setup() -> str:
        """Проверь FFmpeg, FFprobe, whisper-cli и доступность модели Whisper."""
        return await call_media_tool("check_setup", {})

    @server.tool()
    async def media_get_video_metadata(file_path: str) -> str:
        """Получи длительность, разрешение, кодеки, FPS, битрейт и аудиопотоки файла."""
        return await call_media_tool("get_video_metadata", {"file_path": file_path})

    @server.tool()
    async def media_transcribe_media(
        file_path: str,
        language: str = "",
        model_size: str = "base",
    ) -> str:
        """Распознай русскую или другую речь в видео/аудиофайле; верни текст и таймкоды.
        Для audio-only файлов используй этот инструмент. language можно оставить пустым
        для автоопределения; model_size: tiny, base, small, medium или large.
        """
        args: dict[str, Any] = {"file_path": file_path, "model_size": model_size}
        if language.strip():
            args["language"] = language.strip()
        return await call_media_tool("transcribe_video", args)

    @server.tool()
    async def media_extract_video_frames(
        file_path: str,
        count: int = 4,
        timestamps: list[float] | None = None,
    ) -> str:
        """Извлеки кадры из видео как изображения с временными отметками."""
        return await _extract_video_frames(file_path, count, timestamps)

    @server.tool()
    async def media_analyze_video(
        file_path: str,
        frame_count: int = 6,
        language: str = "",
        model_size: str = "base",
    ) -> str:
        """Комплексно проанализируй видео: речь с таймкодами, уровни аудио и ключевые кадры.
        Ответ содержит изображения кадров; сопоставь их содержание с распознанной речью.
        """
        args: dict[str, Any] = {
            "file_path": file_path,
            "frame_count": frame_count,
            "model_size": model_size,
        }
        if language.strip():
            args["language"] = language.strip()
        return await call_media_tool("analyze_video", args)
