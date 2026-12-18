@echo off
setlocal EnableExtensions EnableDelayedExpansion
chcp 65001 >nul 2>&1

:: Установка go-task (https://taskfile.dev) на Windows.
::
:: Использование:
::   scripts\install_task.bat [--version v3.54.0|latest] [--dir "%LOCALAPPDATA%\Programs\task"] [--force]
::
:: Переменные окружения:
::   TASK_VERSION      Версия go-task (по умолчанию v3.54.0; можно указать latest)
::   TASK_INSTALL_DIR  Каталог установки (по умолчанию %LOCALAPPDATA%\Programs\task)

set "DEFAULT_VERSION=v3.54.0"
if defined TASK_VERSION (
  set "VERSION=%TASK_VERSION%"
) else (
  set "VERSION=%DEFAULT_VERSION%"
)

if defined TASK_INSTALL_DIR (
  set "INSTALL_DIR=%TASK_INSTALL_DIR%"
) else (
  set "INSTALL_DIR=%LOCALAPPDATA%\Programs\task"
)

set "FORCE=0"
set "TMP_DIR="

:parse_args
if "%~1"=="" goto :args_done
if /i "%~1"=="-v" goto :arg_version
if /i "%~1"=="--version" goto :arg_version
if /i "%~1"=="-d" goto :arg_dir
if /i "%~1"=="--dir" goto :arg_dir
if /i "%~1"=="-f" (
  set "FORCE=1"
  shift
  goto :parse_args
)
if /i "%~1"=="--force" (
  set "FORCE=1"
  shift
  goto :parse_args
)
if /i "%~1"=="-h" goto :usage
if /i "%~1"=="--help" goto :usage
if "%~1"=="/?" goto :usage

set "ERR_MSG=неизвестный аргумент: %~1 (см. --help)"
goto :fail

:arg_version
if "%~2"=="" (
  set "ERR_MSG=ключ %~1 требует аргумент"
  goto :fail
)
set "VERSION=%~2"
shift
shift
goto :parse_args

:arg_dir
if "%~2"=="" (
  set "ERR_MSG=ключ %~1 требует аргумент"
  goto :fail
)
set "INSTALL_DIR=%~2"
shift
shift
goto :parse_args

:args_done
if "!INSTALL_DIR:~-1!"=="\" (
  if not "!INSTALL_DIR:~-2!"==":\" set "INSTALL_DIR=!INSTALL_DIR:~0,-1!"
)

:: Определение архитектуры (с учётом запуска из 32-битного cmd на 64-битной ОС)
set "RAW_ARCH=%PROCESSOR_ARCHITEW6432%"
if not defined RAW_ARCH set "RAW_ARCH=%PROCESSOR_ARCHITECTURE%"

if /i "!RAW_ARCH!"=="AMD64" (
  set "ARCH=amd64"
) else if /i "!RAW_ARCH!"=="ARM64" (
  set "ARCH=arm64"
) else if /i "!RAW_ARCH!"=="x86" (
  set "ARCH=386"
) else (
  set "ERR_MSG=неподдерживаемая архитектура: !RAW_ARCH!"
  goto :fail
)

:: Проверка обязательных утилит
for %%C in (curl.exe tar.exe certutil.exe) do (
  where %%C >nul 2>&1
  if errorlevel 1 (
    set "ERR_MSG=не найдена обязательная утилита: %%C"
    goto :fail
  )
)

:: Определение последней версии без лимитов GitHub API (через redirect /releases/latest)
if /i "!VERSION!"=="latest" (
  set "LATEST_URL="
  for /f "usebackq delims=" %%U in (`curl.exe -fsSLI -o nul -w "%%{url_effective}" "https://github.com/go-task/task/releases/latest"`) do (
    set "LATEST_URL=%%U"
  )
  echo "!LATEST_URL!" | findstr /l /i /c:"/releases/tag/" >nul 2>&1
  if errorlevel 1 (
    set "ERR_MSG=не удалось определить последнюю версию через GitHub"
    goto :fail
  )
  for %%F in ("!LATEST_URL!") do set "VERSION=%%~nxF"
)

:: Нормализация префикса v
if not "!VERSION:~0,1!"=="v" (
  if "!VERSION:~0,1!"=="V" (
    set "VERSION=v!VERSION:~1!"
  ) else (
    set "VERSION=v!VERSION!"
  )
)

:: Проверка уже установленной версии
set "TARGET_BIN=!INSTALL_DIR!\task.exe"
if "!FORCE!"=="0" if exist "!TARGET_BIN!" (
  set "VER_NUM=!VERSION:~1!"
  set "VER_ESC=!VER_NUM:.=\.!"
  "!TARGET_BIN!" --version 2>nul | findstr /r /c:"\<v*!VER_ESC!\>" >nul 2>&1
  if not errorlevel 1 (
    echo install_task: task !VERSION! уже установлен в !TARGET_BIN!
    exit /b 0
  )
)

