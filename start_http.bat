@echo off
setlocal EnableExtensions
chcp 65001 >nul
title WEB Search MCP - Streamable HTTP
cd /d "%~dp0"

if not exist ".venv\Scripts\python.exe" (
    echo [ERROR] Сначала запусти install.bat.
    pause
    exit /b 1
)

set "MCP_TRANSPORT=streamable-http"
set "MCP_HOST=127.0.0.1"
set "MCP_PORT=8765"
REM Разрешаем только localhost Host и официальный origin Page Assist.
set "MCP_ALLOWED_HOSTS=127.0.0.1:*,localhost:*,[::1]:*"
set "MCP_ALLOWED_ORIGINS=chrome-extension://jfgfiigpkhlkbnfnbobbkinehhfdhndo"
set "WEB_SEARCH_REGION=ru-ru"
set "MCP_LOG_LEVEL=INFO"

echo.
echo WEB_Search_MCP запускается...
echo MCP endpoint: http://%MCP_HOST%:%MCP_PORT%/mcp
echo Allowed browser origin: Page Assist Chrome extension
echo Для доступа из сети измени MCP_HOST на 0.0.0.0 и настрой firewall.
echo Для остановки нажми Ctrl+C.
echo.
".venv\Scripts\python.exe" -m web_search_mcp
set "RC=%ERRORLEVEL%"
if not "%RC%"=="0" echo [ERROR] MCP-сервер завершился с кодом %RC%.
pause
exit /b %RC%
