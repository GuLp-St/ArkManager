@echo off
if "%~1"=="" (
    powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0launch-server.ps1"
) else (
    powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0launch-server.ps1" -ProfileId "%~1"
)
exit /b %ERRORLEVEL%
