@echo off
setlocal EnableExtensions EnableDelayedExpansion
chcp 65001 >nul
title WEB Search MCP - Update Repository

REM ============================================================
REM WEB_Search_MCP: обновление Git-клона / ZIP-копии или клонирование.
REM Git-клон обновляется через fetch + fast-forward merge.
REM ZIP-копия обновляется без удаления локальных данных и .venv.
REM ============================================================

cd /d "%~dp0"
set "PROJECT_ROOT=%CD%"
set "REPO_URL=https://github.com/ORAMAN/WEB_Search_MCP.git"
set "BRANCH=main"
set "ZIP_URL=https://github.com/ORAMAN/WEB_Search_MCP/archive/refs/heads/main.zip"
set "TMP_DIR=%TEMP%\WEB_Search_MCP_update_%RANDOM%_%RANDOM%"

REM Сбрасываем переменные, которые могут перенаправить Git в другой каталог.
set "GIT_DIR="
set "GIT_WORK_TREE="
set "GIT_INDEX_FILE="
set "GIT_COMMON_DIR="
set "GIT_OBJECT_DIRECTORY="
set "GIT_ALTERNATE_OBJECT_DIRECTORIES="

echo.
echo ============================================================
echo WEB_Search_MCP - обновление репозитория
echo ============================================================
echo [INFO] Папка: %PROJECT_ROOT%
echo.

REM Git-клон: только безопасное обновление main.
if exist ".git" goto :git_update

REM ZIP-копия: распознаём структуру проекта.
if exist "pyproject.toml" if exist "web_search_mcp\server.py" goto :zip_update

REM В текущем каталоге проекта нет — клонируем в подпапку.
goto :clone_repo

:git_update
echo [STEP] Найден Git-репозиторий.
call :ensure_git
if errorlevel 1 goto :error

git rev-parse --is-inside-work-tree >nul 2>&1
if not errorlevel 1 goto :git_ok

echo [WARN] Git не распознаёт репозиторий. Проверяю safe.directory...
git config --global --add safe.directory "%PROJECT_ROOT%" >nul 2>&1
git rev-parse --is-inside-work-tree >nul 2>&1
if not errorlevel 1 goto :git_ok

echo [ERROR] Каталог .git найден, но репозиторий Git не распознаётся.
echo Проверь каталог .git или восстанови его из резервной копии.
goto :error

:git_ok
set "CURRENT_BRANCH="
for /f "delims=" %%B in ('git branch --show-current 2^>nul') do set "CURRENT_BRANCH=%%B"
if /I not "!CURRENT_BRANCH!"=="%BRANCH%" (
    echo [ERROR] Текущая ветка: "!CURRENT_BRANCH!", ожидается "%BRANCH%".
    echo Переключи репозиторий на main и повтори обновление.
    goto :error
)

set "ORIGIN="
for /f "delims=" %%R in ('git config --get remote.origin.url 2^>nul') do set "ORIGIN=%%R"
if /I "!ORIGIN!"=="https://github.com/ORAMAN/WEB_Search_MCP.git" goto :origin_ok
if /I "!ORIGIN!"=="https://github.com/ORAMAN/WEB_Search_MCP" goto :origin_ok
if /I "!ORIGIN!"=="git@github.com:ORAMAN/WEB_Search_MCP.git" goto :origin_ok
if /I "!ORIGIN!"=="git@github.com:ORAMAN/WEB_Search_MCP" goto :origin_ok

echo [ERROR] Удалённый origin не соответствует ORAMAN/WEB_Search_MCP:
echo         !ORIGIN!
echo Обновление отменено во избежание изменения другого репозитория.
goto :error

:origin_ok
git diff --quiet
if errorlevel 1 goto :local_changes
git diff --cached --quiet
if errorlevel 1 goto :local_changes
goto :fetch_and_update

:local_changes
echo.
echo [WARN] В отслеживаемых файлах обнаружены локальные изменения:
echo ------------------------------------------------------------
git status --short --untracked-files=no
echo ------------------------------------------------------------
echo.
echo   [1] Выйти без изменений.
echo   [2] Продолжить и ПЕРЕЗАПИСАТЬ локальные изменения.
echo.
echo ВНИМАНИЕ: вариант 2 выполнит git reset --hard и удалит локальные
echo правки и staged-изменения в отслеживаемых файлах.
echo Перед продолжением сохрани нужные изменения отдельно.
echo Неотслеживаемые файлы автоматически не удаляются, если они
echo не мешают восстановлению файлов из репозитория.
echo.

:local_changes_prompt
set "LOCAL_CHANGE_CHOICE="
set /p "LOCAL_CHANGE_CHOICE=Твой выбор [1/2]: "
if "!LOCAL_CHANGE_CHOICE!"=="1" goto :cancelled
if "!LOCAL_CHANGE_CHOICE!"=="2" goto :force_update
echo [WARN] Введи 1 или 2.
goto :local_changes_prompt

:fetch_and_update
echo [STEP] Получение последних изменений с GitHub...
git fetch --prune origin
if errorlevel 1 (
    echo [ERROR] Не удалось получить изменения с GitHub.
    goto :error
)

