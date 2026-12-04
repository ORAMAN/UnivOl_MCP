@echo off
setlocal EnableExtensions
chcp 65001 >nul
title UnivOl_MCP - Install mov-transcriber-mcp
cd /d "%~dp0"

echo.
echo ============================================================
echo Установка mov-transcriber-mcp
echo ============================================================

where node >nul 2>&1
if errorlevel 1 (
    echo [ERROR] Не найден Node.js 18 или новее.
    echo Установи Node.js LTS: https://nodejs.org/
    goto :error
)
where npm >nul 2>&1
if errorlevel 1 (
    echo [ERROR] Не найден npm. Переустанови Node.js LTS.
    goto :error
)
where git >nul 2>&1
if errorlevel 1 (
    echo [ERROR] Не найден Git for Windows.
    echo Установи Git: https://git-scm.com/downloads/win
    goto :error
)

echo [INFO] Node: 
node --version
echo [INFO] npm:
call npm --version

if not exist "media_server\package.json" (
    if exist "media_server" rmdir /s /q "media_server"
    echo [STEP] Клонирование исходного mov-transcriber-mcp...
    git clone https://github.com/truenorthoriginal/mov-transcriber-mcp.git media_server
    if errorlevel 1 goto :error
) else (
    echo [INFO] Исходники уже присутствуют: media_server
)

echo [STEP] Адаптация поиска whisper-cli для Windows...
node "scripts\patch_mov_transcriber_windows.mjs"
if errorlevel 1 goto :error

echo [STEP] Установка Node.js зависимостей...
pushd "media_server"
call npm ci
if errorlevel 1 (
    popd
    goto :error
)

echo [STEP] Сборка MCP-сервера...
call npm run build
set "BUILD_RC=%ERRORLEVEL%"
popd
if not "%BUILD_RC%"=="0" goto :error

echo.
echo [OK] mov-transcriber-mcp собран.
echo.
echo Следующие зависимости устанавливаются отдельно:
echo   1. FFmpeg (должны работать команды ffmpeg и ffprobe).
echo   2. whisper.cpp (whisper-cli.exe и его DLL).
echo.
echo Рекомендуемая команда установки FFmpeg:
echo   winget install -e --id Gyan.FFmpeg
echo.
echo Для whisper.cpp скачай Windows x64 release:
echo   https://github.com/ggml-org/whisper.cpp/releases
echo   Распакуй whisper-cli.exe и DLL в UnivOl_MCP\tools\whisper\
echo.
echo Затем запусти start_media.bat.
goto :success

:error
echo.
echo [ERROR] Установка media MCP не завершена.
pause
exit /b 1

:success
echo.
pause
exit /b 0
