@echo off
setlocal EnableDelayedExpansion

set "ROOT=%~dp0"
if "%ROOT:~-1%"=="\" set "ROOT=%ROOT:~0,-1%"
set "SCRIPTS=%ROOT%\scripts"
set "SERVER_EXE=%ROOT%\server\ShooterGame\Binaries\Win64\ShooterGameServer.exe"
set "ACTION=%~1"

if not exist "%SCRIPTS%\config.bat" if exist "%SCRIPTS%\config.example.bat" (
    echo [INFO] Creating scripts\config.bat from config.example.bat...
    copy /Y "%SCRIPTS%\config.example.bat" "%SCRIPTS%\config.bat" >nul
)

if /I "%ACTION%"=="install" goto :do_install
if /I "%ACTION%"=="update" goto :do_install
if /I "%ACTION%"=="backup" goto :do_backup
if /I "%ACTION%"=="firewall" goto :do_firewall
if /I "%ACTION%"=="start" goto :do_start

REM Default: fresh setup (if needed) + open ARK Server Manager Web UI
if not exist "%SERVER_EXE%" (
    echo [INFO] First-time setup detected - installing ARK Dedicated Server...
    call "%SCRIPTS%\install-or-update.bat"
    if errorlevel 1 (
        echo [ERROR] Installation failed. Fix the error above and run ARK-Manager.bat again.
        pause
        exit /b 1
    )
)
goto :open_ui

:do_install
call "%SCRIPTS%\install-or-update.bat"
exit /b %ERRORLEVEL%

:do_backup
powershell -NoProfile -ExecutionPolicy Bypass -File "%SCRIPTS%\backup-now.ps1"
exit /b %ERRORLEVEL%

:do_firewall
powershell -NoProfile -ExecutionPolicy Bypass -File "%SCRIPTS%\setup-firewall.ps1"
exit /b %ERRORLEVEL%

:do_start
if not exist "%SERVER_EXE%" (
    echo [INFO] Server not installed yet - running first-time install...
    call "%SCRIPTS%\install-or-update.bat"
    if errorlevel 1 exit /b 1
)
powershell -NoProfile -Command "if (Get-Process -Name ShooterGameServer -ErrorAction SilentlyContinue) { exit 0 } else { exit 1 }"
if %ERRORLEVEL%==0 (
    echo [INFO] ShooterGameServer is already running.
) else (
    call "%SCRIPTS%\start-server.bat"
)
goto :open_ui

:open_ui
powershell -NoProfile -Command "try { Invoke-RestMethod -Uri 'http://localhost:8787/api/health' -TimeoutSec 1 | Out-Null; exit 0 } catch { exit 1 }"
if %ERRORLEVEL%==0 (
    echo [INFO] ARK Server Manager is already running. Opening browser...
    start "" "http://localhost:8787/"
    exit /b 0
)

echo [INFO] Starting ARK Server Manager UI on http://localhost:8787/ ...
start "ARK Server Manager API" powershell -NoProfile -ExecutionPolicy Bypass -File "%ROOT%\manager\server.ps1"

powershell -NoProfile -Command "for ($i=0; $i -lt 16; $i++) { try { Invoke-RestMethod -Uri 'http://localhost:8787/api/health' -TimeoutSec 1 | Out-Null; exit 0 } catch { Start-Sleep -Milliseconds 500 } }; exit 1"
start "" "http://localhost:8787/"

endlocal