echo [STEP] Применение обновления (fast-forward)...
git merge --ff-only origin/%BRANCH%
if errorlevel 1 (
    echo [ERROR] Автоматическое обновление невозможно.
    echo Локальная ветка могла разойтись с origin/%BRANCH%.
    echo Локальные изменения не сбрасывались.
    goto :error
)
echo.
echo [OK] Репозиторий успешно обновлён.
goto :post_update

:force_update
echo.
echo [STEP] Получение изменений перед перезаписью...
git fetch --prune origin
if errorlevel 1 (
    echo [ERROR] Не удалось получить изменения. Локальные файлы не сбрасывались.
    goto :error
)
echo [WARN] Сбрасываю текущую ветку к origin/%BRANCH%...
git reset --hard origin/%BRANCH%
if errorlevel 1 (
    echo [ERROR] Не удалось выполнить принудительное обновление.
    goto :error
)
echo.
echo [OK] Отслеживаемые файлы заменены версией из GitHub.
goto :post_update

:zip_update
echo [INFO] Git-клон не найден. Обнаружена ZIP-копия проекта.
echo [INFO] Загружаю актуальный архив main.
echo [INFO] .git, .venv, .env и локальные журналы сохраняются.
call :download_archive
if errorlevel 1 (
    echo [ERROR] Не удалось скачать или распаковать архив GitHub.
    call :cleanup_temp
    goto :error
)

robocopy "%TMP_DIR%\WEB_Search_MCP-main" "%PROJECT_ROOT%" /E /COPY:DAT /DCOPY:DAT /R:2 /W:1 /XD ".git" ".venv" "venv" "__pycache__" ".pytest_cache" ".ruff_cache" "build" "dist" /XF ".env" "*.log" "*.tmp" "*.bak"
set "ROBOCOPY_RC=!ERRORLEVEL!"
call :cleanup_temp
if !ROBOCOPY_RC! GEQ 8 (
    echo [ERROR] Robocopy завершился с кодом !ROBOCOPY_RC!.
    goto :error
)
echo.
echo [OK] Файлы проекта обновлены из GitHub.
echo [INFO] Устаревшие файлы, отсутствующие в репозитории, автоматически не удалялись.
goto :post_update

:clone_repo
set "TARGET_DIR=%~dp0WEB_Search_MCP"
if exist "!TARGET_DIR!" (
    echo [ERROR] Папка назначения уже существует:
    echo         !TARGET_DIR!
    echo Перемести её или выбери другой каталог для клонирования.
    goto :error
)

call :locate_git
if not errorlevel 1 goto :clone_with_git

echo [INFO] Git не найден. Скачиваю ZIP-архив проекта.
call :download_archive
if errorlevel 1 (
    echo [ERROR] Не удалось скачать или распаковать архив GitHub.
    call :cleanup_temp
    goto :error
)
mkdir "!TARGET_DIR!" >nul 2>&1
if errorlevel 1 (
    echo [ERROR] Не удалось создать папку назначения.
    call :cleanup_temp
    goto :error
)
robocopy "%TMP_DIR%\WEB_Search_MCP-main" "!TARGET_DIR!" /E /COPY:DAT /DCOPY:DAT /R:2 /W:1 /XD ".git" ".venv" "venv" "__pycache__" ".pytest_cache" ".ruff_cache" "build" "dist" /XF ".env" "*.log" "*.tmp" "*.bak"
set "ROBOCOPY_RC=!ERRORLEVEL!"
call :cleanup_temp
if !ROBOCOPY_RC! GEQ 8 (
    echo [ERROR] Не удалось скопировать файлы проекта. Код: !ROBOCOPY_RC!.
    goto :error
)
echo.
echo [OK] Проект скачан в папку:
echo      !TARGET_DIR!
echo [NEXT] Перейди в неё и запусти install.bat.
echo [NEXT] Для последующих обновлений запускай update.bat.
goto :success

:clone_with_git
echo [STEP] Клонирование %REPO_URL% ...
git clone --branch "%BRANCH%" "%REPO_URL%" "!TARGET_DIR!"
if errorlevel 1 (
    echo [ERROR] Не удалось клонировать репозиторий.
    goto :error
)
echo.
echo [OK] Репозиторий склонирован в папку:
echo      !TARGET_DIR!
echo [NEXT] Перейди в неё и запусти install.bat.
goto :success

REM ============================================================
REM Проверка/установка Git for Windows для существующего Git-клона.
REM Сначала winget, затем официальный x64 установщик GitHub.
REM ============================================================
:ensure_git
call :locate_git
if not errorlevel 1 goto :git_ready

echo [WARN] Git не найден. Пытаюсь установить Git for Windows...
where winget >nul 2>&1
if errorlevel 1 goto :git_direct_install
winget install --id Git.Git -e --source winget --silent --accept-package-agreements --accept-source-agreements
call :locate_git
if not errorlevel 1 goto :git_ready
echo [WARN] winget не установил Git. Пробую официальный установщик...

