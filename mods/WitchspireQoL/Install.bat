@echo off
REM Installs the Witchspire mods. Double-click this file.
REM
REM -ExecutionPolicy Bypass applies to this one run only and changes nothing on
REM your machine - it is there so Windows does not refuse to run the installer
REM on a default setup.
setlocal
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%~dp0tools\install.ps1" %*
set EXITCODE=%ERRORLEVEL%
echo.
pause
exit /b %EXITCODE%
