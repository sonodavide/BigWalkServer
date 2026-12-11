@echo off
rem Saves the world and stops the Big Walk server. Option: -Force (end it if it does not quit in time).
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0stop-server.ps1" %*
if errorlevel 1 pause
