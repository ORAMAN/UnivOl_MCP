@echo off
setlocal EnableExtensions
chcp 65001 >nul
title UnivOl_MCP - mov-transcriber-mcp
cd /d "%~dp0"

if not exist "media_server\dist\index.js" (
    echo [ERROR] Media MCP не собран. Сначала запусти install_media.bat.
    pause
    exit /b 1
)

where node >nul 2>&1
if errorlevel 1 (
    echo [ERROR] Не найден Node.js.
    pause
    exit /b 1
)
where ffmpeg >nul 2>&1
if errorlevel 1 (
    echo [ERROR] Не найден ffmpeg. Установи: winget install -e --id Gyan.FFmpeg
    pause
    exit /b 1
)
where ffprobe >nul 2>&1
if errorlevel 1 (
    echo [ERROR] Не найден ffprobe. Проверь установку FFmpeg и PATH.
    pause
    exit /b 1
)

set "WHISPER_MODELS_DIR=%~dp0media_server\models"
if defined WHISPER_BINARY_PATH (
    if not exist "%WHISPER_BINARY_PATH%" (
        echo [ERROR] WHISPER_BINARY_PATH указывает на несуществующий файл:
        echo %WHISPER_BINARY_PATH%
        pause
        exit /b 1
    )
) else if exist "%~dp0tools\whisper\whisper-cli.exe" (
    set "WHISPER_BINARY_PATH=%~dp0tools\whisper\whisper-cli.exe"
) else (
    where whisper-cli >nul 2>&1
    if errorlevel 1 (
        echo [ERROR] Не найден whisper-cli.exe.
        echo Помести whisper-cli.exe и DLL в tools\whisper\ или добавь его в PATH.
        pause
        exit /b 1
    )
)

if not exist "%WHISPER_MODELS_DIR%" mkdir "%WHISPER_MODELS_DIR%"
set "PORT=3100"

echo.
echo ============================================================
echo mov-transcriber-mcp - Streamable HTTP
echo ============================================================
echo Local endpoint: http://127.0.0.1:3100/mcp
echo Health:         http://127.0.0.1:3100/health
echo Whisper binary: %WHISPER_BINARY_PATH%
echo Models:         %WHISPER_MODELS_DIR%
echo.
echo MCP endpoint предназначен для локального UnivOl_MCP proxy.
echo Не открывай TCP/3100 для LAN или Интернета.
echo Для завершения нажми Ctrl+C.
echo ============================================================
echo.

node "media_server\dist\index.js" --http --port=3100
set "RC=%ERRORLEVEL%"
if not "%RC%"=="0" echo [ERROR] mov-transcriber завершился с кодом %RC%.
pause
exit /b %RC%