:git_direct_install
set "GIT_INSTALLER=%TEMP%\WEB_Search_MCP_GitSetup_%RANDOM%.exe"
powershell -NoProfile -ExecutionPolicy Bypass -Command "$ErrorActionPreference='Stop'; $ProgressPreference='SilentlyContinue'; $h=@{'User-Agent'='WEB_Search_MCP-Updater'}; $r=Invoke-RestMethod -Uri 'https://api.github.com/repos/git-for-windows/git/releases/latest' -Headers $h; $a=$r.assets | Where-Object { $_.name -match '^Git-.*-64-bit\.exe$' } | Select-Object -First 1; if (-not $a) { throw 'Не найден x64 установщик Git for Windows' }; Invoke-WebRequest -UseBasicParsing -Uri $a.browser_download_url -OutFile $env:GIT_INSTALLER; if (-not (Test-Path -LiteralPath $env:GIT_INSTALLER)) { throw 'Установщик не загружен' }"
if errorlevel 1 (
    echo [ERROR] Не удалось скачать установщик Git for Windows.
    exit /b 1)
start /wait "" "%GIT_INSTALLER%" /VERYSILENT /NORESTART /NOCANCEL /SP- /CLOSEAPPLICATIONS
del /q "%GIT_INSTALLER%" >nul 2>&1
call :locate_git
if not errorlevel 1 goto :git_ready
echo [ERROR] Git не найден после установки.
exit /b 1

:git_ready
echo [INFO] Git доступен: "!GIT_EXE!"
"!GIT_EXE!" --version
exit /b 0

:locate_git
set "GIT_EXE="
set "GIT_CMD_DIR="
for /f "delims=" %%G in ('where git 2^>nul') do if not defined GIT_EXE set "GIT_EXE=%%G"
if not defined GIT_EXE if exist "%ProgramFiles%\Git\cmd\git.exe" set "GIT_EXE=%ProgramFiles%\Git\cmd\git.exe"
if not defined GIT_EXE if exist "%ProgramFiles(x86)%\Git\cmd\git.exe" set "GIT_EXE=%ProgramFiles(x86)%\Git\cmd\git.exe"
if not defined GIT_EXE if exist "%LOCALAPPDATA%\Programs\Git\cmd\git.exe" set "GIT_EXE=%LOCALAPPDATA%\Programs\Git\cmd\git.exe"
if not defined GIT_EXE exit /b 1
"!GIT_EXE!" --version >nul 2>&1
if errorlevel 1 (
    set "GIT_EXE="
    exit /b 1
)
for %%D in ("!GIT_EXE!") do set "GIT_CMD_DIR=%%~dpD"
set "PATH=!GIT_CMD_DIR!;!PATH!"
exit /b 0

:download_archive
if not exist "%TMP_DIR%" mkdir "%TMP_DIR%" >nul 2>&1
set "WSEARCH_UPDATE_TMP=%TMP_DIR%"
set "WSEARCH_UPDATE_URL=%ZIP_URL%"
powershell -NoProfile -ExecutionPolicy Bypass -Command "$ErrorActionPreference='Stop'; $ProgressPreference='SilentlyContinue'; $zip=Join-Path $env:WSEARCH_UPDATE_TMP 'repo.zip'; Invoke-WebRequest -UseBasicParsing -Uri $env:WSEARCH_UPDATE_URL -OutFile $zip; Expand-Archive -LiteralPath $zip -DestinationPath $env:WSEARCH_UPDATE_TMP -Force; $root=Join-Path $env:WSEARCH_UPDATE_TMP 'WEB_Search_MCP-main'; if (-not (Test-Path -LiteralPath (Join-Path $root 'web_search_mcp\server.py'))) { throw 'В архиве не найден web_search_mcp\server.py' }; if (-not (Test-Path -LiteralPath (Join-Path $root 'pyproject.toml'))) { throw 'В архиве не найден pyproject.toml' }"
if errorlevel 1 exit /b 1
exit /b 0

:cleanup_temp
if exist "%TMP_DIR%" rmdir /s /q "%TMP_DIR%" >nul 2>&1
exit /b 0

:post_update
echo.
echo [INFO] Проверяю Python-зависимости.
echo [INFO] install.bat создаст .venv при необходимости и обновит пакет.
set "RUN_INSTALL="
set /p "RUN_INSTALL=Запустить install.bat сейчас? [Y/N]: "
if /I not "!RUN_INSTALL!"=="Y" goto :success
if not exist "%PROJECT_ROOT%\install.bat" (
    echo [WARN] install.bat не найден.
    goto :success
)
call "%PROJECT_ROOT%\install.bat"
if errorlevel 1 (
    echo [ERROR] install.bat завершился с ошибкой.
    goto :error
)
goto :success

:cancelled
echo.
echo ============================================================
echo [INFO] Обновление отменено. Локальные файлы не изменялись.
echo ============================================================
pause
exit /b 0

:success
echo.
echo ============================================================
echo [OK] Операция завершена.
echo ============================================================
pause
exit /b 0

:error
echo.
echo ============================================================
echo [ERROR] Операция не завершена. См. сообщения выше.
echo ============================================================
pause
exit /b 1
