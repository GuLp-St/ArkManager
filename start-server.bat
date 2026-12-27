@echo off
setlocal EnableDelayedExpansion
if not exist "%~dp0config.bat" if exist "%~dp0config.example.bat" (
    echo [INFO] Creating config.bat from config.example.bat...
    copy /Y "%~dp0config.example.bat" "%~dp0config.bat" >nul
)
call "%~dp0config.bat"

set "ROOT=%~dp0"
if "%ROOT:~-1%"=="\" set "ROOT=%ROOT:~0,-1%"
set "SERVER_BIN=%ROOT%\server\ShooterGame\Binaries\Win64"
set "SERVER_EXE=%SERVER_BIN%\ShooterGameServer.exe"

if not exist "%SERVER_EXE%" (
    echo [ERROR] Server executable not found:
    echo         %SERVER_EXE%
    echo [INFO]  Run install-or-update.bat first to download the server.
    exit /b 1
)

set "URL_ARGS=%MAP_NAME%?listen?SessionName=%SESSION_NAME%?Port=%GAME_PORT%?QueryPort=%QUERY_PORT%?MaxPlayers=%MAX_PLAYERS%?ServerAdminPassword=%ADMIN_PASSWORD%"

if not "%SERVER_PASSWORD%"=="" (
    set "URL_ARGS=!URL_ARGS!?ServerPassword=%SERVER_PASSWORD%"
)

if /I "%ENABLE_RCON%"=="true" (
    set "URL_ARGS=!URL_ARGS!?RCONEnabled=True?RCONPort=%RCON_PORT%"
)

set "ALL_MODS="
if not "%MAP_MOD_ID%"=="" (
    if not "%MOD_IDS%"=="" (
        set "ALL_MODS=%MAP_MOD_ID%,%MOD_IDS%"
    ) else (
        set "ALL_MODS=%MAP_MOD_ID%"
    )
) else (
    if not "%MOD_IDS%"=="" (
        set "ALL_MODS=%MOD_IDS%"
    )
)

if not "!ALL_MODS!"=="" (
    set "URL_ARGS=!URL_ARGS!?GameModIds=!ALL_MODS!"
)

if not "%MAP_MOD_ID%"=="" (
    set "URL_ARGS=!URL_ARGS!?MapModId=%MAP_MOD_ID%"
)

set "EXTRA_FLAGS=-server -log -automanagedmods -useallavailablecores"
if /I "%USE_BATTLEYE%"=="false" (
    set "EXTRA_FLAGS=!EXTRA_FLAGS! -NoBattlEye"
)

echo ============================================================
echo Starting ARK: Survival Evolved Dedicated Server
echo ------------------------------------------------------------
echo   Session Name : %SESSION_NAME%
echo   Map          : %MAP_NAME%
if not "%MAP_MOD_ID%"=="" (
    echo   Map Mod ID   : %MAP_MOD_ID%
)
if not "!ALL_MODS!"=="" (
    echo   Loaded Mods  : !ALL_MODS!
) else (
    echo   Loaded Mods  : none
)
echo   Ports        : Game UDP %GAME_PORT% (+1), Query UDP %QUERY_PORT%
if /I "%ENABLE_RCON%"=="true" (
    echo   RCON         : Enabled - TCP %RCON_PORT%
) else (
    echo   RCON         : Disabled
)
echo   BattlEye     : %USE_BATTLEYE%
if /I "%ADMIN_PASSWORD%"=="ChangeMeAdmin123" (
    echo   [WARNING] Using default ADMIN_PASSWORD - change it in config.bat.
)
echo ============================================================

pushd "%SERVER_BIN%"
start "ARK Dedicated Server" "ShooterGameServer.exe" "!URL_ARGS!" !EXTRA_FLAGS!
popd

endlocal

