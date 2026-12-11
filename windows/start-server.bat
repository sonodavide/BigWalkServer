@echo off
rem Starts the Big Walk server in this window. Ctrl+C or stop-server.bat saves and stops it.
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0start-server.ps1" %*
if errorlevel 1 pause
