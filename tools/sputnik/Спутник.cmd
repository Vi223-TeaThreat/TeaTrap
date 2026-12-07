@echo off
cd /d "%~dp0"
if not exist ".local\packages.ready" goto setup
if not exist ".local\base-model\model.safetensors" goto setup
goto chat
:setup
if not exist ".local\python\python.exe" (
  call :python
  if errorlevel 1 goto failed
)
".local\python\python.exe" setup.py
if errorlevel 1 goto failed
:chat
".local\python\python.exe" chat.py %*
if errorlevel 1 goto failed
exit /b 0

:python
if not exist ".local" mkdir ".local"
curl.exe -fLsS --retry 3 https://www.python.org/ftp/python/3.12.10/python-3.12.10-amd64.exe -o ".local\python-installer.exe"
if errorlevel 1 exit /b 1
powershell.exe -NoProfile -Command "if ((Get-AuthenticodeSignature -LiteralPath '.local\python-installer.exe').Status -ne 'Valid') { exit 1 }"
if errorlevel 1 exit /b 1
".local\python-installer.exe" /quiet InstallAllUsers=0 Include_launcher=0 Include_test=0 Include_doc=0 Shortcuts=0 PrependPath=0 TargetDir="%CD%\.local\python"
if not exist ".local\python\python.exe" exit /b 1
exit /b 0

:failed
pause
exit /b 1
