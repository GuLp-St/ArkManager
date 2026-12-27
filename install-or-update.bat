@echo off
setlocal EnableDelayedExpansion
if not exist "%~dp0config.bat" if exist "%~dp0config.example.bat" (
    echo [INFO] Creating config.bat from config.example.bat...
    copy /Y "%~dp0config.example.bat" "%~dp0config.bat" >nul
)
call "%~dp0config.bat"

set "ROOT=%~dp0"
if "%ROOT:~-1%"=="\" set "ROOT=%ROOT:~0,-1%"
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

REM Copy steamcmd.exe into ARK's ThirdParty directory so -automanagedmods works reliably
if not exist "%ARK_STEAMCMD_DIR%\steamcmd.exe" (
    echo [INFO] Copying steamcmd.exe for -automanagedmods support...
    if not exist "%ARK_STEAMCMD_DIR%" mkdir "%ARK_STEAMCMD_DIR%"
    copy /Y "%STEAMCMD_EXE%" "%ARK_STEAMCMD_DIR%\steamcmd.exe" >nul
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
) else (
    echo [ERROR] ShooterGameServer.exe was not found!
    echo [ERROR] SteamCMD exit code: %SC_EXIT%
    echo [INFO] If SteamCMD just finished self-updating, run this script again.
    exit /b 1
)

endlocal

