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

REM Do not start a second instance if mov-transcriber is already listening.
set "PORT_CHECK_FILE=%TEMP%\mov_transcriber_port_check.txt"
powershell -NoProfile -ExecutionPolicy Bypass -Command ^
 "$listener = Get-NetTCPConnection -LocalPort %PORT% -State Listen -ErrorAction SilentlyContinue | Select-Object -First 1; if (-not $listener) { exit 2 }; " ^
 "$process = Get-CimInstance Win32_Process -Filter ('ProcessId = ' + $listener.OwningProcess); " ^
 "$req = [System.Net.HttpWebRequest]::Create('http://127.0.0.1:%PORT%/health'); $req.Timeout = 3000; " ^
 "try { $resp = $req.GetResponse() } catch [System.Net.WebException] { $resp = $_.Exception.Response }; " ^
 "if ($resp) { $reader = New-Object System.IO.StreamReader($resp.GetResponseStream()); $body = $reader.ReadToEnd(); $resp.Close(); " ^
 "if ($body -match '""status""\s*:\s*""(healthy|degraded)""') { Write-Output ('MOV_TRANSCRIBER_ALREADY_RUNNING: ' + $body); exit 0 } }; " ^
 "if ($process) { Write-Output ('PORT_3100_IN_USE: ' + $process.Name + ' PID=' + $process.ProcessId + ' ' + $process.CommandLine) } else { Write-Output 'PORT_3100_IN_USE: unknown process' }; exit 1" > "%PORT_CHECK_FILE%" 2>&1
set "PORT_CHECK=%ERRORLEVEL%"

if "%PORT_CHECK%"=="0" (
    echo [INFO] mov-transcriber-mcp уже запущен и отвечает на /health.
    type "%PORT_CHECK_FILE%"
    echo.
    echo Второй экземпляр не требуется. UnivOl_MCP может использовать текущий сервер.
    del "%PORT_CHECK_FILE%" >nul 2>&1
    pause
    exit /b 0
)

if "%PORT_CHECK%"=="1" (
    echo [ERROR] TCP/%PORT% занят, но это не подтверждённый экземпляр mov-transcriber-mcp.
    type "%PORT_CHECK_FILE%"
    echo.
    echo Проверь процесс-владелец порта и освободи TCP/%PORT% перед запуском.
    del "%PORT_CHECK_FILE%" >nul 2>&1
    pause
    exit /b 1
)

del "%PORT_CHECK_FILE%" >nul 2>&1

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
