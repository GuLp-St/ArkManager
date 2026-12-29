@echo off
REM ============================================================
REM ARK: Survival Evolved Dedicated Server Configuration
REM Copy to config.bat (auto-copied on first run) and edit,
REM then run install-or-update.bat and ARK-Manager.bat
REM ============================================================

REM Name shown in the Steam server browser
set "SESSION_NAME=MyArkServer"

REM Map to host.
REM Official maps:
REM   TheIsland, Ragnarok, Fjordur, TheCenter, Valguero_P,
REM   CrystalIsles, LostIsland, ScorchedEarth_P, Aberration_P,
REM   Extinction, Genesis, Gen2
REM
REM Steam Workshop maps:
REM   Set MAP_NAME to the map's internal name (case-sensitive,
REM   check the Workshop page description) AND set MAP_MOD_ID
REM   below to the Workshop numeric ID (?id=XXXXXXXXX).
set "MAP_NAME=TheIsland"

REM Optional: Steam Workshop Mod ID for a custom map (blank for official maps)
set "MAP_MOD_ID="

REM Optional: Comma-separated Steam Workshop Mod IDs (no spaces)
REM Example: set "MOD_IDS=123456789,987654321"
set "MOD_IDS="

REM Optional: Steam Workshop Collection ID for 1-click Subscribe All link
set "MOD_COLLECTION_ID="

REM Optional: Password required to join the server (leave blank for none)
set "SERVER_PASSWORD="

REM IMPORTANT: Change this before opening your server to players!
set "ADMIN_PASSWORD=ChangeMeAdmin123"

REM Max concurrent players
set "MAX_PLAYERS=20"

REM Game port (UDP). ARK automatically uses GAME_PORT+1 (7778 UDP) as well.
set "GAME_PORT=7777"

REM Steam query / server browser port (UDP)
set "QUERY_PORT=27015"

REM Remote admin console (RCON)
set "ENABLE_RCON=true"
set "RCON_PORT=27020"

REM BattlEye anti-cheat (true or false)
set "USE_BATTLEYE=true"

REM Steam branch (leave blank for default live branch)
REM Set to "preaquatica" only if you and all players use the pre-Aquatica beta.
set "STEAM_BRANCH="
