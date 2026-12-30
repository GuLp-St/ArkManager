@echo off
setlocal EnableDelayedExpansion
set "STEAM_BRANCH="
if exist "%~dp0config.bat" call "%~dp0config.bat"

for %%I in ("%~dp0..") do set "ROOT=%%~fI"
set "STEAMCMD_DIR=%ROOT%\steamcmd"
set "STEAMCMD_EXE=%STEAMCMD_DIR%\steamcmd.exe"
set "SERVER_DIR=%ROOT%\server"
set "ZIP_PATH=%ROOT%\steamcmd.zip"
set "ARK_STEAMCMD_DIR=%SERVER_DIR%\Engine\Binaries\ThirdParty\SteamCMD\Win64"
set "SERVER_EXE=%SERVER_DIR%\ShooterGame\Binaries\Win64\ShooterGameServer.exe"

if not exist "%STEAMCMD_DIR%" mkdir "%STEAMCMD_DIR%"
if not exist "%SERVER_DIR%" mkdir "%SERVER_DIR%"

if not exist "%STEAMCMD_EXE%" (
    echo [INFO] Downloading SteamCMD...
    powershell -NoProfile -ExecutionPolicy Bypass -Command "Invoke-WebRequest -Uri 'https://steamcdn-a.akamaihd.net/client/installer/steamcmd.zip' -OutFile '%ZIP_PATH%'; Expand-Archive -Path '%ZIP_PATH%' -DestinationPath '%STEAMCMD_DIR%' -Force; Remove-Item -Path '%ZIP_PATH%' -Force"
    if not exist "%STEAMCMD_EXE%" (
        echo [ERROR] Failed to download or extract SteamCMD.
        pause
        exit /b 1
    )
)

set "UPDATE_ARGS=+app_update 376030 validate"
if not "%STEAM_BRANCH%"=="" (
    set "UPDATE_ARGS=+app_update 376030 -beta %STEAM_BRANCH% validate"
)

echo [INFO] Installing/updating ARK: Survival Evolved Dedicated Server (App 376030)...
if not "%STEAM_BRANCH%"=="" (
    echo [INFO] Branch: %STEAM_BRANCH%
) else (
    echo [INFO] Branch: default live
)

"%STEAMCMD_EXE%" +force_install_dir "%SERVER_DIR%" +login anonymous %UPDATE_ARGS% +quit
set "SC_EXIT=%ERRORLEVEL%"

REM Auto-retry up to 2 times when fresh SteamCMD exits with code 7 after self-updating
set "SC_RETRY=0"
:retry_steamcmd
if "%SC_EXIT%"=="0" if exist "%SERVER_EXE%" goto :after_steamcmd
if %SC_RETRY% GEQ 2 goto :after_steamcmd
set /a SC_RETRY+=1
echo [INFO] SteamCMD exited with code %SC_EXIT% ^(normal after first-time self-update^) - retrying ARK Server download ^(%SC_RETRY%/2^)...
timeout /t 2 /nobreak >nul
"%STEAMCMD_EXE%" +force_install_dir "%SERVER_DIR%" +login anonymous %UPDATE_ARGS% +quit
set "SC_EXIT=%ERRORLEVEL%"
goto :retry_steamcmd

:after_steamcmd

REM Copy steamcmd.exe into ARK's ThirdParty directory so -automanagedmods works reliably
if not exist "%ARK_STEAMCMD_DIR%\steamcmd.exe" (
    echo [INFO] Copying steamcmd.exe for -automanagedmods support...
    if not exist "%ARK_STEAMCMD_DIR%" mkdir "%ARK_STEAMCMD_DIR%"
    copy /Y "%STEAMCMD_EXE%" "%ARK_STEAMCMD_DIR%\steamcmd.exe" >nul
)

REM Bootstrap ARK's internal SteamCMD once on fresh installs so -automanagedmods never exits early
if exist "%ARK_STEAMCMD_DIR%\steamcmd.exe" if not exist "%ARK_STEAMCMD_DIR%\steamclient64.dll" (
    echo [INFO] Bootstrapping ARK's internal SteamCMD ^(first-time self-update^)...
    "%ARK_STEAMCMD_DIR%\steamcmd.exe" +quit
)

REM Seed starter INI templates on first install without overwriting existing configs
set "TEMPLATE_DIR=%ROOT%\templates\WindowsServer"
set "CONFIG_DIR=%SERVER_DIR%\ShooterGame\Saved\Config\WindowsServer"
if exist "%TEMPLATE_DIR%" (
    if not exist "%CONFIG_DIR%" mkdir "%CONFIG_DIR%"
    for %%F in (GameUserSettings.ini Game.ini Engine.ini) do (
        if not exist "%CONFIG_DIR%\%%F" if exist "%TEMPLATE_DIR%\%%F" (
            echo [INFO] Copying starter template %%F...
            copy /Y "%TEMPLATE_DIR%\%%F" "%CONFIG_DIR%\%%F" >nul
        )
    )
)

if exist "%SERVER_EXE%" (
    echo [OK] ARK Dedicated Server is installed at: %SERVER_EXE%
    echo [OK] SteamCMD exit code: %SC_EXIT%
    echo [INFO] Installation complete! Closing window in 3 seconds...
    timeout /t 3 /nobreak >nul
    exit /b 0
) else (
    echo [ERROR] ShooterGameServer.exe was not found!
    echo [ERROR] SteamCMD exit code: %SC_EXIT%
    echo [INFO] Retried automatically, but download did not complete. Check disk space/network and try again.
    pause
    exit /b 1
)

endlocal