:: Создание временного каталога
set "TMP_DIR=%TEMP%\install_task_%RANDOM%_%RANDOM%"
mkdir "!TMP_DIR!" >nul 2>&1
if errorlevel 1 (
  set "ERR_MSG=не удалось создать временный каталог !TMP_DIR!"
  goto :fail
)

set "ARCHIVE=task_windows_!ARCH!.zip"
set "BASE_URL=https://github.com/go-task/task/releases/download/!VERSION!"

echo install_task: загрузка !VERSION! (!ARCH!)...
curl.exe -fsSL -o "!TMP_DIR!\!ARCHIVE!" "!BASE_URL!/!ARCHIVE!"
if errorlevel 1 (
  set "ERR_MSG=не удалось скачать !BASE_URL!/!ARCHIVE!"
  goto :fail
)

curl.exe -fsSL -o "!TMP_DIR!\checksums.txt" "!BASE_URL!/task_checksums.txt"
if errorlevel 1 (
  set "ERR_MSG=не удалось скачать !BASE_URL!/task_checksums.txt"
  goto :fail
)

:: Проверка SHA-256 контрольной суммы
set "EXPECTED_SHA="
for /f "usebackq tokens=1,2" %%A in ("!TMP_DIR!\checksums.txt") do (
  if /i "%%B"=="!ARCHIVE!" set "EXPECTED_SHA=%%A"
)
if not defined EXPECTED_SHA (
  set "ERR_MSG=не найдена контрольная сумма для !ARCHIVE!"
  goto :fail
)

certutil.exe -hashfile "!TMP_DIR!\!ARCHIVE!" SHA256 > "!TMP_DIR!\sha.txt" 2>&1
if errorlevel 1 (
  set "ERR_MSG=не удалось вычислить SHA256 для !ARCHIVE!"
  goto :fail
)

set "ACTUAL_SHA="
for /f "usebackq skip=1 delims=" %%H in ("!TMP_DIR!\sha.txt") do (
  if not defined ACTUAL_SHA set "ACTUAL_SHA=%%H"
)
set "ACTUAL_SHA=!ACTUAL_SHA: =!"

if /i not "!EXPECTED_SHA!"=="!ACTUAL_SHA!" (
  set "ERR_MSG=контрольная сумма не совпала (ожидалось !EXPECTED_SHA!, получено !ACTUAL_SHA!)"
  goto :fail
)

:: Распаковка и установка
tar.exe -xf "!TMP_DIR!\!ARCHIVE!" -C "!TMP_DIR!" task.exe
if errorlevel 1 (
  set "ERR_MSG=не удалось распаковать !ARCHIVE!"
  goto :fail
)
if not exist "!TMP_DIR!\task.exe" (
  set "ERR_MSG=бинарник task.exe не найден в архиве"
  goto :fail
)

if not exist "!INSTALL_DIR!" (
  mkdir "!INSTALL_DIR!" >nul 2>&1
  if errorlevel 1 (
    set "ERR_MSG=нет прав на создание каталога !INSTALL_DIR!; запустите от имени администратора или укажите --dir"
    goto :fail
  )
)

copy /y "!TMP_DIR!\task.exe" "!TARGET_BIN!" >nul 2>&1
if errorlevel 1 (
  set "ERR_MSG=нет прав на запись в !INSTALL_DIR! (или task.exe используется); запустите от имени администратора или укажите --dir"
  goto :fail
)

set "INSTALLED_VER="
for /f "usebackq delims=" %%V in (`"!TARGET_BIN!" --version 2^>nul`) do (
  if not defined INSTALLED_VER set "INSTALLED_VER=%%V"
)
echo install_task: установлено !TARGET_BIN! (!INSTALLED_VER!)

if exist "!TMP_DIR!" rmdir /s /q "!TMP_DIR!" >nul 2>&1

:: Проверка наличия каталога установки в PATH
set "NORM_PATH=;!PATH!;"
set "NORM_PATH=!NORM_PATH:"=!"
set "NORM_PATH=!NORM_PATH:\;=;!"
echo "!NORM_PATH!" | findstr /l /i /c:";!INSTALL_DIR!;" >nul 2>&1
if errorlevel 1 (
  >&2 echo install_task: предупреждение: !INSTALL_DIR! отсутствует в PATH
)

exit /b 0

:usage
echo Установка go-task на Windows.
echo.
echo Использование:
echo   install_task.bat [опции]
echo.
echo Опции:
echo   -v, --version ^<ver^>   Версия для установки (по умолчанию %DEFAULT_VERSION%, или latest)
echo   -d, --dir ^<path^>      Каталог установки бинарника (по умолчанию %%LOCALAPPDATA%%\Programs\task)
echo   -f, --force           Переустановить, даже если нужная версия уже установлена
echo   -h, --help            Показать эту справку
exit /b 0

:fail
if defined TMP_DIR if exist "!TMP_DIR!" rmdir /s /q "!TMP_DIR!" >nul 2>&1
>&2 echo install_task: ошибка: !ERR_MSG!
exit /b 1
