@echo off
setlocal EnableExtensions
chcp 65001 >nul
title WEB Search MCP - Add Firewall Rule

echo.
echo Добавление правила Windows Firewall для WEB_Search_MCP.
echo TCP порты: 8765 (MCP), 8766 (защищённая загрузка), 3100 (локально закрыт)
echo Профиль: Private
echo Источник: LocalSubnet
echo.

net session >nul 2>&1
if errorlevel 1 (
    echo [ERROR] Запусти этот BAT-файл от имени администратора.
    pause
    exit /b 1
)

netsh advfirewall firewall delete rule name="WEB_Search_MCP_Streamable_HTTP" >nul 2>&1
netsh advfirewall firewall add rule name="WEB_Search_MCP_Streamable_HTTP" dir=in action=allow protocol=TCP localport=8765 profile=private remoteip=localsubnet
if errorlevel 1 (
    echo [ERROR] Не удалось добавить правило Firewall.
    pause
    exit /b 1
)

netsh advfirewall firewall delete rule name="UnivOl_MCP_Media_Upload" >nul 2>&1
netsh advfirewall firewall add rule name="UnivOl_MCP_Media_Upload" dir=in action=allow protocol=TCP localport=8766 profile=private remoteip=localsubnet
if errorlevel 1 (
    echo [ERROR] Не удалось добавить правило Firewall для загрузки медиа.
    pause
    exit /b 1
)

REM mov-transcriber listens on all interfaces upstream; block remote LAN access.
REM UnivOl accesses it through loopback 127.0.0.1:3100 only.
netsh advfirewall firewall delete rule name="Mov_Transcriber_MCP_Block_LAN" >nul 2>&1
netsh advfirewall firewall add rule name="Mov_Transcriber_MCP_Block_LAN" dir=in action=block protocol=TCP localport=3100 profile=private remoteip=localsubnet
if errorlevel 1 (
    echo [ERROR] Не удалось закрыть TCP/3100 для локальной подсети.
    pause
    exit /b 1
)

echo.
echo [OK] TCP/8765 и TCP/8766 разрешены только из LocalSubnet (Private).
echo [OK] TCP/3100 заблокирован для входящих LAN-подключений; UnivOl использует localhost.
echo.
pause
exit /b 0
