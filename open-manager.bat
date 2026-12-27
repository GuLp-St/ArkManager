@echo off
setlocal

if not exist "%~dp0config.bat" if exist "%~dp0config.example.bat" (
    echo [INFO] Creating config.bat from config.example.bat...
    copy /Y "%~dp0config.example.bat" "%~dp0config.bat" >nul
)

powershell -NoProfile -Command "try { Invoke-RestMethod -Uri 'http://localhost:8787/api/health' -TimeoutSec 1 | Out-Null; exit 0 } catch { exit 1 }"
if %ERRORLEVEL%==0 (
    echo [INFO] ARK Server Manager is already running. Opening browser...
    start "" "http://localhost:8787/"
    exit /b 0
)

echo [INFO] Starting ARK Server Manager UI on http://localhost:8787/ ...
start "ARK Server Manager API" powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0manager\server.ps1"

powershell -NoProfile -Command "for ($i=0; $i -lt 16; $i++) { try { Invoke-RestMethod -Uri 'http://localhost:8787/api/health' -TimeoutSec 1 | Out-Null; exit 0 } catch { Start-Sleep -Milliseconds 500 } }; exit 1"
start "" "http://localhost:8787/"

endlocal

