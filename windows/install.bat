@echo off
rem Big Walk Server installer. Options: -Task, -RemoveTask, -Firewall (see install.ps1).
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0install.ps1" %*
set RC=%ERRORLEVEL%
pause
exit /b %RC%
