@echo off
REM Removes the Witchspire mods and restores the game's own script files.
REM Double-click this file.
setlocal
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%~dp0tools\install.ps1" -Revert %*
set EXITCODE=%ERRORLEVEL%
echo.
pause
exit /b %EXITCODE%
