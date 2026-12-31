param(
    [switch]$AutoStartServers
)

$ErrorActionPreference = 'Stop'

[Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
Add-Type -AssemblyName System.IO.Compression.FileSystem

$RconSource = @'
using System;
using System.IO;
using System.Net.Sockets;
using System.Text;

public class ArkRconClient
{
    private static byte[] BuildPacket(int requestId, int packetType, string body)
    {
        byte[] bodyBytes = Encoding.UTF8.GetBytes(body ?? string.Empty);
        int length = 4 + 4 + bodyBytes.Length + 2;
        byte[] packet = new byte[4 + length];
        Buffer.BlockCopy(BitConverter.GetBytes(length), 0, packet, 0, 4);
        Buffer.BlockCopy(BitConverter.GetBytes(requestId), 0, packet, 4, 4);
        Buffer.BlockCopy(BitConverter.GetBytes(packetType), 0, packet, 8, 4);
        if (bodyBytes.Length > 0)
        {
            Buffer.BlockCopy(bodyBytes, 0, packet, 12, bodyBytes.Length);
        }
        packet[12 + bodyBytes.Length] = 0;
        packet[13 + bodyBytes.Length] = 0;
        return packet;
    }

    private static bool ReadExact(NetworkStream stream, byte[] buffer, int count)
    {
        int offset = 0;
        while (offset < count)
        {
            int read = stream.Read(buffer, offset, count - offset);
            if (read <= 0) return false;
            offset += read;
        }
        return true;
    }

    private static bool ReadPacket(NetworkStream stream, out int requestId, out int packetType, out string body)
    {
        requestId = 0;
        packetType = 0;
        body = string.Empty;

        byte[] lenBuf = new byte[4];
        if (!ReadExact(stream, lenBuf, 4)) return false;
        int length = BitConverter.ToInt32(lenBuf, 0);
        if (length < 10 || length > 1048576) return false;
        byte[] payload = new byte[length];
        if (!ReadExact(stream, payload, length)) return false;
        requestId = BitConverter.ToInt32(payload, 0);
        packetType = BitConverter.ToInt32(payload, 4);
        int bodyLen = length - 10;
        if (bodyLen > 0)
        {
            body = Encoding.UTF8.GetString(payload, 8, bodyLen);
        }
        return true;
    }

    public static string Send(string host, int port, string password, string command)
    {
        TcpClient client = new TcpClient();
        try
        {
            IAsyncResult ar = client.BeginConnect(host, port, null, null);
            if (!ar.AsyncWaitHandle.WaitOne(TimeSpan.FromSeconds(3)))
            {
                throw new TimeoutException("Timed out connecting to RCON port " + port + ".");
            }
            client.EndConnect(ar);
            client.ReceiveTimeout = 3000;
            client.SendTimeout = 3000;

            using (NetworkStream stream = client.GetStream())
            {
                byte[] authPacket = BuildPacket(1, 3, password);
                stream.Write(authPacket, 0, authPacket.Length);

                int authRespId = 0;
                int authRespType = 0;
                string authBody = string.Empty;
                if (!ReadPacket(stream, out authRespId, out authRespType, out authBody))
                {
                    throw new IOException("No authentication response from RCON server.");
                }
                if (authRespType == 0)
                {
                    if (!ReadPacket(stream, out authRespId, out authRespType, out authBody))
                    {
                        throw new IOException("Incomplete authentication response from RCON server.");
                    }
                }
                if (authRespId == -1)
                {
                    throw new UnauthorizedAccessException("RCON authentication failed (wrong ADMIN_PASSWORD).");
                }

                byte[] cmdPacket = BuildPacket(2, 2, command);
                stream.Write(cmdPacket, 0, cmdPacket.Length);

                StringBuilder sb = new StringBuilder();
                int respId = 0;
                int respType = 0;
                string respBody = string.Empty;

                if (ReadPacket(stream, out respId, out respType, out respBody))
                {
                    sb.Append(respBody);
                    client.ReceiveTimeout = 350;
                    while (true)
                    {
                        try
                        {
                            if (!ReadPacket(stream, out respId, out respType, out respBody)) break;
                            if (!string.IsNullOrEmpty(respBody)) sb.Append(respBody);
                        }
                        catch (IOException)
                        {
                            break;
                        }
                    }
                }
                return sb.ToString();
            }
        }
        finally
        {
            client.Close();
        }
    }
}
'@

if (-not ("ArkRconClient" -as [type])) {
    Add-Type -TypeDefinition $RconSource -Language CSharp
}

$ScriptDir = Split-Path -Parent $MyInvocation.MyCommand.Path
$RootDir = Split-Path -Parent $ScriptDir
$ScriptsDir = Join-Path $RootDir "scripts"
$ConfigBat = Join-Path $ScriptsDir "config.bat"
$StartBat = Join-Path $ScriptsDir "start-server.bat"
$LaunchScript = Join-Path $ScriptsDir "launch-server.ps1"
$LaunchJsonPath = Join-Path $ScriptsDir "launch-options.json"
$LaunchExamplePath = Join-Path $ScriptsDir "launch-options.example.json"
$ProfilesScript = Join-Path $ScriptsDir "profiles.ps1"
if (Test-Path $ProfilesScript) {
    . $ProfilesScript
}
function Write-MgrLog {
    param(
        [string]$Category = "system",
        [string]$Action = "",
        [string]$Detail = "",
        [string]$Level = "info",
        [string]$ProfileId = ""
    )
    if (Get-Command -Name "Write-ManagerActivityLog" -ErrorAction SilentlyContinue) {
        $pidUse = if ([string]::IsNullOrWhiteSpace($ProfileId)) { [string]$script:CurrentProfileId } else { $ProfileId }
        Write-ManagerActivityLog -RootDir $RootDir -Category $Category -Action $Action -Detail $Detail -Level $Level -ProfileId $pidUse
    }
}
$CloudStorageScript = Join-Path $ScriptsDir "cloud-storage.ps1"
if (Test-Path $CloudStorageScript) {
    . $CloudStorageScript
}
$MonitoringLib = Join-Path $ScriptDir "lib\monitoring.ps1"
if (Test-Path -LiteralPath $MonitoringLib) {
    . $MonitoringLib
}
$RemoteRelayLib = Join-Path $ScriptDir "lib\remote-relay.ps1"
if (Test-Path -LiteralPath $RemoteRelayLib) {
    . $RemoteRelayLib
}
$DiagVaultLib = Join-Path $ScriptDir "lib\diagnostics-and-vault.ps1"
if (Test-Path -LiteralPath $DiagVaultLib) {
    . $DiagVaultLib
}
$UpdateBat = Join-Path $ScriptsDir "install-or-update.bat"
$IndexHtml = Join-Path $ScriptDir "index.html"
$ArkIniSchemaJs = Join-Path $ScriptDir "ark-ini-schema.js"
$IconPng = Join-Path $ScriptDir "icon.png"
$FaviconIco = Join-Path $ScriptDir "favicon.ico"
$MapsDir = Join-Path $ScriptDir "maps"
$ServerDir = Join-Path $RootDir "server"
$BinDir = Join-Path $ServerDir "ShooterGame\Binaries\Win64"
$SavedDir = Join-Path $ServerDir "ShooterGame\Saved"
$ConfigDir = Join-Path $SavedDir "Config\WindowsServer"
$GusPath = Join-Path $ConfigDir "GameUserSettings.ini"
$GamePath = Join-Path $ConfigDir "Game.ini"
$EnginePath = Join-Path $ConfigDir "Engine.ini"
$LogsDir = Join-Path $SavedDir "Logs"
$SavesDir = Join-Path $SavedDir "SavedArks"
$ModsDir = Join-Path $ServerDir "ShooterGame\Content\Mods"
$ManifestPath = Join-Path $ServerDir "steamapps\appmanifest_376030.acf"
$BanListSaved = Join-Path $SavedDir "BanList.txt"
$BanListBin = Join-Path $BinDir "BanList.txt"
$WhitelistPath = Join-Path $BinDir "PlayersExclusiveJoinList.txt"
$AdminListPath = Join-Path $BinDir "AllowedCheaterAccountIDs.txt"
$BackupDir = Join-Path $RootDir "backups"
$BackupScript = Join-Path $ScriptsDir "backup-now.ps1"
$BackupSettingsPath = Join-Path $ScriptDir "backup-settings.json"
$AutoSettingsPath = Join-Path $ScriptDir "automation-settings.json"
$PortalSyncPath = Join-Path $ScriptDir "portal-sync.json"
$UpdateCachePath = Join-Path $ScriptDir "last-update-check.json"
$UpdateManagerScript = Join-Path $ScriptsDir "update-manager.ps1"
$ManagerUpdateCachePath = Join-Path $ScriptDir "manager-update-cache.json"
$LastSelfUpdatePath = Join-Path $ScriptDir "last-self-update.json"
$ManagerVersionPath = Join-Path $ScriptDir "version.json"
$ModProfilesPath = Join-Path $ScriptDir "mod-profiles.json"
$BackupTaskName = "ARK Server Auto-Backup"
$TailscaleExe = "C:\Program Files\Tailscale\tailscale.exe"
$Utf8NoBom = New-Object System.Text.UTF8Encoding($false)

$KnownMods = @{}
$script:SteamModTitleCache = @{}

function Resolve-ModTitles {
    param([string[]]$ModIds)
    $cleanIds = @($ModIds | Where-Object { $_ -match '^\d+$' } | Select-Object -Unique)
    $missing = @($cleanIds | Where-Object { -not $script:SteamModTitleCache.ContainsKey($_) })
    if ($missing.Count -gt 0) {
        try {
            $parts = [System.Collections.Generic.List[string]]::new()
            $parts.Add("itemcount=" + $missing.Count)
            for ($i = 0; $i -lt $missing.Count; $i++) {
                $parts.Add("publishedfileids[$i]=" + $missing[$i])
            }
            $resp = Invoke-RestMethod -Uri "https://api.steampowered.com/ISteamRemoteStorage/GetPublishedFileDetails/v1/" -Method POST -Body ($parts -join "&") -ContentType "application/x-www-form-urlencoded" -TimeoutSec 5
            if ($resp.response -and $resp.response.publishedfiledetails) {
                foreach ($it in $resp.response.publishedfiledetails) {
                    $pidStr = [string]$it.publishedfileid
                    if ($it.title) { $script:SteamModTitleCache[$pidStr] = [string]$it.title }
                }
            }
        }
        catch { }
    }
    $out = @{}
    foreach ($id in $cleanIds) {
        if ($script:SteamModTitleCache.ContainsKey($id)) { $out[$id] = $script:SteamModTitleCache[$id] }
        else { $out[$id] = "Workshop Mod $id" }
    }
    return $out
}

function Get-PopularModCatalog {
    return @(
        @{ id = "731604991";  name = "Structures Plus (S+)" },
        @{ id = "1609138312"; name = "Dino Storage v2" },
        @{ id = "1404697612"; name = "Awesome SpyGlass!" },
        @{ id = "761535755";  name = "Ultra Stacks" },
        @{ id = "1967741708"; name = "Dino Tracker" },
        @{ id = "1428596566"; name = "Auto Engrams!" },
        @{ id = "2859999627"; name = "Awesome Teleporters!" },
        @{ id = "566885854";  name = "Death Helper" },
        @{ id = "889745138";  name = "Awesome Teleporters Classic" },
        @{ id = "821530042";  name = "Upgrade Station v1.8i" },
        @{ id = "2127326898"; name = "Super Spyglass Plus" },
        @{ id = "1679826889"; name = "Caballus Custom Map" }
    )
}

function Get-BuiltinModProfiles {
    return @(
        @{
            id           = "builtin-caballus-qol"
            name         = "Original Caballus + QoL Pack"
            description  = "Caballus custom map + 8 original QoL mods"
            builtin      = $true
            mapModId     = "1679826889"
            collectionId = "3865157426"
            mods         = @("731604991", "1609138312", "1404697612", "1967741708", "1428596566", "2859999627", "566885854", "761535755")
            disabledMods = @()
        },
        @{
            id           = "builtin-qol-pack"
            name         = "Original QoL Pack (8 Mods)"
            description  = "8 QoL mods (keeps your current map)"
            builtin      = $true
            mapModId     = ""
            collectionId = ""
            mods         = @("731604991", "1609138312", "1404697612", "1967741708", "1428596566", "2859999627", "566885854", "761535755")
            disabledMods = @()
        },
        @{
            id           = "builtin-qol-lite"
            name         = "QoL Lite (4 Core Mods)"
            description  = "S+, Dino Storage v2, Awesome SpyGlass!, Ultra Stacks"
            builtin      = $true
            mapModId     = ""
            collectionId = ""
            mods         = @("731604991", "1609138312", "1404697612", "761535755")
            disabledMods = @()
        },
        @{
            id           = "builtin-vanilla"
            name         = "Vanilla (No Mods)"
            description  = "Clears all mods and collection link"
            builtin      = $true
            mapModId     = ""
            collectionId = ""
            mods         = @()
            disabledMods = @()
        }
    )
}

function Read-CustomModProfiles {
    if (-not (Test-Path -LiteralPath $ModProfilesPath)) { return @() }
    try {
        $raw = ([System.IO.File]::ReadAllText($ModProfilesPath, [System.Text.Encoding]::UTF8)) -replace "^\uFEFF", ""
        if ([string]::IsNullOrWhiteSpace($raw)) { return @() }
        $parsed = $raw | ConvertFrom-Json
        $out = [System.Collections.Generic.List[object]]::new()
        foreach ($p in @($parsed)) {
            if ($null -eq $p -or -not $p.id -or -not $p.name) { continue }
            $idStr = ([string]$p.id).Trim().ToLowerInvariant()
            if (-not $idStr -or $idStr.StartsWith("builtin-")) { continue }
            $modsArr = @(@($p.mods) | ForEach-Object { Sanitize-ModId ([string]$_) } | Where-Object { $_ -match '^\d+$' })
            $disArr = @(@($p.disabledMods) | ForEach-Object { Sanitize-ModId ([string]$_) } | Where-Object { $_ -match '^\d+$' })
            $out.Add(@{
                id           = $idStr
                name         = ([string]$p.name).Trim()
                description  = if ($p.description) { ([string]$p.description).Trim() } else { "" }
                builtin      = $false
                mapModId     = Sanitize-ModId ([string]$p.mapModId)
                collectionId = Sanitize-ModId ([string]$p.collectionId)
                mods         = @($modsArr)
                disabledMods = @($disArr)
                updatedAt    = if ($p.updatedAt) { [string]$p.updatedAt } else { "" }
            })
        }
        return @($out)
    }
    catch {
        return @()
    }
}

function Write-CustomModProfiles {
    param([object[]]$Profiles)
    $clean = @($Profiles)
    $json = ConvertTo-Json -InputObject $clean -Depth 5
    if (-not $json) { $json = "[]" }
    Write-TextNoBom -Path $ModProfilesPath -Content ($json + "`r`n")
}

function Get-ModLocalStatusMap {
    param([string[]]$ModIds)
    $cacheOutdated = @{}
    if (Test-Path -LiteralPath $UpdateCachePath) {
        try {
            $ucRaw = ([System.IO.File]::ReadAllText($UpdateCachePath, [System.Text.Encoding]::UTF8)) -replace "^\uFEFF", ""
            $ucObj = $ucRaw | ConvertFrom-Json
            if ($ucObj -and $ucObj.mods) {
                foreach ($um in @($ucObj.mods)) {
                    $uid = [string]$um.id
                    if ($uid -and [bool]$um.updateAvailable) {
                        $cacheOutdated[$uid] = $true
                    }
                }
            }
        }
        catch { }
    }
    $vaultExtDir = (Get-ModVaultPaths -RootDir $RootDir).ExtractedDir
    $map = @{}
    foreach ($id in @($ModIds)) {
        if (-not ($id -match '^\d+$')) { continue }
        $mInfo = Get-LocalModMarkerInfo -ModsDir $ModsDir -ModId $id
        if (-not $mInfo.installed -and (Test-Path -LiteralPath $vaultExtDir)) {
            $mInfo = Get-LocalModMarkerInfo -ModsDir $vaultExtDir -ModId $id
        }
        if (-not $mInfo.installed) {
            $map[$id] = "missing"
        }
        elseif ($cacheOutdated.ContainsKey($id)) {
            $map[$id] = "outdated"
        }
        else {
            $map[$id] = "installed"
        }
    }
    return $map
}

function Get-SteamCollectionDetails {
    param([string]$CollectionId)
    $cleanCol = Sanitize-ModId $CollectionId
    if (-not ($cleanCol -match '^\d+$')) {
        return @{ ok = $false; error = "Enter a valid Steam Collection ID or URL." }
    }
    try {
        $body = "collectioncount=1&publishedfileids[0]=$cleanCol"
        $resp = Invoke-RestMethod -Uri "https://api.steampowered.com/ISteamRemoteStorage/GetCollectionDetails/v1/" -Method POST -Body $body -ContentType "application/x-www-form-urlencoded" -TimeoutSec 10
        $details = if ($resp.response -and $resp.response.collectiondetails) { @($resp.response.collectiondetails)[0] } else { $null }
        if (-not $details -or [int]$details.result -ne 1) {
            return @{ ok = $false; error = "Steam collection '$cleanCol' not found or is private." }
        }
        $childIds = [System.Collections.Generic.List[string]]::new()
        foreach ($ch in @($details.children)) {
            if ($null -eq $ch -or -not $ch.publishedfileid) { continue }
            $cid = Sanitize-ModId ([string]$ch.publishedfileid)
            if ($cid -match '^\d+$' -and -not $childIds.Contains($cid)) {
                $childIds.Add($cid)
            }
        }
        $lookupIds = @(@($cleanCol) + @($childIds))
        $titles = Resolve-ModTitles -ModIds $lookupIds
        $statusMap = Get-ModLocalStatusMap -ModIds @($childIds)
        $colTitle = if ($titles.ContainsKey($cleanCol)) { $titles[$cleanCol] } else { "Steam Collection $cleanCol" }
        $items = [System.Collections.Generic.List[object]]::new()
        foreach ($cid in $childIds) {
            $items.Add(@{
                id       = $cid
                name     = if ($titles.ContainsKey($cid)) { $titles[$cid] } else { "Workshop Mod $cid" }
                status   = if ($statusMap.ContainsKey($cid)) { $statusMap[$cid] } else { "missing" }
                url      = "https://steamcommunity.com/sharedfiles/filedetails/?id=$cid"
                steamUrl = "steam://url/CommunityFilePage/$cid"
            })
        }
        return @{
            ok           = $true
            collectionId = $cleanCol
            title        = $colTitle
            webUrl       = "https://steamcommunity.com/sharedfiles/filedetails/?id=$cleanCol"
            steamUrl     = "steam://url/CommunityFilePage/$cleanCol"
            items        = @($items)
        }
    }
    catch {
        return @{ ok = $false; error = "Failed to query Steam Workshop: $($_.Exception.Message)" }
    }
}

$GusRateKeys = @(
    "DifficultyOffset", "OverrideOfficialDifficulty", "ServerPVE", "AllowFlyerCarryPvE",
    "AllowAnyoneBabyImprintCuddle", "AllowCaveBuildingPvE", "PvEAllowStructuresAtSupplyDrops",
    "AllowRaidDinoFeeding", "AllowThirdPersonPlayer", "ShowMapPlayerLocation", "ServerCrosshair",
    "ShowFloatingDamageText", "AllowHitMarkers", "AlwaysAllowStructurePickup",
    "DisableStructureDecayPvE", "DisableDinoDecayPvE", "AllowUnlimitedRespecs",
    "bAllowFlyerSpeedLeveling", "XPMultiplier", "HarvestAmountMultiplier", "TamingSpeedMultiplier",
    "DayCycleSpeedScale", "NightTimeSpeedScale", "PlayerCharacterFoodDrainMultiplier",
    "PlayerCharacterWaterDrainMultiplier", "GlobalSpoilingTimeMultiplier",
    "GlobalItemDecompositionTimeMultiplier", "GlobalCorpseDecompositionTimeMultiplier",
    "SupplyCrateLootQualityMultiplier", "FishingLootQualityMultiplier",
    "ResourcesRespawnPeriodMultiplier", "AutoSavePeriodMinutes"
)

$GameRateKeys = @(
    "MatingIntervalMultiplier", "MatingSpeedMultiplier", "EggHatchSpeedMultiplier",
    "BabyMatureSpeedMultiplier", "BabyCuddleIntervalMultiplier", "BabyImprintAmountMultiplier",
    "BabyFoodConsumptionSpeedMultiplier", "LayEggIntervalMultiplier", "CropGrowthSpeedMultiplier",
    "PerLevelStatsMultiplier_Player[7]", "PerLevelStatsMultiplier_Player[11]",
    "PerLevelStatsMultiplier_DinoTamed[7]", "bDisableStructurePlacementCollision", "bAllowUnlimitedRespecs", "bUseCorpseLocator",
    "ResourceNoReplenishRadiusStructures", "ResourceNoReplenishRadiusPlayers"
)

$ConfigKeys = @(
    "SESSION_NAME", "MAP_NAME", "MAP_MOD_ID", "MOD_IDS", "MOD_COLLECTION_ID", "SERVER_PASSWORD", "ADMIN_PASSWORD",
    "MAX_PLAYERS", "GAME_PORT", "QUERY_PORT", "ENABLE_RCON", "RCON_PORT", "USE_BATTLEYE", "STEAM_BRANCH"
)

# Runtime state per profile (keyed by profileId)
$script:CurrentProfileId = ""
$script:ChatHistoryByProfile = @{}
$script:WasRunningByProfile = @{}
$script:IntentionalStopByProfile = @{}
$script:LastPortalSyncAttemptByProfile = @{}
$script:LastPortalSnapshotHashByProfile = @{}
$script:LastPortalFullSyncAtByProfile = @{}
$script:LastPortalStateCheckAtByProfile = @{}
$script:LastPortalSyncAtByProfile = @{}
$script:LastPortalSyncStatusByProfile = @{}
$script:LastPortalSyncErrorByProfile = @{}
$script:LastPlayerCountAtByProfile = @{}
$script:CachedPlayerCountByProfile = @{}
$script:PendingPostRestartWipeByProfile = @{}
$script:MaintStatusTextByProfile = @{}
$script:PendingAutoStartAfterInstall = [System.Collections.Generic.HashSet[string]]::new([System.StringComparer]::OrdinalIgnoreCase)
$script:PendingAutoStartSawRunningByProfile = @{}
$script:AutoStartNoticeByProfile = @{}
$script:ActiveInstallUpdatePids = [System.Collections.Generic.List[int]]::new()
$script:ActiveModSyncPidByProfile = @{}
$script:LastAutoStartCheckAt = (Get-Date).AddSeconds(-10)
$script:StartupUpdateCheckDone = $false

function Test-ProfileModSyncRunning {
    param([string]$ProfileId)
    if ([string]::IsNullOrWhiteSpace($ProfileId)) { return $false }
    if (-not $script:ActiveModSyncPidByProfile.ContainsKey($ProfileId)) { return $false }
    $mpid = [int]$script:ActiveModSyncPidByProfile[$ProfileId]
    if ($mpid -le 0) {
        [void]$script:ActiveModSyncPidByProfile.Remove($ProfileId)
        return $false
    }
    if (Get-Process -Id $mpid -ErrorAction SilentlyContinue) {
        return $true
    }
    [void]$script:ActiveModSyncPidByProfile.Remove($ProfileId)
    return $false
}

function Save-PendingAutoStartState {
    try {
        $stPa = Read-ManagerState -RootDir $RootDir
        $stPa.pendingAutoStartProfiles = @($script:PendingAutoStartAfterInstall)
        [void](Write-ManagerState -RootDir $RootDir -State $stPa)
    }
    catch { }
}
$script:LastWatchdogCheck = (Get-Date).AddSeconds(-48)
$script:CachedPublicIp = $null
$script:CachedPublicIpAt = (Get-Date).AddHours(-2)

function Set-ActiveProfileContext {
    param([string]$ProfileId)
    $fallbackId = Get-ActiveProfileId -RootDir $RootDir
    $id = if ([string]::IsNullOrWhiteSpace($ProfileId)) { $fallbackId } else { Sanitize-ProfileId -Value $ProfileId -Fallback $fallbackId }
    if ([string]::IsNullOrWhiteSpace($id)) {
        $script:CurrentProfileId = ""
        return $null
    }
    $p = Get-ProfilePaths -RootDir $RootDir -ProfileId $id
    $script:CurrentProfileId = $p.ProfileId
    $script:ConfigBat = $p.ConfigBat
    $script:LaunchJsonPath = $p.LaunchJson
    $script:BinDir = $p.BinDir
    $script:SavedDir = $p.SavedDir
    $script:ConfigDir = $p.ConfigDir
    $script:GusPath = $p.GusPath
    $script:GamePath = $p.GamePath
    $script:EnginePath = $p.EnginePath
    $script:LogsDir = $p.LogsDir
    $script:SavesDir = $p.SavesDir
    $script:ModsDir = $p.ModsDir
    $script:BanListSaved = $p.BanListSaved
    $script:BanListBin = $p.BanListBin
    $script:WhitelistPath = $p.WhitelistPath
    $script:AdminListPath = $p.AdminListPath
    $script:BackupDir = $p.BackupsDir
    $script:BackupSettingsPath = $p.BackupSettings
    $script:AutoSettingsPath = $p.AutoSettings
    $script:PortalSyncPath = $p.PortalSync
    $script:UpdateCachePath = $p.UpdateCache
    $script:BackupTaskName = "ARK Server Auto-Backup - " + $p.ProfileId
    if (-not $script:ChatHistoryByProfile.ContainsKey($p.ProfileId)) {
        $script:ChatHistoryByProfile[$p.ProfileId] = [System.Collections.Generic.List[object]]::new()
    }
    if (-not $script:WasRunningByProfile.ContainsKey($p.ProfileId)) {
        $script:WasRunningByProfile[$p.ProfileId] = ($null -ne (Get-ProfileServerProcess -RootDir $RootDir -ProfileId $p.ProfileId))
    }
    if (-not $script:IntentionalStopByProfile.ContainsKey($p.ProfileId)) { $script:IntentionalStopByProfile[$p.ProfileId] = $false }
    if (-not $script:LastPortalSyncAttemptByProfile.ContainsKey($p.ProfileId)) { $script:LastPortalSyncAttemptByProfile[$p.ProfileId] = (Get-Date).AddMinutes(-5) }
    if (-not $script:LastPortalFullSyncAtByProfile.ContainsKey($p.ProfileId)) { $script:LastPortalFullSyncAtByProfile[$p.ProfileId] = (Get-Date).AddMinutes(-10) }
    if (-not $script:LastPortalStateCheckAtByProfile.ContainsKey($p.ProfileId)) { $script:LastPortalStateCheckAtByProfile[$p.ProfileId] = (Get-Date).AddMinutes(-5) }
    if (-not $script:LastPortalSyncStatusByProfile.ContainsKey($p.ProfileId)) { $script:LastPortalSyncStatusByProfile[$p.ProfileId] = "idle" }
    if (-not $script:LastPlayerCountAtByProfile.ContainsKey($p.ProfileId)) { $script:LastPlayerCountAtByProfile[$p.ProfileId] = (Get-Date).AddMinutes(-5) }
    if (-not $script:CachedPlayerCountByProfile.ContainsKey($p.ProfileId)) { $script:CachedPlayerCountByProfile[$p.ProfileId] = 0 }
    return $p
}

function Get-CurrentServerProc {
    param([string]$ProfileId = "")
    $target = if ([string]::IsNullOrWhiteSpace($ProfileId)) { $script:CurrentProfileId } else { $ProfileId }
    return (Get-ProfileServerProcess -RootDir $RootDir -ProfileId $target)
}

function Get-ProfileChatList {
    param([string]$ProfileId = "")
    $target = if ([string]::IsNullOrWhiteSpace($ProfileId)) { $script:CurrentProfileId } else { $ProfileId }
    if (-not $script:ChatHistoryByProfile.ContainsKey($target)) {
        $script:ChatHistoryByProfile[$target] = [System.Collections.Generic.List[object]]::new()
    }
    return $script:ChatHistoryByProfile[$target]
}

$script:ServerReadyCache = @{}

function Get-ServerReadinessState {
    param(
        [string]$ProfileId,
        $Proc,
        [int]$QueryPort = 27015
    )
    if ($null -eq $Proc) {
        if ($ProfileId -and $script:ServerReadyCache.ContainsKey($ProfileId)) {
            $script:ServerReadyCache.Remove($ProfileId)
        }
        return "offline"
    }
    $now = Get-Date
    if ($ProfileId -and $script:ServerReadyCache.ContainsKey($ProfileId)) {
        $entry = $script:ServerReadyCache[$ProfileId]
        if (($now - $entry.at).TotalSeconds -lt 4) {
            return [string]$entry.state
        }
    }
    $state = "starting"
    if ($QueryPort -gt 0 -and (Get-Command Test-A2SInfoQuery -ErrorAction SilentlyContinue)) {
        $a2s = Test-A2SInfoQuery -Ip "127.0.0.1" -Port $QueryPort -TimeoutMs 500
        if ($a2s -and $a2s.ok) { $state = "online" }
    }
    if ($ProfileId) {
        $script:ServerReadyCache[$ProfileId] = @{ at = $now; state = $state }
    }
    return $state
}

function Get-AllProfilesSummary {
    $savedCtx = $script:CurrentProfileId
    $list = [System.Collections.Generic.List[object]]::new()
    $totalRunning = 0
    $totalRamMB = 0
    foreach ($profId in @(Get-LocalProfileIds -RootDir $RootDir)) {
        $p = Get-ProfilePaths -RootDir $RootDir -ProfileId $profId
        $meta = Read-ProfileMeta -RootDir $RootDir -ProfileId $profId
        $cfg = Read-ProfileConfigBatMap -ConfigBatPath $p.ConfigBat
        $proc = Get-ProfileServerProcess -RootDir $RootDir -ProfileId $profId
        $running = ($null -ne $proc)
        $qPortInt = if ($cfg["QUERY_PORT"] -match '^\d+$') { [int]$cfg["QUERY_PORT"] } else { 27015 }
        $srvState = Get-ServerReadinessState -ProfileId $profId -Proc $proc -QueryPort $qPortInt
        $ramMB = 0; $srvPid = $null; $uptime = $null
        if ($running) {
            $totalRunning++
            $srvPid = $proc.Id
            $ramMB = [math]::Round($proc.WorkingSet64 / 1MB, 0)
            $totalRamMB += $ramMB
            try {
                $ts = (Get-Date) - $proc.StartTime
                $uptime = "{0}h {1}m" -f ([int][math]::Floor($ts.TotalHours)), $ts.Minutes
            }
            catch { }
        }
        $pCount = if ($running -and $script:CachedPlayerCountByProfile.ContainsKey($profId)) { [int]$script:CachedPlayerCountByProfile[$profId] } else { 0 }
        $list.Add(@{
                profileId            = $profId
                displayName          = $meta.displayName
                sessionName          = if ($cfg["SESSION_NAME"]) { $cfg["SESSION_NAME"] } else { $meta.displayName }
                mapName              = if ($cfg["MAP_NAME"]) { $cfg["MAP_NAME"] } else { "Unknown" }
                mapModId             = (Sanitize-ModId $cfg["MAP_MOD_ID"])
                maxPlayers           = if ($cfg["MAX_PLAYERS"] -match '^\d+$') { [int]$cfg["MAX_PLAYERS"] } else { 20 }
                gamePort             = if ($cfg["GAME_PORT"]) { $cfg["GAME_PORT"] } else { "7777" }
                queryPort            = if ($cfg["QUERY_PORT"]) { $cfg["QUERY_PORT"] } else { "27015" }
                rconPort             = if ($cfg["RCON_PORT"]) { $cfg["RCON_PORT"] } else { "27020" }
                running              = $running
                state                = $srvState
                ready                = ($srvState -eq "online")
                pid                  = $srvPid
                ramMB                = $ramMB
                uptime               = $uptime
                playersOnline        = $pCount
                cloudAutoSync        = [bool]$meta.cloudAutoSync
                cloudRetentionPolicy = if ($meta.cloudRetentionPolicy) { [string]$meta.cloudRetentionPolicy } else { "smart" }
                cloudKeepTodayCount  = if ($null -ne $meta.cloudKeepTodayCount) { [int]$meta.cloudKeepTodayCount } else { 0 }
                cloudKeepPerDay      = if ($null -ne $meta.cloudKeepPerDay -and [int]$meta.cloudKeepPerDay -ge 1) { [int]$meta.cloudKeepPerDay } else { 1 }
                cloudKeepDays        = if ($null -ne $meta.cloudKeepDays -and [int]$meta.cloudKeepDays -ge 1) { [int]$meta.cloudKeepDays } else { 7 }
                cloudKeepPerWeek     = if ($null -ne $meta.cloudKeepPerWeek -and [int]$meta.cloudKeepPerWeek -ge 1) { [int]$meta.cloudKeepPerWeek } else { 1 }
                cloudKeepWeeks       = if ($null -ne $meta.cloudKeepWeeks) { [int]$meta.cloudKeepWeeks } else { 4 }
                cloudKeepCount       = [int]$meta.cloudKeepCount
                cloudAllocEnabled    = [bool]$meta.cloudAllocEnabled
                cloudAllocPercent    = if ($null -ne $meta.cloudAllocPercent -and [int]$meta.cloudAllocPercent -ge 1) { [int]$meta.cloudAllocPercent } else { 80 }
                clusterEnabled       = [bool]$meta.clusterEnabled
                clusterId            = [string]$meta.clusterId
            })
    }
    if ($savedCtx) { [void](Set-ActiveProfileContext -ProfileId $savedCtx) }
    return @{
        profiles          = @($list)
        totalRunningCount = $totalRunning
        totalRunningRamMB = $totalRamMB
    }
}

# Ensure initial profile exists and load it into context
[void](Initialize-ProfilesIfNeeded -RootDir $RootDir)
[void](Set-ActiveProfileContext -ProfileId (Get-ActiveProfileId -RootDir $RootDir))

function Write-TextNoBom {
    param([string]$Path, [string]$Content)
    $parent = Split-Path -Parent $Path
    if ($parent -and -not (Test-Path $parent)) {
        New-Item -ItemType Directory -Force -Path $parent | Out-Null
    }
    [System.IO.File]::WriteAllText($Path, $Content, $Utf8NoBom)
}

function Read-LinesSafe {
    param([string]$Path)
    if (-not (Test-Path $Path)) { return @() }
    $raw = [System.IO.File]::ReadAllText($Path, [System.Text.Encoding]::UTF8)
    $raw = $raw -replace "^\uFEFF", ""
    if ($raw.Length -eq 0) { return @() }
    return @($raw -split "\r?\n")
}

function Read-SteamIdList {
    param([string[]]$Paths)
    $ids = [System.Collections.Generic.List[string]]::new()
    foreach ($p in $Paths) {
        if (-not (Test-Path $p)) { continue }
        foreach ($line in (Read-LinesSafe -Path $p)) {
            $t = $line.Trim()
            if ($t -match '^(\d{17})$' -and -not $ids.Contains($Matches[1])) {
                $ids.Add($Matches[1])
            }
        }
    }
    return @($ids)
}

function Add-SteamIdToFile {
    param([string]$Path, [string]$SteamId)
    $ids = [System.Collections.Generic.List[string]]::new()
    foreach ($existing in (Read-SteamIdList -Paths @($Path))) { $ids.Add($existing) }
    if (-not $ids.Contains($SteamId)) { $ids.Add($SteamId) }
    Write-TextNoBom -Path $Path -Content (($ids -join "`r`n") + "`r`n")
}

function Remove-SteamIdFromFile {
    param([string]$Path, [string]$SteamId)
    if (-not (Test-Path $Path)) { return }
    $ids = [System.Collections.Generic.List[string]]::new()
    foreach ($existing in (Read-SteamIdList -Paths @($Path))) {
        if ($existing -ne $SteamId) { $ids.Add($existing) }
    }
    $text = if ($ids.Count -gt 0) { ($ids -join "`r`n") + "`r`n" } else { "" }
    Write-TextNoBom -Path $Path -Content $text
}

function Read-ConfigBat {
    $cfg = @{}
    foreach ($k in $ConfigKeys) { $cfg[$k] = "" }
    foreach ($line in (Read-LinesSafe -Path $ConfigBat)) {
        if ($line -match '^\s*set\s+"([^"=]+)=(.*)"\s*$') {
            $cfg[$Matches[1].Trim()] = $Matches[2]
        }
    }
    return $cfg
}

function Write-ConfigBat {
    param([hashtable]$Updates)
    $lines = [System.Collections.Generic.List[string]]::new()
    $written = @{}
    foreach ($line in (Read-LinesSafe -Path $ConfigBat)) {
        if ($line -match '^\s*set\s+"([^"=]+)=(.*)"\s*$') {
            $k = $Matches[1].Trim()
            if ($Updates.ContainsKey($k)) {
                $val = ([string]$Updates[$k]) -replace '[\r\n"]', ''
                $lines.Add('set "' + $k + '=' + $val + '"')
                $written[$k] = $true
                continue
            }
        }
        $lines.Add($line)
    }
    foreach ($k in $Updates.Keys) {
        if (-not $written.ContainsKey($k)) {
            $val = ([string]$Updates[$k]) -replace '[\r\n"]', ''
            $lines.Add('set "' + $k + '=' + $val + '"')
        }
    }
    Write-TextNoBom -Path $ConfigBat -Content (($lines -join "`r`n") + "`r`n")
}

function Get-IniKeyInSection {
    param([string]$Path, [string]$Section, [string]$Key)
    $inSection = $false
    $targetHeader = "[" + $Section.ToLowerInvariant() + "]"
    $keyLower = $Key.ToLowerInvariant()
    foreach ($line in (Read-LinesSafe -Path $Path)) {
        $trim = $line.Trim()
        if ($trim -match '^\[.+\]$') {
            $inSection = ($trim.ToLowerInvariant() -eq $targetHeader)
            continue
        }
        if ($inSection -and $trim -match '^([^=]+?)=(.*)$') {
            if ($Matches[1].Trim().ToLowerInvariant() -eq $keyLower) {
                return $Matches[2].Trim()
            }
        }
    }
    return $null
}

function Set-IniKeyInSection {
    param([string]$Path, [string]$Section, [hashtable]$KeyValues)
    $lines = [System.Collections.Generic.List[string]]::new()
    foreach ($l in (Read-LinesSafe -Path $Path)) { $lines.Add($l) }
    $targetHeader = "[" + $Section.ToLowerInvariant() + "]"
    $sectionStart = -1
    $sectionEnd = $lines.Count
    for ($i = 0; $i -lt $lines.Count; $i++) {
        $trim = $lines[$i].Trim()
        if ($trim -match '^\[.+\]$') {
            if ($sectionStart -ge 0) { $sectionEnd = $i; break }
            if ($trim.ToLowerInvariant() -eq $targetHeader) { $sectionStart = $i }
        }
    }
    $lowerMap = @{}
    foreach ($k in $KeyValues.Keys) { $lowerMap[$k.ToLowerInvariant()] = $k }
    $found = @{}
    if ($sectionStart -ge 0) {
        for ($i = $sectionStart + 1; $i -lt $sectionEnd; $i++) {
            $trim = $lines[$i].Trim()
            if ($trim -match '^([^=;#]+?)=(.*)$') {
                $kLower = $Matches[1].Trim().ToLowerInvariant()
                if ($lowerMap.ContainsKey($kLower)) {
                    $origKey = $lowerMap[$kLower]
                    $lines[$i] = $origKey + "=" + ([string]$KeyValues[$origKey])
                    $found[$kLower] = $true
                }
            }
        }
        $insertAt = $sectionEnd
        while ($insertAt -gt ($sectionStart + 1) -and $lines[$insertAt - 1].Trim() -eq "") { $insertAt-- }
        foreach ($k in $KeyValues.Keys) {
            if (-not $found.ContainsKey($k.ToLowerInvariant())) {
                $lines.Insert($insertAt, $k + "=" + ([string]$KeyValues[$k]))
                $insertAt++
            }
        }
    }
    else {
        if ($lines.Count -gt 0 -and $lines[$lines.Count - 1].Trim() -ne "") { $lines.Add("") }
        $lines.Add("[" + $Section + "]")
        foreach ($k in $KeyValues.Keys) { $lines.Add($k + "=" + ([string]$KeyValues[$k])) }
    }
    $outText = ($lines -join "`r`n")
    if (-not $outText.EndsWith("`r`n")) { $outText += "`r`n" }
    Write-TextNoBom -Path $Path -Content $outText
}

function Get-ModInstallerIds {
    $inSection = $false
    $ids = [System.Collections.Generic.List[string]]::new()
    foreach ($line in (Read-LinesSafe -Path $GamePath)) {
        $trim = $line.Trim()
        if ($trim -match '^\[.+\]$') {
            $inSection = ($trim.ToLowerInvariant() -eq "[modinstaller]")
            continue
        }
        if ($inSection -and $trim -match '^ModIDS\s*=\s*(\d+)$') { $ids.Add($Matches[1]) }
    }
    return @($ids)
}

function Set-ModInstallerSection {
    param([string[]]$Ids)
    $lines = [System.Collections.Generic.List[string]]::new()
    foreach ($l in (Read-LinesSafe -Path $GamePath)) { $lines.Add($l) }
    $sectionStart = -1
    $sectionEnd = $lines.Count
    for ($i = 0; $i -lt $lines.Count; $i++) {
        $trim = $lines[$i].Trim()
        if ($trim -match '^\[.+\]$') {
            if ($sectionStart -ge 0) { $sectionEnd = $i; break }
            if ($trim.ToLowerInvariant() -eq "[modinstaller]") { $sectionStart = $i }
        }
    }
    if ($sectionStart -ge 0) {
        $keepLines = [System.Collections.Generic.List[string]]::new()
        for ($i = $sectionStart + 1; $i -lt $sectionEnd; $i++) {
            $trim = $lines[$i].Trim()
            if ($trim -match '^ModIDS\s*=' -or $trim -eq "") { continue }
            $keepLines.Add($lines[$i])
        }
        $lines.RemoveRange($sectionStart + 1, $sectionEnd - ($sectionStart + 1))
        $insertAt = $sectionStart + 1
        foreach ($kl in $keepLines) { $lines.Insert($insertAt, $kl); $insertAt++ }
        foreach ($id in $Ids) {
            if ($id -match '^\d+$') { $lines.Insert($insertAt, "ModIDS=" + $id); $insertAt++ }
        }
        if ($insertAt -lt $lines.Count) { $lines.Insert($insertAt, "") }
    }
    else {
        if ($lines.Count -gt 0 -and $lines[$lines.Count - 1].Trim() -ne "") { $lines.Add("") }
        $lines.Add("[ModInstaller]")
        foreach ($id in $Ids) {
            if ($id -match '^\d+$') { $lines.Add("ModIDS=" + $id) }
        }
    }
    $outText = ($lines -join "`r`n")
    if (-not $outText.EndsWith("`r`n")) { $outText += "`r`n" }
    Write-TextNoBom -Path $GamePath -Content $outText
}

function Sanitize-ModId {
    param([string]$InputVal)
    if ([string]::IsNullOrWhiteSpace($InputVal)) { return "" }
    $s = $InputVal.Trim()
    if ($s -match '[?&]id=(\d+)') { return $Matches[1] }
    if ($s -match '^\d+$') { return $s }
    return ($s -replace '[^\d]', '')
}

function Get-AllConfiguredModIds {
    param([hashtable]$Cfg)
    $all = [System.Collections.Generic.List[string]]::new()
    $mapId = Sanitize-ModId $Cfg["MAP_MOD_ID"]
    if ($mapId) { $all.Add($mapId) }
    if ($Cfg["MOD_IDS"]) {
        foreach ($m in ($Cfg["MOD_IDS"] -split ',')) {
            $c = Sanitize-ModId $m
            if ($c -and -not $all.Contains($c)) { $all.Add($c) }
        }
    }
    return @($all)
}

function Get-OnlinePlayersViaRcon {
    param([hashtable]$Cfg)
    $proc = Get-CurrentServerProc
    if (-not $proc -or $Cfg["ENABLE_RCON"] -ine "true") {
        return @{ rconOnline = $false; players = @() }
    }
    try {
        $raw = [ArkRconClient]::Send("127.0.0.1", [int]$Cfg["RCON_PORT"], $Cfg["ADMIN_PASSWORD"], "ListPlayers")
        $list = [System.Collections.Generic.List[object]]::new()
        foreach ($line in ($raw -split "\r?\n")) {
            if ($line -match '^\s*(\d+)\.\s*(.+?),\s*(\d{17})\s*$') {
                $sid = $Matches[3]
                $list.Add(@{
                        index      = [int]$Matches[1]
                        name       = $Matches[2].Trim()
                        steamId    = $sid
                        profileUrl = "https://steamcommunity.com/profiles/$sid"
                    })
            }
        }
        return @{ rconOnline = $true; players = @($list) }
    }
    catch {
        return @{ rconOnline = $false; players = @(); error = $_.Exception.Message }
    }
}

function Format-BackupIntervalLabel {
    param([int]$Minutes)
    if ($Minutes -lt 60) { return "${Minutes}m" }
    $h = [int][math]::Floor($Minutes / 60)
    $m = [int]($Minutes % 60)
    if ($m -eq 0) { return "${h}h" }
    return "${h}h ${m}m"
}

function Read-BackupSettings {
    $defaults = @{
        enabled              = $true
        intervalHours        = 2
        intervalMinutes      = 120
        retentionPolicy      = "smart"
        keepTodayCount       = 0
        keepPerDay           = 1
        keepDays             = 7
        keepPerWeek          = 1
        keepWeeks            = 4
        keepCount            = 12
        onlyIfRunning        = $true
        localAllocEnabled    = $true
        localAllocPercent    = 10
        cloudAllocEnabled    = $true
        cloudAllocPercent    = 80
        includeManagerConfig = $true
        includeGameConfig    = $true
        includeGameSave      = $true
    }
    if (-not (Test-Path $BackupSettingsPath)) { return $defaults }
    try {
        $raw = ([System.IO.File]::ReadAllText($BackupSettingsPath, [System.Text.Encoding]::UTF8)) -replace "^\uFEFF", ""
        $obj = $raw | ConvertFrom-Json
        if ($null -ne $obj.enabled) { $defaults.enabled = [bool]$obj.enabled }
        if ($null -ne $obj.intervalHours) { $defaults.intervalHours = [int]$obj.intervalHours }
        if ($null -ne $obj.PSObject.Properties["intervalMinutes"]) {
            $ivMin = [int]$obj.intervalMinutes
            if ($ivMin -lt 15) { $ivMin = 15 }
            if ($ivMin -gt 10080) { $ivMin = 10080 }
            $defaults.intervalMinutes = $ivMin
            $defaults.intervalHours = [math]::Max(1, [int][math]::Round($ivMin / 60.0))
        } else {
            $defaults.intervalMinutes = [math]::Min(10080, [math]::Max(15, [int]$defaults.intervalHours * 60))
        }
        if ($null -ne $obj.PSObject.Properties["retentionPolicy"] -and @("smart", "count", "tiered") -contains ([string]$obj.retentionPolicy).ToLowerInvariant()) {
            $defaults.retentionPolicy = ([string]$obj.retentionPolicy).ToLowerInvariant()
        }
        if ($null -ne $obj.PSObject.Properties["keepTodayCount"]) {
            $ktc = [int]$obj.keepTodayCount
            if ($ktc -lt 0) { $ktc = 0 }
            if ($ktc -gt 100) { $ktc = 100 }
            $defaults.keepTodayCount = $ktc
        }
        if ($null -ne $obj.PSObject.Properties["keepPerDay"]) {
            $kpd = [int]$obj.keepPerDay
            if ($kpd -lt 1) { $kpd = 1 }
            if ($kpd -gt 24) { $kpd = 24 }
            $defaults.keepPerDay = $kpd
        }
        if ($null -ne $obj.PSObject.Properties["keepDays"]) {
            $kd = [int]$obj.keepDays
            if ($kd -lt 1) { $kd = 1 }
            if ($kd -gt 90) { $kd = 90 }
            $defaults.keepDays = $kd
        }
        if ($null -ne $obj.PSObject.Properties["keepPerWeek"]) {
            $kpw = [int]$obj.keepPerWeek
            if ($kpw -lt 1) { $kpw = 1 }
            if ($kpw -gt 10) { $kpw = 10 }
            $defaults.keepPerWeek = $kpw
        }
        if ($null -ne $obj.PSObject.Properties["keepWeeks"]) {
            $kw = [int]$obj.keepWeeks
            if ($kw -lt 0) { $kw = 0 }
            if ($kw -gt 52) { $kw = 52 }
            $defaults.keepWeeks = $kw
        }
        if ($null -ne $obj.keepCount) { $defaults.keepCount = [int]$obj.keepCount }
        if ($null -ne $obj.onlyIfRunning) { $defaults.onlyIfRunning = [bool]$obj.onlyIfRunning }
        if ($null -ne $obj.PSObject.Properties["localAllocEnabled"]) { $defaults.localAllocEnabled = [bool]$obj.localAllocEnabled }
        if ($null -ne $obj.PSObject.Properties["localAllocPercent"]) {
            $lap = [int]$obj.localAllocPercent
            if ($lap -lt 1) { $lap = 1 }
            if ($lap -gt 90) { $lap = 90 }
            $defaults.localAllocPercent = $lap
        }
        if ($null -ne $obj.PSObject.Properties["cloudAllocEnabled"]) { $defaults.cloudAllocEnabled = [bool]$obj.cloudAllocEnabled }
        if ($null -ne $obj.PSObject.Properties["cloudAllocPercent"]) {
            $cap = [int]$obj.cloudAllocPercent
            if ($cap -lt 1) { $cap = 1 }
            if ($cap -gt 90) { $cap = 90 }
            $defaults.cloudAllocPercent = $cap
        }
        if ($null -ne $obj.PSObject.Properties["includeManagerConfig"]) { $defaults.includeManagerConfig = [bool]$obj.includeManagerConfig }
        if ($null -ne $obj.PSObject.Properties["includeGameConfig"]) { $defaults.includeGameConfig = [bool]$obj.includeGameConfig }
        if ($null -ne $obj.PSObject.Properties["includeGameSave"]) { $defaults.includeGameSave = [bool]$obj.includeGameSave }
        if (-not ($defaults.includeManagerConfig -or $defaults.includeGameConfig -or $defaults.includeGameSave)) {
            $defaults.includeManagerConfig = $true
            $defaults.includeGameConfig = $true
            $defaults.includeGameSave = $true
        }
    }
    catch { }
    return $defaults
}

function Write-BackupSettings {
    param([hashtable]$Settings)
    Write-TextNoBom -Path $BackupSettingsPath -Content (($Settings | ConvertTo-Json -Depth 4) + "`r`n")
}

function Get-DefaultActionBroadcastMessages {
    return @{
        stop        = "Server shutting down in {delay}s - saving world!"
        restart     = "Server restarting in {delay}s - saving world!"
        backup      = "Creating world backup in {delay}s (brief lag possible)!"
        save        = "Saving world in {delay}s..."
        dinoWipe    = "Wiping & refreshing wild dinosaurs in {delay}s!"
        maintenance = "Scheduled server maintenance in {delay}s - saving world!"
    }
}

function Read-AutoSettings {
    $defaults = @{
        autoCheckUpdatesEnabled  = $true
        checkUpdatesOnStartup    = $true
        autoCheckUpdatesHours    = 6
        autoUpdateManager        = $true
        autoUpdateMods           = $true
        autoUpdateServer         = $true
        crashAutoRestart         = $true
        autoKickPhantomPlayers   = $true
        actionBroadcastEnabled   = $true
        actionDelayEnabled       = $true
        actionDelaySeconds       = 5
        actionBroadcastTemplate  = "{action} in {delay}s!"
        actionBroadcastMessages  = (Get-DefaultActionBroadcastMessages)
        maintEnabled             = $false
        maintWindowStart         = "04:00"
        maintWindowEnd           = "06:00"
        maintIntervalDays        = 1
        maintDelayIfPlayers      = $true
        maintForceAtWindowEnd    = $false
        maintRestartServer       = $true
        maintBackupBeforeRestart = $true
        maintWildDinoWipe        = $true
        maintUpdateMods          = $true
        maintUpdateServer        = $true
        maintUpdateSteamCmd      = $true
        maintUpdateManager       = $true
        maintPendingWipeAt       = ""
        maintLastRunAt           = ""
    }
    if (-not (Test-Path $AutoSettingsPath)) { return $defaults }
    try {
        $raw = ([System.IO.File]::ReadAllText($AutoSettingsPath, [System.Text.Encoding]::UTF8)) -replace "^\uFEFF", ""
        $obj = $raw | ConvertFrom-Json
        $hasEnabledProp = ($null -ne $obj.PSObject.Properties["autoCheckUpdatesEnabled"])
        if ($hasEnabledProp) {
            $defaults.autoCheckUpdatesEnabled = [bool]$obj.autoCheckUpdatesEnabled
        }
        if ($null -ne $obj.PSObject.Properties["checkUpdatesOnStartup"]) {
            $defaults.checkUpdatesOnStartup = [bool]$obj.checkUpdatesOnStartup
        }
        if ($null -ne $obj.autoCheckUpdatesHours) {
            $hrs = [int]$obj.autoCheckUpdatesHours
            if (-not $hasEnabledProp -and $hrs -eq 0) {
                $defaults.autoCheckUpdatesEnabled = $false
                $defaults.autoCheckUpdatesHours = 6
            }
            else {
                if ($hrs -lt 1) { $hrs = 1 }
                if ($hrs -gt 168) { $hrs = 168 }
                $defaults.autoCheckUpdatesHours = $hrs
            }
        }
        if ($null -ne $obj.crashAutoRestart) { $defaults.crashAutoRestart = [bool]$obj.crashAutoRestart }
        if ($null -ne $obj.PSObject.Properties["autoUpdateManager"]) { $defaults.autoUpdateManager = [bool]$obj.autoUpdateManager }
        if ($null -ne $obj.PSObject.Properties["autoUpdateMods"]) { $defaults.autoUpdateMods = [bool]$obj.autoUpdateMods }
        if ($null -ne $obj.PSObject.Properties["autoUpdateServer"]) { $defaults.autoUpdateServer = [bool]$obj.autoUpdateServer }
        if ($null -ne $obj.PSObject.Properties["autoKickPhantomPlayers"]) { $defaults.autoKickPhantomPlayers = [bool]$obj.autoKickPhantomPlayers }
        if ($null -ne $obj.PSObject.Properties["actionBroadcastEnabled"]) { $defaults.actionBroadcastEnabled = [bool]$obj.actionBroadcastEnabled }
        if ($null -ne $obj.PSObject.Properties["actionDelayEnabled"]) { $defaults.actionDelayEnabled = [bool]$obj.actionDelayEnabled }
        if ($null -ne $obj.PSObject.Properties["actionDelaySeconds"]) {
            $ds = [int]$obj.actionDelaySeconds
            if ($ds -lt 1) { $ds = 1 }
            if ($ds -gt 120) { $ds = 120 }
            $defaults.actionDelaySeconds = $ds
        }
        if ($null -ne $obj.PSObject.Properties["actionBroadcastTemplate"] -and -not [string]::IsNullOrWhiteSpace([string]$obj.actionBroadcastTemplate)) {
            $defaults.actionBroadcastTemplate = ([string]$obj.actionBroadcastTemplate).Trim()
        }
        if ($null -ne $obj.PSObject.Properties["actionBroadcastMessages"] -and $null -ne $obj.actionBroadcastMessages) {
            $msgMap = Get-DefaultActionBroadcastMessages
            foreach ($mk in @("stop", "restart", "backup", "save", "dinoWipe", "maintenance")) {
                if ($null -ne $obj.actionBroadcastMessages.PSObject.Properties[$mk]) {
                    $mv = ([string]$obj.actionBroadcastMessages.$mk).Trim()
                    if (-not [string]::IsNullOrWhiteSpace($mv)) {
                        if ($mv.Length -gt 160) { $mv = $mv.Substring(0, 160) }
                        $msgMap[$mk] = $mv
                    }
                }
            }
            $defaults.actionBroadcastMessages = $msgMap
        }
        if ($null -ne $obj.PSObject.Properties["maintEnabled"]) { $defaults.maintEnabled = [bool]$obj.maintEnabled }
        if ($null -ne $obj.PSObject.Properties["maintWindowStart"] -and ([string]$obj.maintWindowStart) -match '^([01]\d|2[0-3]):[0-5]\d$') {
            $defaults.maintWindowStart = [string]$obj.maintWindowStart
        }
        if ($null -ne $obj.PSObject.Properties["maintWindowEnd"] -and ([string]$obj.maintWindowEnd) -match '^([01]\d|2[0-3]):[0-5]\d$') {
            $defaults.maintWindowEnd = [string]$obj.maintWindowEnd
        }
        if ($null -ne $obj.PSObject.Properties["maintIntervalDays"]) {
            $md = [int]$obj.maintIntervalDays
            if ($md -lt 1) { $md = 1 }
            if ($md -gt 30) { $md = 30 }
            $defaults.maintIntervalDays = $md
        }
        if ($null -ne $obj.PSObject.Properties["maintDelayIfPlayers"]) { $defaults.maintDelayIfPlayers = [bool]$obj.maintDelayIfPlayers }
        if ($null -ne $obj.PSObject.Properties["maintForceAtWindowEnd"]) { $defaults.maintForceAtWindowEnd = [bool]$obj.maintForceAtWindowEnd }
        if ($null -ne $obj.PSObject.Properties["maintRestartServer"]) { $defaults.maintRestartServer = [bool]$obj.maintRestartServer }
        if ($null -ne $obj.PSObject.Properties["maintBackupBeforeRestart"]) { $defaults.maintBackupBeforeRestart = [bool]$obj.maintBackupBeforeRestart }
        if ($null -ne $obj.PSObject.Properties["maintWildDinoWipe"]) { $defaults.maintWildDinoWipe = [bool]$obj.maintWildDinoWipe }
        if ($null -ne $obj.PSObject.Properties["maintUpdateMods"]) { $defaults.maintUpdateMods = [bool]$obj.maintUpdateMods }
        if ($null -ne $obj.PSObject.Properties["maintUpdateServer"]) { $defaults.maintUpdateServer = [bool]$obj.maintUpdateServer }
        if ($null -ne $obj.PSObject.Properties["maintUpdateSteamCmd"]) { $defaults.maintUpdateSteamCmd = [bool]$obj.maintUpdateSteamCmd }
        if ($null -ne $obj.PSObject.Properties["maintUpdateManager"]) { $defaults.maintUpdateManager = [bool]$obj.maintUpdateManager }
        if ($null -ne $obj.PSObject.Properties["maintPendingWipeAt"]) { $defaults.maintPendingWipeAt = [string]$obj.maintPendingWipeAt }
        if ($null -ne $obj.PSObject.Properties["maintLastRunAt"]) { $defaults.maintLastRunAt = [string]$obj.maintLastRunAt }
    }
    catch { }
    return $defaults
}

function Write-AutoSettings {
    param([hashtable]$Settings)
    Write-TextNoBom -Path $AutoSettingsPath -Content (($Settings | ConvertTo-Json -Depth 4) + "`r`n")
}

function New-RandomHex {
    param([int]$ByteCount = 32)
    $bytes = New-Object byte[] $ByteCount
    $rng = [System.Security.Cryptography.RandomNumberGenerator]::Create()
    try {
        $rng.GetBytes($bytes)
    }
    finally {
        $rng.Dispose()
    }
    return (($bytes | ForEach-Object { $_.ToString("x2") }) -join "")
}

function Read-PortalSyncSettings {
    $defaultPortalUrl = "https://arkmanager-vercel-portal.vercel.app"
    $defaults = @{ enabled = $false; portalUrl = $defaultPortalUrl; syncSecret = ""; serverId = ""; intervalSeconds = 60; connectionMode = "auto"; customJoinIp = "" }
    $existed = Test-Path $PortalSyncPath
    if ($existed) {
        try {
            $raw = ([System.IO.File]::ReadAllText($PortalSyncPath, [System.Text.Encoding]::UTF8)) -replace "^\uFEFF", ""
            $obj = $raw | ConvertFrom-Json
            if ($null -ne $obj.enabled) { $defaults.enabled = [bool]$obj.enabled }
            if ($null -ne $obj.portalUrl) { $defaults.portalUrl = [string]$obj.portalUrl }
            if ($null -ne $obj.syncSecret) { $defaults.syncSecret = [string]$obj.syncSecret }
            if ($null -ne $obj.serverId) { $defaults.serverId = [string]$obj.serverId }
            if ($null -ne $obj.PSObject.Properties["intervalSeconds"] -and $null -ne $obj.intervalSeconds) {
                $isec = [int]$obj.intervalSeconds
                if ($isec -lt 15) { $isec = 15 }
                if ($isec -gt 300) { $isec = 300 }
                $defaults.intervalSeconds = $isec
            }
            if ($null -ne $obj.connectionMode -and @("auto", "tailscale", "public", "lan", "custom") -contains ([string]$obj.connectionMode).ToLower()) {
                $defaults.connectionMode = ([string]$obj.connectionMode).ToLower()
            }
            if ($null -ne $obj.customJoinIp) { $defaults.customJoinIp = ([string]$obj.customJoinIp).Trim() }
        }
        catch { }
    }
    $changed = $false
    if ([string]::IsNullOrWhiteSpace($defaults.portalUrl)) {
        $defaults.portalUrl = $defaultPortalUrl
        $changed = $true
    }
    if ([string]::IsNullOrWhiteSpace($defaults.syncSecret)) {
        $defaults.syncSecret = New-RandomHex -ByteCount 32
        $changed = $true
    }
    if ([string]::IsNullOrWhiteSpace($defaults.serverId)) {
        $cfg = Read-ConfigBat
        $rawName = [string]$cfg["SESSION_NAME"]
        $slug = ($rawName.ToLowerInvariant() -replace '[^a-z0-9]+', '-').Trim('-')
        if ([string]::IsNullOrWhiteSpace($slug)) { $slug = "ark-server" }
        if ($slug.Length -gt 40) { $slug = $slug.Substring(0, 40).TrimEnd('-') }
        $defaults.serverId = $slug + "-" + (New-RandomHex -ByteCount 2)
        $changed = $true
    }
    if ($changed -or -not $existed) {
        try { Write-PortalSyncSettings -Settings $defaults } catch { }
    }
    return $defaults
}

function Write-PortalSyncSettings {
    param([hashtable]$Settings)
    Write-TextNoBom -Path $PortalSyncPath -Content (($Settings | ConvertTo-Json -Depth 4) + "`r`n")
}

function Get-Sha256Hex {
    param([string]$Text)
    $sha = [System.Security.Cryptography.SHA256]::Create()
    try {
        $bytes = [System.Text.Encoding]::UTF8.GetBytes([string]$Text)
        $hash = $sha.ComputeHash($bytes)
        return (($hash | ForEach-Object { $_.ToString("x2") }) -join "")
    }
    finally {
        $sha.Dispose()
    }
}

function Get-HeatmapRulesFromGameIni {
    $lines = Read-LinesSafe -Path $GamePath
    $customSpawns = [System.Collections.Generic.List[object]]::new()
    $customDrops = [System.Collections.Generic.List[object]]::new()
    foreach ($line in $lines) {
        $trim = $line.Trim()
        if ($trim -match '^ConfigAddNPCSpawnEntriesContainer=' -and $trim -match 'NPCSpawnEntriesContainerClassString="([^"]+)"') {
            $container = $Matches[1]
            $limits = @{}
            foreach ($lm in [regex]::Matches($trim, 'NPCClassString="([^"]+)",MaxPercentageOfDesiredNumToAllow=([0-9.]+)')) {
                $limits[$lm.Groups[1].Value] = [double]$lm.Groups[2].Value
            }
            foreach ($em in [regex]::Matches($trim, 'AnEntryName="([^"]+)",EntryWeight=([0-9.]+),NPCsToSpawnStrings=\("([^"]+)"\)')) {
                $bp = $em.Groups[3].Value
                $pct = if ($limits.ContainsKey($bp)) { $limits[$bp] } else { 0.0 }
                $customSpawns.Add(@{
                        container   = $container
                        entryName   = $em.Groups[1].Value
                        creatureBp  = $bp
                        entryWeight = [double]$em.Groups[2].Value
                        maxPct      = $pct
                    })
            }
        }
        if ($trim -match '^ConfigOverrideSupplyCrateItems=' -and $trim -match 'SupplyCrateClassString="([^"]+)"') {
            $dropComp = $Matches[1]
            foreach ($im in [regex]::Matches($trim, 'ItemClassStrings=\("([^"]+)"\),ItemsWeights=\([0-9.]+\),MinQuantity=([0-9.]+),MaxQuantity=([0-9.]+)')) {
                $customDrops.Add(@{
                        dropComponent = $dropComp
                        itemClass     = $im.Groups[1].Value
                        minQty        = [double]$im.Groups[2].Value
                        maxQty        = [double]$im.Groups[3].Value
                    })
            }
        }
    }
    return @{ customSpawns = @($customSpawns); customDrops = @($customDrops) }
}

function Build-PortalSnapshot {
    param([string]$ServerId)
    $cfg = Read-ConfigBat
    $proc = Get-CurrentServerProc
    $qPortInt = if ($cfg["QUERY_PORT"] -match '^\d+$') { [int]$cfg["QUERY_PORT"] } else { 27015 }
    $gameState = Get-ServerReadinessState -ProfileId $script:CurrentProfileId -Proc $proc -QueryPort $qPortInt
    $gameOnline = ($gameState -eq "online")
    $uptimeStr = $null
    $playerNames = @()
    if ($proc) {
        try {
            $ts = (Get-Date) - $proc.StartTime
            $uptimeStr = "{0}h {1}m" -f ([int][math]::Floor($ts.TotalHours)), $ts.Minutes
        }
        catch { }
        $pr = Get-OnlinePlayersViaRcon -Cfg $cfg
        if ($pr.rconOnline) {
            $playerNames = @($pr.players | ForEach-Object { [string]$_.name })
        }
    }
    $psCfg = Read-PortalSyncSettings
    if ($psCfg.connectionMode -eq "auto") {
        $nd = Get-NetworkDiagnostics -ProfileId $script:CurrentProfileId
        $conn = @{
            type  = $nd.resolved.effectiveMode
            label = $nd.resolved.label
            ip    = $nd.resolved.joinIp
            note  = $nd.resolved.note
        }
    }
    else {
        $conn = Get-BestHostConnection -Mode $psCfg.connectionMode -CustomIp $psCfg.customJoinIp
    }
    $qPort = if ($cfg["QUERY_PORT"]) { $cfg["QUERY_PORT"] } else { "27015" }
    $gPort = if ($cfg["GAME_PORT"]) { $cfg["GAME_PORT"] } else { "7777" }
    $joinHost = if ($conn.ip) { "$($conn.ip):$qPort" } else { "" }
    $steamUrl = if ($conn.ip) { "steam://run/346110//+connect%20$($conn.ip):$qPort" } else { "" }
    $hasPw = (-not [string]::IsNullOrWhiteSpace($cfg["SERVER_PASSWORD"]))
    $pwHash = if ($hasPw) { Get-Sha256Hex -Text $cfg["SERVER_PASSWORD"] } else { "" }

    $crossplayEnabled = $false
    $epicOnlyEnabled = $false
    if (Test-Path -LiteralPath $LaunchJsonPath) {
        try {
            $loRaw = ([System.IO.File]::ReadAllText($LaunchJsonPath, [System.Text.Encoding]::UTF8)) -replace "^\uFEFF", ""
            if (-not [string]::IsNullOrWhiteSpace($loRaw)) {
                $loObj = $loRaw | ConvertFrom-Json
                if ($loObj -and $loObj.flags) {
                    foreach ($prop in $loObj.flags.PSObject.Properties) {
                        $fn = ([string]$prop.Name).Trim().ToLowerInvariant()
                        if ($fn -eq "-crossplay" -and $prop.Value -and [bool]$prop.Value.enabled) { $crossplayEnabled = $true }
                        if ($fn -eq "-epiconly" -and $prop.Value -and [bool]$prop.Value.enabled) { $epicOnlyEnabled = $true }
                    }
                }
                if ($loObj -and $loObj.customFlags) {
                    foreach ($cf in @($loObj.customFlags)) {
                        $cfNorm = ([string]$cf).Trim().ToLowerInvariant()
                        if ($cfNorm -eq "-crossplay") { $crossplayEnabled = $true }
                        if ($cfNorm -eq "-epiconly") { $epicOnlyEnabled = $true }
                    }
                }
            }
        } catch { }
    }

    $modIds = Get-AllConfiguredModIds -Cfg $cfg
    $titleMap = Resolve-ModTitles -ModIds $modIds
    $mods = [System.Collections.Generic.List[object]]::new()
    foreach ($id in $modIds) {
        $name = if ($titleMap.ContainsKey($id)) { $titleMap[$id] } else { "Workshop Mod $id" }
        $mods.Add(@{ id = $id; name = $name; url = "https://steamcommunity.com/sharedfiles/filedetails/?id=$id" })
    }

    $rates = @{}
    foreach ($k in @("XPMultiplier", "HarvestAmountMultiplier", "TamingSpeedMultiplier", "OverrideOfficialDifficulty", "DayCycleSpeedScale", "NightTimeSpeedScale", "DisablePvEGamma", "ServerPVE")) {
        $v = Get-IniKeyInSection -Path $GusPath -Section "ServerSettings" -Key $k
        if ($null -ne $v) { $rates[$k] = $v }
    }
    foreach ($k in @("EggHatchSpeedMultiplier", "BabyMatureSpeedMultiplier", "MatingIntervalMultiplier")) {
        $v = Get-IniKeyInSection -Path $GamePath -Section "/script/shootergame.shootergamemode" -Key $k
        if ($null -ne $v) { $rates[$k] = $v }
    }

    $hm = Get-HeatmapRulesFromGameIni
    $profMeta = Read-ProfileMeta -RootDir $RootDir -ProfileId $script:CurrentProfileId
    $clusterEnabled = [bool]$profMeta.clusterEnabled
    $clusterId = if ($clusterEnabled -and $profMeta.clusterId) { [string]$profMeta.clusterId } else { "" }
    return @{
        serverId        = $ServerId
        sessionName     = $cfg["SESSION_NAME"]
        mapName         = $cfg["MAP_NAME"]
        mapModId        = (Sanitize-ModId $cfg["MAP_MOD_ID"])
        gameOnline      = $gameOnline
        gameState       = $gameState
        uptime          = $uptimeStr
        playersOnline   = $playerNames.Count
        maxPlayers      = [int]($(if ($cfg["MAX_PLAYERS"] -match '^\d+$') { $cfg["MAX_PLAYERS"] } else { 20 }))
        players         = @($playerNames)
        recentActivity  = @(if (Get-Command -Name "Get-PlayerActivityHistory" -ErrorAction SilentlyContinue) { Get-PlayerActivityHistory -ProfileId $script:CurrentProfileId } else { @() })
        joinHost        = $joinHost
        gamePort        = $gPort
        queryPort       = $qPort
        steamConnectUrl = $steamUrl
        connectionType  = $conn.type
        connectionLabel = $conn.label
        connectionNote  = $conn.note
        crossplay       = [bool]$crossplayEnabled
        epicOnly        = [bool]$epicOnlyEnabled
        clusterEnabled  = $clusterEnabled
        clusterId       = $clusterId
        hasPassword     = $hasPw
        passwordHash    = $pwHash
        modCollectionId = (Sanitize-ModId $cfg["MOD_COLLECTION_ID"])
        mods            = @($mods)
        rates           = $rates
        customSpawns    = @($hm.customSpawns)
        customDrops     = @($hm.customDrops)
    }
}

function Get-PortalErrorMessage {
    param($Exception)
    $msg = if ($Exception) { [string]$Exception.Message } else { "Unknown error" }
    try {
        if ($Exception -and $Exception.Response) {
            $stream = $Exception.Response.GetResponseStream()
            if ($stream) {
                $sr = New-Object System.IO.StreamReader($stream, [System.Text.Encoding]::UTF8)
                $bodyText = $sr.ReadToEnd()
                $sr.Dispose()
                if (-not [string]::IsNullOrWhiteSpace($bodyText)) {
                    try {
                        $parsed = $bodyText | ConvertFrom-Json
                        if ($parsed -and $parsed.error) { return [string]$parsed.error }
                    } catch { }
                    return $bodyText.Trim()
                }
            }
        }
    } catch { }
    return $msg
}

function Invoke-PortalSync {
    param([switch]$ForceFull)
    $id = $script:CurrentProfileId
    $ps = Read-PortalSyncSettings
    if ([string]::IsNullOrWhiteSpace($ps.portalUrl) -or [string]::IsNullOrWhiteSpace($ps.syncSecret)) {
        $script:LastPortalSyncStatusByProfile[$id] = "unconfigured"
        $script:LastPortalSyncErrorByProfile[$id] = "Portal URL or Sync Secret is blank."
        return @{ ok = $false; error = $script:LastPortalSyncErrorByProfile[$id] }
    }
    $now = Get-Date
    $heartbeatSec = if ($ps.intervalSeconds -ge 15) { [int]$ps.intervalSeconds } else { 60 }
    $endpoint = ($ps.portalUrl.TrimEnd('/')) + "/api/sync"
    $headers = @{ Authorization = ("Bearer " + $ps.syncSecret) }
    try {
        $snap = Build-PortalSnapshot -ServerId $ps.serverId
        $hashObj = @{}
        foreach ($k in $snap.Keys) {
            if ($k -eq "uptime") { continue }
            $hashObj[$k] = $snap[$k]
        }
        $stateJson = $hashObj | ConvertTo-Json -Depth 8 -Compress
        $stateHash = Get-Sha256Hex -Text $stateJson

        $lastFull = if ($script:LastPortalFullSyncAtByProfile.ContainsKey($id)) { $script:LastPortalFullSyncAtByProfile[$id] } else { $now.AddMinutes(-10) }
        $lastAttempt = if ($script:LastPortalSyncAttemptByProfile.ContainsKey($id)) { $script:LastPortalSyncAttemptByProfile[$id] } else { $now.AddMinutes(-5) }
        $prevHash = if ($script:LastPortalSnapshotHashByProfile.ContainsKey($id)) { $script:LastPortalSnapshotHashByProfile[$id] } else { $null }

        $needFull = $ForceFull -or ($null -eq $prevHash) -or ($stateHash -ne $prevHash) -or (($now - $lastFull).TotalSeconds -ge 300)

        if (-not $needFull) {
            if (($now - $lastAttempt).TotalSeconds -lt $heartbeatSec) {
                return @{ ok = $true; skipped = $true; serverId = $ps.serverId }
            }
            $hbBody = (@{ serverId = $ps.serverId; heartbeat = $true } | ConvertTo-Json -Compress)
            try {
                $hbResp = Invoke-RestMethod -Uri $endpoint -Method POST -Headers $headers -ContentType "application/json; charset=utf-8" -Body $hbBody -TimeoutSec 8
                $script:LastPortalSyncAttemptByProfile[$id] = $now
                $script:LastPortalSyncAtByProfile[$id] = (Get-Date -Format "yyyy-MM-dd HH:mm:ss")
                $script:LastPortalSyncStatusByProfile[$id] = "ok"
                $script:LastPortalSyncErrorByProfile[$id] = $null
                return @{ ok = $true; heartbeat = $true; pushedAt = $script:LastPortalSyncAtByProfile[$id]; serverId = $ps.serverId; response = $hbResp }
            }
            catch {
                $statusCode = 0
                try { if ($_.Exception.Response) { $statusCode = [int]$_.Exception.Response.StatusCode } } catch { }
                if ($statusCode -ne 404) { throw }
                # Server row missing in DB; fall through to full snapshot upload
            }
        }

        $json = $snap | ConvertTo-Json -Depth 8 -Compress
        $resp = Invoke-RestMethod -Uri $endpoint -Method POST -Headers $headers -ContentType "application/json; charset=utf-8" -Body $json -TimeoutSec 8
        $script:LastPortalSnapshotHashByProfile[$id] = $stateHash
        $script:LastPortalFullSyncAtByProfile[$id] = $now
        $script:LastPortalSyncAttemptByProfile[$id] = $now
        $script:LastPortalSyncAtByProfile[$id] = (Get-Date -Format "yyyy-MM-dd HH:mm:ss")
        $script:LastPortalSyncStatusByProfile[$id] = "ok"
        $script:LastPortalSyncErrorByProfile[$id] = $null
        return @{ ok = $true; full = $true; pushedAt = $script:LastPortalSyncAtByProfile[$id]; serverId = $ps.serverId; response = $resp }
    }
    catch {
        $script:LastPortalSyncAttemptByProfile[$id] = $now
        $script:LastPortalSyncStatusByProfile[$id] = "error"
        $script:LastPortalSyncErrorByProfile[$id] = Get-PortalErrorMessage -Exception $_.Exception
        return @{ ok = $false; error = $script:LastPortalSyncErrorByProfile[$id] }
    }
}

function Get-SaveHistory {
    $cfg = Read-ConfigBat
    $mapName = if ([string]::IsNullOrWhiteSpace($cfg["MAP_NAME"])) { "Caballus_P" } else { $cfg["MAP_NAME"].Trim() }
    $activeWorld = $null
    $profilesCount = 0
    $tribesCount = 0
    $events = [System.Collections.Generic.List[object]]::new()

    if (Test-Path $SavesDir) {
        $mainArk = Join-Path $SavesDir ($mapName + ".ark")
        if (Test-Path $mainArk) {
            $fi = Get-Item $mainArk
            $activeWorld = @{
                name      = $fi.Name
                sizeMB    = [math]::Round($fi.Length / 1MB, 2)
                updatedAt = $fi.LastWriteTime.ToString("yyyy-MM-dd HH:mm:ss")
            }
        }
        $profilesCount = @(Get-ChildItem -Path $SavesDir -Filter "*.arkprofile" -File -ErrorAction SilentlyContinue).Count
        $tribesCount = @(Get-ChildItem -Path $SavesDir -Filter "*.arktribe" -File -ErrorAction SilentlyContinue).Count

        $snaps = @(Get-ChildItem -Path $SavesDir -File -ErrorAction SilentlyContinue | Where-Object {
                ($_.Extension -eq ".bak") -or ($_.Extension -eq ".ark" -and $_.Name -ine ($mapName + ".ark"))
            })
        foreach ($sf in $snaps) {
            $events.Add([PSCustomObject]@{
                    type    = "snapshot"
                    time    = $sf.LastWriteTime.ToString("yyyy-MM-dd HH:mm:ss")
                    sortKey = $sf.LastWriteTime.ToString("o")
                    label   = $sf.Name
                    detail  = ("{0:N2} MB (SavedArks)" -f ($sf.Length / 1MB))
                })
        }
    }

    $zipCount = 0
    $lastZip = $null
    if (Test-Path $BackupDir) {
        $zips = @(Get-ChildItem -Path $BackupDir -Filter "*.zip" -File -ErrorAction SilentlyContinue | Sort-Object LastWriteTime -Descending)
        $zipCount = $zips.Count
        if ($zips.Count -gt 0) {
            $lastZip = @{
                name    = $zips[0].Name
                sizeMB  = [math]::Round($zips[0].Length / 1MB, 2)
                created = $zips[0].LastWriteTime.ToString("yyyy-MM-dd HH:mm:ss")
            }
        }
        foreach ($zf in ($zips | Select-Object -First 15)) {
            $events.Add([PSCustomObject]@{
                    type    = "zip_backup"
                    time    = $zf.LastWriteTime.ToString("yyyy-MM-dd HH:mm:ss")
                    sortKey = $zf.LastWriteTime.ToString("o")
                    label   = $zf.Name
                    detail  = ("{0:N2} MB (Full Backup)" -f ($zf.Length / 1MB))
                })
        }
    }

    if (Test-Path $LogsDir) {
        $logFiles = @(Get-ChildItem -Path $LogsDir -Filter "ShooterGame*.log" -File -ErrorAction SilentlyContinue | Sort-Object LastWriteTime -Descending | Select-Object -First 4)
        foreach ($lf in $logFiles) {
            try {
                $matches = @(Select-String -Path $lf.FullName -Pattern '\[(\d{4})\.(\d{2})\.(\d{2})-(\d{2})\.(\d{2})\.(\d{2}):\d+\].*World Save Complete\. Took ([0-9.]+)' -ErrorAction SilentlyContinue | Select-Object -Last 15)
                foreach ($m in $matches) {
                    $g = $m.Matches[0].Groups
                    $utc = [DateTime]::new([int]$g[1].Value, [int]$g[2].Value, [int]$g[3].Value, [int]$g[4].Value, [int]$g[5].Value, [int]$g[6].Value, [DateTimeKind]::Utc)
                    $loc = $utc.ToLocalTime()
                    $took = [double]$g[7].Value
                    $events.Add([PSCustomObject]@{
                            type    = "world_save"
                            time    = $loc.ToString("yyyy-MM-dd HH:mm:ss")
                            sortKey = $loc.ToString("o")
                            label   = "World Save Complete"
                            detail  = ("Took {0:N2}s ({1})" -f $took, $lf.Name)
                        })
                }
            }
            catch { }
        }
    }

    $sorted = @($events | Sort-Object sortKey -Descending | Select-Object -First 25)
    $lastSaveTime = $null
    $lastWorldEv = $sorted | Where-Object { $_.type -eq "world_save" } | Select-Object -First 1
    if ($lastWorldEv) {
        $lastSaveTime = $lastWorldEv.time
    }
    elseif ($activeWorld) {
        $lastSaveTime = $activeWorld.updatedAt
    }

    return @{
        ok            = $true
        activeWorld   = $activeWorld
        activeBackup  = (Get-ActiveRestoredBackupInfo -RootDir $RootDir -ProfileId $script:CurrentProfileId)
        profilesCount = $profilesCount
        tribesCount   = $tribesCount
        zipCount      = $zipCount
        lastZip       = $lastZip
        lastSaveTime  = $lastSaveTime
        events        = @($sorted)
    }
}

function Send-SafeBroadcast {
    param([hashtable]$Cfg, [string]$Message)
    if ([string]::IsNullOrWhiteSpace($Message)) { return }
    if ($Cfg["ENABLE_RCON"] -ine "true") { return }
    if (-not (Get-CurrentServerProc)) { return }
    try {
        [void][ArkRconClient]::Send("127.0.0.1", [int]$Cfg["RCON_PORT"], $Cfg["ADMIN_PASSWORD"], ("Broadcast " + $Message))
    }
    catch { }
}

function Invoke-ActionBroadcastAndDelay {
    param(
        [hashtable]$Cfg,
        [string]$ActionLabel,
        [string]$NowLabel = "",
        [string]$ActionKey = ""
    )
    $auto = Read-AutoSettings
    $doBroadcast = [bool]$auto.actionBroadcastEnabled
    $delaySec = if ($auto.actionDelayEnabled) { [int]$auto.actionDelaySeconds } else { 0 }
    if ($delaySec -lt 0) { $delaySec = 0 }
    if ($delaySec -gt 120) { $delaySec = 120 }

    if ($doBroadcast) {
        $rawMsg = ""
        if ($ActionKey -and $auto.actionBroadcastMessages -and $auto.actionBroadcastMessages.ContainsKey($ActionKey)) {
            $rawMsg = [string]$auto.actionBroadcastMessages[$ActionKey]
        }
        if ([string]::IsNullOrWhiteSpace($rawMsg)) {
            $rawMsg = if ([string]::IsNullOrWhiteSpace($auto.actionBroadcastTemplate)) { "{action} in {delay}s!" } else { [string]$auto.actionBroadcastTemplate }
        }
        if ($delaySec -gt 0) {
            $msg = $rawMsg.Replace("{action}", $ActionLabel).Replace("{delay}", [string]$delaySec)
            Send-SafeBroadcast -Cfg $Cfg -Message $msg
        }
        else {
            if ($rawMsg -match '\{delay\}') {
                $nowMsg = ($rawMsg -replace '(?i)\s+in\s+\{delay\}\s*(s|sec|secs|seconds)?\b', ' now').Replace("{delay}", "0").Replace("{action}", $ActionLabel)
            }
            else {
                $nowMsg = if ($NowLabel) { $NowLabel } else { $rawMsg.Replace("{action}", $ActionLabel) }
            }
            Send-SafeBroadcast -Cfg $Cfg -Message $nowMsg
        }
    }

    if ($delaySec -gt 0) {
        if ($doBroadcast -and $delaySec -ge 15) {
            Start-Sleep -Seconds ($delaySec - 5)
            Send-SafeBroadcast -Cfg $Cfg -Message "$ActionLabel in 5s!"
            Start-Sleep -Seconds 5
        }
        else {
            Start-Sleep -Seconds $delaySec
        }
    }
    return @{ broadcast = $doBroadcast; delaySeconds = $delaySec }
}

function Poll-RconChat {
    param([hashtable]$Cfg)
    if ($Cfg["ENABLE_RCON"] -ine "true") { return $false }
    if (-not (Get-CurrentServerProc)) { return $false }
    $chatList = Get-ProfileChatList
    try {
        $raw = [ArkRconClient]::Send("127.0.0.1", [int]$Cfg["RCON_PORT"], $Cfg["ADMIN_PASSWORD"], "GetChat")
        if (-not [string]::IsNullOrWhiteSpace($raw)) {
            $trimmed = $raw.Trim()
            if ($trimmed -notmatch '^Server received, But no response') {
                foreach ($line in ($trimmed -split "\r?\n")) {
                    $lt = $line.Trim()
                    if ($lt -and $lt -notmatch '^Server received, But no response') {
                        $chatList.Add(@{ time = (Get-Date -Format "HH:mm:ss"); text = $lt; isAdmin = $false })
                    }
                }
                while ($chatList.Count -gt 100) { $chatList.RemoveAt(0) }
            }
        }
        return $true
    }
    catch { return $false }
}

function New-SafetyBackupZip {
    param([string]$Prefix = "ark-pre-restore")
    if (-not (Test-Path $BackupDir)) { New-Item -ItemType Directory -Force -Path $BackupDir | Out-Null }
    $stamp = Get-Date -Format "yyyyMMdd-HHmmss"
    $zipName = "$Prefix-$stamp.zip"
    $zipPath = Join-Path $BackupDir $zipName
    $stageDir = Join-Path $BackupDir "_stage_$stamp"
    try {
        $null = Copy-ProfileBackupStage -RootDir $RootDir -ProfileId $script:CurrentProfileId -StageDir $stageDir -IncludeManagerConfig $true -IncludeGameConfig $true -IncludeGameSave $true
        if (Test-Path $zipPath) { Remove-Item -Path $zipPath -Force }
        [System.IO.Compression.ZipFile]::CreateFromDirectory($stageDir, $zipPath, [System.IO.Compression.CompressionLevel]::Optimal, $false)
        return $zipName
    }
    finally {
        if (Test-Path $stageDir) { Remove-Item -Path $stageDir -Recurse -Force -ErrorAction SilentlyContinue }
    }
}

$script:MultiOccurrenceIniKeys = @(
    "configaddnpcsawnentriescontainer",
    "configaddnpcspawnentriescontainer",
    "configoverridesupplycrateitems",
    "modids",
    "overridenamedengramentries",
    "configoverrideitemcraftingcosts",
    "excludeitemindices",
    "configoverridenpcspawnentriescontainer",
    "npcreplacements",
    "dinospawnweightmultipliers",
    "harvestresourceitemamountclassmultipliers",
    "tameddinoclassdamagemultipliers",
    "tameddinoclassresistancemultipliers",
    "dinoclassdamagemultipliers",
    "dinoclassresistancemultipliers",
    "preventdinoTameclassnames",
    "preventdinotameclassnames",
    "configoverrideitemmaxquantity",
    "supplycrateitemsets"
)

function Read-LaunchOptions {
    $defaults = @{
        flags           = [ordered]@{
            "-server"               = @{ enabled = $true; value = "" }
            "-log"                  = @{ enabled = $true; value = "" }
            "-usecache"             = @{ enabled = $true; value = "" }
            "-automanagedmods"      = @{ enabled = $true; value = "" }
            "-useallavailablecores" = @{ enabled = $true; value = "" }
        }
        urlParams       = [ordered]@{}
        customFlags     = @()
        customUrlParams = @()
    }
    $src = if (Test-Path $LaunchJsonPath) { $LaunchJsonPath } elseif (Test-Path $LaunchExamplePath) { $LaunchExamplePath } else { $null }
    if (-not $src) { return $defaults }
    try {
        $raw = ([System.IO.File]::ReadAllText($src, [System.Text.Encoding]::UTF8)) -replace "^\uFEFF", ""
        $obj = $raw | ConvertFrom-Json
        $flags = [ordered]@{}
        if ($obj.flags) {
            foreach ($p in $obj.flags.PSObject.Properties) {
                $flags[$p.Name] = @{
                    enabled = if ($null -ne $p.Value.enabled) { [bool]$p.Value.enabled } else { $false }
                    value   = if ($null -ne $p.Value.value) { [string]$p.Value.value } else { "" }
                }
            }
        }
        $urlParams = [ordered]@{}
        if ($obj.urlParams) {
            foreach ($p in $obj.urlParams.PSObject.Properties) {
                $urlParams[$p.Name] = @{
                    enabled = if ($null -ne $p.Value.enabled) { [bool]$p.Value.enabled } else { $false }
                    value   = if ($null -ne $p.Value.value) { [string]$p.Value.value } else { "" }
                }
            }
        }
        $cFlags = [System.Collections.Generic.List[object]]::new()
        if ($obj.customFlags) {
            foreach ($cf in @($obj.customFlags)) {
                if ($null -eq $cf) { continue }
                $nm = ([string]$cf.name).Trim()
                if (-not $nm) { continue }
                $cFlags.Add(@{
                        name    = $nm
                        value   = if ($null -ne $cf.value) { [string]$cf.value } else { "" }
                        enabled = if ($null -ne $cf.enabled) { [bool]$cf.enabled } else { $true }
                    })
            }
        }
        $cUrl = [System.Collections.Generic.List[object]]::new()
        if ($obj.customUrlParams) {
            foreach ($cu in @($obj.customUrlParams)) {
                if ($null -eq $cu) { continue }
                $nm = ([string]$cu.name).Trim()
                if (-not $nm) { continue }
                $cUrl.Add(@{
                        name    = $nm
                        value   = if ($null -ne $cu.value) { [string]$cu.value } else { "" }
                        enabled = if ($null -ne $cu.enabled) { [bool]$cu.enabled } else { $true }
                    })
            }
        }
        return @{
            flags           = $flags
            urlParams       = $urlParams
            customFlags     = @($cFlags)
            customUrlParams = @($cUrl)
        }
    }
    catch {
        return $defaults
    }
}

function Write-LaunchOptions {
    param([hashtable]$Options)
    Write-TextNoBom -Path $LaunchJsonPath -Content (($Options | ConvertTo-Json -Depth 6) + "`r`n")
}

function Get-UseCacheDeferredInfo {
    $cfg = Read-ConfigBat
    $allMods = Get-AllConfiguredModIds -Cfg $cfg
    $missing = [System.Collections.Generic.List[string]]::new()
    foreach ($id in $allMods) {
        $mInfo = Get-LocalModMarkerInfo -ModsDir $ModsDir -ModId $id
        if (-not $mInfo.installed) {
            $missing.Add($id)
        }
    }
    $isDeferred = ($missing.Count -gt 0)
    $reason = if ($isDeferred) {
        "Fresh install detected ($($missing.Count) mod(s) not downloaded yet). -usecache cannot be enabled on first launch and will automatically enable on your next launch."
    } else { "" }
    return @{
        deferred     = $isDeferred
        missingCount = $missing.Count
        missingMods  = @($missing)
        reason       = $reason
    }
}

function Get-LaunchCommandPreview {
    if (-not (Test-Path $LaunchScript)) { return "" }
    try {
        $out = & powershell.exe -NoProfile -ExecutionPolicy Bypass -File $LaunchScript -ProfileId $script:CurrentProfileId -DryRun 2>$null
        if ($LASTEXITCODE -eq 0 -and $out) {
            $parsed = ($out -join "`n") | ConvertFrom-Json
            if ($parsed -and $parsed.commandLine) { return [string]$parsed.commandLine }
        }
    }
    catch { }
    return ""
}

function Get-StructuredIni {
    param([string]$Path)
    $sectionOrder = [System.Collections.Generic.List[string]]::new()
    $sections = [ordered]@{}
    $counts = @{}
    $currentSection = ""
    $lines = Read-LinesSafe -Path $Path

    # First pass: count occurrences of each (section, key) to preserve multi-occurrence keys
    foreach ($line in $lines) {
        $trim = $line.Trim()
        if ($trim -eq "" -or $trim.StartsWith(";") -or $trim.StartsWith("#")) { continue }
        if ($trim -match '^\[([^\]]+)\]$') {
            $currentSection = $Matches[1].Trim()
            if (-not $sections.Contains($currentSection)) {
                $sections[$currentSection] = [ordered]@{}
                $sectionOrder.Add($currentSection)
            }
            continue
        }
        $eqIdx = $trim.IndexOf('=')
        if ($eqIdx -gt 0 -and $currentSection -ne "") {
            $k = $trim.Substring(0, $eqIdx).Trim()
            $ck = $currentSection.ToLowerInvariant() + "||" + $k.ToLowerInvariant()
            if (-not $counts.ContainsKey($ck)) { $counts[$ck] = 0 }
            $counts[$ck]++
        }
    }

    $currentSection = ""
    $preservedMultiCount = 0
    foreach ($line in $lines) {
        $trim = $line.Trim()
        if ($trim -eq "" -or $trim.StartsWith(";") -or $trim.StartsWith("#")) { continue }
        if ($trim -match '^\[([^\]]+)\]$') {
            $currentSection = $Matches[1].Trim()
            continue
        }
        $eqIdx = $trim.IndexOf('=')
        if ($eqIdx -gt 0 -and $currentSection -ne "") {
            $k = $trim.Substring(0, $eqIdx).Trim()
            $v = $trim.Substring($eqIdx + 1)
            $kl = $k.ToLowerInvariant()
            $ck = $currentSection.ToLowerInvariant() + "||" + $kl
            if ($counts[$ck] -gt 1 -or ($script:MultiOccurrenceIniKeys -contains $kl)) {
                $preservedMultiCount++
                continue
            }
            $sections[$currentSection][$k] = $v
        }
    }

    return @{
        sections            = $sections
        sectionOrder        = @($sectionOrder)
        preservedMultiCount = $preservedMultiCount
    }
}

function Apply-StructuredIniChanges {
    param([string]$Path, [object[]]$Changes)
    if (Test-Path $Path) {
        Copy-Item -Path $Path -Destination ($Path + ".bak") -Force
    }
    $lines = [System.Collections.Generic.List[string]]::new()
    foreach ($l in (Read-LinesSafe -Path $Path)) { $lines.Add($l) }

    foreach ($ch in $Changes) {
        if ($null -eq $ch) { continue }
        $section = ([string]$ch.section).Trim()
        $key = ([string]$ch.key).Trim()
        $enabled = [bool]$ch.enabled
        $val = if ($null -ne $ch.value) { [string]$ch.value } else { "" }
        if (-not $section -or -not $key) { continue }
        $kl = $key.ToLowerInvariant()
        if ($script:MultiOccurrenceIniKeys -contains $kl) { continue }

        $targetHeader = "[" + $section.ToLowerInvariant() + "]"
        $secStart = -1
        $secEnd = $lines.Count
        for ($i = 0; $i -lt $lines.Count; $i++) {
            $t = $lines[$i].Trim()
            if ($t -match '^\[([^\]]+)\]$') {
                if ($secStart -ge 0) { $secEnd = $i; break }
                if ($t.ToLowerInvariant() -eq $targetHeader) { $secStart = $i }
            }
        }

        if ($secStart -ge 0) {
            # Collect exact key matches (skipping comments)
            $matchIndices = [System.Collections.Generic.List[int]]::new()
            for ($i = $secStart + 1; $i -lt $secEnd; $i++) {
                $t = $lines[$i].Trim()
                if ($t -eq "" -or $t.StartsWith(";") -or $t.StartsWith("#")) { continue }
                $eqIdx = $t.IndexOf('=')
                if ($eqIdx -gt 0) {
                    $lineKey = $t.Substring(0, $eqIdx).Trim().ToLowerInvariant()
                    if ($lineKey -eq $kl) {
                        $matchIndices.Add($i)
                    }
                }
            }
            if ($matchIndices.Count -gt 1) {
                # Never clobber multi-occurrence keys
                continue
            }
            if ($enabled) {
                if ($matchIndices.Count -eq 1) {
                    $lines[$matchIndices[0]] = $key + "=" + $val
                }
                else {
                    $insertAt = $secEnd
                    while ($insertAt -gt ($secStart + 1) -and $lines[$insertAt - 1].Trim() -eq "") { $insertAt-- }
                    $lines.Insert($insertAt, $key + "=" + $val)
                }
            }
            else {
                if ($matchIndices.Count -eq 1) {
                    $lines.RemoveAt($matchIndices[0])
                }
            }
        }
        elseif ($enabled) {
            if ($lines.Count -gt 0 -and $lines[$lines.Count - 1].Trim() -ne "") { $lines.Add("") }
            $lines.Add("[" + $section + "]")
            $lines.Add($key + "=" + $val)
        }
    }

    $outText = ($lines -join "`r`n")
    if (-not $outText.EndsWith("`r`n")) { $outText += "`r`n" }
    Write-TextNoBom -Path $Path -Content $outText
}

function Invoke-AutoCloudConfigSync {
    if (-not (Get-Command Read-CloudStorageConfig -ErrorAction SilentlyContinue)) {
        return @{ skipped = $true; reason = "Cloud storage library not loaded." }
    }
    try {
        $cc = Read-CloudStorageConfig -RootDir $RootDir
        $meta = Read-ProfileMeta -RootDir $RootDir -ProfileId $script:CurrentProfileId
        if (-not ($cc.enabled -and $meta.cloudAutoSync)) {
            return @{ skipped = $true }
        }
        return (Sync-CloudProfileBundle -RootDir $RootDir -Config $cc -ProfileId $script:CurrentProfileId)
    }
    catch {
        return @{ ok = $false; error = $_.Exception.Message }
    }
}

function Build-CloudConfigResponse {
    param([hashtable]$Config)
    $link = ""
    try { $link = Build-CloudConnectionLink -Config $Config } catch { }
    return @{
        ok                 = $true
        config             = $Config
        connectionLink     = $link
        supportedProviders = (Get-CloudStorageProviders)
    }
}

function Set-CloudStorageVerifiedIfNeeded {
    param([hashtable]$Config)
    try {
        if ($Config -and $Config.enabled -and -not $Config.verified -and $Config.endpoint -and $Config.accessKey) {
            $Config["verified"] = $true
            [void](Write-CloudStorageConfig -RootDir $RootDir -Config $Config)
        }
    }
    catch { }
}

function Get-BackupTaskStatus {
    $task = Get-ScheduledTask -TaskName $BackupTaskName -ErrorAction SilentlyContinue
    if (-not $task) {
        return @{ exists = $false; state = "Not registered"; nextRunTime = $null; lastRunTime = $null; lastResult = $null }
    }
    $info = Get-ScheduledTaskInfo -TaskName $BackupTaskName -ErrorAction SilentlyContinue
    $nextStr = $null; $lastStr = $null; $lastRes = $null
    if ($info) {
        if ($info.NextRunTime -and $info.NextRunTime.Year -gt 2000) { $nextStr = $info.NextRunTime.ToString("yyyy-MM-dd HH:mm:ss") }
        if ($info.LastRunTime -and $info.LastRunTime.Year -gt 2000) { $lastStr = $info.LastRunTime.ToString("yyyy-MM-dd HH:mm:ss") }
        $lastRes = $info.LastTaskResult
    }
    return @{ exists = $true; state = [string]$task.State; nextRunTime = $nextStr; lastRunTime = $lastStr; lastResult = $lastRes }
}

function Invoke-PostRestoreSync {
    param(
        [string]$ProfileId,
        [bool]$RestoredManagerConfig = $false,
        [bool]$RestoredGameConfig = $false,
        [bool]$FirewallDesired = $false,
        [bool]$IncludeTailscale = $false
    )
    $syncOut = @{
        tasksSynced         = $false
        bootTaskSynced      = $false
        remoteControlSynced = $false
        firewallStatus      = "skipped"
        note                = ""
    }
    $notes = [System.Collections.Generic.List[string]]::new()
    $targetPid = Sanitize-ProfileId -Value $ProfileId -Fallback $script:CurrentProfileId
    if (-not $targetPid) { return $syncOut }
    try { [void](Sync-ProfileInstance -RootDir $RootDir -ProfileId $targetPid) } catch { }

    if ($RestoredManagerConfig) {
        $prevPid = $script:CurrentProfileId
        try {
            if ($targetPid -ne $prevPid) { [void](Set-ActiveProfileContext -ProfileId $targetPid) }
            if (Get-Command -Name "Sync-BackupScheduledTask" -ErrorAction SilentlyContinue) {
                Sync-BackupScheduledTask -Settings (Read-BackupSettings)
                $syncOut.tasksSynced = $true
                $notes.Add("Backup task synced")
            }
        } catch { }
        finally {
            if ($prevPid -and $prevPid -ne $script:CurrentProfileId) {
                [void](Set-ActiveProfileContext -ProfileId $prevPid)
            }
        }
        if (Get-Command -Name "Set-BootAutoStartTask" -ErrorAction SilentlyContinue) {
            try {
                $stSync = Read-ManagerState -RootDir $RootDir
                $bootProfs = @($stSync.bootAutoStartProfiles | Where-Object { -not [string]::IsNullOrWhiteSpace([string]$_) })
                [void](Set-BootAutoStartTask -RootDir $RootDir -Enabled ($bootProfs.Count -gt 0) -AutoStartProfiles $bootProfs)
                $syncOut.bootTaskSynced = $true
            } catch { }
        }
        if (Get-Command -Name "Read-RemoteControlSettings" -ErrorAction SilentlyContinue) {
            try {
                $rcSync = Read-RemoteControlSettings
                if ($rcSync.enabled -and -not [string]::IsNullOrWhiteSpace($rcSync.remoteKey)) {
                    try { Invoke-RemoteRelayTick -ForceSnapshot } catch { }
                    $syncOut.remoteControlSynced = $true
                    $notes.Add("Remote Admin key restored & reconnected")
                }
            } catch { }
        }
    }

    # Auto-create/port Windows Firewall rules for this profile's ports when needed
    try {
        $pFw = Get-ProfilePaths -RootDir $RootDir -ProfileId $targetPid
        $cfgFw = Read-ProfileConfigBatMap -ConfigBatPath $pFw.ConfigBat
        $metaFw = Read-ProfileMeta -RootDir $RootDir -ProfileId $targetPid
        $gp = if ($cfgFw["GAME_PORT"] -match '^\d+$') { [int]$cfgFw["GAME_PORT"] } else { 7777 }
        $qp = if ($cfgFw["QUERY_PORT"] -match '^\d+$') { [int]$cfgFw["QUERY_PORT"] } else { 27015 }
        $rp = if ($cfgFw["RCON_PORT"] -match '^\d+$') { [int]$cfgFw["RCON_PORT"] } else { 27020 }
        $enRcon = ($cfgFw["ENABLE_RCON"] -ine "false")
        $netModeFw = if ($metaFw.networkMode) { ([string]$metaFw.networkMode).ToLowerInvariant() } else { "auto" }
        $vpnProvFw = if ($metaFw.vpnProvider) { ([string]$metaFw.vpnProvider).ToLowerInvariant() } else { "auto" }
        $wantTs = ($IncludeTailscale -or ($netModeFw -eq "vpn" -and $vpnProvFw -eq "tailscale"))
        $shouldEnsureFw = ($FirewallDesired -or ($RestoredGameConfig -and ($netModeFw -in @("public", "auto") -or $wantTs)))

        if ($shouldEnsureFw) {
            $script:CachedFwPorts = $null
            $covG1 = Test-FirewallPortCovered -Port $gp -Protocol "UDP"
            $covG2 = Test-FirewallPortCovered -Port ($gp + 1) -Protocol "UDP"
            $covQ  = Test-FirewallPortCovered -Port $qp -Protocol "UDP"
            $covR  = if ($enRcon) { Test-FirewallPortCovered -Port $rp -Protocol "TCP" } else { $true }
            $covTs = if ($wantTs) { Test-FirewallPortCovered -Port 41641 -Protocol "UDP" } else { $true }
            if ($covG1 -eq $true -and $covG2 -eq $true -and $covQ -eq $true -and $covR -eq $true -and $covTs -eq $true) {
                $syncOut.firewallStatus = "already_ok"
            } else {
                $fwScript = Join-Path $ScriptsDir "setup-firewall.ps1"
                if (Test-Path -LiteralPath $fwScript) {
                    $fwArgs = @("-NoProfile", "-ExecutionPolicy", "Bypass", "-File", ('"' + $fwScript + '"'), "-GamePort", "$gp", "-QueryPort", "$qp", "-RconPort", "$rp", "-EnableRcon:$enRcon")
                    if ($wantTs) { $fwArgs += "-IncludeTailscale" }
                    $isAdmin = ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
                    if ($isAdmin) {
                        & $fwScript -GamePort $gp -QueryPort $qp -RconPort $rp -EnableRcon:$enRcon -IncludeTailscale:$wantTs | Out-Null
                        $script:CachedFwPorts = $null
                        $syncOut.firewallStatus = "created"
                        $notes.Add("Firewall rules added ($gp-$($gp+1)/$qp$(if ($enRcon) { "/$rp" }))")
                        Write-MgrLog -Category "config" -Level "ok" -ProfileId $targetPid -Action "Firewall Rules Ported" -Detail "Added Windows Firewall rules for ports $gp-$($gp+1) UDP, $qp UDP$(if ($enRcon) { ", $rp TCP" })$(if ($wantTs) { ", 41641 UDP" })."
                    } else {
                        $fwProc = Start-Process -FilePath "powershell.exe" -ArgumentList $fwArgs -Verb RunAs -Wait -PassThru -WorkingDirectory $RootDir
                        $script:CachedFwPorts = $null
                        if ($fwProc -and $fwProc.ExitCode -eq 0) {
                            $syncOut.firewallStatus = "created"
                            $notes.Add("Firewall rules added ($gp-$($gp+1)/$qp$(if ($enRcon) { "/$rp" }))")
                            Write-MgrLog -Category "config" -Level "ok" -ProfileId $targetPid -Action "Firewall Rules Ported" -Detail "Added Windows Firewall rules via UAC for ports $gp-$($gp+1) UDP, $qp UDP$(if ($enRcon) { ", $rp TCP" })$(if ($wantTs) { ", 41641 UDP" })."
                        } else {
                            $syncOut.firewallStatus = "uac_declined"
                            $notes.Add("Firewall rules skipped (UAC canceled - add later in Network tab)")
                        }
                    }
                }
            }
        }
    } catch {
        $syncOut.firewallStatus = "error"
        $notes.Add("Firewall sync skipped (add later in Network tab)")
    }

    if ($notes.Count -gt 0) {
        $syncOut.note = " " + ($notes -join "; ") + "."
    }
    return $syncOut
}

function Sync-BackupScheduledTask {
    param([hashtable]$Settings)
    $ktcVal = if ($null -ne $Settings.keepTodayCount) { [int]$Settings.keepTodayCount } else { 0 }
    $kpdVal = if ($null -ne $Settings.keepPerDay -and [int]$Settings.keepPerDay -ge 1) { [int]$Settings.keepPerDay } else { 1 }
    $kpwVal = if ($null -ne $Settings.keepPerWeek -and [int]$Settings.keepPerWeek -ge 1) { [int]$Settings.keepPerWeek } else { 1 }
    $kwVal = if ($null -ne $Settings.keepWeeks) { [int]$Settings.keepWeeks } else { 4 }
    $psArgs = '-NoProfile -WindowStyle Hidden -ExecutionPolicy Bypass -File "' + $BackupScript + '" -ProfileId "' + $script:CurrentProfileId + '" -RetentionPolicy ' + $Settings.retentionPolicy + ' -KeepTodayCount ' + $ktcVal + ' -KeepPerDay ' + $kpdVal + ' -KeepDays ' + $Settings.keepDays + ' -KeepPerWeek ' + $kpwVal + ' -KeepWeeks ' + $kwVal + ' -KeepCount ' + $Settings.keepCount
    if ($Settings.localAllocEnabled) {
        $lapVal = if ($null -ne $Settings.localAllocPercent -and [int]$Settings.localAllocPercent -ge 1) { [int]$Settings.localAllocPercent } else { 10 }
        $psArgs += ' -LocalAllocEnabled -LocalAllocPercent ' + $lapVal
    }
    if ($Settings.onlyIfRunning) { $psArgs += ' -OnlyIfRunning' }
    $action = New-ScheduledTaskAction -Execute "powershell.exe" -Argument $psArgs -WorkingDirectory $RootDir
    $ivMin = if ($null -ne $Settings.intervalMinutes -and [int]$Settings.intervalMinutes -ge 15) { [int]$Settings.intervalMinutes } else { [int]$Settings.intervalHours * 60 }
    if ($ivMin -lt 15) { $ivMin = 15 }
    if ($ivMin -gt 10080) { $ivMin = 10080 }
    $trigger = New-ScheduledTaskTrigger -Once -At (Get-Date).AddMinutes(2) -RepetitionInterval (New-TimeSpan -Minutes $ivMin)
    $taskSettings = New-ScheduledTaskSettingsSet -AllowStartIfOnBatteries -DontStopIfGoingOnBatteries -StartWhenAvailable -ExecutionTimeLimit (New-TimeSpan -Minutes 15)
    Register-ScheduledTask -TaskName $BackupTaskName -Action $action -Trigger $trigger -Settings $taskSettings -Description "Automatic zip backup for ARK profile $($script:CurrentProfileId)" -Force | Out-Null
    if ($Settings.enabled) { Enable-ScheduledTask -TaskName $BackupTaskName | Out-Null } else { Disable-ScheduledTask -TaskName $BackupTaskName | Out-Null }
}

function Get-ArkServerBuildStatus {
    param([string]$Branch = "public")
    if ([string]::IsNullOrWhiteSpace($Branch)) { $Branch = "public" }
    $exePath = Join-Path $RootDir "server\ShooterGame\Binaries\Win64\ShooterGameServer.exe"
    $serverInstalled = (Test-Path -LiteralPath $exePath)
    $manifestMissing = (-not (Test-Path -LiteralPath $ManifestPath))
    $installedBuild = $null
    if (-not $manifestMissing) {
        try {
            $m = Select-String -Path $ManifestPath -Pattern '"buildid"\s+"(\d+)"' | Select-Object -First 1
            if ($m) { $installedBuild = $m.Matches.Groups[1].Value }
        } catch { }
    }
    $latestBuild = $null
    $err = $null
    if ($serverInstalled) {
        try {
            $info = Invoke-RestMethod -Uri "https://api.steamcmd.net/v1/info/376030" -TimeoutSec 6
            $branchObj = $info.data.'376030'.depots.branches.$Branch
            if ($branchObj -and $branchObj.buildid) {
                $latestBuild = [string]$branchObj.buildid
            } else {
                $err = "Branch '$Branch' not found in Steam metadata."
            }
        } catch {
            $err = $_.Exception.Message
        }
    }
    return @{
        ok              = $true
        serverInstalled = $serverInstalled
        branch          = $Branch
        installedBuild  = $installedBuild
        latestBuild     = $latestBuild
        updateAvailable = [bool]($installedBuild -and $latestBuild -and ($installedBuild -ne $latestBuild))
        manifestMissing = $manifestMissing
        error           = $err
    }
}

function Invoke-UpdateCheck {
    $cfg = Read-ConfigBat
    $branch = if ([string]::IsNullOrWhiteSpace($cfg["STEAM_BRANCH"])) { "public" } else { $cfg["STEAM_BRANCH"].Trim() }
    $installedBuild = $null
    if (Test-Path $ManifestPath) {
        $m = Select-String -Path $ManifestPath -Pattern '"buildid"\s+"(\d+)"' | Select-Object -First 1
        if ($m) { $installedBuild = $m.Matches.Groups[1].Value }
    }
    $latestBuild = $null
    $serverError = $null
    try {
        $info = Invoke-RestMethod -Uri "https://api.steamcmd.net/v1/info/376030" -TimeoutSec 10
        $branchObj = $info.data.'376030'.depots.branches.$branch
        if ($branchObj -and $branchObj.buildid) {
            $latestBuild = [string]$branchObj.buildid
        }
        else {
            $serverError = "Branch '$branch' not found in Steam metadata."
        }
    }
    catch {
        $serverError = $_.Exception.Message
    }
    $serverUpdateAvailable = ($installedBuild -and $latestBuild -and ($installedBuild -ne $latestBuild))

    $modIds = Get-AllConfiguredModIds -Cfg $cfg
    $modResults = [System.Collections.Generic.List[object]]::new()
    $modError = $null
    if ($modIds.Count -gt 0) {
        $remoteMap = @{}
        try {
            $parts = [System.Collections.Generic.List[string]]::new()
            $parts.Add("itemcount=" + $modIds.Count)
            for ($i = 0; $i -lt $modIds.Count; $i++) {
                $parts.Add("publishedfileids[$i]=" + $modIds[$i])
            }
            $bodyStr = ($parts -join "&")
            $resp = Invoke-RestMethod -Uri "https://api.steampowered.com/ISteamRemoteStorage/GetPublishedFileDetails/v1/" -Method POST -Body $bodyStr -ContentType "application/x-www-form-urlencoded" -TimeoutSec 10
            if ($resp.response -and $resp.response.publishedfiledetails) {
                foreach ($it in $resp.response.publishedfiledetails) {
                    $remoteMap[[string]$it.publishedfileid] = $it
                }
            }
        }
        catch {
            $modError = $_.Exception.Message
        }

        foreach ($id in $modIds) {
            $mInfo = Get-LocalModMarkerInfo -ModsDir $ModsDir -ModId $id
            $localUtc = $null
            $isMissing = $true
            $localStr = "Not downloaded yet"
            if ($mInfo.installed) {
                $isMissing = $false
                if ($null -ne $mInfo.lastWriteUtc) {
                    $dt = [datetime]$mInfo.lastWriteUtc
                    $localUtc = [int64](($dt - [datetime]'1970-01-01T00:00:00Z').TotalSeconds)
                    $localStr = $dt.ToLocalTime().ToString("yyyy-MM-dd HH:mm")
                } else {
                    $localStr = "Installed"
                }
            }
            $title = if ($KnownMods.ContainsKey($id)) { $KnownMods[$id] } else { "Workshop Mod $id" }
            $remoteUtc = $null
            $remoteStr = "Unknown"
            $updAvail = $false
            if ($remoteMap.ContainsKey($id)) {
                $it = $remoteMap[$id]
                if ($it.title) { $title = [string]$it.title }
                if ($it.time_updated) {
                    $remoteUtc = [int64]$it.time_updated
                    $remoteStr = ([datetime]'1970-01-01T00:00:00Z').AddSeconds($remoteUtc).ToLocalTime().ToString("yyyy-MM-dd HH:mm")
                    if (-not $isMissing -and ($remoteUtc -gt ($localUtc + 60))) {
                        $updAvail = $true
                    }
                }
            }
            $modResults.Add(@{
                    id              = $id
                    title           = $title
                    localUpdated    = $localStr
                    remoteUpdated   = $remoteStr
                    missingLocal    = $isMissing
                    updateAvailable = $updAvail
                    url             = "https://steamcommunity.com/sharedfiles/filedetails/?id=$id"
                })
        }
    }

    $modUpdatesCount = @($modResults | Where-Object { $_.updateAvailable -and -not $_.missingLocal }).Count
    $missingModsCount = @($modResults | Where-Object { $_.missingLocal }).Count
    $result = @{
        ok               = $true
        checkedAt        = (Get-Date -Format "yyyy-MM-dd HH:mm:ss")
        server           = @{
            branch          = $branch
            installedBuild  = $installedBuild
            latestBuild     = $latestBuild
            updateAvailable = [bool]$serverUpdateAvailable
            error           = $serverError
        }
        mods             = @($modResults)
        modUpdatesCount  = $modUpdatesCount
        missingModsCount = $missingModsCount
        modError         = $modError
    }
    Write-TextNoBom -Path $UpdateCachePath -Content ($result | ConvertTo-Json -Depth 6)
    $uLvl = if ($serverUpdateAvailable -or $modUpdatesCount -gt 0) { "warn" } else { "info" }
    $uSrvTxt = if ($serverError) { "Server check error" } elseif ($serverUpdateAvailable) { "Server update available ($installedBuild -> $latestBuild)" } else { "Server up to date ($installedBuild)" }
    Write-MgrLog -Category "updates" -Level $uLvl -Action "Update Check" -Detail "$uSrvTxt; $modUpdatesCount mod update(s); $missingModsCount missing local."
    return $result
}

function Sync-UpdateCacheToConfiguredMods {
    if (-not (Test-Path -LiteralPath $UpdateCachePath)) { return $null }
    try {
        $raw = ([System.IO.File]::ReadAllText($UpdateCachePath, [System.Text.Encoding]::UTF8)) -replace "^\uFEFF", ""
        $obj = $raw | ConvertFrom-Json
        $cfgIds = @(Get-AllConfiguredModIds -Cfg (Read-ConfigBat))
        $cachedMods = if ($null -ne $obj.mods) { @($obj.mods) } else { @() }
        $filteredMods = @($cachedMods | Where-Object { $null -ne $_ -and ($cfgIds -contains ([string]$_.id)) })
        $changed = ($filteredMods.Count -ne $cachedMods.Count)
        foreach ($m in $filteredMods) {
            $mInfo = Get-LocalModMarkerInfo -ModsDir $ModsDir -ModId ([string]$m.id)
            $hasMissingProp = ($null -ne $m.PSObject.Properties["missingLocal"])
            $curMissing = if ($hasMissingProp) { [bool]$m.missingLocal } else { $false }
            if (-not $mInfo.installed) {
                if (-not $hasMissingProp -or -not $curMissing -or [bool]$m.updateAvailable -or ([string]$m.localUpdated -ne "Not downloaded yet")) {
                    $m | Add-Member -NotePropertyName missingLocal -NotePropertyValue $true -Force
                    $m | Add-Member -NotePropertyName updateAvailable -NotePropertyValue $false -Force
                    $m | Add-Member -NotePropertyName localUpdated -NotePropertyValue "Not downloaded yet" -Force
                    $changed = $true
                }
            }
            else {
                if (-not $hasMissingProp -or $curMissing -or ([string]$m.localUpdated -in @("Missing", "Not downloaded yet"))) {
                    $lStr = if ($null -ne $mInfo.lastWriteUtc) { ([datetime]$mInfo.lastWriteUtc).ToLocalTime().ToString("yyyy-MM-dd HH:mm") } else { "Installed" }
                    $m | Add-Member -NotePropertyName localUpdated -NotePropertyValue $lStr -Force
                    $m | Add-Member -NotePropertyName missingLocal -NotePropertyValue $false -Force
                    $m | Add-Member -NotePropertyName updateAvailable -NotePropertyValue $false -Force
                    $changed = $true
                }
            }
        }
        $newCount = @($filteredMods | Where-Object { [bool]$_.updateAvailable -and -not [bool]$_.missingLocal }).Count
        $newMissing = @($filteredMods | Where-Object { [bool]$_.missingLocal }).Count
        $oldCount = if ($null -ne $obj.modUpdatesCount) { [int]$obj.modUpdatesCount } else { 0 }
        $oldMissing = if ($null -ne $obj.PSObject.Properties["missingModsCount"]) { [int]$obj.missingModsCount } else { -1 }
        if ($changed -or ($newCount -ne $oldCount) -or ($newMissing -ne $oldMissing)) {
            $obj.mods = @($filteredMods)
            $obj.modUpdatesCount = $newCount
            $obj | Add-Member -NotePropertyName missingModsCount -NotePropertyValue $newMissing -Force
            Write-TextNoBom -Path $UpdateCachePath -Content ($obj | ConvertTo-Json -Depth 6)
        }
        return $obj
    }
    catch { return $null }
}

function Read-UpdateCacheSummary {
    $obj = Sync-UpdateCacheToConfiguredMods
    if ($null -eq $obj) { return $null }
    return @{
        checkedAt             = [string]$obj.checkedAt
        serverUpdateAvailable = [bool]$obj.server.updateAvailable
        modUpdatesCount       = [int]$obj.modUpdatesCount
        missingModsCount      = if ($null -ne $obj.PSObject.Properties["missingModsCount"]) { [int]$obj.missingModsCount } else { 0 }
    }
}

function Get-ManagerRepoInfo {
    $repo = "GuLp-St/ArkManager"
    $branch = "main"
    $method = "zip"
    $localSha = $null
    $localShort = $null
    $dirty = $false
    $dirtyCount = 0

    $gitCmd = Get-Command git -ErrorAction SilentlyContinue
    if ((Test-Path -LiteralPath (Join-Path $RootDir ".git")) -and ($null -ne $gitCmd)) {
        $method = "git"
        try {
            $remoteUrl = (& git -C $RootDir remote get-url origin 2>$null | Out-String).Trim()
            if ($remoteUrl -match 'github\.com[:/]([^/]+/[^/.]+?)(?:\.git)?$') {
                $repo = $Matches[1]
            }
        }
        catch { }
        try {
            $br = (& git -C $RootDir rev-parse --abbrev-ref HEAD 2>$null | Out-String).Trim()
            if ($br -and $br -ne "HEAD") { $branch = $br }
        }
        catch { }
        try {
            $sha = (& git -C $RootDir rev-parse HEAD 2>$null | Out-String).Trim()
            if ($sha -match '^[0-9a-f]{7,40}$') {
                $localSha = $sha
                $localShort = $sha.Substring(0, [Math]::Min(7, $sha.Length))
            }
        }
        catch { }
        try {
            $stLines = @(& git -C $RootDir status --porcelain 2>$null | Where-Object { -not [string]::IsNullOrWhiteSpace($_) })
            $dirtyCount = $stLines.Count
            $dirty = ($dirtyCount -gt 0)
        }
        catch { }
    }
    elseif (Test-Path -LiteralPath $ManagerVersionPath) {
        try {
            $vRaw = ([System.IO.File]::ReadAllText($ManagerVersionPath, [System.Text.Encoding]::UTF8)) -replace "^\uFEFF", ""
            $vObj = $vRaw | ConvertFrom-Json
            if ($vObj.repo) { $repo = [string]$vObj.repo }
            if ($vObj.branch) { $branch = [string]$vObj.branch }
            if ($vObj.sha) {
                $localSha = [string]$vObj.sha
                $localShort = $localSha.Substring(0, [Math]::Min(7, $localSha.Length))
            }
        }
        catch { }
    }

    return @{
        repo       = $repo
        branch     = $branch
        method     = $method
        localSha   = $localSha
        localShort = $localShort
        dirty      = $dirty
        dirtyCount = $dirtyCount
    }
}

function Invoke-ManagerUpdateCheck {
    $info = Get-ManagerRepoInfo
    $headers = @{ "User-Agent" = "ArkManager-Updater"; "Accept" = "application/vnd.github+json" }
    $result = @{
        ok              = $true
        checkedAt       = (Get-Date -Format "yyyy-MM-dd HH:mm:ss")
        repo            = $info.repo
        branch          = $info.branch
        method          = $info.method
        localSha        = $info.localSha
        localShort      = $info.localShort
        dirty           = $info.dirty
        dirtyCount      = $info.dirtyCount
        remoteSha       = $null
        remoteShort     = $null
        commitMessage   = $null
        commitDate      = $null
        commitAuthor    = $null
        commitUrl       = $null
        commitsBehind   = 0
        localAhead      = $false
        unknownLocal    = ($null -eq $info.localSha)
        updateAvailable = $false
        error           = $null
    }

    try {
        $commitUrl = "https://api.github.com/repos/$($info.repo)/commits/$($info.branch)"
        $resp = Invoke-RestMethod -Uri $commitUrl -Headers $headers -TimeoutSec 8
        $remoteSha = if ($resp.sha) { [string]$resp.sha } else { $null }
        $result.remoteSha = $remoteSha
        if ($remoteSha) {
            $result.remoteShort = $remoteSha.Substring(0, [Math]::Min(7, $remoteSha.Length))
        }
        if ($resp.commit) {
            if ($resp.commit.message) {
                $result.commitMessage = ([string]$resp.commit.message -split "`r?`n")[0].Trim()
            }
            if ($resp.commit.author) {
                $result.commitAuthor = [string]$resp.commit.author.name
                $result.commitDate = [string]$resp.commit.author.date
            }
        }
        if ($resp.html_url) { $result.commitUrl = [string]$resp.html_url }

        if ($info.localSha -and $remoteSha) {
            if ($info.localSha -eq $remoteSha) {
                $result.updateAvailable = $false
                $result.commitsBehind = 0
            }
            else {
                $compared = $false
                try {
                    $cmpUrl = "https://api.github.com/repos/$($info.repo)/compare/$($info.localSha)...$($info.branch)"
                    $cmp = Invoke-RestMethod -Uri $cmpUrl -Headers $headers -TimeoutSec 8
                    if ($cmp -and $cmp.status) {
                        $compared = $true
                        $cmpStatus = [string]$cmp.status
                        if ($cmpStatus -eq "ahead" -or $cmpStatus -eq "diverged") {
                            $result.commitsBehind = [int]$cmp.ahead_by
                            $result.updateAvailable = ($result.commitsBehind -gt 0)
                        }
                        elseif ($cmpStatus -eq "behind" -or $cmpStatus -eq "identical") {
                            $result.commitsBehind = 0
                            $result.updateAvailable = $false
                            $result.localAhead = ($cmpStatus -eq "behind")
                        }
                    }
                }
                catch { }

                if (-not $compared) {
                    if ($info.method -eq "git") {
                        & git -C $RootDir merge-base --is-ancestor $remoteSha HEAD 2>$null
                        if ($LASTEXITCODE -eq 0) {
                            $result.updateAvailable = $false
                            $result.localAhead = $true
                        }
                        else {
                            $result.updateAvailable = $true
                        }
                    }
                    else {
                        $result.updateAvailable = ($info.localSha -ne $remoteSha)
                    }
                }
            }
        }
        else {
            $result.updateAvailable = $false
            $result.unknownLocal = $true
        }
    }
    catch {
        $result.ok = $false
        $result.error = $_.Exception.Message
    }

    try {
        Write-TextNoBom -Path $ManagerUpdateCachePath -Content (($result | ConvertTo-Json -Depth 5) + "`r`n")
    }
    catch { }
    return $result
}

function Read-ManagerUpdateCache {
    if (-not (Test-Path -LiteralPath $ManagerUpdateCachePath)) { return $null }
    try {
        $raw = ([System.IO.File]::ReadAllText($ManagerUpdateCachePath, [System.Text.Encoding]::UTF8)) -replace "^\uFEFF", ""
        return ($raw | ConvertFrom-Json)
    }
    catch { return $null }
}

function Read-LastSelfUpdate {
    if (-not (Test-Path -LiteralPath $LastSelfUpdatePath)) { return $null }
    try {
        $raw = ([System.IO.File]::ReadAllText($LastSelfUpdatePath, [System.Text.Encoding]::UTF8)) -replace "^\uFEFF", ""
        return ($raw | ConvertFrom-Json)
    }
    catch { return $null }
}

function Get-TailscaleDiagnostics {
    $res = @{
        installed      = (Test-Path $TailscaleExe)
        self           = $null
        peers          = @()
        firewall41641  = $false
        engineTuned    = $false
        serverPriority = $null
    }
    $fw = Get-NetFirewallRule -DisplayName "ARK Server - Tailscale Direct UDP (41641)" -ErrorAction SilentlyContinue
    if ($fw -and $fw.Enabled -eq "True") { $res.firewall41641 = $true }
    if (Test-Path $EnginePath) {
        $engText = [System.IO.File]::ReadAllText($EnginePath, [System.Text.Encoding]::UTF8)
        if ($engText -match 'MaxClientRate=100000') { $res.engineTuned = $true }
    }
    $proc = Get-CurrentServerProc
    if ($proc) { $res.serverPriority = [string]$proc.PriorityClass }

    if ($res.installed) {
        try {
            $raw = & $TailscaleExe status --json 2>$null
            if ($LASTEXITCODE -eq 0 -and $raw) {
                $j = ($raw -join "`n") | ConvertFrom-Json
                if ($j.Self) {
                    $res.self = @{
                        hostName = [string]$j.Self.HostName
                        ip       = if ($j.Self.TailscaleIPs) { [string]$j.Self.TailscaleIPs[0] } else { $null }
                        online   = [bool]$j.Self.Online
                    }
                }
                $plist = [System.Collections.Generic.List[object]]::new()
                if ($j.Peer) {
                    foreach ($prop in $j.Peer.PSObject.Properties) {
                        $v = $prop.Value
                        $cur = [string]$v.CurAddr
                        $plist.Add(@{
                                hostName = [string]$v.HostName
                                ip       = if ($v.TailscaleIPs) { [string]$v.TailscaleIPs[0] } else { "" }
                                online   = [bool]$v.Online
                                active   = [bool]$v.Active
                                direct   = (-not [string]::IsNullOrWhiteSpace($cur))
                                curAddr  = $cur
                                relay    = [string]$v.Relay
                                os       = [string]$v.OS
                            })
                    }
                }
                $res.peers = @($plist)
            }
        }
        catch { }
    }
    return $res
}

function Get-TailscaleIp {
    if (-not (Test-Path $TailscaleExe)) { return $null }
    try {
        $out = & $TailscaleExe ip -4 2>$null
        if ($LASTEXITCODE -eq 0 -and $out) {
            $ip = ($out | Select-Object -First 1).Trim()
            if ($ip -match '^\d+\.\d+\.\d+\.\d+$') { return $ip }
        }
    }
    catch { }
    return $null
}

function Get-LocalIp {
    try {
        return (Get-NetIPConfiguration | Where-Object { $_.IPv4DefaultGateway -ne $null } | Select-Object -First 1).IPv4Address.IPAddress
    }
    catch { return $null }
}

function Get-PublicIpv4 {
    $now = Get-Date
    if ($script:CachedPublicIp -and (($now - $script:CachedPublicIpAt).TotalMinutes -lt 60)) {
        return $script:CachedPublicIp
    }
    try {
        $resp = (Invoke-RestMethod -Uri "https://api.ipify.org" -TimeoutSec 4).ToString().Trim()
        if ($resp -match '^\d{1,3}(\.\d{1,3}){3}$') {
            $script:CachedPublicIp = $resp
            $script:CachedPublicIpAt = $now
            return $resp
        }
    }
    catch { }
    return $null
}

function Get-VpnOverlayIp {
    try {
        $addrs = Get-NetIPAddress -AddressFamily IPv4 -ErrorAction SilentlyContinue | Where-Object { $_.AddressState -eq "Preferred" -and $_.IPAddress -ne "127.0.0.1" }
        foreach ($a in $addrs) {
            $ip = [string]$a.IPAddress
            $alias = [string]$a.InterfaceAlias
            if ($ip -match '^26\.' -or $alias -match 'Radmin') {
                return @{ ip = $ip; label = "Radmin VPN" }
            }
            if ($ip -match '^25\.' -or $alias -match 'Hamachi') {
                return @{ ip = $ip; label = "Hamachi VPN" }
            }
            if ($alias -match 'ZeroTier') {
                return @{ ip = $ip; label = "ZeroTier VPN" }
            }
        }
    }
    catch { }
    return $null
}

$script:CachedFwPorts = $null
$script:CachedFwPortsAt = (Get-Date).AddMinutes(-10)

function Get-AllowedInboundFirewallPorts {
    param([switch]$ForceRefresh)
    $now = Get-Date
    if (-not $ForceRefresh -and $null -ne $script:CachedFwPorts -and (($now - $script:CachedFwPortsAt).TotalSeconds -lt 60)) {
        return ,$script:CachedFwPorts
    }
    $entries = [System.Collections.Generic.List[object]]::new()
    try {
        $rules = @(Get-NetFirewallRule -DisplayName "*ARK*" -ErrorAction SilentlyContinue | Where-Object { $_.Direction -eq "Inbound" -and $_.Action -eq "Allow" -and $_.Enabled -eq "True" })
        foreach ($r in $rules) {
            $pf = $r | Get-NetFirewallPortFilter -ErrorAction SilentlyContinue
            if (-not $pf) { continue }
            $entries.Add(@{ protocol = [string]$pf.Protocol; localPort = [string]$pf.LocalPort })
        }
        $script:CachedFwPorts = @($entries)
        $script:CachedFwPortsAt = $now
    }
    catch { return $null }
    return ,$script:CachedFwPorts
}

function Test-FirewallPortCovered {
    param([int]$Port, [string]$Protocol = "UDP")
    $entries = Get-AllowedInboundFirewallPorts
    if ($null -eq $entries) { return $null }
    foreach ($e in $entries) {
        if ($e.protocol -ine $Protocol) { continue }
        $lp = [string]$e.localPort
        if ($lp -eq "Any") { return $true }
        foreach ($tok in @($lp -split ',')) {
            $t = $tok.Trim()
            if ($t -match '^(\d+)-(\d+)$') {
                if ($Port -ge [int]$Matches[1] -and $Port -le [int]$Matches[2]) { return $true }
            }
            elseif ($t -match '^\d+$' -and [int]$t -eq $Port) {
                return $true
            }
        }
    }
    return $false
}

function Test-PortListening {
    param([int]$Port, [string]$Protocol = "UDP")
    try {
        if ($Protocol -ieq "TCP") {
            return ($null -ne (Get-NetTCPConnection -LocalPort $Port -State Listen -ErrorAction SilentlyContinue | Select-Object -First 1))
        }
        return ($null -ne (Get-NetUDPEndpoint -LocalPort $Port -ErrorAction SilentlyContinue | Select-Object -First 1))
    }
    catch { return $null }
}

function Get-AllVpnAdapters {
    $list = [System.Collections.Generic.List[object]]::new()
    $tsIp = Get-TailscaleIp
    if ($tsIp) {
        $list.Add(@{ kind = "tailscale"; label = "Tailscale"; ip = $tsIp })
    }
    try {
        $addrs = Get-NetIPAddress -AddressFamily IPv4 -ErrorAction SilentlyContinue | Where-Object { $_.AddressState -eq "Preferred" -and $_.IPAddress -ne "127.0.0.1" }
        foreach ($a in $addrs) {
            $ip = [string]$a.IPAddress
            $alias = [string]$a.InterfaceAlias
            if ($ip -eq $tsIp) { continue }
            if ($alias -match 'ZeroTier') {
                $list.Add(@{ kind = "zerotier"; label = "ZeroTier"; ip = $ip })
            }
            elseif ($ip -match '^26\.' -or $alias -match 'Radmin') {
                $list.Add(@{ kind = "radmin"; label = "Radmin VPN"; ip = $ip })
            }
            elseif ($ip -match '^25\.' -or $alias -match 'Hamachi') {
                $list.Add(@{ kind = "hamachi"; label = "Hamachi"; ip = $ip })
            }
        }
    }
    catch { }
    return @($list)
}

$script:SteamMasterCache = @{}
$script:SteamMasterLastCallByIp = @{}

function Test-A2SInfoQuery {
    param(
        [string]$Ip,
        [int]$Port,
        [int]$TimeoutMs = 2000
    )
    if ([string]::IsNullOrWhiteSpace($Ip) -or $Port -le 0) {
        return @{ ok = $false; addr = "" }
    }
    $udp = $null
    try {
        $udp = New-Object System.Net.Sockets.UdpClient
        $udp.Client.ReceiveTimeout = $TimeoutMs
        $udp.Client.SendTimeout = $TimeoutMs
        $basePayload = [byte[]](0xFF, 0xFF, 0xFF, 0xFF, 0x54) + [System.Text.Encoding]::ASCII.GetBytes("Source Engine Query") + [byte[]](0x00)
        [void]$udp.Send($basePayload, $basePayload.Length, $Ip, $Port)
        $ep = New-Object System.Net.IPEndPoint([System.Net.IPAddress]::Any, 0)
        $resp = $udp.Receive([ref]$ep)
        if ($resp -and $resp.Length -ge 5 -and $resp[0] -eq 0xFF -and $resp[1] -eq 0xFF -and $resp[2] -eq 0xFF -and $resp[3] -eq 0xFF) {
            if ($resp[4] -eq 0x41 -and $resp.Length -ge 9) {
                $chalPayload = $basePayload + [byte[]]@($resp[5], $resp[6], $resp[7], $resp[8])
                [void]$udp.Send($chalPayload, $chalPayload.Length, $Ip, $Port)
                try {
                    $resp2 = $udp.Receive([ref]$ep)
                    if ($resp2 -and $resp2.Length -ge 5 -and $resp2[4] -eq 0x49) {
                        return @{ ok = $true; addr = "${Ip}:${Port}" }
                    }
                }
                catch { }
                return @{ ok = $true; addr = "${Ip}:${Port}" }
            }
            if ($resp[4] -eq 0x49 -or $resp[4] -eq 0x41) {
                return @{ ok = $true; addr = "${Ip}:${Port}" }
            }
        }
    }
    catch { }
    finally {
        if ($null -ne $udp) { try { $udp.Close(); $udp.Dispose() } catch { } }
    }
    return @{ ok = $false; addr = "" }
}

function Test-SteamMasterReachable {
    param(
        [string]$PublicIp,
        [int]$QueryPort,
        [int]$GamePort,
        [switch]$ForceFresh
    )
    if ([string]::IsNullOrWhiteSpace($PublicIp)) {
        return @{ reachable = $false; matchedAddr = ""; serverCount = 0; via = ""; rateLimited = $false; error = "No public IP" }
    }
    $key = "$PublicIp|$QueryPort|$GamePort"
    $now = Get-Date
    if ($script:SteamMasterCache.ContainsKey($key)) {
        $entry = $script:SteamMasterCache[$key]
        $age = ($now - $entry.at).TotalSeconds
        if ((-not $ForceFresh -and $age -lt 75) -or ([bool]$entry.result.reachable -and $age -lt 65)) {
            return $entry.result
        }
    }

    # Try direct UDP A2S_INFO first (instant, zero rate limits)
    $a2s = Test-A2SInfoQuery -Ip $PublicIp -Port $QueryPort -TimeoutMs 2000
    if ($a2s.ok) {
        $a2sRes = @{ reachable = $true; matchedAddr = $a2s.addr; serverCount = 1; via = "a2s"; rateLimited = $false; error = $null }
        $script:SteamMasterCache[$key] = @{ at = $now; result = $a2sRes }
        return $a2sRes
    }

    # Respect Steam Master API's 1-request-per-minute per-IP limit
    if ($script:SteamMasterLastCallByIp.ContainsKey($PublicIp)) {
        $sinceLast = ($now - $script:SteamMasterLastCallByIp[$PublicIp]).TotalSeconds
        if ($sinceLast -lt 65) {
            if ($script:SteamMasterCache.ContainsKey($key)) {
                return $script:SteamMasterCache[$key].result
            }
            return @{ reachable = $false; matchedAddr = ""; serverCount = 0; via = "steam"; rateLimited = $true; error = "Steam Master API allows 1 check per minute - wait a moment and click Re-Verify" }
        }
    }

    $result = @{ reachable = $false; matchedAddr = ""; serverCount = 0; via = "steam"; rateLimited = $false; error = $null }
    try {
        $script:SteamMasterLastCallByIp[$PublicIp] = $now
        $url = "https://api.steampowered.com/ISteamApps/GetServersAtAddress/v1/?addr=" + [System.Uri]::EscapeDataString($PublicIp)
        $resp = Invoke-RestMethod -Uri $url -TimeoutSec 5
        if ($resp -and $resp.response -and ($null -ne $resp.response.PSObject.Properties["success"]) -and ($resp.response.success -eq $false)) {
            $result.rateLimited = $true
            $result.error = if ($resp.response.message) { [string]$resp.response.message } else { "Steam Master API rate-limited (1/min)" }
            return $result
        }
        $servers = @()
        if ($resp -and $resp.response -and $resp.response.servers) {
            $servers = @($resp.response.servers)
        }
        $result.serverCount = $servers.Count
        foreach ($srv in $servers) {
            $sAddr = if ($srv.addr) { [string]$srv.addr } else { "" }
            $sGamePort = if ($null -ne $srv.gameport) { [int]$srv.gameport } else { -1 }
            $sAppId = if ($null -ne $srv.appid) { [int]$srv.appid } else { -1 }
            if ($sAddr.EndsWith(":$QueryPort") -or $sGamePort -eq $GamePort -or ($sAppId -eq 346110 -and $sAddr.EndsWith(":$QueryPort"))) {
                $result.reachable = $true
                $result.matchedAddr = $sAddr
                break
            }
        }
    }
    catch {
        $result.error = $_.Exception.Message
    }
    $script:SteamMasterCache[$key] = @{ at = $now; result = $result }
    return $result
}

function Get-NetworkDiagnostics {
    param(
        [string]$ProfileId = "",
        [switch]$ForceFresh
    )
    $targetId = if ([string]::IsNullOrWhiteSpace($ProfileId)) { $script:CurrentProfileId } else { $ProfileId }
    $p = Get-ProfilePaths -RootDir $RootDir -ProfileId $targetId
    $meta = Read-ProfileMeta -RootDir $RootDir -ProfileId $p.ProfileId
    $cfg = Read-ProfileConfigBatMap -ConfigBatPath $p.ConfigBat

    $gPort = if ($cfg["GAME_PORT"] -match '^\d+$') { [int]$cfg["GAME_PORT"] } else { 7777 }
    $gPort2 = $gPort + 1
    $qPort = if ($cfg["QUERY_PORT"] -match '^\d+$') { [int]$cfg["QUERY_PORT"] } else { 27015 }
    $rconEnabled = ($cfg["ENABLE_RCON"] -ieq "true")
    $rPort = if ($cfg["RCON_PORT"] -match '^\d+$') { [int]$cfg["RCON_PORT"] } else { 27020 }

    $configuredMode = if ($meta.networkMode) { ([string]$meta.networkMode).ToLowerInvariant() } else { "auto" }
    $vpnProviderPref = if ($meta.vpnProvider) { ([string]$meta.vpnProvider).ToLowerInvariant() } else { "auto" }
    $customHost = if ($meta.customHost) { ([string]$meta.customHost).Trim() } else { "" }

    $localIp = Get-LocalIp
    $publicIp = Get-PublicIpv4
    $gatewayIp = $null
    $ifaceName = $null
    try {
        $nic = Get-NetIPConfiguration | Where-Object { $_.IPv4DefaultGateway -ne $null } | Select-Object -First 1
        if ($nic) {
            $gatewayIp = [string]$nic.IPv4DefaultGateway.NextHop
            $ifaceName = [string]$nic.InterfaceAlias
        }
    }
    catch { }

    $vpns = @(Get-AllVpnAdapters)
    $tsDiag = $null
    $tsInstalled = (Test-Path $TailscaleExe)
    $hasTsAdapter = ($null -ne ($vpns | Where-Object { $_.kind -eq "tailscale" }))
    $cgnatLikely = $false
    if ($gatewayIp -and ($gatewayIp -match '^100\.(6[4-9]|[7-9]\d|1[01]\d|12[0-7])\.')) {
        $cgnatLikely = $true
    }

    # Engine.ini tuning check
    $engineTuned = $false
    if (Test-Path -LiteralPath $p.EnginePath) {
        try {
            $engText = [System.IO.File]::ReadAllText($p.EnginePath, [System.Text.Encoding]::UTF8)
            if ($engText -match 'MaxClientRate\s*=\s*100000') { $engineTuned = $true }
        }
        catch { }
    }
    $proc = Get-ProfileServerProcess -RootDir $RootDir -ProfileId $p.ProfileId
    $srvRunning = ($null -ne $proc)
    $srvPriority = if ($proc) { try { [string]$proc.PriorityClass } catch { $null } } else { $null }

    # Firewall checks (non-fatal if restricted)
    $fwGame1 = Test-FirewallPortCovered -Port $gPort -Protocol "UDP"
    $fwGame2 = Test-FirewallPortCovered -Port $gPort2 -Protocol "UDP"
    $fwQuery = Test-FirewallPortCovered -Port $qPort -Protocol "UDP"
    $fwRcon = if ($rconEnabled) { Test-FirewallPortCovered -Port $rPort -Protocol "TCP" } else { $true }
    $fwAllOk = ($fwGame1 -eq $true -and $fwGame2 -eq $true -and $fwQuery -eq $true -and $fwRcon -eq $true)
    $fwUnknown = ($null -eq $fwGame1 -or $null -eq $fwQuery)

    # Listening socket checks (only meaningful when running)
    $listenGame = if ($srvRunning) { Test-PortListening -Port $gPort -Protocol "UDP" } else { $null }
    $listenQuery = if ($srvRunning) { Test-PortListening -Port $qPort -Protocol "UDP" } else { $null }

    # Resolve effective mode
    $effectiveMode = $configuredMode
    $autoReason = ""
    if ($configuredMode -eq "auto") {
        if (-not [string]::IsNullOrWhiteSpace($customHost) -or ($publicIp -and -not $cgnatLikely)) {
            $effectiveMode = "public"
            $autoReason = if ($customHost) { "Custom domain/host configured" } else { "Public IPv4 detected (primary mode)" }
        }
        elseif ($vpns.Count -gt 0) {
            $effectiveMode = "vpn"
            $autoReason = "$($vpns[0].label) VPN adapter active"
        }
        else {
            $effectiveMode = "lan"
            $autoReason = "Local LAN adapter fallback"
        }
    }

    # Resolve join IP, VPN kind, label, note, and mode-specific verification checks
    $vpnKind = ""
    $vpnLabel = ""
    $joinIp = ""
    $modeLabel = ""
    $note = ""
    $checks = [System.Collections.Generic.List[object]]::new()

    if ($effectiveMode -eq "public") {
        $modeLabel = "Public IP (Port Forwarded)"
        $joinIp = if ($customHost) { $customHost } elseif ($publicIp) { $publicIp } else { "" }
        $note = "Players connect directly over the internet (no VPN required). Forward the ports below on your router."

        $extCheckIp = $publicIp
        if ($customHost) {
            $dnsOk = $false; $dnsDetail = "Could not resolve DNS"
            try {
                $ips = [System.Net.Dns]::GetHostAddresses($customHost) | Where-Object { $_.AddressFamily -eq [System.Net.Sockets.AddressFamily]::InterNetwork } | Select-Object -First 1
                if ($ips) {
                    $dnsOk = $true
                    $extCheckIp = $ips.IPAddressToString
                    $dnsDetail = "Resolves to $($ips.IPAddressToString)"
                }
            }
            catch { $dnsDetail = $_.Exception.Message }
            $checks.Add(@{ label = "Custom Domain / Host ($customHost)"; status = $(if ($dnsOk) { "ok" } else { "err" }); detail = $dnsDetail })
        }
        $checks.Add(@{
                label  = "Public IPv4 Detected"
                status = $(if ($publicIp) { "ok" } else { "err" })
                detail = $(if ($publicIp) { $publicIp } else { "Could not reach api.ipify.org" })
            })
        $checks.Add(@{
                label  = "CGNAT Heuristic Check"
                status = $(if ($cgnatLikely) { "warn" } else { "ok" })
                detail = $(if ($cgnatLikely) { "Gateway in 100.64/10 range - ISP may use CGNAT (use VPN mode if port forwarding fails)" } else { "No obvious CGNAT on gateway ($gatewayIp)" })
            })
        $checks.Add(@{
                label  = "Windows Firewall Rules ($gPort-$gPort2 UDP, $qPort UDP$(if ($rconEnabled) { ", $rPort TCP" }))"
                status = $(if ($fwAllOk) { "ok" } elseif ($fwUnknown) { "warn" } else { "warn" })
                detail = $(if ($fwAllOk) { "ALLOWED" } elseif ($fwUnknown) { "Check manually (needs elevation)" } else { "MISSING - run ARK-Manager.bat firewall" })
            })
        $checks.Add(@{
                label  = "Server Listening Sockets"
                status = $(if (-not $srvRunning) { "warn" } elseif ($listenGame -and $listenQuery) { "ok" } else { "warn" })
                detail = $(if (-not $srvRunning) { "Server offline" } elseif ($listenGame -and $listenQuery) { "UDP $gPort & $qPort active" } else { "Ports not yet bound (booting?)" })
            })
        if (-not $srvRunning) {
            $checks.Add(@{
                    label  = "External Port Forward Test (Steam Master)"
                    status = "warn"
                    detail = "Start server to verify external UDP $gPort-$gPort2 & $qPort"
                })
        }
        elseif (-not $extCheckIp) {
            $checks.Add(@{
                    label  = "External Port Forward Test (Steam Master)"
                    status = "err"
                    detail = "No public IPv4 to check"
                })
        }
        else {
            $sm = Test-SteamMasterReachable -PublicIp $extCheckIp -QueryPort $qPort -GamePort $gPort -ForceFresh:$ForceFresh
            if ($sm.reachable) {
                $okDetail = if ($sm.via -eq "a2s") { "OPEN & VERIFIED (Direct UDP query OK at $($sm.matchedAddr))" } else { "OPEN & VERIFIED (Visible on Steam at $($sm.matchedAddr))" }
                $checks.Add(@{
                        label  = "External Port Forward Test (Steam Master)"
                        status = "ok"
                        detail = $okDetail
                    })
            }
            elseif ($sm.rateLimited) {
                $checks.Add(@{
                        label  = "External Port Forward Test (Steam Master)"
                        status = "warn"
                        detail = "Steam API rate-limited (1/min) - wait 60s and click Re-Verify"
                    })
            }
            elseif ($sm.error) {
                $checks.Add(@{
                        label  = "External Port Forward Test (Steam Master)"
                        status = "warn"
                        detail = "Steam API unreachable ($($sm.error))"
                    })
            }
            else {
                $upSecs = 999
                try { $upSecs = ((Get-Date) - $proc.StartTime).TotalSeconds } catch { }
                if ($upSecs -lt 120) {
                    $checks.Add(@{
                            label  = "External Port Forward Test (Steam Master)"
                            status = "warn"
                            detail = "Server booting (<2 min) - click Re-Verify once loaded"
                        })
                }
                else {
                    $checks.Add(@{
                            label  = "External Port Forward Test (Steam Master)"
                            status = "err"
                            detail = "NOT REACHABLE externally (check router port forward UDP $gPort-$gPort2, $qPort or ISP CGNAT)"
                        })
                }
            }
        }
        $checks.Add(@{
                label  = "Engine.ini Bandwidth Tuning (100k)"
                status = $(if ($engineTuned) { "ok" } else { "warn" })
                detail = $(if ($engineTuned) { "ACTIVE" } else { "Not set (apply Low-Ping preset)" })
            })
    }
    elseif ($effectiveMode -eq "vpn") {
        $chosenVpn = $null
        if ($vpnProviderPref -eq "custom" -and $customHost) {
            $vpnKind = "custom"; $vpnLabel = "Custom VPN"; $joinIp = $customHost
        }
        elseif ($vpnProviderPref -ne "auto" -and $vpnProviderPref -ne "custom") {
            $chosenVpn = $vpns | Where-Object { $_.kind -eq $vpnProviderPref } | Select-Object -First 1
            $vpnKind = $vpnProviderPref
            $vpnLabel = switch ($vpnProviderPref) { "tailscale" { "Tailscale" } "zerotier" { "ZeroTier" } "radmin" { "Radmin VPN" } "hamachi" { "Hamachi" } default { "VPN" } }
            $joinIp = if ($chosenVpn) { $chosenVpn.ip } else { "" }
        }
        elseif ($vpns.Count -gt 0) {
            $chosenVpn = $vpns[0]
            $vpnKind = $chosenVpn.kind; $vpnLabel = $chosenVpn.label; $joinIp = $chosenVpn.ip
        }
        else {
            $vpnKind = "none"; $vpnLabel = "VPN"; $joinIp = ""
        }
        $modeLabel = "VPN ($vpnLabel)"
        $note = if ($vpnKind -eq "tailscale") { "Requires players to connect via Tailscale and accept your share invite." } else { "Requires players to be connected to the same $vpnLabel virtual network." }

        if ($vpnKind -eq "tailscale") {
            $tsDiag = Get-TailscaleDiagnostics
            $checks.Add(@{ label = "Tailscale Installed & Online"; status = $(if ($joinIp) { "ok" } else { "err" }); detail = $(if ($joinIp) { $joinIp } else { "Not connected" }) })
            $checks.Add(@{ label = "Tailscale Direct UDP 41641 Firewall"; status = $(if ($tsDiag.firewall41641) { "ok" } else { "warn" }); detail = $(if ($tsDiag.firewall41641) { "ALLOWED" } else { "MISSING" }) })
            $checks.Add(@{ label = "Engine.ini Bandwidth Tuning (100k)"; status = $(if ($engineTuned) { "ok" } else { "warn" }); detail = $(if ($engineTuned) { "ACTIVE" } else { "Not set" }) })
            $checks.Add(@{ label = "Server CPU Priority"; status = $(if ($srvPriority -eq "High") { "ok" } else { "warn" }); detail = $(if ($srvPriority) { $srvPriority } else { "OFFLINE" }) })
        }
        else {
            $checks.Add(@{ label = "$vpnLabel Adapter IPv4"; status = $(if ($joinIp) { "ok" } else { "err" }); detail = $(if ($joinIp) { $joinIp } else { "Adapter not detected - start $vpnLabel" }) })
            $checks.Add(@{ label = "Windows Firewall Rules ($gPort-$gPort2, $qPort UDP)"; status = $(if ($fwAllOk) { "ok" } else { "warn" }); detail = $(if ($fwAllOk) { "ALLOWED" } else { "Check firewall rules" }) })
            $checks.Add(@{ label = "Server Listening Sockets"; status = $(if (-not $srvRunning) { "warn" } elseif ($listenGame -and $listenQuery) { "ok" } else { "warn" }); detail = $(if (-not $srvRunning) { "Server offline" } elseif ($listenGame -and $listenQuery) { "UDP $gPort & $qPort active" } else { "Waiting for server" }) })
            $checks.Add(@{ label = "Engine.ini Bandwidth Tuning (100k)"; status = $(if ($engineTuned) { "ok" } else { "warn" }); detail = $(if ($engineTuned) { "ACTIVE" } else { "Not set" }) })
        }
    }
    else {
        # LAN
        $effectiveMode = "lan"
        $modeLabel = "Local Network (LAN)"
        $joinIp = if ($localIp) { $localIp } else { "" }
        $note = "Same home Wi-Fi / LAN network only. No router port forwarding required."
        $checks.Add(@{ label = "Local IPv4 Address"; status = $(if ($localIp) { "ok" } else { "err" }); detail = $(if ($localIp) { "$localIp ($ifaceName)" } else { "Not detected" }) })
        $checks.Add(@{ label = "Windows Firewall Rules ($gPort-$gPort2, $qPort UDP)"; status = $(if ($fwAllOk) { "ok" } else { "warn" }); detail = $(if ($fwAllOk) { "ALLOWED" } else { "Run ARK-Manager.bat firewall" }) })
        $checks.Add(@{ label = "Server Listening Sockets"; status = $(if (-not $srvRunning) { "warn" } elseif ($listenGame -and $listenQuery) { "ok" } else { "warn" }); detail = $(if (-not $srvRunning) { "Server offline" } elseif ($listenGame -and $listenQuery) { "UDP $gPort & $qPort active" } else { "Waiting for server" }) })
        $checks.Add(@{ label = "Engine.ini Bandwidth Tuning (100k)"; status = $(if ($engineTuned) { "ok" } else { "warn" }); detail = $(if ($engineTuned) { "ACTIVE" } else { "Not set" }) })
    }

    $hasErr = ($null -ne ($checks | Where-Object { $_.status -eq "err" }))
    $hasWarn = ($null -ne ($checks | Where-Object { $_.status -eq "warn" }))
    $verStatus = if ($hasErr) { "error" } elseif ($hasWarn) { "warn" } else { "verified" }
    $verSummary = if ($verStatus -eq "verified") { "All checks passed for $modeLabel" } elseif ($verStatus -eq "warn") { "Connected with item(s) to check" } else { "Action needed - $modeLabel not ready" }

    $joinAddr = if ($joinIp) { "${joinIp}:${qPort}" } else { "" }
    $consoleCmd = if ($joinIp) { "open ${joinIp}:${gPort}" } else { "" }
    $pfTable = @(
        @{ external = $gPort; internal = $gPort; protocol = "UDP"; purpose = "Game traffic" },
        @{ external = $gPort2; internal = $gPort2; protocol = "UDP"; purpose = "Raw UDP / peer port (GamePort + 1)" },
        @{ external = $qPort; internal = $qPort; protocol = "UDP"; purpose = "Steam query / server browser" }
    )
    if ($rconEnabled) {
        $pfTable += @{ external = $rPort; internal = $rPort; protocol = "TCP"; purpose = "RCON remote admin (optional - keep local only if not needed externally)" }
    }

    return @{
        ok               = $true
        config           = @{
            networkMode = $configuredMode
            vpnProvider = $vpnProviderPref
            customHost  = $customHost
        }
        resolved         = @{
            effectiveMode = $effectiveMode
            autoReason    = $autoReason
            label         = $modeLabel
            vpnKind       = $vpnKind
            vpnLabel      = $vpnLabel
            joinIp        = $joinIp
            joinAddress   = $joinAddr
            consoleCmd    = $consoleCmd
            gamePort      = $gPort
            queryPort     = $qPort
            rconPort      = $rPort
            rconEnabled   = $rconEnabled
            note          = $note
        }
        detected         = @{
            localIp        = $localIp
            gatewayIp      = $gatewayIp
            publicIp       = $publicIp
            cgnatLikely    = $cgnatLikely
            vpns           = $vpns
            engineTuned    = $engineTuned
            serverPriority = $srvPriority
        }
        verification     = @{
            status  = $verStatus
            summary = $verSummary
            checks  = @($checks)
        }
        portForwardTable = $pfTable
        tailscale        = $(if ($vpnKind -eq "tailscale" -and $tsDiag) { $tsDiag } else { $null })
    }
}

function Get-BestHostConnection {
    param([string]$Mode = "auto", [string]$CustomIp = "")
    $m = ([string]$Mode).Trim().ToLower()
    $cIp = ([string]$CustomIp).Trim()
    if ($m -eq "custom" -and -not [string]::IsNullOrWhiteSpace($cIp)) {
        return @{ type = "custom"; label = "Custom Host / Domain"; ip = $cIp; note = "Connects directly via the host's configured address." }
    }
    if ($m -eq "tailscale") {
        $ts = Get-TailscaleIp
        return @{ type = "tailscale"; label = "Tailscale VPN"; ip = $(if ($ts) { $ts } else { "" }); note = "Requires Tailscale connected and the host's Share invite accepted." }
    }
    if ($m -eq "public") {
        $pub = Get-PublicIpv4
        return @{ type = "public"; label = "Direct / Port Forwarded"; ip = $(if ($pub) { $pub } else { "" }); note = "Direct internet connection (no VPN required)." }
    }
    if ($m -eq "lan") {
        $lan = Get-LocalIp
        return @{ type = "lan"; label = "Local Network (LAN)"; ip = $(if ($lan) { $lan } else { "" }); note = "Same home Wi-Fi / LAN network only." }
    }
    # Auto-detect priority: Tailscale -> VPN Overlay (Radmin/Hamachi/ZeroTier) -> Public IP -> LAN
    $tsAuto = Get-TailscaleIp
    if ($tsAuto) {
        return @{ type = "tailscale"; label = "Tailscale VPN"; ip = $tsAuto; note = "Requires Tailscale connected and the host's Share invite accepted." }
    }
    $vpn = Get-VpnOverlayIp
    if ($vpn) {
        return @{ type = "vpn"; label = $vpn.label; ip = $vpn.ip; note = ("Requires the host's " + $vpn.label + " network connected.") }
    }
    $pubAuto = Get-PublicIpv4
    if ($pubAuto) {
        return @{ type = "public"; label = "Direct / Port Forwarded"; ip = $pubAuto; note = "Direct internet connection (no VPN required)." }
    }
    $lanAuto = Get-LocalIp
    if ($lanAuto) {
        return @{ type = "lan"; label = "Local Network (LAN)"; ip = $lanAuto; note = "Same home Wi-Fi / LAN network only." }
    }
    return @{ type = "unknown"; label = "Not Detected"; ip = ""; note = "Ask the host to configure a connection method in the Manager UI." }
}

function Send-Json {
    param($Response, $Data, [int]$StatusCode = 200)
    $json = $Data | ConvertTo-Json -Depth 8 -Compress
    $bytes = $Utf8NoBom.GetBytes($json)
    $Response.StatusCode = $StatusCode
    $Response.ContentType = "application/json; charset=utf-8"
    $Response.ContentLength64 = $bytes.Length
    $Response.Headers.Add("Cache-Control", "no-store")
    $Response.OutputStream.Write($bytes, 0, $bytes.Length)
    $Response.Close()
}

function Send-Text {
    param($Response, [string]$Text, [string]$ContentType = "text/plain; charset=utf-8", [int]$StatusCode = 200)
    $bytes = $Utf8NoBom.GetBytes($Text)
    $Response.StatusCode = $StatusCode
    $Response.ContentType = $ContentType
    $Response.ContentLength64 = $bytes.Length
    $Response.Headers.Add("Cache-Control", "no-store")
    $Response.OutputStream.Write($bytes, 0, $bytes.Length)
    $Response.Close()
}

function Read-RequestJson {
    param($Request)
    $reader = New-Object System.IO.StreamReader($Request.InputStream, [System.Text.Encoding]::UTF8)
    $body = $reader.ReadToEnd()
    $reader.Close()
    if ([string]::IsNullOrWhiteSpace($body)) { return @{} }
    $obj = $body | ConvertFrom-Json
    $ht = @{}
    if ($obj -is [System.Management.Automation.PSCustomObject]) {
        foreach ($p in $obj.PSObject.Properties) { $ht[$p.Name] = $p.Value }
    }
    return $ht
}

function Test-InMaintenanceWindow {
    param(
        [datetime]$Now,
        [string]$StartHHmm = "04:00",
        [string]$EndHHmm = "06:00"
    )
    if ($StartHHmm -notmatch '^(\d{2}):(\d{2})$') { return @{ inWindow = $false; minsRemaining = 0 } }
    $startMin = ([int]$Matches[1] * 60) + [int]$Matches[2]
    if ($EndHHmm -notmatch '^(\d{2}):(\d{2})$') { return @{ inWindow = $false; minsRemaining = 0 } }
    $endMin = ([int]$Matches[1] * 60) + [int]$Matches[2]
    $curMin = ($Now.Hour * 60) + $Now.Minute
    if ($startMin -eq $endMin) {
        $diff = ($curMin - $startMin + 1440) % 1440
        $inWin = ($diff -lt 5)
        return @{ inWindow = $inWin; minsRemaining = 0; exactTime = $true }
    }

    if ($startMin -lt $endMin) {
        $inWin = ($curMin -ge $startMin -and $curMin -lt $endMin)
        $rem = if ($inWin) { $endMin - $curMin } else { 0 }
        return @{ inWindow = $inWin; minsRemaining = $rem; exactTime = $false }
    }
    else {
        $inWin = ($curMin -ge $startMin -or $curMin -lt $endMin)
        $rem = if (-not $inWin) { 0 } elseif ($curMin -ge $startMin) { (1440 - $curMin) + $endMin } else { $endMin - $curMin }
        return @{ inWindow = $inWin; minsRemaining = $rem; exactTime = $false }
    }
}

function Invoke-ProfileMaintenance {
    param(
        [string]$ProfileId,
        [hashtable]$Auto,
        [switch]$ForceImmediate
    )
    $savedCtx = $script:CurrentProfileId
    try {
        [void](Set-ActiveProfileContext -ProfileId $ProfileId)
        $proc = Get-CurrentServerProc -ProfileId $ProfileId
        if (-not $proc) {
            return @{ ok = $false; error = "Server is offline." }
        }
        $cfg = Read-ConfigBat
        if ($cfg["ENABLE_RCON"] -ine "true") {
            return @{ ok = $false; error = "RCON must be enabled for scheduled maintenance." }
        }
        if (-not $Auto.maintRestartServer -and -not $Auto.maintWildDinoWipe) {
            return @{ ok = $false; error = "Enable either Restart Server or Wild Dino Wipe first." }
        }

        $nowStr = Get-Date -Format "yyyy-MM-dd HH:mm:ss"
        $autoSave = @{}
        foreach ($k in @($Auto.Keys)) { $autoSave[$k] = $Auto[$k] }
        $autoSave["maintLastRunAt"] = $nowStr
        Write-AutoSettings -Settings $autoSave

        $rp = [int]$cfg["RCON_PORT"]
        $pw = $cfg["ADMIN_PASSWORD"]

        if ($Auto.maintRestartServer) {
            $updMods = [bool]$Auto.maintUpdateMods
            $updServer = [bool]$Auto.maintUpdateServer
            $updSteamCmd = [bool]$Auto.maintUpdateSteamCmd
            $updManager = [bool]$Auto.maintUpdateManager

            # Pre-check phase (while server is still online so downtime is minimized)
            $needServerUpdate = $false
            $srvFromBuild = ""
            $srvToBuild = ""
            $outdatedModCount = 0
            $needManagerUpdate = $false
            $mgrUpdInfo = $null
            $appliedNotes = [System.Collections.Generic.List[string]]::new()
            $warnNotes = [System.Collections.Generic.List[string]]::new()

            if ($updMods -or $updServer) {
                try {
                    $chk = Invoke-UpdateCheck
                    if ($chk -and $chk.ok) {
                        if ($updServer -and $chk.server -and [bool]$chk.server.updateAvailable) {
                            $needServerUpdate = $true
                            $srvFromBuild = [string]$chk.server.installedBuild
                            $srvToBuild = [string]$chk.server.latestBuild
                        }
                        if ($updMods) {
                            $outdatedModCount = [int]$chk.modUpdatesCount + [int]$chk.missingModsCount
                        }
                    }
                }
                catch {
                    $warnNotes.Add("Update check failed: $($_.Exception.Message)")
                }
            }

            if ($updManager) {
                try {
                    $mgrChk = Invoke-ManagerUpdateCheck
                    if ($mgrChk -and $mgrChk.ok -and [bool]$mgrChk.updateAvailable) {
                        if ([bool]$mgrChk.dirty) {
                            $warnNotes.Add("Manager update skipped (local uncommitted git edits)")
                            Write-MgrLog -Category "updates" -Level "warn" -ProfileId $ProfileId -Action "Maintenance Manager Update Skipped" -Detail "Local uncommitted git changes detected; resolve them to enable auto self-update."
                        }
                        else {
                            $needManagerUpdate = $true
                            $mgrUpdInfo = Get-ManagerRepoInfo
                        }
                    }
                }
                catch {
                    $warnNotes.Add("Manager update check failed: $($_.Exception.Message)")
                }
            }

            $script:IntentionalStopByProfile[$ProfileId] = $true
            $hasPendingUpd = ($updSteamCmd -or $needServerUpdate -or ($updMods -and $outdatedModCount -gt 0) -or $needManagerUpdate)
            $rLabel = if ($Auto.maintBackupBeforeRestart -and $hasPendingUpd) {
                "Scheduled server maintenance restart (saving, backing up & updating)"
            }
            elseif ($Auto.maintBackupBeforeRestart) {
                "Scheduled server maintenance restart (saving & backing up)"
            }
            elseif ($hasPendingUpd) {
                "Scheduled server maintenance restart (saving & updating)"
            }
            else {
                "Scheduled server maintenance restart (saving world)"
            }
            try {
                [void](Invoke-ActionBroadcastAndDelay -Cfg $cfg -ActionLabel $rLabel -NowLabel "$rLabel now!" -ActionKey "maintenance")
                [void][ArkRconClient]::Send("127.0.0.1", $rp, $pw, "SaveWorld")
                Start-Sleep -Seconds 2
                try { [void][ArkRconClient]::Send("127.0.0.1", $rp, $pw, "DoExit") } catch { }
            }
            catch {
                $script:IntentionalStopByProfile[$ProfileId] = $false
                $script:MaintStatusTextByProfile[$ProfileId] = "Last run failed (RCON): " + $_.Exception.Message
                Write-MgrLog -Category "maintenance" -Level "error" -ProfileId $ProfileId -Action ($(if ($ForceImmediate) { "Manual Maintenance Failed" } else { "Scheduled Maintenance Failed" })) -Detail ("RCON error: " + $_.Exception.Message)
                return @{ ok = $false; error = $_.Exception.Message }
            }
            $waited = 0
            while ($waited -lt 25 -and (Get-CurrentServerProc -ProfileId $ProfileId)) {
                Start-Sleep -Seconds 1
                $waited++
            }
            if (Get-CurrentServerProc -ProfileId $ProfileId) {
                $script:MaintStatusTextByProfile[$ProfileId] = "Server did not exit in 25s during maintenance"
                Write-MgrLog -Category "maintenance" -Level "error" -ProfileId $ProfileId -Action ($(if ($ForceImmediate) { "Manual Maintenance Failed" } else { "Scheduled Maintenance Failed" })) -Detail "Server did not exit within 25s."
                return @{ ok = $false; error = "Server did not exit within 25s." }
            }
            if ($Auto.maintBackupBeforeRestart -and (Test-Path $BackupScript)) {
                & powershell.exe -NoProfile -ExecutionPolicy Bypass -File $BackupScript -ProfileId $ProfileId -NoRconSave | Out-Null
            }

            # Apply updates while server is stopped
            # 1) SteamCMD self-update
            if ($updSteamCmd) {
                $scPaths = @(
                    (Join-Path $RootDir "steamcmd\steamcmd.exe"),
                    (Join-Path $RootDir "server\Engine\Binaries\ThirdParty\SteamCMD\Win64\steamcmd.exe")
                ) | Where-Object { Test-Path -LiteralPath $_ }
                $scUpdated = 0
                foreach ($scExe in $scPaths) {
                    try {
                        $scDir = Split-Path -Parent $scExe
                        $scProc = Start-Process -FilePath $scExe -ArgumentList "+quit" -WorkingDirectory $scDir -NoNewWindow -PassThru
                        if ($scProc.WaitForExit(120000)) {
                            $scUpdated++
                        }
                        else {
                            try { $scProc.Kill() } catch { }
                            $warnNotes.Add("SteamCMD update timed out ($scDir)")
                            Write-MgrLog -Category "updates" -Level "warn" -ProfileId $ProfileId -Action "Maintenance SteamCMD Timeout" -Detail "Timed out after 120s at $scExe"
                        }
                    }
                    catch {
                        $warnNotes.Add("SteamCMD update error: $($_.Exception.Message)")
                        Write-MgrLog -Category "updates" -Level "error" -ProfileId $ProfileId -Action "Maintenance SteamCMD Failed" -Detail $_.Exception.Message
                    }
                }
                if ($scUpdated -gt 0) {
                    $appliedNotes.Add("SteamCMD checked/updated ($scUpdated)")
                    Write-MgrLog -Category "updates" -Level "ok" -ProfileId $ProfileId -Action "Maintenance SteamCMD Update" -Detail "Checked/updated $scUpdated SteamCMD installation(s)."
                }
            }

            # 2) ARK Dedicated Server update (App 376030)
            if ($updServer -and $needServerUpdate) {
                $otherRunning = @(Get-Process -Name "ShooterGameServer" -ErrorAction SilentlyContinue)
                if ($otherRunning.Count -gt 0) {
                    $warnNotes.Add("ARK Server update skipped (another profile is running)")
                    Write-MgrLog -Category "updates" -Level "warn" -ProfileId $ProfileId -Action "Maintenance Server Update Skipped" -Detail "Another ShooterGameServer.exe process is still running."
                }
                else {
                    $rootScExe = Join-Path $RootDir "steamcmd\steamcmd.exe"
                    $serverRootDir = Join-Path $RootDir "server"
                    if (-not (Test-Path -LiteralPath $rootScExe)) {
                        $warnNotes.Add("ARK Server update skipped (steamcmd.exe not found)")
                        Write-MgrLog -Category "updates" -Level "warn" -ProfileId $ProfileId -Action "Maintenance Server Update Skipped" -Detail "steamcmd\steamcmd.exe not found."
                    }
                    else {
                        try {
                            $branch = if ([string]::IsNullOrWhiteSpace($cfg["STEAM_BRANCH"])) { "" } else { $cfg["STEAM_BRANCH"].Trim() }
                            $betaArg = if ($branch -and $branch -ine "public") { "-beta $branch " } else { "" }
                            $updArgs = "+force_install_dir `"$serverRootDir`" +login anonymous +app_update 376030 ${betaArg}validate +quit"
                            $srvUpdProc = Start-Process -FilePath $rootScExe -ArgumentList $updArgs -WorkingDirectory (Split-Path -Parent $rootScExe) -NoNewWindow -PassThru
                            if ($srvUpdProc.WaitForExit(1200000)) {
                                if ($srvUpdProc.ExitCode -eq 0) {
                                    [void](Sync-ProfileInstance -RootDir $RootDir -ProfileId $ProfileId)
                                    $appliedNotes.Add("ARK Server ($srvFromBuild -> $srvToBuild)")
                                    Write-MgrLog -Category "updates" -Level "ok" -ProfileId $ProfileId -Action "Maintenance Server Update" -Detail "Updated ARK Server ($srvFromBuild -> $srvToBuild) and synced profile links."
                                }
                                else {
                                    $warnNotes.Add("ARK Server update exited with code $($srvUpdProc.ExitCode)")
                                    Write-MgrLog -Category "updates" -Level "error" -ProfileId $ProfileId -Action "Maintenance Server Update Failed" -Detail "SteamCMD exited with code $($srvUpdProc.ExitCode)."
                                }
                            }
                            else {
                                try { $srvUpdProc.Kill() } catch { }
                                $warnNotes.Add("ARK Server update timed out (20m)")
                                Write-MgrLog -Category "updates" -Level "error" -ProfileId $ProfileId -Action "Maintenance Server Update Timeout" -Detail "Timed out after 20 minutes; proceeding to restart server."
                            }
                        }
                        catch {
                            $warnNotes.Add("ARK Server update error: $($_.Exception.Message)")
                            Write-MgrLog -Category "updates" -Level "error" -ProfileId $ProfileId -Action "Maintenance Server Update Failed" -Detail $_.Exception.Message
                        }
                    }
                }
            }

            # 3) Workshop Mods (handled automatically on launch-server.ps1 unless skipped)
            if ($updMods -and $outdatedModCount -gt 0) {
                $appliedNotes.Add("Mods ($outdatedModCount updating on launch)")
            }

            $script:IntentionalStopByProfile[$ProfileId] = $false
            $launchArgs = @("-NoProfile", "-ExecutionPolicy", "Bypass", "-File", ('"' + $LaunchScript + '"'), "-ProfileId", $ProfileId)
            if (-not $updMods) { $launchArgs += "-SkipModUpdates" }
            Start-Process -FilePath "powershell.exe" -ArgumentList $launchArgs -WorkingDirectory $RootDir
            $script:LastPortalSyncAttemptByProfile[$ProfileId] = (Get-Date).AddMinutes(-5)
            $script:LastPortalStateCheckAtByProfile[$ProfileId] = (Get-Date).AddMinutes(-5)
            [void]$script:LastPortalSnapshotHashByProfile.Remove($ProfileId)

            $mActPrefix = if ($ForceImmediate) { "Manual Maintenance" } else { "Scheduled Maintenance" }
            $mBkTxt = if ($Auto.maintBackupBeforeRestart) { " + Backup" } else { "" }
            if ($Auto.maintWildDinoWipe) {
                $wipeAt = Get-Date
                $script:PendingPostRestartWipeByProfile[$ProfileId] = $wipeAt
                $autoSave["maintPendingWipeAt"] = $wipeAt.ToString("o")
                Write-AutoSettings -Settings $autoSave
            }

            # 4) ArkManager GitHub self-update (LAST, after ARK server is already launching)
            $managerUpdating = $false
            if ($needManagerUpdate -and $mgrUpdInfo -and (Test-Path -LiteralPath $UpdateManagerScript)) {
                $uArgs = @(
                    "-NoProfile",
                    "-ExecutionPolicy", "Bypass",
                    "-File", ('"' + $UpdateManagerScript + '"'),
                    "-Repo", ('"' + $mgrUpdInfo.repo + '"'),
                    "-Branch", ('"' + $mgrUpdInfo.branch + '"'),
                    "-WaitPid", "$PID",
                    "-Relaunch"
                )
                Start-Process -FilePath "powershell.exe" -ArgumentList $uArgs -WorkingDirectory $RootDir | Out-Null
                $managerUpdating = $true
                $appliedNotes.Add("ArkManager self-update ($($mgrUpdInfo.branch))")
                Write-MgrLog -Category "updates" -Level "info" -ProfileId $ProfileId -Action "Maintenance Manager Self-Update" -Detail "Launched update-manager.ps1 ($($mgrUpdInfo.repo)@$($mgrUpdInfo.branch)) after server relaunch."
            }

            $updDetail = if ($appliedNotes.Count -gt 0) { " | Updates: " + ($appliedNotes -join ", ") } else { "" }
            $warnDetail = if ($warnNotes.Count -gt 0) { " | Warnings: " + ($warnNotes -join "; ") } else { "" }
            $logLevel = if ($warnNotes.Count -gt 0) { "warn" } else { "ok" }

            if ($Auto.maintWildDinoWipe) {
                $script:MaintStatusTextByProfile[$ProfileId] = "Restarted - waiting for server boot to run wild dino wipe"
                Write-MgrLog -Category "maintenance" -Level $logLevel -ProfileId $ProfileId -Action $mActPrefix -Detail "Restart$mBkTxt initiated; wild dino wipe queued for post-boot$updDetail$warnDetail."
                return @{
                    ok              = $true
                    managerUpdating = $managerUpdating
                    message         = "Maintenance restart started$updDetail! Wild dino wipe will run automatically once the server is online." + $(if ($managerUpdating) { " ArkManager UI is updating and restarting..." } else { "" })
                }
            }
            $script:MaintStatusTextByProfile[$ProfileId] = "Last restart completed at " + (Get-Date -Format "HH:mm")
            Write-MgrLog -Category "maintenance" -Level $logLevel -ProfileId $ProfileId -Action $mActPrefix -Detail "Restart$mBkTxt completed$updDetail$warnDetail."
            return @{
                ok              = $true
                managerUpdating = $managerUpdating
                message         = "Scheduled maintenance restart started$updDetail!" + $(if ($managerUpdating) { " ArkManager UI is updating and restarting..." } else { "" })
            }
        }
        else {
            [void](Invoke-ActionBroadcastAndDelay -Cfg $cfg -ActionLabel "Scheduled wild dino wipe" -NowLabel "Refreshing wild dinosaurs across the map..." -ActionKey "dinoWipe")
            try {
                [void][ArkRconClient]::Send("127.0.0.1", $rp, $pw, "DestroyWildDinos")
            }
            catch {
                $script:MaintStatusTextByProfile[$ProfileId] = "Wild dino wipe failed: " + $_.Exception.Message
                Write-MgrLog -Category "maintenance" -Level "error" -ProfileId $ProfileId -Action ($(if ($ForceImmediate) { "Manual Dino Wipe Failed" } else { "Scheduled Dino Wipe Failed" })) -Detail $_.Exception.Message
                return @{ ok = $false; error = $_.Exception.Message }
            }
            $script:MaintStatusTextByProfile[$ProfileId] = "Wild dino wipe completed at " + (Get-Date -Format "HH:mm")
            Write-MgrLog -Category "maintenance" -Level "ok" -ProfileId $ProfileId -Action ($(if ($ForceImmediate) { "Manual Dino Wipe" } else { "Scheduled Dino Wipe" })) -Detail "Executed DestroyWildDinos."
            return @{ ok = $true; message = "Scheduled wild dino wipe completed!" }
        }
    }
    finally {
        if ($savedCtx) { [void](Set-ActiveProfileContext -ProfileId $savedCtx) }
    }
}

function Invoke-PendingAutoStartCheck {
    param([switch]$Force)
    if ($script:PendingAutoStartAfterInstall.Count -eq 0) { return }
    $now = Get-Date
    if (-not $Force -and (($now - $script:LastAutoStartCheckAt).TotalSeconds -lt 3)) { return }
    $script:LastAutoStartCheckAt = $now

    $serverExePath = Join-Path $RootDir "server\ShooterGame\Binaries\Win64\ShooterGameServer.exe"
    $serverExeInstalled = (Test-Path -LiteralPath $serverExePath)
    $act = Get-ArkInstallUpdateActivity -ServerExeInstalled $serverExeInstalled
    if ($act.running) {
        foreach ($p in @($script:PendingAutoStartAfterInstall)) {
            $script:PendingAutoStartSawRunningByProfile[$p] = $true
        }
        return
    }

    $queuedIds = @($script:PendingAutoStartAfterInstall)
    $validLocals = @(Get-LocalProfileIds -RootDir $RootDir)
    $queueChanged = $false
    $savedCtx = $script:CurrentProfileId
    try {
        foreach ($profId in $queuedIds) {
            if ($validLocals -notcontains $profId) {
                [void]$script:PendingAutoStartAfterInstall.Remove($profId)
                $queueChanged = $true
                if ($script:PendingAutoStartSawRunningByProfile.ContainsKey($profId)) {
                    [void]$script:PendingAutoStartSawRunningByProfile.Remove($profId)
                }
                continue
            }

            $saw = ($script:PendingAutoStartSawRunningByProfile.ContainsKey($profId) -and [bool]$script:PendingAutoStartSawRunningByProfile[$profId])
            if (-not $serverExeInstalled) {
                if ($saw) {
                    [void]$script:PendingAutoStartAfterInstall.Remove($profId)
                    $queueChanged = $true
                    [void]$script:PendingAutoStartSawRunningByProfile.Remove($profId)
                    $script:AutoStartNoticeByProfile[$profId] = @{
                        level   = "warn"
                        at      = $now.ToString("o")
                        message = "Install/update ended without ShooterGameServer.exe - auto-start cancelled."
                    }
                    Write-MgrLog -Category "server" -Level "warn" -ProfileId $profId -Action "Auto-Start Cancelled" -Detail "Install/update exited before ShooterGameServer.exe was installed."
                }
                continue
            }

            # Remove from queue before launching to prevent duplicate launches or loops
            [void]$script:PendingAutoStartAfterInstall.Remove($profId)
            $queueChanged = $true
            if ($script:PendingAutoStartSawRunningByProfile.ContainsKey($profId)) {
                [void]$script:PendingAutoStartSawRunningByProfile.Remove($profId)
            }

            if (Get-CurrentServerProc -ProfileId $profId) {
                continue
            }

            $portCheck = Test-ProfilePortConflicts -RootDir $RootDir -ProfileId $profId
            if ($portCheck.hasConflict) {
                $script:AutoStartNoticeByProfile[$profId] = @{
                    level   = "err"
                    at      = $now.ToString("o")
                    message = "Auto-start blocked by port conflict: $($portCheck.message)"
                }
                Write-MgrLog -Category "server" -Level "warn" -ProfileId $profId -Action "Auto-Start Blocked" -Detail "Port conflict: $($portCheck.message)"
                continue
            }

            if (-not (Test-Path -LiteralPath $LaunchScript)) {
                $script:AutoStartNoticeByProfile[$profId] = @{
                    level   = "err"
                    at      = $now.ToString("o")
                    message = "Auto-start failed: launch-server.ps1 not found."
                }
                Write-MgrLog -Category "server" -Level "error" -ProfileId $profId -Action "Auto-Start Failed" -Detail "launch-server.ps1 not found."
                continue
            }

            [void](Set-ActiveProfileContext -ProfileId $profId)
            [void](Sync-ProfileInstance -RootDir $RootDir -ProfileId $profId)
            $script:IntentionalStopByProfile[$profId] = $false
            [void](Write-ProfileMeta -RootDir $RootDir -ProfileId $profId -Meta @{ expectedRunning = $true })
            $script:LastPortalSyncAttemptByProfile[$profId] = $now.AddMinutes(-5)
            $script:LastPortalStateCheckAtByProfile[$profId] = $now.AddMinutes(-5)
            [void]$script:LastPortalSnapshotHashByProfile.Remove($profId)
            Start-Process -FilePath "powershell.exe" -ArgumentList @("-NoProfile", "-ExecutionPolicy", "Bypass", "-File", ('"' + $LaunchScript + '"'), "-ProfileId", $profId) -WorkingDirectory $RootDir
            $script:AutoStartNoticeByProfile[$profId] = @{
                level   = "ok"
                at      = $now.ToString("o")
                message = "Install/update finished - auto-starting server '$profId'!"
            }
            Write-MgrLog -Category "server" -Level "ok" -ProfileId $profId -Action "Auto-Started After Install/Update" -Detail "Install/update finished; automatically launched profile '$profId'."
            Write-Host ("[WATCHDOG {0}] Install/update finished - auto-starting profile '$profId'!" -f $now.ToString("HH:mm:ss")) -ForegroundColor Green
        }
    }
    finally {
        if ($queueChanged) { Save-PendingAutoStartState }
        if ($savedCtx) { [void](Set-ActiveProfileContext -ProfileId $savedCtx) }
    }
}

function Invoke-Watchdog {
    $now = Get-Date
    $script:LastWatchdogHeartbeatAt = $now
    try { Poll-BackgroundWatchdogUpdateChecks } catch { }
    try { Invoke-PendingAutoStartCheck } catch { }
    $savedCtx = $script:CurrentProfileId
    $doFast = (($now - $script:LastFastWatchdogCheck).TotalSeconds -ge 15)
    $doMetrics = (($now - $script:LastMetricsSampleAt).TotalSeconds -ge 30)
    $doHeavy = (($now - $script:LastWatchdogCheck).TotalSeconds -ge 60)
    $isStartupRun = $false
    if ($doFast) { $script:LastFastWatchdogCheck = $now }
    if ($doMetrics) { $script:LastMetricsSampleAt = $now }
    if ($doHeavy) {
        $script:LastWatchdogCheck = $now
        $isStartupRun = (-not $script:StartupUpdateCheckDone)
    }

    foreach ($profId in @(Get-LocalProfileIds -RootDir $RootDir)) {
        try {
            [void](Set-ActiveProfileContext -ProfileId $profId)
            $proc = $null
            if ($doFast -or $doMetrics -or $doHeavy) {
                $proc = Get-CurrentServerProc -ProfileId $profId
            }

            if ($doFast) {
                $autoFast = Read-AutoSettings
                $metaFast = Read-ProfileMeta -RootDir $RootDir -ProfileId $profId
                if ($proc) {
                    $script:WasRunningByProfile[$profId] = $true
                    $cfgP = Read-ConfigBat
                    if ($cfgP["ENABLE_RCON"] -ieq "true") {
                        $prFast = Get-OnlinePlayersViaRcon -Cfg $cfgP
                        if ($prFast.rconOnline) {
                            $pNamesFast = @($prFast.players | ForEach-Object { [string]$_.name })
                            $script:CachedPlayerCountByProfile[$profId] = $pNamesFast.Count
                            if (Get-Command -Name "Update-PlayerActivityHistory" -ErrorAction SilentlyContinue) {
                                Update-PlayerActivityHistory -ProfileId $profId -PlayerNames $pNamesFast
                            }
                            if ($autoFast.autoKickPhantomPlayers -and (Get-Command -Name "Invoke-PhantomPlayerCheck" -ErrorAction SilentlyContinue)) {
                                [void](Invoke-PhantomPlayerCheck -ProfileId $profId -Cfg $cfgP -LogsDir $LogsDir -OnlinePlayers @($prFast.players))
                            }
                        }
                    }
                }
                else {
                    $script:CachedPlayerCountByProfile[$profId] = 0
                    if (Get-Command -Name "Update-PlayerActivityHistory" -ErrorAction SilentlyContinue) {
                        Update-PlayerActivityHistory -ProfileId $profId -PlayerNames @()
                    }
                    $shouldRecover = ($script:WasRunningByProfile[$profId] -or ($isStartupRun -and [bool]$metaFast.expectedRunning))
                    if ($autoFast.crashAutoRestart -and $shouldRecover -and -not $script:IntentionalStopByProfile[$profId]) {
                        $existingLoop = if (Get-Command -Name "Get-ProfileCrashLoopState" -ErrorAction SilentlyContinue) { Get-ProfileCrashLoopState -ProfileId $profId } else { $null }
                        if ($existingLoop -and $existingLoop.paused) {
                            $script:WasRunningByProfile[$profId] = $false
                            continue
                        }
                        $crashReasonOnly = "Server exited unexpectedly."
                        $crashDetail = "Server exited unexpectedly; auto-restarting (24/7 watchdog)."
                        try {
                            if (Get-Command -Name "Save-LastCrashSnapshot" -ErrorAction SilentlyContinue) {
                                $cSnap = Save-LastCrashSnapshot -RootDir $RootDir -ProfileId $profId -LogsDir $LogsDir
                                if ($cSnap -and $cSnap.reason) {
                                    $crashReasonOnly = [string]$cSnap.reason
                                    $crashDetail = "Crash reason: $($cSnap.reason) (auto-restarting)."
                                }
                            }
                        } catch { }
                        $loopRes = $null
                        if (Get-Command -Name "Register-ProfileCrashEvent" -ErrorAction SilentlyContinue) {
                            $loopRes = Register-ProfileCrashEvent -ProfileId $profId -Reason $crashReasonOnly -MaxCrashes 3 -WindowMinutes 10
                        }
                        if ($loopRes -and $loopRes.loopPaused) {
                            $pauseMsg = "Server crashed $($loopRes.count) times within 10 minutes; auto-restart paused until manually resumed. Last reason: $crashReasonOnly"
                            Write-Host ("[WATCHDOG {0}] CRASH-LOOP GUARD PAUSED profile '$profId'!" -f $now.ToString("HH:mm:ss")) -ForegroundColor Red
                            Write-MgrLog -Category "server" -Level "error" -ProfileId $profId -Action "Crash-Loop Guard Paused" -Detail $pauseMsg
                            [void](Write-ProfileMeta -RootDir $RootDir -ProfileId $profId -Meta @{ expectedRunning = $false })
                            $script:WasRunningByProfile[$profId] = $false
                            continue
                        }
                        Write-Host ("[WATCHDOG {0}] Profile '$profId' exited unexpectedly - auto-restarting..." -f $now.ToString("HH:mm:ss")) -ForegroundColor Yellow
                        Write-MgrLog -Category "server" -Level "warn" -ProfileId $profId -Action "Crash Auto-Restart" -Detail $crashDetail
                        $script:IntentionalStopByProfile[$profId] = $false
                        if (Test-Path $LaunchScript) {
                            Start-Process -FilePath "powershell.exe" -ArgumentList @("-NoProfile", "-ExecutionPolicy", "Bypass", "-File", ('"' + $LaunchScript + '"'), "-ProfileId", $profId) -WorkingDirectory $RootDir
                        }
                        $script:WasRunningByProfile[$profId] = $false
                    }
                }
            }

            if ($doMetrics -and (Get-Command -Name "Sample-ProfileMetrics" -ErrorAction SilentlyContinue)) {
                $pCntMet = if ($proc -and $script:CachedPlayerCountByProfile.ContainsKey($profId)) { [int]$script:CachedPlayerCountByProfile[$profId] } else { 0 }
                Sample-ProfileMetrics -ProfileId $profId -Proc $proc -PlayersOnline $pCntMet
            }

            $lastStateCheck = if ($script:LastPortalStateCheckAtByProfile.ContainsKey($profId)) { $script:LastPortalStateCheckAtByProfile[$profId] } else { $now.AddMinutes(-5) }
            if (($now - $lastStateCheck).TotalSeconds -ge 15) {
                $script:LastPortalStateCheckAtByProfile[$profId] = $now
                $ps = Read-PortalSyncSettings
                if ($ps.enabled -and -not [string]::IsNullOrWhiteSpace($ps.portalUrl) -and -not [string]::IsNullOrWhiteSpace($ps.syncSecret)) {
                    try { [void](Invoke-PortalSync) } catch { }
                }
            }

            if ($doHeavy) {
                $auto = Read-AutoSettings
                if ($auto.autoCheckUpdatesEnabled -and $auto.autoCheckUpdatesHours -gt 0) {
                    $needCheck = ($isStartupRun -and $auto.checkUpdatesOnStartup)
                    if (-not $needCheck) {
                        if (-not (Test-Path $UpdateCachePath)) { $needCheck = $true }
                        else {
                            $ageHours = ($now - (Get-Item $UpdateCachePath).LastWriteTime).TotalHours
                            if ($ageHours -ge $auto.autoCheckUpdatesHours) { $needCheck = $true }
                        }
                    }
                    if ($needCheck) {
                        try {
                            if (Get-Command -Name "Start-BackgroundArkUpdateCheck" -ErrorAction SilentlyContinue) {
                                $cfgBg = Read-ConfigBat
                                $bgBranch = if ([string]::IsNullOrWhiteSpace($cfgBg["STEAM_BRANCH"])) { "public" } else { $cfgBg["STEAM_BRANCH"].Trim() }
                                $bgModIds = @(Get-AllConfiguredModIds -Cfg $cfgBg)
                                $bgLocalMods = @{}
                                foreach ($bmid in $bgModIds) {
                                    $bgLocalMods[$bmid] = Get-LocalModMarkerInfo -ModsDir $ModsDir -ModId $bmid
                                }
                                $bgKnown = @{}
                                if ($KnownMods) {
                                    foreach ($kk in @($KnownMods.Keys)) { $bgKnown[$kk] = [string]$KnownMods[$kk] }
                                }
                                [void](Start-BackgroundArkUpdateCheck -Branch $bgBranch -ManifestPath $ManifestPath -ModIds $bgModIds -LocalModMap $bgLocalMods -KnownModsMap $bgKnown -CachePath $UpdateCachePath)
                            } else {
                                [void](Invoke-UpdateCheck)
                            }
                        } catch { }
                    }
                }

                # Check 1: Pending post-restart wild dino wipe (restores persisted timestamp after Manager self-update)
                if (-not $script:PendingPostRestartWipeByProfile.ContainsKey($profId) -and -not [string]::IsNullOrWhiteSpace([string]$auto.maintPendingWipeAt)) {
                    try {
                        $script:PendingPostRestartWipeByProfile[$profId] = [datetime]::Parse([string]$auto.maintPendingWipeAt)
                    }
                    catch {
                        $clrBad = @{}
                        foreach ($k in @($auto.Keys)) { $clrBad[$k] = $auto[$k] }
                        $clrBad["maintPendingWipeAt"] = ""
                        Write-AutoSettings -Settings $clrBad
                    }
                }
                if ($script:PendingPostRestartWipeByProfile.ContainsKey($profId)) {
                    $queuedAt = $script:PendingPostRestartWipeByProfile[$profId]
                    if (($now - $queuedAt).TotalMinutes -gt 30) {
                        $script:PendingPostRestartWipeByProfile.Remove($profId)
                        if (-not [string]::IsNullOrWhiteSpace([string]$auto.maintPendingWipeAt)) {
                            $clrT = @{}
                            foreach ($k in @($auto.Keys)) { $clrT[$k] = $auto[$k] }
                            $clrT["maintPendingWipeAt"] = ""
                            Write-AutoSettings -Settings $clrT
                        }
                        $script:MaintStatusTextByProfile[$profId] = "Pending wild dino wipe timed out (30m)"
                        Write-MgrLog -Category "maintenance" -Level "warn" -ProfileId $profId -Action "Post-Restart Dino Wipe Timeout" -Detail "Timed out after 30 minutes waiting for server boot."
                    }
                    elseif ($proc) {
                        $cfgW = Read-ConfigBat
                        $qPortW = if ($cfgW["QUERY_PORT"] -match '^\d+$') { [int]$cfgW["QUERY_PORT"] } else { 27015 }
                        $stW = Get-ServerReadinessState -ProfileId $profId -Proc $proc -QueryPort $qPortW
                        $upSecW = 0
                        try { $upSecW = ($now - $proc.StartTime).TotalSeconds } catch { }
                        if ($stW -eq "online" -and $upSecW -ge 20 -and $cfgW["ENABLE_RCON"] -ieq "true") {
                            try {
                                [void][ArkRconClient]::Send("127.0.0.1", [int]$cfgW["RCON_PORT"], $cfgW["ADMIN_PASSWORD"], "DestroyWildDinos")
                                if ($auto.actionBroadcastEnabled) {
                                    Send-SafeBroadcast -Cfg $cfgW -Message "Post-restart wild dino refresh complete!"
                                }
                                $script:PendingPostRestartWipeByProfile.Remove($profId)
                                if (-not [string]::IsNullOrWhiteSpace([string]$auto.maintPendingWipeAt)) {
                                    $clrOk = @{}
                                    foreach ($k in @($auto.Keys)) { $clrOk[$k] = $auto[$k] }
                                    $clrOk["maintPendingWipeAt"] = ""
                                    Write-AutoSettings -Settings $clrOk
                                }
                                $script:MaintStatusTextByProfile[$profId] = "Restart + wild dino wipe completed at " + $now.ToString("HH:mm")
                                Write-MgrLog -Category "maintenance" -Level "ok" -ProfileId $profId -Action "Post-Restart Dino Wipe" -Detail "Executed DestroyWildDinos after maintenance restart."
                                Write-Host ("[WATCHDOG {0}] Profile '$profId' post-restart DestroyWildDinos completed." -f $now.ToString("HH:mm:ss")) -ForegroundColor Green
                            }
                            catch { }
                        }
                    }
                }

                # Check 2: Scheduled maintenance (lowest-hour window, player-aware delay)
                if ($auto.maintEnabled -and $proc -and ($auto.maintRestartServer -or $auto.maintWildDinoWipe)) {
                    $win = Test-InMaintenanceWindow -Now $now -StartHHmm $auto.maintWindowStart -EndHHmm $auto.maintWindowEnd
                    $isDue = $true
                    if (-not [string]::IsNullOrWhiteSpace([string]$auto.maintLastRunAt)) {
                        try {
                            $lastDt = [datetime]::Parse([string]$auto.maintLastRunAt)
                            $daysSince = ($now.Date - $lastDt.Date).TotalDays
                            $hoursSince = ($now - $lastDt).TotalHours
                            if ($daysSince -lt $auto.maintIntervalDays -or $hoursSince -lt 12) {
                                $isDue = $false
                            }
                        }
                        catch { }
                    }
                    if ($win.inWindow -and $isDue) {
                        $cfgM = Read-ConfigBat
                        $prM = Get-OnlinePlayersViaRcon -Cfg $cfgM
                        $pCntM = if ($prM.rconOnline) { @($prM.players).Count } else { 0 }
                        if ($auto.maintDelayIfPlayers -and $pCntM -gt 0 -and -not ($auto.maintForceAtWindowEnd -and $win.minsRemaining -le 5)) {
                            $winEndNote = if ($win.exactTime) { "exact time $($auto.maintWindowStart)" } else { "window ends $($auto.maintWindowEnd)" }
                            $prevMaintTxt = [string]$script:MaintStatusTextByProfile[$profId]
                            $script:MaintStatusTextByProfile[$profId] = "Delayed - waiting for $pCntM online player(s) to log off ($winEndNote)"
                            if ($prevMaintTxt -notlike "Delayed*") {
                                Write-MgrLog -Category "maintenance" -Level "warn" -ProfileId $profId -Action "Maintenance Delayed" -Detail "Waiting for $pCntM online player(s) to log off ($winEndNote)."
                            }
                        }
                        else {
                            Write-Host ("[WATCHDOG {0}] Running scheduled maintenance for '$profId'..." -f $now.ToString("HH:mm:ss")) -ForegroundColor Cyan
                            try {
                                $mRes = Invoke-ProfileMaintenance -ProfileId $profId -Auto $auto
                                if ($mRes -and $mRes.managerUpdating) {
                                    $script:Running = $false
                                    break
                                }
                            } catch { }
                        }
                    }
                    elseif (-not $win.inWindow -and ($script:MaintStatusTextByProfile[$profId] -like "Delayed*")) {
                        $script:MaintStatusTextByProfile[$profId] = "Idle (window passed)"
                    }
                }
            }
        }
        catch { }
    }
    if ($savedCtx) { [void](Set-ActiveProfileContext -ProfileId $savedCtx) }
    if ($doHeavy) {
        $mgrAuto = Read-AutoSettings
        if ($mgrAuto.autoCheckUpdatesEnabled -and $mgrAuto.autoCheckUpdatesHours -gt 0) {
            $needMgrCheck = ($isStartupRun -and $mgrAuto.checkUpdatesOnStartup)
            if (-not $needMgrCheck) {
                if (-not (Test-Path -LiteralPath $ManagerUpdateCachePath)) { $needMgrCheck = $true }
                else {
                    $ageHoursMgr = ($now - (Get-Item -LiteralPath $ManagerUpdateCachePath).LastWriteTime).TotalHours
                    if ($ageHoursMgr -ge $mgrAuto.autoCheckUpdatesHours) { $needMgrCheck = $true }
                }
            }
            if ($needMgrCheck) {
                try {
                    if (Get-Command -Name "Start-BackgroundManagerUpdateCheck" -ErrorAction SilentlyContinue) {
                        $bgRepoInfo = Get-ManagerRepoInfo
                        [void](Start-BackgroundManagerUpdateCheck -RepoInfo $bgRepoInfo -CachePath $ManagerUpdateCachePath)
                    } else {
                        [void](Invoke-ManagerUpdateCheck)
                    }
                } catch { }
            }
        }
        $script:StartupUpdateCheckDone = $true
    }
    if (Get-Command -Name "Invoke-RemoteRelayTick" -ErrorAction SilentlyContinue) {
        try { Invoke-RemoteRelayTick } catch { }
    }
}

$Port = 8787
$Prefix = "http://localhost:$Port/"
$Listener = New-Object System.Net.HttpListener
$Listener.Prefixes.Add($Prefix)
$Listener.Start()
if (Get-Command -Name "Invoke-PruneManagerActivityLog" -ErrorAction SilentlyContinue) {
    [void](Invoke-PruneManagerActivityLog -RootDir $RootDir)
}
if (Get-Command -Name "Invoke-BackupTempSweep" -ErrorAction SilentlyContinue) {
    try {
        $swRes = Invoke-BackupTempSweep -RootDir $RootDir -OlderThanMinutes 60
        if ($swRes -and $swRes.removedCount -gt 0) {
            Write-MgrLog -Category "backups" -Level "info" -Action "Temp Folder Sweep" -Detail "Cleaned $($swRes.removedCount) orphaned temp folder(s), freeing $($swRes.freedMB) MB."
        }
    } catch { }
}
try {
    $stHydrate = Read-ManagerState -RootDir $RootDir
    $validLocalsHyd = @(Get-LocalProfileIds -RootDir $RootDir)
    $hydratedAny = $false
    foreach ($hp in @($stHydrate.pendingAutoStartProfiles)) {
        $hpClean = Sanitize-ProfileId -Value ([string]$hp) -Fallback ""
        if ($hpClean -and ($validLocalsHyd -contains $hpClean)) {
            [void]$script:PendingAutoStartAfterInstall.Add($hpClean)
            $hydratedAny = $true
        }
    }
    if ($hydratedAny) {
        $srvExeHyd = (Test-Path -LiteralPath (Join-Path $RootDir "server\ShooterGame\Binaries\Win64\ShooterGameServer.exe"))
        $actHyd = Get-ArkInstallUpdateActivity -ServerExeInstalled $srvExeHyd
        if ($actHyd.running) {
            foreach ($hp in @($script:PendingAutoStartAfterInstall)) {
                $script:PendingAutoStartSawRunningByProfile[$hp] = $true
            }
        }
        Write-MgrLog -Category "system" -Level "info" -Action "Auto-Start Queue Restored" -Detail ("Restored pending auto-start profile(s): " + ((@($script:PendingAutoStartAfterInstall)) -join ", "))
    }
}
catch { }
Write-MgrLog -Category "system" -Level "ok" -Action "Manager Started" -Detail "ARK Server Manager UI listening on $Prefix (localhost-only; active profile: $($script:CurrentProfileId))."

if ($AutoStartServers) {
    try {
        $stBoot = Read-ManagerState -RootDir $RootDir
        $bootIds = @($stBoot.bootAutoStartProfiles | Where-Object { -not [string]::IsNullOrWhiteSpace([string]$_) })
        foreach ($bp in $bootIds) {
            $bpClean = Sanitize-ProfileId -Value ([string]$bp) -Fallback ""
            if (-not $bpClean) { continue }
            if (-not (Get-ProfileServerProcess -RootDir $RootDir -ProfileId $bpClean) -and (Test-Path -LiteralPath $LaunchScript)) {
                [void](Sync-ProfileInstance -RootDir $RootDir -ProfileId $bpClean)
                $script:IntentionalStopByProfile[$bpClean] = $false
                [void](Write-ProfileMeta -RootDir $RootDir -ProfileId $bpClean -Meta @{ expectedRunning = $true })
                Start-Process -FilePath "powershell.exe" -ArgumentList @("-NoProfile", "-ExecutionPolicy", "Bypass", "-File", ('"' + $LaunchScript + '"'), "-ProfileId", $bpClean) -WorkingDirectory $RootDir
                Write-MgrLog -Category "server" -Level "ok" -ProfileId $bpClean -Action "Boot Auto-Start" -Detail "Auto-started server profile '$bpClean' on Windows logon."
            }
        }
    } catch {
        Write-MgrLog -Category "system" -Level "error" -Action "Boot Auto-Start Error" -Detail $_.Exception.Message
    }
}

Write-Host "============================================================" -ForegroundColor Cyan
Write-Host "  ARK Server Manager UI v2 running at $Prefix" -ForegroundColor Green
Write-Host "  Keep this window open while using the web dashboard." -ForegroundColor Gray
Write-Host "  Close this window (or press Ctrl+C) to stop the UI only." -ForegroundColor Gray
Write-Host "============================================================" -ForegroundColor Cyan

$Running = $true
$Pending = $null

while ($Running -and $Listener.IsListening) {
    try { Invoke-Watchdog } catch { }

    if ($null -eq $Pending) {
        try {
            $Pending = $Listener.BeginGetContext($null, $null)
        }
        catch { break }
    }

    $signaled = $Pending.AsyncWaitHandle.WaitOne(2000)
    if (-not $signaled) {
        continue
    }

    $ctx = $null
    try {
        $ctx = $Listener.EndGetContext($Pending)
        $Pending = $null
    }
    catch {
        $Pending = $null
        continue
    }

    $req = $ctx.Request
    $res = $ctx.Response
    if (-not $req.IsLocal) {
        try {
            Send-Json -Response $res -Data @{ ok = $false; error = "Access denied: ArkManager is locked to localhost (127.0.0.1) only." } -StatusCode 403
        } catch {
            try { $res.Close() } catch { }
        }
        continue
    }
    $path = $req.Url.AbsolutePath.TrimEnd('/')
    if ($path -eq "") { $path = "/" }
    $method = $req.HttpMethod.ToUpperInvariant()

    # Cross-origin (CSRF) protection for state-changing localhost requests
    if ($method -notin @("GET", "HEAD", "OPTIONS")) {
        $csrfBlocked = $false
        foreach ($hdrName in @("Origin", "Referer")) {
            $hdrVal = [string]$req.Headers[$hdrName]
            if ([string]::IsNullOrWhiteSpace($hdrVal)) { continue }
            try {
                $u = [uri]$hdrVal
                if (($u.Host -notin @("localhost", "127.0.0.1", "[::1]")) -or ($u.Port -ne $Port)) {
                    $csrfBlocked = $true
                    break
                }
            } catch {
                $csrfBlocked = $true
                break
            }
        }
        if ($csrfBlocked) {
            try {
                Send-Json -Response $res -Data @{ ok = $false; error = "Blocked cross-origin request." } -StatusCode 403
            } catch {
                try { $res.Close() } catch { }
            }
            continue
        }
    }

    # Bind request context to ?profile=<id> or activeProfileId
    $reqProfId = if ($req.QueryString["profile"]) { [string]$req.QueryString["profile"] } else { Get-ActiveProfileId -RootDir $RootDir }
    [void](Set-ActiveProfileContext -ProfileId $reqProfId)

    try {
        if ($method -eq "GET" -and $path -eq "/") {
            if (Test-Path $IndexHtml) {
                $html = [System.IO.File]::ReadAllText($IndexHtml, [System.Text.Encoding]::UTF8)
                try {
                    if (@(Get-LocalProfileIds -RootDir $RootDir).Count -eq 0) {
                        $html = $html.Replace('<div class="onboard-gate" id="onboardingWelcomeGate">', '<div class="onboard-gate open" id="onboardingWelcomeGate">')
                    }
                }
                catch { }
                Send-Text -Response $res -Text $html -ContentType "text/html; charset=utf-8"
            }
            else {
                Send-Text -Response $res -Text "manager/index.html not found" -StatusCode 404
            }
            continue
        }

        if ($method -eq "GET" -and $path -eq "/styles.css") {
            $stylesPath = Join-Path $ScriptDir "styles.css"
            if (Test-Path -LiteralPath $stylesPath) {
                $css = [System.IO.File]::ReadAllText($stylesPath, [System.Text.Encoding]::UTF8)
                Send-Text -Response $res -Text $css -ContentType "text/css; charset=utf-8"
            }
            else {
                Send-Text -Response $res -Text "manager/styles.css not found" -StatusCode 404
            }
            continue
        }

        if ($method -eq "GET" -and $path -match '^/js/([A-Za-z0-9._-]+\.js)$') {
            $jsFile = Join-Path $ScriptDir ("js\" + $Matches[1])
            if (Test-Path -LiteralPath $jsFile) {
                $js = [System.IO.File]::ReadAllText($jsFile, [System.Text.Encoding]::UTF8)
                Send-Text -Response $res -Text $js -ContentType "application/javascript; charset=utf-8"
            }
            else {
                Send-Text -Response $res -Text "JS asset not found" -StatusCode 404
            }
            continue
        }

        if ($method -eq "GET" -and $path -eq "/ark-ini-schema.js") {
            if (Test-Path $ArkIniSchemaJs) {
                $js = [System.IO.File]::ReadAllText($ArkIniSchemaJs, [System.Text.Encoding]::UTF8)
                Send-Text -Response $res -Text $js -ContentType "application/javascript; charset=utf-8"
            }
            else {
                Send-Text -Response $res -Text "manager/ark-ini-schema.js not found" -StatusCode 404
            }
            continue
        }

        if ($method -eq "GET" -and $path -eq "/icon.png") {
            if (Test-Path $IconPng) {
                $iconBytes = [System.IO.File]::ReadAllBytes($IconPng)
                $res.StatusCode = 200
                $res.ContentType = "image/png"
                $res.ContentLength64 = $iconBytes.Length
                $res.Headers.Add("Cache-Control", "public, max-age=86400")
                $res.OutputStream.Write($iconBytes, 0, $iconBytes.Length)
                $res.Close()
            }
            else {
                Send-Text -Response $res -Text "manager/icon.png not found" -StatusCode 404
            }
            continue
        }

        if ($method -eq "GET" -and $path -eq "/favicon.ico") {
            if (Test-Path $FaviconIco) {
                $icoBytes = [System.IO.File]::ReadAllBytes($FaviconIco)
                $res.StatusCode = 200
                $res.ContentType = "image/x-icon"
                $res.ContentLength64 = $icoBytes.Length
                $res.Headers.Add("Cache-Control", "public, max-age=86400")
                $res.OutputStream.Write($icoBytes, 0, $icoBytes.Length)
                $res.Close()
            }
            else {
                Send-Text -Response $res -Text "manager/favicon.ico not found" -StatusCode 404
            }
            continue
        }

        if ($method -eq "GET" -and $path -match '^/maps/([a-z0-9-]+\.(jpg|json))$') {
            $mf = Join-Path $MapsDir $Matches[1]
            if (Test-Path $mf) {
                $ext = $Matches[2]
                $bytes = [System.IO.File]::ReadAllBytes($mf)
                $res.StatusCode = 200
                $res.ContentType = if ($ext -eq "jpg") { "image/jpeg" } else { "application/json; charset=utf-8" }
                $res.ContentLength64 = $bytes.Length
                $res.Headers.Add("Cache-Control", "public, max-age=86400")
                $res.OutputStream.Write($bytes, 0, $bytes.Length)
                $res.Close()
            }
            else {
                Send-Text -Response $res -Text "Map asset not found" -StatusCode 404
            }
            continue
        }

        if ($method -eq "GET" -and $path -eq "/api/health") {
            Send-Json -Response $res -Data @{ ok = $true; port = $Port; version = 2 }
            continue
        }

function Get-ArkInstallUpdateActivity {
    param([bool]$ServerExeInstalled)
    $running = $false
    try {
        $alive = [System.Collections.Generic.List[int]]::new()
        foreach ($trackedPid in @($script:ActiveInstallUpdatePids)) {
            if ($trackedPid -le 0) { continue }
            if (Get-Process -Id $trackedPid -ErrorAction SilentlyContinue) {
                $alive.Add([int]$trackedPid)
                $running = $true
            }
        }
        $script:ActiveInstallUpdatePids = $alive
    }
    catch { }

    if (-not $running) {
        try {
            if (Get-Process -Name "cmd" -ErrorAction SilentlyContinue) {
                $cmds = @(Get-CimInstance Win32_Process -Filter "Name='cmd.exe'" -ErrorAction SilentlyContinue)
                foreach ($cp in $cmds) {
                    if (([string]$cp.CommandLine).ToLowerInvariant().Contains("install-or-update.bat")) {
                        $running = $true
                        break
                    }
                }
            }
        }
        catch { }
    }

    if (-not $running) {
        try {
            if (Get-Process -Name "steamcmd" -ErrorAction SilentlyContinue) {
                $scProcs = @(Get-CimInstance Win32_Process -Filter "Name='steamcmd.exe'" -ErrorAction Stop)
                foreach ($sp in $scProcs) {
                    $cmdLower = ([string]$sp.CommandLine).ToLowerInvariant()
                    $exeLower = ([string]$sp.ExecutablePath).ToLowerInvariant()
                    $hasAppUpdate = $cmdLower.Contains("app_update")
                    # Skip Workshop mod downloads started by launch-server.ps1 (which starts the server itself when done)
                    if (-not $hasAppUpdate -and ($cmdLower.Contains("workshop_download_item") -or $exeLower.Contains("thirdparty\steamcmd"))) {
                        continue
                    }
                    $running = $true
                    break
                }
            }
        }
        catch {
            if (Get-Process -Name "steamcmd" -ErrorAction SilentlyContinue) {
                $running = $true
            }
        }
    }

    return @{
        running = $running
        mode    = $(if ($ServerExeInstalled) { "update" } else { "install" })
    }
}

function Get-ArkInstallProgress {
    param(
        [string]$RootDir,
        [bool]$SteamCmdInstalled,
        [bool]$ServerExeInstalled,
        [bool]$InstallRunning
    )
    $mode = if ($ServerExeInstalled) { "update" } else { "install" }
    if (-not $InstallRunning) {
        $ready = ($SteamCmdInstalled -and $ServerExeInstalled)
        return @{
            running      = $false
            mode         = $mode
            stage        = $(if ($ready) { "ready" } else { "idle" })
            stageLabel   = $(if ($ready) { "Installed & Ready" } else { "Not installed" })
            percent      = $(if ($ready) { 100 } else { 0 })
            downloadedGB = $null
            totalGB      = $null
            detail       = ""
        }
    }
    if (-not $SteamCmdInstalled) {
        return @{
            running      = $true
            mode         = $mode
            stage        = "downloading_steamcmd"
            stageLabel   = "Downloading & extracting SteamCMD..."
            percent      = $null
            downloadedGB = $null
            totalGB      = $null
            detail       = "Fetching steamcmd.zip..."
        }
    }

    $manifestPath = Join-Path $RootDir "server\steamapps\appmanifest_376030.acf"
    [int64]$bytesToDownload = 0
    [int64]$bytesDownloaded = 0
    [int64]$bytesToStage = 0
    [int64]$bytesStaged = 0
    if (Test-Path -LiteralPath $manifestPath) {
        try {
            $acfText = [System.IO.File]::ReadAllText($manifestPath, [System.Text.Encoding]::UTF8)
            if ($acfText -match '"BytesToDownload"\s+"(\d+)"') { $bytesToDownload = [int64]$Matches[1] }
            if ($acfText -match '"BytesDownloaded"\s+"(\d+)"') { $bytesDownloaded = [int64]$Matches[1] }
            if ($acfText -match '"BytesToStage"\s+"(\d+)"') { $bytesToStage = [int64]$Matches[1] }
            if ($acfText -match '"BytesStaged"\s+"(\d+)"') { $bytesStaged = [int64]$Matches[1] }
        }
        catch { }
    }

    if ($bytesToDownload -gt 0 -and $bytesDownloaded -lt $bytesToDownload) {
        $pct = [math]::Min(99, [math]::Round(($bytesDownloaded / $bytesToDownload) * 100, 1))
        $dlGB = [math]::Round($bytesDownloaded / 1GB, 2)
        $totGB = [math]::Round($bytesToDownload / 1GB, 2)
        return @{
            running      = $true
            mode         = $mode
            stage        = $(if ($ServerExeInstalled) { "updating_ark" } else { "downloading_ark" })
            stageLabel   = $(if ($ServerExeInstalled) { "Updating ARK Dedicated Server (App 376030)..." } else { "Downloading ARK Dedicated Server (App 376030)..." })
            percent      = $pct
            downloadedGB = $dlGB
            totalGB      = $totGB
            detail       = "$dlGB / $totGB GB ($pct%)"
        }
    }
    elseif ($bytesToStage -gt 0 -and $bytesStaged -lt $bytesToStage) {
        $pct = [math]::Min(99, [math]::Round(($bytesStaged / $bytesToStage) * 100, 1))
        $stGB = [math]::Round($bytesStaged / 1GB, 2)
        $totStGB = [math]::Round($bytesToStage / 1GB, 2)
        return @{
            running      = $true
            mode         = $mode
            stage        = "staging_ark"
            stageLabel   = $(if ($ServerExeInstalled) { "Unpacking & verifying ARK Server update..." } else { "Unpacking & verifying ARK Server files..." })
            percent      = $pct
            downloadedGB = $stGB
            totalGB      = $totStGB
            detail       = "Verifying $stGB / $totStGB GB ($pct%)"
        }
    }
    elseif ($ServerExeInstalled) {
        return @{
            running      = $true
            mode         = $mode
            stage        = "finalizing"
            stageLabel   = "Validating ARK Server update files..."
            percent      = $null
            downloadedGB = $null
            totalGB      = $null
            detail       = "SteamCMD active - checking & validating App 376030..."
        }
    }

    return @{
        running      = $true
        mode         = $mode
        stage        = "preparing_ark"
        stageLabel   = "SteamCMD active - preparing ARK Server download (~30 GB)..."
        percent      = $null
        downloadedGB = $null
        totalGB      = $null
        detail       = "Connecting to Steam & allocating disk space..."
    }
}

function Invoke-UpnpPortForward {
    param(
        [int]$GamePort,
        [int]$QueryPort,
        [string]$ProfileId = ""
    )
    $mapped = [System.Collections.Generic.List[string]]::new()
    try {
        $localIp = Get-LocalIp
        if ([string]::IsNullOrWhiteSpace($localIp)) {
            return @{ ok = $false; supported = $false; mapped = @(); message = "Could not detect local LAN IPv4 address for UPnP." }
        }
        $upnp = New-Object -ComObject HNetCfg.NATUPnP
        if ($null -eq $upnp) {
            return @{ ok = $false; supported = $false; mapped = @(); message = "UPnP COM interface is unavailable on this system." }
        }
        $mappings = $upnp.StaticPortMappingCollection
        if ($null -eq $mappings) {
            Write-MgrLog -Category "network" -Level "warn" -ProfileId $ProfileId -Action "UPnP Unavailable" -Detail "Router UPnP is unavailable or disabled."
            return @{ ok = $false; supported = $false; mapped = @(); message = "Router UPnP is unavailable or disabled. Forward UDP $GamePort-$($GamePort + 1) and $QueryPort manually in your router if needed." }
        }
        $tag = if ([string]::IsNullOrWhiteSpace($ProfileId)) { "default" } else { $ProfileId }
        $portsToMap = @(
            @{ port = $GamePort; desc = "ARK Server Game ($tag)" },
            @{ port = ($GamePort + 1); desc = "ARK Server Raw ($tag)" },
            @{ port = $QueryPort; desc = "ARK Server Query ($tag)" }
        )
        foreach ($pm in $portsToMap) {
            $pNum = [int]$pm.port
            if ($pNum -le 0) { continue }
            try {
                [void]$mappings.Remove($pNum, "UDP")
            } catch { }
            try {
                [void]$mappings.Add($pNum, "UDP", $pNum, $localIp, $true, [string]$pm.desc)
                $mapped.Add("UDP $pNum")
            }
            catch {
                # Continue attempting remaining ports
            }
        }
        if ($mapped.Count -gt 0) {
            $msg = "UPnP forwarded " + ($mapped -join ", ") + " to $localIp."
            Write-MgrLog -Category "network" -Level "ok" -ProfileId $ProfileId -Action "UPnP Port-Forward" -Detail $msg
            return @{ ok = $true; supported = $true; mapped = @($mapped); localIp = $localIp; message = $msg }
        }
        $failMsg = "Router did not accept UPnP port mappings. Forward UDP $GamePort-$($GamePort + 1) and $QueryPort manually if needed."
        Write-MgrLog -Category "network" -Level "warn" -ProfileId $ProfileId -Action "UPnP Failed" -Detail $failMsg
        return @{ ok = $false; supported = $true; mapped = @(); localIp = $localIp; message = $failMsg }
    }
    catch {
        $errMsg = "UPnP port forwarding skipped: $($_.Exception.Message)"
        Write-MgrLog -Category "network" -Level "warn" -ProfileId $ProfileId -Action "UPnP Skipped" -Detail $errMsg
        return @{ ok = $false; supported = $false; mapped = @(); message = $errMsg }
    }
}

function Invoke-ApplyProfileFirewall {
    param([string]$ProfileId)
    $fwScript = Join-Path $ScriptsDir "setup-firewall.ps1"
    if (-not (Test-Path -LiteralPath $fwScript)) {
        return @{ ok = $false; message = "scripts/setup-firewall.ps1 not found." }
    }
    try {
        $pFw = Get-ProfilePaths -RootDir $RootDir -ProfileId $ProfileId
        $cfgFw = Read-ProfileConfigBatMap -ConfigBatPath $pFw.ConfigBat
        $gp = if ($cfgFw["GAME_PORT"] -match '^\d+$') { [int]$cfgFw["GAME_PORT"] } else { 7777 }
        $qp = if ($cfgFw["QUERY_PORT"] -match '^\d+$') { [int]$cfgFw["QUERY_PORT"] } else { 27015 }
        $rp = if ($cfgFw["RCON_PORT"] -match '^\d+$') { [int]$cfgFw["RCON_PORT"] } else { 27020 }
        $er = ($cfgFw["ENABLE_RCON"] -ine "false")

        $isAdmin = ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
        if ($isAdmin) {
            & $fwScript -GamePort $gp -QueryPort $qp -RconPort $rp -EnableRcon:$er -IncludeTailscale | Out-Null
            $script:CachedFwPorts = $null
            Write-MgrLog -Category "network" -Level "ok" -ProfileId $ProfileId -Action "Firewall Rules Applied" -Detail "Added inbound Windows Firewall rules (UDP $gp-$($gp+1), $qp; RCON=${er}:$rp; Tailscale 41641)."
            return @{ ok = $true; message = "Windows Firewall rules added for ports UDP $gp-$($gp+1), $qp" + $(if ($er) { " & TCP $rp" } else { "" }) + " (+ Tailscale 41641)." }
        }
        else {
            $argList = @(
                "-NoProfile", "-ExecutionPolicy", "Bypass",
                "-File", ('"' + $fwScript + '"'),
                "-GamePort", "$gp",
                "-QueryPort", "$qp",
                "-RconPort", "$rp",
                "-EnableRcon", $(if ($er) { '$true' } else { '$false' }),
                "-IncludeTailscale"
            )
            $proc = Start-Process -FilePath "powershell.exe" -ArgumentList $argList -Verb RunAs -Wait -PassThru -WorkingDirectory $RootDir
            $script:CachedFwPorts = $null
            if ($proc -and $proc.ExitCode -eq 0) {
                Write-MgrLog -Category "network" -Level "ok" -ProfileId $ProfileId -Action "Firewall Rules Applied" -Detail "Added inbound Windows Firewall rules via UAC (UDP $gp-$($gp+1), $qp; RCON=${er}:$rp; Tailscale 41641)."
                return @{ ok = $true; message = "Windows Firewall rules added!" }
            }
            return @{ ok = $false; message = "Firewall setup exited with code $($proc.ExitCode)." }
        }
    }
    catch {
        return @{ ok = $false; message = "Firewall UAC canceled or failed: $($_.Exception.Message)" }
    }
}

function Get-OnboardingStatus {
    param(
        [switch]$FreshFirewall,
        [hashtable]$NetworkDiag = $null
    )
    if ($FreshFirewall) { $script:CachedFwPorts = $null }

    $driveLetter = "C"
    try {
        $rootQual = [System.IO.Path]::GetPathRoot($RootDir)
        if ($rootQual -match '^([A-Za-z]):') { $driveLetter = $Matches[1] }
    }
    catch { }
    $disk = Get-PSDrive -Name $driveLetter -ErrorAction SilentlyContinue
    $diskFreeGB = if ($disk) { [math]::Round($disk.Free / 1GB, 1) } else { 0 }
    $diskOk = ($diskFreeGB -ge 45)

    $steamCmdExe = Join-Path $RootDir "steamcmd\steamcmd.exe"
    $serverExe = Join-Path $RootDir "server\ShooterGame\Binaries\Win64\ShooterGameServer.exe"
    $thirdPartySc = Join-Path $RootDir "server\Engine\Binaries\ThirdParty\SteamCMD\Win64\steamcmd.exe"

    $steamCmdInstalled = (Test-Path -LiteralPath $steamCmdExe)
    $serverExeInstalled = (Test-Path -LiteralPath $serverExe)
    $thirdPartySteamCmdOk = (Test-Path -LiteralPath $thirdPartySc)

    $act = Get-ArkInstallUpdateActivity -ServerExeInstalled $serverExeInstalled
    $installRunning = [bool]$act.running

    $st = Read-ManagerState -RootDir $RootDir
    $locals = @(Get-LocalProfileIds -RootDir $RootDir)
    $profileCount = $locals.Count
    $hasProfiles = ($profileCount -gt 0)

    # Skip cold NetSecurity firewall query on fresh 0-profile launch (unless explicitly requested)
    if (-not $hasProfiles -and -not $FreshFirewall) {
        $fwOk = $false
        $fwUnknown = $true
    }
    else {
        $fw7777 = Test-FirewallPortCovered -Port 7777 -Protocol "UDP"
        $fw7778 = Test-FirewallPortCovered -Port 7778 -Protocol "UDP"
        $fw27015 = Test-FirewallPortCovered -Port 27015 -Protocol "UDP"
        $fwOk = ($fw7777 -eq $true -and $fw7778 -eq $true -and $fw27015 -eq $true)
        $fwUnknown = ($null -eq $fw7777 -or $null -eq $fw27015)
    }
    $steamCmdSkipped = [bool]$st.steamCmdSkipped
    $serverInstallSkipped = [bool]$st.serverInstallSkipped
    $firewallSkipped = [bool]$st.firewallSkipped
    $prereqsMet = $true
    $dashboardAlert = (-not $diskOk -or -not $steamCmdInstalled -or -not $serverExeInstalled)

    # Mode-aware network alert (suppressed in VPN and LAN modes)
    $configuredNetMode = "auto"
    $effectiveNetMode = "public"
    if ($null -ne $NetworkDiag) {
        if ($NetworkDiag.config -and $NetworkDiag.config.networkMode) {
            $configuredNetMode = ([string]$NetworkDiag.config.networkMode).ToLowerInvariant()
        }
        if ($NetworkDiag.resolved -and $NetworkDiag.resolved.effectiveMode) {
            $effectiveNetMode = ([string]$NetworkDiag.resolved.effectiveMode).ToLowerInvariant()
        }
    }
    elseif ($hasProfiles -and $script:CurrentProfileId) {
        try {
            $activeMetaOb = Read-ProfileMeta -RootDir $RootDir -ProfileId $script:CurrentProfileId
            if ($activeMetaOb -and $activeMetaOb.networkMode) {
                $configuredNetMode = ([string]$activeMetaOb.networkMode).ToLowerInvariant()
            }
            $effectiveNetMode = if ($configuredNetMode -in @("vpn", "lan", "public")) { $configuredNetMode } else { "public" }
        }
        catch { }
    }

    $needsPublicAccess = ($effectiveNetMode -eq "public")
    $portForwardFailed = $false
    $portForwardDetail = ""
    if ($needsPublicAccess -and $null -ne $NetworkDiag -and $NetworkDiag.verification -and $NetworkDiag.verification.checks) {
        foreach ($chk in @($NetworkDiag.verification.checks)) {
            if ($chk.label -like "External Port Forward Test*" -and $chk.status -eq "err") {
                $portForwardFailed = $true
                $portForwardDetail = [string]$chk.detail
                break
            }
        }
    }

    $networkAlert = $false
    $networkAlertReason = "none"
    $networkAlertDetail = ""
    if ($needsPublicAccess) {
        if (-not $fwOk) {
            $networkAlert = $true
            $networkAlertReason = "firewall_missing"
            $networkAlertDetail = if ($fwUnknown) {
                "Run as Administrator to verify/add Windows Firewall rules (UDP 7777-7778, 27015 & TCP 27020), or switch Player Connection Mode to VPN or LAN."
            } else {
                "Ports UDP 7777-7778, 27015 & TCP 27020 are not allowed yet. Add Firewall Rules below, or switch Player Connection Mode to VPN or LAN."
            }
        }
        elseif ($portForwardFailed) {
            $networkAlert = $true
            $networkAlertReason = "port_forward_failed"
            $networkAlertDetail = if ($portForwardDetail) {
                $portForwardDetail
            } else {
                "External Steam Master check could not reach your Public IP. Forward the ARK ports in your router, or switch Player Connection Mode to VPN or LAN."
            }
        }
    }

    $installProgress = Get-ArkInstallProgress -RootDir $RootDir -SteamCmdInstalled $steamCmdInstalled -ServerExeInstalled $serverExeInstalled -InstallRunning $installRunning
    $needsWelcome = (-not $hasProfiles)

    $activeAutoStartNotice = if (-not [string]::IsNullOrWhiteSpace($script:CurrentProfileId) -and $script:AutoStartNoticeByProfile.ContainsKey($script:CurrentProfileId)) { $script:AutoStartNoticeByProfile[$script:CurrentProfileId] } else { $null }
    return @{
        driveLetter                   = $driveLetter
        diskFreeGB                    = $diskFreeGB
        diskOk                        = $diskOk
        steamCmdInstalled             = $steamCmdInstalled
        steamCmdSkipped               = $steamCmdSkipped
        serverExeInstalled            = $serverExeInstalled
        serverInstallSkipped          = $serverInstallSkipped
        thirdPartySteamCmdOk          = $thirdPartySteamCmdOk
        installRunning                = $installRunning
        installMode                   = $act.mode
        installProgress               = $installProgress
        autoStartAfterInstall         = ($hasProfiles -and -not [string]::IsNullOrWhiteSpace($script:CurrentProfileId) -and $script:PendingAutoStartAfterInstall.Contains($script:CurrentProfileId))
        autoStartAfterInstallProfiles = @($script:PendingAutoStartAfterInstall)
        autoStartNotice               = $activeAutoStartNotice
        firewallOk           = $fwOk
        firewallUnknown      = $fwUnknown
        firewallSkipped      = $firewallSkipped
        prereqsMet           = $prereqsMet
        dashboardAlert       = $dashboardAlert
        networkMode          = $configuredNetMode
        effectiveNetworkMode = $effectiveNetMode
        needsPublicAccess    = $needsPublicAccess
        networkAlert         = $networkAlert
        networkAlertReason   = $networkAlertReason
        networkAlertDetail   = $networkAlertDetail
        profileCount         = $profileCount
        hasProfiles          = $hasProfiles
        needsWelcome         = $needsWelcome
        tourActive           = [bool]$st.tourActive
        tourStep             = [int]$st.tourStep
        tourCompleted        = [bool]$st.tourCompleted
    }
}

# --- Status ---
        if ($method -eq "GET" -and $path -eq "/api/status") {
            $onboard = Get-OnboardingStatus
            $allSummary = Get-AllProfilesSummary
            $hasProfiles = ($allSummary.profiles.Count -gt 0)
            $disk = Get-PSDrive -Name $onboard.driveLetter -ErrorAction SilentlyContinue

            if (-not $hasProfiles) {
                Send-Json -Response $res -Data @{
                    ok                = $true
                    hasProfiles       = $false
                    onboarding        = $onboard
                    activeProfileId   = ""
                    activeProfileMeta = $null
                    allProfiles       = @()
                    totalRunningCount = 0
                    totalRunningRamMB = 0
                    connection        = @{
                        configuredMode = "auto"
                        effectiveMode  = "auto"
                        label          = "Auto-Detect"
                        joinIp         = ""
                        joinAddress    = ""
                        consoleCmd     = ""
                        note           = "Create your first server profile to configure networking."
                        verifiedStatus = "warn"
                        verifiedSummary = "No server profiles yet"
                    }
                    server            = @{
                        running       = $false
                        state         = "offline"
                        ready         = $false
                        pid           = $null
                        ramMB         = 0
                        uptime        = $null
                        startTime     = $null
                        priority      = $null
                        playersOnline = 0
                    }
                    host              = @{
                        ramFreeGB            = 0
                        ramTotalGB           = 0
                        ramUsedGB            = 0
                        diskFreeGB           = if ($disk) { [math]::Round($disk.Free / 1GB, 1) } else { 0 }
                        localIp              = (Get-LocalIp)
                        publicIp             = $null
                        tailscalePeersOnline = 0
                    }
                    config            = @{
                        sessionName               = "No Server Yet"
                        mapName                   = ""
                        mapModId                  = ""
                        maxPlayers                = "20"
                        gamePort                  = "7777"
                        queryPort                 = "27015"
                        rconPort                  = "27020"
                        rconEnabled               = $true
                        useBattlEye               = $true
                        modCount                  = 0
                        usingDefaultAdminPassword = $false
                    }
                    updates           = $null
                    managerUpdate     = (Read-ManagerUpdateCache)
                    lastSelfUpdate    = (Read-LastSelfUpdate)
                }
                continue
            }

            $os = Get-CimInstance Win32_OperatingSystem

            $activeId = $script:CurrentProfileId
            $activeMeta = Read-ProfileMeta -RootDir $RootDir -ProfileId $activeId
            $proc = Get-CurrentServerProc -ProfileId $activeId
            $cfg = Read-ConfigBat
            $allMods = Get-AllConfiguredModIds -Cfg $cfg

            $uptimeStr = $null; $startTimeStr = $null; $ramMB = 0; $srvPid = $null; $priority = $null; $isRunning = $false
            if ($proc) {
                $isRunning = $true
                $script:WasRunningByProfile[$activeId] = $true
                $srvPid = $proc.Id
                $ramMB = [math]::Round($proc.WorkingSet64 / 1MB, 0)
                try { $priority = [string]$proc.PriorityClass } catch { }
                try {
                    $ts = (Get-Date) - $proc.StartTime
                    $uptimeStr = "{0}h {1}m {2}s" -f ([int][math]::Floor($ts.TotalHours)), $ts.Minutes, $ts.Seconds
                    $startTimeStr = $proc.StartTime.ToString("yyyy-MM-dd HH:mm:ss")
                }
                catch { }
                if (((Get-Date) - $script:LastPlayerCountAtByProfile[$activeId]).TotalSeconds -ge 10) {
                    $pr = Get-OnlinePlayersViaRcon -Cfg $cfg
                    if ($pr.rconOnline) { $script:CachedPlayerCountByProfile[$activeId] = @($pr.players).Count }
                    $script:LastPlayerCountAtByProfile[$activeId] = Get-Date
                }
            }
            else {
                $script:CachedPlayerCountByProfile[$activeId] = 0
            }

            $qPortInt = if ($cfg["QUERY_PORT"] -match '^\d+$') { [int]$cfg["QUERY_PORT"] } else { 27015 }
            $srvState = Get-ServerReadinessState -ProfileId $activeId -Proc $proc -QueryPort $qPortInt

            $netDiag = Get-NetworkDiagnostics -ProfileId $activeId
            $onboard = Get-OnboardingStatus -NetworkDiag $netDiag
            $tsPeersOnline = 0
            if ($netDiag.tailscale -and $netDiag.tailscale.peers) {
                $tsPeersOnline = @($netDiag.tailscale.peers | Where-Object { $_.online }).Count
            }

            Send-Json -Response $res -Data @{
                ok                = $true
                hasProfiles       = $true
                onboarding        = $onboard
                activeProfileId   = $activeId
                activeProfileMeta = $activeMeta
                allProfiles       = $allSummary.profiles
                totalRunningCount = $allSummary.totalRunningCount
                totalRunningRamMB = $allSummary.totalRunningRamMB
                connection        = @{
                    configuredMode       = $netDiag.config.networkMode
                    effectiveMode        = $netDiag.resolved.effectiveMode
                    label                = $netDiag.resolved.label
                    vpnKind              = $netDiag.resolved.vpnKind
                    vpnLabel             = $netDiag.resolved.vpnLabel
                    joinIp               = $netDiag.resolved.joinIp
                    joinAddress          = $netDiag.resolved.joinAddress
                    consoleCmd           = $netDiag.resolved.consoleCmd
                    note                 = $netDiag.resolved.note
                    verifiedStatus       = $netDiag.verification.status
                    verifiedSummary      = $netDiag.verification.summary
                    tailscalePeersOnline = $tsPeersOnline
                }
                server            = @{
                    running       = $isRunning
                    state         = $srvState
                    ready         = ($srvState -eq "online")
                    pid           = $srvPid
                    ramMB         = $ramMB
                    uptime        = $uptimeStr
                    startTime     = $startTimeStr
                    priority      = $priority
                    playersOnline = [int]$script:CachedPlayerCountByProfile[$activeId]
                    bootStage     = $(if ($isRunning -and $srvState -eq "starting" -and (Get-Command -Name "Get-ServerBootStage" -ErrorAction SilentlyContinue)) { Get-ServerBootStage -ProfileId $activeId -Proc $proc -LogsDir $LogsDir } else { $null })
                }
                metricsHistory      = @(if (Get-Command -Name "Get-ProfileMetricsHistory" -ErrorAction SilentlyContinue) { Get-ProfileMetricsHistory -ProfileId $activeId } else { @() })
                recentActivity      = @(if (Get-Command -Name "Get-PlayerActivityHistory" -ErrorAction SilentlyContinue) { Get-PlayerActivityHistory -ProfileId $activeId } else { @() })
                localhostOnly       = $true
                watchdogHeartbeatAt = $(if ($null -ne $script:LastWatchdogHeartbeatAt) { $script:LastWatchdogHeartbeatAt.ToString("o") } else { $null })
                host              = @{
                    ramFreeGB            = [math]::Round($os.FreePhysicalMemory / 1MB, 2)
                    ramTotalGB           = [math]::Round($os.TotalVisibleMemorySize / 1MB, 2)
                    diskFreeGB           = if ($disk) { [math]::Round($disk.Free / 1GB, 1) } else { 0 }
                    localIp              = $netDiag.detected.localIp
                    publicIp             = $netDiag.detected.publicIp
                    tailscalePeersOnline = $tsPeersOnline
                }
                config            = @{
                    sessionName               = $cfg["SESSION_NAME"]
                    mapName                   = $cfg["MAP_NAME"]
                    mapModId                  = (Sanitize-ModId $cfg["MAP_MOD_ID"])
                    maxPlayers                = $cfg["MAX_PLAYERS"]
                    gamePort                  = $cfg["GAME_PORT"]
                    queryPort                 = $cfg["QUERY_PORT"]
                    rconPort                  = $cfg["RCON_PORT"]
                    rconEnabled               = ($cfg["ENABLE_RCON"] -ieq "true")
                    useBattlEye               = ($cfg["USE_BATTLEYE"] -ine "false")
                    modCount                  = $allMods.Count
                    usingDefaultAdminPassword = ($cfg["ADMIN_PASSWORD"] -eq "ChangeMeAdmin123")
                }
                updates               = (Read-UpdateCacheSummary)
                managerUpdate         = (Read-ManagerUpdateCache)
                lastSelfUpdate        = (Read-LastSelfUpdate)
                modSyncRunning        = (Test-ProfileModSyncRunning -ProfileId $activeId)
                modSyncProgress       = $(if (Get-Command -Name "Read-ModSyncProgress" -ErrorAction SilentlyContinue) { Read-ModSyncProgress -RootDir $RootDir -ProfileId $activeId } else { $null })
                lastCrash             = $activeMeta.lastCrash
                crashLoopPaused       = $(if (Get-Command -Name "Get-ProfileCrashLoopState" -ErrorAction SilentlyContinue) { Get-ProfileCrashLoopState -ProfileId $activeId } else { $null })
                backupStorageWarnings = @(try {
                    $bsStat = Read-BackupSettings
                    if ($bsStat.localAllocEnabled) {
                        $lbStat = Get-LocalStorageBudgetInfo -RootDir $RootDir -ProfileId $activeId -AllocPercent $bsStat.localAllocPercent
                        Get-StorageBudgetWarnings -Label "Local" -UsedBytes $lbStat.profileUsedBytes -BudgetBytes $lbStat.budgetBytes -AvgBackupBytes $lbStat.avgBackupBytes -AllocPercent $bsStat.localAllocPercent -Enabled $true
                    } else { @() }
                } catch { @() })
            }
            continue
        }

        # --- Onboarding & Prerequisites ---
        if ($method -eq "GET" -and $path -eq "/api/onboarding/status") {
            $freshFw = ($req.QueryString["fresh"] -eq "1")
            Send-Json -Response $res -Data (@{ ok = $true } + (Get-OnboardingStatus -FreshFirewall:$freshFw))
            continue
        }
        if ($method -eq "GET" -and $path -eq "/api/onboarding/server-update-check") {
            $bName = if ($req.QueryString["branch"]) { ([string]$req.QueryString["branch"]).Trim() } else { "public" }
            Send-Json -Response $res -Data (Get-ArkServerBuildStatus -Branch $bName)
            continue
        }
        if ($method -eq "POST" -and $path -eq "/api/onboarding/install-server") {
            if (-not (Test-Path -LiteralPath $UpdateBat)) {
                Send-Json -Response $res -Data @{ ok = $false; error = "scripts/install-or-update.bat not found." } -StatusCode 404
                continue
            }
            $procInst = Start-Process -FilePath "cmd.exe" -ArgumentList @("/c", ('"' + $UpdateBat + '"')) -WorkingDirectory $RootDir -PassThru
            if ($procInst -and $procInst.Id) { [void]$script:ActiveInstallUpdatePids.Add([int]$procInst.Id) }
            Send-Json -Response $res -Data @{ ok = $true; message = "Launched SteamCMD & ARK Server installer window. It will close automatically once complete." }
            continue
        }
        if ($method -eq "POST" -and $path -eq "/api/network/upnp-forward") {
            $body = Read-RequestJson -Request $req
            $targetId = if ($body.ContainsKey("profileId") -and $body["profileId"]) { Sanitize-ProfileId ([string]$body["profileId"]) $script:CurrentProfileId } else { $script:CurrentProfileId }
            $pUp = Get-ProfilePaths -RootDir $RootDir -ProfileId $targetId
            $cfgUp = Read-ProfileConfigBatMap -ConfigBatPath $pUp.ConfigBat
            $gp = if ($cfgUp["GAME_PORT"] -match '^\d+$') { [int]$cfgUp["GAME_PORT"] } else { 7777 }
            $qp = if ($cfgUp["QUERY_PORT"] -match '^\d+$') { [int]$cfgUp["QUERY_PORT"] } else { 27015 }
            $uRes = Invoke-UpnpPortForward -GamePort $gp -QueryPort $qp -ProfileId $targetId
            Send-Json -Response $res -Data $uRes
            continue
        }
        if ($method -eq "POST" -and $path -eq "/api/onboarding/quick-start") {
            $body = Read-RequestJson -Request $req
            $allIds = @(Get-LocalProfileIds -RootDir $RootDir)
            if ($allIds.Count -eq 0) {
                Send-Json -Response $res -Data @{ ok = $false; error = "No server profile exists yet." } -StatusCode 400
                continue
            }
            $targetId = if ($body.ContainsKey("profileId") -and $body["profileId"]) { Sanitize-ProfileId ([string]$body["profileId"]) $script:CurrentProfileId } else { $script:CurrentProfileId }
            if (-not $targetId -or ($allIds -notcontains $targetId)) {
                Send-Json -Response $res -Data @{ ok = $false; error = "Profile '$targetId' not found." } -StatusCode 404
                continue
            }
            [void](Set-ActiveProfileContext -ProfileId $targetId)
            $stQs = Read-ManagerState -RootDir $RootDir
            $stQs.activeProfileId = $targetId
            $stQs.tourActive = $false
            [void](Write-ManagerState -RootDir $RootDir -State $stQs)

            if ($body.ContainsKey("networkMode") -and -not [string]::IsNullOrWhiteSpace([string]$body["networkMode"])) {
                $nmQs = ([string]$body["networkMode"]).Trim().ToLowerInvariant()
                if (@("auto", "public", "vpn", "lan") -contains $nmQs) {
                    [void](Write-ProfileMeta -RootDir $RootDir -ProfileId $targetId -Meta @{ networkMode = $nmQs })
                }
            }
            $metaQs = Read-ProfileMeta -RootDir $RootDir -ProfileId $targetId
            $cfgModeQs = if ($metaQs -and $metaQs.networkMode) { ([string]$metaQs.networkMode).ToLowerInvariant() } else { "auto" }
            $effModeQs = if ($cfgModeQs -in @("vpn", "lan", "public")) { $cfgModeQs } else { "public" }

            $cfgQs = Read-ConfigBat
            $gpQs = if ($cfgQs["GAME_PORT"] -match '^\d+$') { [int]$cfgQs["GAME_PORT"] } else { 7777 }
            $qpQs = if ($cfgQs["QUERY_PORT"] -match '^\d+$') { [int]$cfgQs["QUERY_PORT"] } else { 27015 }

            # Windows Firewall rules for ALL modes (Public IP, VPN, LAN)
            $fwRes = @{ ok = $true; skipped = $true; message = "Firewall ports already covered." }
            $fwCovered = ((Test-FirewallPortCovered -Port $gpQs -Protocol "UDP") -eq $true -and
                          (Test-FirewallPortCovered -Port ($gpQs + 1) -Protocol "UDP") -eq $true -and
                          (Test-FirewallPortCovered -Port $qpQs -Protocol "UDP") -eq $true)
            if (-not $fwCovered) {
                $fwRes = Invoke-ApplyProfileFirewall -ProfileId $targetId
            }

            # Best-effort UPnP router port-forward for Public IP mode ONLY
            $upnpRes = $null
            if ($effModeQs -eq "public") {
                $upnpRes = Invoke-UpnpPortForward -GamePort $gpQs -QueryPort $qpQs -ProfileId $targetId
            }

            $srvExePathQs = Join-Path $RootDir "server\ShooterGame\Binaries\Win64\ShooterGameServer.exe"
            $srvExeInstalledQs = (Test-Path -LiteralPath $srvExePathQs)
            $actQs = Get-ArkInstallUpdateActivity -ServerExeInstalled $srvExeInstalledQs

            $notes = [System.Collections.Generic.List[string]]::new()
            if ($fwRes -and -not $fwRes.skipped) {
                if ($fwRes.ok) { $notes.Add("Firewall rules added") }
                else { $notes.Add("Firewall note: " + $fwRes.message) }
            }
            if ($upnpRes) {
                if ($upnpRes.ok) { $notes.Add("UPnP forwarded") }
                else { $notes.Add("UPnP skipped (forward manually if needed)") }
            }
            $noteSuffix = if ($notes.Count -gt 0) { " (" + ($notes -join " | ") + ")" } else { "" }

            if (-not $srvExeInstalledQs) {
                [void]$script:PendingAutoStartAfterInstall.Add($targetId)
                if ($script:AutoStartNoticeByProfile.ContainsKey($targetId)) {
                    [void]$script:AutoStartNoticeByProfile.Remove($targetId)
                }
                if (-not $actQs.running) {
                    if (-not (Test-Path -LiteralPath $UpdateBat)) {
                        Save-PendingAutoStartState
                        Send-Json -Response $res -Data @{ ok = $false; error = "scripts/install-or-update.bat not found." } -StatusCode 404
                        continue
                    }
                    $procQs = Start-Process -FilePath "cmd.exe" -ArgumentList @("/c", ('"' + $UpdateBat + '"')) -WorkingDirectory $RootDir -PassThru
                    if ($procQs -and $procQs.Id) { [void]$script:ActiveInstallUpdatePids.Add([int]$procQs.Id) }
                }
                $script:PendingAutoStartSawRunningByProfile[$targetId] = $true
                Save-PendingAutoStartState
                Write-MgrLog -Category "server" -Level "ok" -ProfileId $targetId -Action "Quick Start (Installing)" -Detail "Installing SteamCMD/ARK Server and armed auto-start for '$targetId'$noteSuffix."
                Send-Json -Response $res -Data @{
                    ok        = $true
                    profileId = $targetId
                    action    = "installing_and_queued"
                    firewall  = $fwRes
                    upnp      = $upnpRes
                    message   = "Installing SteamCMD & ARK Server with Auto-Start armed! Your server (and any mods) will launch automatically once complete.$noteSuffix"
                }
                continue
            }

            if ($actQs.running) {
                [void]$script:PendingAutoStartAfterInstall.Add($targetId)
                $script:PendingAutoStartSawRunningByProfile[$targetId] = $true
                if ($script:AutoStartNoticeByProfile.ContainsKey($targetId)) {
                    [void]$script:AutoStartNoticeByProfile.Remove($targetId)
                }
                Save-PendingAutoStartState
                Write-MgrLog -Category "server" -Level "info" -ProfileId $targetId -Action "Quick Start (Queued)" -Detail "ARK install/update already running; armed auto-start for '$targetId'$noteSuffix."
                Send-Json -Response $res -Data @{
                    ok        = $true
                    profileId = $targetId
                    action    = "queued"
                    firewall  = $fwRes
                    upnp      = $upnpRes
                    message   = "Auto-Start armed! '$targetId' will launch automatically once the current install/update finishes.$noteSuffix"
                }
                continue
            }

            $portCheckQs = Test-ProfilePortConflicts -RootDir $RootDir -ProfileId $targetId
            if ($portCheckQs.hasConflict) {
                Send-Json -Response $res -Data @{ ok = $false; error = "Port conflict: $($portCheckQs.message). Change ports in Server Settings first." } -StatusCode 409
                continue
            }

            # Existing ARK server: auto-fetch SteamCMD (~3 MB) if missing and apply fast delta update if outdated
            $rootScDirQs = Join-Path $RootDir "steamcmd"
            $rootScExeQs = Join-Path $rootScDirQs "steamcmd.exe"
            if (-not (Test-Path -LiteralPath $rootScExeQs)) {
                try {
                    $zipTmpQs = Join-Path $RootDir "steamcmd.zip"
                    New-Item -ItemType Directory -Force -Path $rootScDirQs | Out-Null
                    Invoke-WebRequest -Uri "https://steamcdn-a.akamaihd.net/client/installer/steamcmd.zip" -OutFile $zipTmpQs -UseBasicParsing -TimeoutSec 20
                    Expand-Archive -Path $zipTmpQs -DestinationPath $rootScDirQs -Force
                    Remove-Item -LiteralPath $zipTmpQs -Force -ErrorAction SilentlyContinue
                    Write-MgrLog -Category "system" -Level "ok" -ProfileId $targetId -Action "SteamCMD Auto-Fetched" -Detail "Downloaded SteamCMD (~3 MB) into steamcmd\ for existing ARK server."
                } catch {
                    Write-MgrLog -Category "system" -Level "warn" -ProfileId $targetId -Action "SteamCMD Auto-Fetch Skipped" -Detail $_.Exception.Message
                }
            }

            $branchQs = if ([string]::IsNullOrWhiteSpace($cfgQs["STEAM_BRANCH"])) { "public" } else { $cfgQs["STEAM_BRANCH"].Trim() }
            $buildChkQs = $null
            try { $buildChkQs = Get-ArkServerBuildStatus -Branch $branchQs } catch { }
            if ($buildChkQs -and ($buildChkQs.updateAvailable -or $buildChkQs.manifestMissing) -and -not (Get-Process -Name "ShooterGameServer" -ErrorAction SilentlyContinue)) {
                $serverRootQs = Join-Path $RootDir "server"
                $betaArgQs = if ($branchQs -and $branchQs -ine "public") { "-beta $branchQs " } else { "" }
                $escScQs = $rootScExeQs.Replace("'", "''")
                $escSrvQs = $serverRootQs.Replace("'", "''")
                $escBatQs = $UpdateBat.Replace("'", "''")
                $escRootQs = $RootDir.Replace("'", "''")
                $escBetaQs = $betaArgQs.Replace("'", "''")
                $updScriptQs = @"
Set-Location -LiteralPath '$escRootQs'
if (Test-Path -LiteralPath '$escScQs') {
    Write-Host 'Updating existing ARK Dedicated Server (App 376030)...' -ForegroundColor Cyan
    & '$escScQs' +force_install_dir '$escSrvQs' +login anonymous +app_update 376030 ${escBetaQs}validate +quit
} elseif (Test-Path -LiteralPath '$escBatQs') {
    Write-Host 'Running install-or-update.bat...' -ForegroundColor Cyan
    & cmd.exe /c '"$escBatQs"'
} else {
    Write-Host 'Neither steamcmd.exe nor install-or-update.bat found!' -ForegroundColor Red
}
"@
                [void]$script:PendingAutoStartAfterInstall.Add($targetId)
                $script:PendingAutoStartSawRunningByProfile[$targetId] = $true
                if ($script:AutoStartNoticeByProfile.ContainsKey($targetId)) {
                    [void]$script:AutoStartNoticeByProfile.Remove($targetId)
                }
                Save-PendingAutoStartState
                $script:IntentionalStopByProfile[$targetId] = $false
                [void](Write-ProfileMeta -RootDir $RootDir -ProfileId $targetId -Meta @{ expectedRunning = $true })
                $encQs = [Convert]::ToBase64String([System.Text.Encoding]::Unicode.GetBytes($updScriptQs))
                $procUpdQs = Start-Process -FilePath "powershell.exe" -ArgumentList @("-NoProfile", "-ExecutionPolicy", "Bypass", "-EncodedCommand", $encQs) -WorkingDirectory $RootDir -PassThru
                if ($procUpdQs -and $procUpdQs.Id) { [void]$script:ActiveInstallUpdatePids.Add([int]$procUpdQs.Id) }
                Write-MgrLog -Category "updates" -Level "info" -ProfileId $targetId -Action "Quick Start (Updating Existing Server)" -Detail "Existing ARK server update/verify initiated (installed=$($buildChkQs.installedBuild), latest=$($buildChkQs.latestBuild)); auto-start armed."
                Send-Json -Response $res -Data @{
                    ok        = $true
                    profileId = $targetId
                    action    = "updating_and_queued"
                    firewall  = $fwRes
                    upnp      = $upnpRes
                    message   = "Existing ARK Server detected with an update available - applying delta update and auto-starting '$targetId' once complete!$noteSuffix"
                }
                continue
            }

            [void](Sync-ProfileInstance -RootDir $RootDir -ProfileId $targetId)
            if (-not (Test-Path -LiteralPath $LaunchScript)) {
                Send-Json -Response $res -Data @{ ok = $false; error = "launch-server.ps1 not found." } -StatusCode 404
                continue
            }
            $script:IntentionalStopByProfile[$targetId] = $false
            [void](Write-ProfileMeta -RootDir $RootDir -ProfileId $targetId -Meta @{ expectedRunning = $true })
            $script:LastPortalSyncAttemptByProfile[$targetId] = (Get-Date).AddMinutes(-5)
            $script:LastPortalStateCheckAtByProfile[$targetId] = (Get-Date).AddMinutes(-5)
            [void]$script:LastPortalSnapshotHashByProfile.Remove($targetId)
            Start-Process -FilePath "powershell.exe" -ArgumentList @("-NoProfile", "-ExecutionPolicy", "Bypass", "-File", ('"' + $LaunchScript + '"'), "-ProfileId", $targetId) -WorkingDirectory $RootDir
            Write-MgrLog -Category "server" -Level "ok" -ProfileId $targetId -Action "Quick Start (Launched)" -Detail "Quick-started server profile '$targetId'$noteSuffix."
            Send-Json -Response $res -Data @{
                ok        = $true
                profileId = $targetId
                action    = "started"
                firewall  = $fwRes
                upnp      = $upnpRes
                message   = "Server '$targetId' is starting now!$noteSuffix"
            }
            continue
        }
        if ($method -eq "POST" -and $path -eq "/api/onboarding/setup-firewall") {
            $fwScript = Join-Path $ScriptsDir "setup-firewall.ps1"
            if (-not (Test-Path -LiteralPath $fwScript)) {
                Send-Json -Response $res -Data @{ ok = $false; error = "scripts/setup-firewall.ps1 not found." } -StatusCode 404
                continue
            }
            try {
                $isAdmin = ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
                if ($isAdmin) {
                    & $fwScript | Out-Null
                    $script:CachedFwPorts = $null
                    $obAfter = Get-OnboardingStatus -FreshFirewall
                    Send-Json -Response $res -Data (@{ ok = $true; message = "Windows Firewall rules added!" } + $obAfter)
                }
                else {
                    $proc = Start-Process -FilePath "powershell.exe" -ArgumentList @("-NoProfile", "-ExecutionPolicy", "Bypass", "-File", ('"' + $fwScript + '"')) -Verb RunAs -Wait -PassThru -WorkingDirectory $RootDir
                    $script:CachedFwPorts = $null
                    $obAfter = Get-OnboardingStatus -FreshFirewall
                    if ($proc.ExitCode -eq 0) {
                        Send-Json -Response $res -Data (@{ ok = $true; message = "Windows Firewall rules added!" } + $obAfter)
                    }
                    else {
                        Send-Json -Response $res -Data (@{ ok = $false; error = "setup-firewall.ps1 exited with code $($proc.ExitCode)." } + $obAfter)
                    }
                }
            }
            catch {
                Send-Json -Response $res -Data @{ ok = $false; error = "UAC canceled or failed: $($_.Exception.Message)" }
            }
            continue
        }
        if ($method -eq "POST" -and $path -eq "/api/onboarding/state") {
            $body = Read-RequestJson -Request $req
            $st = Read-ManagerState -RootDir $RootDir
            if ($body.ContainsKey("steamCmdSkipped")) { $st.steamCmdSkipped = [bool]$body["steamCmdSkipped"] }
            if ($body.ContainsKey("serverInstallSkipped")) { $st.serverInstallSkipped = [bool]$body["serverInstallSkipped"] }
            if ($body.ContainsKey("firewallSkipped")) { $st.firewallSkipped = [bool]$body["firewallSkipped"] }
            if ($body.ContainsKey("tourActive")) { $st.tourActive = [bool]$body["tourActive"] }
            if ($body.ContainsKey("tourStep")) { $st.tourStep = [int]$body["tourStep"] }
            if ($body.ContainsKey("tourCompleted")) { $st.tourCompleted = [bool]$body["tourCompleted"] }
            [void](Write-ManagerState -RootDir $RootDir -State $st)
            Send-Json -Response $res -Data (@{ ok = $true } + (Get-OnboardingStatus))
            continue
        }

        # --- Multi-Profile Management ---
        if ($method -eq "GET" -and $path -eq "/api/profiles") {
            $sum = Get-AllProfilesSummary
            $nextPorts = Get-NextFreePorts -RootDir $RootDir
            Send-Json -Response $res -Data @{
                ok                = $true
                activeProfileId   = (Get-ActiveProfileId -RootDir $RootDir)
                profiles          = $sum.profiles
                totalRunningCount = $sum.totalRunningCount
                totalRunningRamMB = $sum.totalRunningRamMB
                nextFreePorts     = $nextPorts
            }
            continue
        }
        if ($method -eq "POST" -and $path -eq "/api/profiles/select") {
            $body = Read-RequestJson -Request $req
            $profId = Sanitize-ProfileId -Value ([string]$body["profileId"]) -Fallback ""
            $locals = @(Get-LocalProfileIds -RootDir $RootDir)
            if (-not $profId -or $locals -notcontains $profId) {
                Send-Json -Response $res -Data @{ ok = $false; error = "Profile '$profId' not found locally." } -StatusCode 404
                continue
            }
            $st = Read-ManagerState -RootDir $RootDir
            $st.activeProfileId = $profId
            [void](Write-ManagerState -RootDir $RootDir -State $st)
            [void](Set-ActiveProfileContext -ProfileId $profId)
            $meta = Read-ProfileMeta -RootDir $RootDir -ProfileId $profId
            Write-MgrLog -Category "config" -Level "info" -ProfileId $profId -Action "Switched Profile" -Detail "Active profile set to '$($meta.displayName)' ($profId)."
            Send-Json -Response $res -Data @{ ok = $true; activeProfileId = $profId; profile = $meta; message = "Switched to profile '$($meta.displayName)'." }
            continue
        }
        if ($method -eq "POST" -and $path -eq "/api/profiles/create") {
            $body = Read-RequestJson -Request $req
            $profId = [string]$body["profileId"]
            $displayName = [string]$body["displayName"]
            $cloneFrom = [string]$body["cloneFrom"]
            $sessionName = [string]$body["sessionName"]
            $mapName = [string]$body["mapName"]
            $mapModId = [string]$body["mapModId"]
            $adminPw = if ($body.ContainsKey("adminPassword")) { [string]$body["adminPassword"] } else { "" }
            $copySaves = ($body["copySaves"] -eq $true)
            $created = New-LocalProfile -RootDir $RootDir -ProfileId $profId -DisplayName $displayName -CloneFromProfileId $cloneFrom -SessionName $sessionName -MapName $mapName -MapModId $mapModId -AdminPassword $adminPw -CopySaves $copySaves
            if ($created.ok) {
                if ($body.ContainsKey("networkMode") -and -not [string]::IsNullOrWhiteSpace([string]$body["networkMode"])) {
                    $nmCreate = ([string]$body["networkMode"]).Trim().ToLowerInvariant()
                    if (@("auto", "public", "vpn", "lan") -contains $nmCreate) {
                        [void](Write-ProfileMeta -RootDir $RootDir -ProfileId $created.profile.profileId -Meta @{ networkMode = $nmCreate })
                        $created.profile.networkMode = $nmCreate
                    }
                }
                Write-MgrLog -Category "config" -Level "ok" -ProfileId $created.profile.profileId -Action "Created Profile" -Detail "Created profile '$($created.profile.displayName)' (map=$mapName)."
            }
            if ($body["select"] -ne $false) {
                $st = Read-ManagerState -RootDir $RootDir
                $st.activeProfileId = $created.profile.profileId
                if ($body["startTour"] -eq $true) {
                    $st.tourActive = $true
                    $st.tourStep = 0
                    $st.tourCompleted = $false
                }
                [void](Write-ManagerState -RootDir $RootDir -State $st)
            }
            Send-Json -Response $res -Data $created
            continue
        }
        if ($method -eq "GET" -and $path -eq "/api/profiles/export") {
            $profId = if ($req.QueryString["profileId"]) { Sanitize-ProfileId ([string]$req.QueryString["profileId"]) $script:CurrentProfileId } else { $script:CurrentProfileId }
            $incMgr = ($req.QueryString["includeManagerConfig"] -ne "0" -and $req.QueryString["includeManagerConfig"] -ine "false")
            $incGame = ($req.QueryString["includeGameConfig"] -ne "0" -and $req.QueryString["includeGameConfig"] -ine "false")
            $incSave = if ($null -ne $req.QueryString["includeGameSave"]) {
                ($req.QueryString["includeGameSave"] -ne "0" -and $req.QueryString["includeGameSave"] -ine "false")
            } else {
                ($req.QueryString["includeSave"] -ne "0" -and $req.QueryString["includeSave"] -ine "false")
            }
            if (-not $profId) {
                Send-Json -Response $res -Data @{ ok = $false; error = "Profile ID is required." } -StatusCode 400
                continue
            }
            if (-not ($incMgr -or $incGame -or $incSave)) {
                Send-Json -Response $res -Data @{ ok = $false; error = "Select at least one category to export (Manager Config, Game Config, or Game Save File)." } -StatusCode 400
                continue
            }
            $stamp = Get-Date -Format "yyyyMMdd-HHmmss"
            $dlName = "ark-profile-$profId-$stamp.zip"
            $tmpZip = Join-Path ([System.IO.Path]::GetTempPath()) ("ark-exp-" + [Guid]::NewGuid().ToString("N") + ".zip")
            try {
                [void](Export-LocalProfileZip -RootDir $RootDir -ProfileId $profId -DestZipPath $tmpZip -IncludeManagerConfig $incMgr -IncludeGameConfig $incGame -IncludeGameSave $incSave)
                $zipBytes = [System.IO.File]::ReadAllBytes($tmpZip)
                $res.StatusCode = 200
                $res.ContentType = "application/zip"
                $res.ContentLength64 = $zipBytes.Length
                $res.Headers.Add("Content-Disposition", "attachment; filename=`"$dlName`"")
                $res.Headers.Add("Cache-Control", "no-store")
                $res.OutputStream.Write($zipBytes, 0, $zipBytes.Length)
                $res.Close()
                Write-MgrLog -Category "backups" -Level "ok" -ProfileId $profId -Action "Profile Exported" -Detail "Exported $dlName (mgr=$incMgr, game=$incGame, save=$incSave, $([math]::Round($zipBytes.Length / 1MB, 2)) MB)."
            }
            finally {
                if (Test-Path -LiteralPath $tmpZip) { Remove-Item -LiteralPath $tmpZip -Force -ErrorAction SilentlyContinue }
            }
            continue
        }
        if ($method -eq "POST" -and $path -eq "/api/profiles/import-local") {
            $targetPid = if ($req.QueryString["targetProfileId"]) { ([string]$req.QueryString["targetProfileId"]).Trim() } else { "" }
            $overwrite = ($req.QueryString["overwrite"] -eq "1" -or $req.QueryString["overwrite"] -ieq "true")
            $applyConfigs = ($req.QueryString["applyConfigs"] -ne "0" -and $req.QueryString["applyConfigs"] -ine "false")
            $autoPorts = ($req.QueryString["autoResolvePorts"] -ne "0" -and $req.QueryString["autoResolvePorts"] -ine "false")
            $createSafety = ($req.QueryString["createSafetyBackup"] -ne "0" -and $req.QueryString["createSafetyBackup"] -ine "false")
            [Nullable[bool]]$incMgrQ = if ($null -ne $req.QueryString["includeManagerConfig"]) { ($req.QueryString["includeManagerConfig"] -eq "1" -or $req.QueryString["includeManagerConfig"] -ieq "true") } else { $null }
            [Nullable[bool]]$incGameQ = if ($null -ne $req.QueryString["includeGameConfig"]) { ($req.QueryString["includeGameConfig"] -eq "1" -or $req.QueryString["includeGameConfig"] -ieq "true") } else { $null }
            [Nullable[bool]]$incSaveQ = if ($null -ne $req.QueryString["includeGameSave"]) { ($req.QueryString["includeGameSave"] -eq "1" -or $req.QueryString["includeGameSave"] -ieq "true") } else { $null }
            $tmpZip = Join-Path ([System.IO.Path]::GetTempPath()) ("ark-imp-" + [Guid]::NewGuid().ToString("N") + ".zip")
            try {
                $fs = [System.IO.File]::Create($tmpZip)
                try { $req.InputStream.CopyTo($fs) } finally { $fs.Close() }
                $fi = Get-Item -LiteralPath $tmpZip
                if ($fi.Length -lt 22) {
                    Send-Json -Response $res -Data @{ ok = $false; error = "Uploaded file is empty or not a valid ZIP archive." } -StatusCode 400
                    continue
                }
                $impRes = Import-LocalProfileZip -RootDir $RootDir -ZipPath $tmpZip -TargetProfileId $targetPid -OverwriteExisting $overwrite -ApplyConfigs $applyConfigs -IncludeManagerConfig $incMgrQ -IncludeGameConfig $incGameQ -IncludeGameSave $incSaveQ -AutoResolvePorts $autoPorts -CreateSafetyBackup $createSafety
                if ($impRes.ok -and $impRes.profileId) {
                    $didMgrImp = ($impRes.restoredCategories -and ($impRes.restoredCategories -contains "managerConfig"))
                    $didGameImp = ($impRes.restoredCategories -and ($impRes.restoredCategories -contains "gameConfig"))
                    $syncRes = Invoke-PostRestoreSync -ProfileId ([string]$impRes.profileId) -RestoredManagerConfig ([bool]$didMgrImp) -RestoredGameConfig ([bool]$didGameImp) -FirewallDesired ([bool]$impRes.restoredFirewallDesired) -IncludeTailscale ([bool]$impRes.restoredFirewallTailscale)
                    if ($syncRes -and $syncRes.note) { $impRes["message"] = ([string]$impRes["message"]) + $syncRes.note }
                    $impRes["osSync"] = $syncRes
                }
                Write-MgrLog -Category "backups" -Level $(if ($impRes.ok) { "ok" } else { "error" }) -ProfileId $(if ($impRes.profileId) { $impRes.profileId } else { $targetPid }) -Action "Local Profile Import" -Detail $(if ($impRes.ok) { $impRes.message } else { $impRes.error })
                Send-Json -Response $res -Data $impRes
            }
            finally {
                if (Test-Path -LiteralPath $tmpZip) { Remove-Item -LiteralPath $tmpZip -Force -ErrorAction SilentlyContinue }
            }
            continue
        }
        if ($method -eq "POST" -and $path -eq "/api/profiles/update") {
            $body = Read-RequestJson -Request $req
            $targetId = if ($body.ContainsKey("profileId") -and $body["profileId"]) { Sanitize-ProfileId ([string]$body["profileId"]) $script:CurrentProfileId } else { $script:CurrentProfileId }
            [void](Set-ActiveProfileContext -ProfileId $targetId)
            $updates = @{}
            if ($body.ContainsKey("displayName")) { $updates["displayName"] = ([string]$body["displayName"]).Trim() }
            if ($body.ContainsKey("cloudAutoSync")) { $updates["cloudAutoSync"] = [bool]$body["cloudAutoSync"] }
            if ($body.ContainsKey("cloudKeepCount")) {
                $kc = [int]$body["cloudKeepCount"]
                if ($kc -lt 0 -or $kc -gt 500) { $kc = 15 }
                $updates["cloudKeepCount"] = $kc
            }
            if ($body.ContainsKey("cloudRetentionPolicy")) {
                $crp = ([string]$body["cloudRetentionPolicy"]).Trim().ToLowerInvariant()
                if (@("smart", "count", "tiered") -contains $crp) { $updates["cloudRetentionPolicy"] = $crp }
            }
            if ($body.ContainsKey("cloudKeepTodayCount")) {
                $cktc = [int]$body["cloudKeepTodayCount"]
                if ($cktc -lt 0 -or $cktc -gt 100) { $cktc = 0 }
                $updates["cloudKeepTodayCount"] = $cktc
            }
            if ($body.ContainsKey("cloudKeepPerDay")) {
                $ckpd = [int]$body["cloudKeepPerDay"]
                if ($ckpd -lt 1 -or $ckpd -gt 24) { $ckpd = 1 }
                $updates["cloudKeepPerDay"] = $ckpd
            }
            if ($body.ContainsKey("cloudKeepDays")) {
                $ckd = [int]$body["cloudKeepDays"]
                if ($ckd -lt 1 -or $ckd -gt 90) { $ckd = 7 }
                $updates["cloudKeepDays"] = $ckd
            }
            if ($body.ContainsKey("cloudKeepPerWeek")) {
                $ckpw = [int]$body["cloudKeepPerWeek"]
                if ($ckpw -lt 1 -or $ckpw -gt 10) { $ckpw = 1 }
                $updates["cloudKeepPerWeek"] = $ckpw
            }
            if ($body.ContainsKey("cloudKeepWeeks")) {
                $ckw = [int]$body["cloudKeepWeeks"]
                if ($ckw -lt 0 -or $ckw -gt 52) { $ckw = 4 }
                $updates["cloudKeepWeeks"] = $ckw
            }
            if ($body.ContainsKey("cloudAllocEnabled")) {
                $updates["cloudAllocEnabled"] = [bool]$body["cloudAllocEnabled"]
            }
            if ($body.ContainsKey("cloudAllocPercent")) {
                $ccap = [int]$body["cloudAllocPercent"]
                if ($ccap -lt 1 -or $ccap -gt 90) { $ccap = 50 }
                $updates["cloudAllocPercent"] = $ccap
            }
            if ($body.ContainsKey("clusterEnabled")) { $updates["clusterEnabled"] = [bool]$body["clusterEnabled"] }
            if ($body.ContainsKey("backupMode")) {
                $bm = ([string]$body["backupMode"]).Trim().ToLowerInvariant()
                if (@("local", "cloud", "both") -contains $bm) {
                    $updates["backupMode"] = $bm
                    $updates["cloudAutoSync"] = ($bm -ne "local")
                }
            }
            if ($body.ContainsKey("clusterId")) {
                $cid = ([string]$body["clusterId"]).Trim() -replace '[^a-zA-Z0-9_-]', ''
                $updates["clusterId"] = if ($cid) { $cid } else { "ArkManagerCluster" }
            }
            if ($body.ContainsKey("networkMode")) {
                $nm = ([string]$body["networkMode"]).Trim().ToLowerInvariant()
                if (@("auto", "public", "vpn", "lan") -contains $nm) { $updates["networkMode"] = $nm }
            }
            if ($body.ContainsKey("vpnProvider")) {
                $vp = ([string]$body["vpnProvider"]).Trim().ToLowerInvariant()
                if (@("auto", "tailscale", "zerotier", "radmin", "hamachi", "custom") -contains $vp) { $updates["vpnProvider"] = $vp }
            }
            if ($body.ContainsKey("customHost")) {
                $updates["customHost"] = (([string]$body["customHost"]).Trim() -replace '[^a-zA-Z0-9.\-]', '')
            }
            $savedMeta = Write-ProfileMeta -RootDir $RootDir -ProfileId $targetId -Meta $updates
            $cloudSync = Invoke-AutoCloudConfigSync
            Send-Json -Response $res -Data @{ ok = $true; profile = $savedMeta; cloudSync = $cloudSync; message = "Saved profile settings for '$($savedMeta.displayName)'." }
            continue
        }
        if ($method -eq "GET" -and $path -eq "/api/profiles/delete-info") {
            $rawId = if ($req.QueryString["profileId"]) { [string]$req.QueryString["profileId"] } else { $script:CurrentProfileId }
            $profId = Sanitize-ProfileId -Value $rawId -Fallback ""
            $allIds = @(Get-LocalProfileIds -RootDir $RootDir)
            if (-not $profId -or ($allIds -notcontains $profId)) {
                Send-Json -Response $res -Data @{ ok = $false; error = "Profile '$profId' not found." } -StatusCode 404
                continue
            }
            $pp = Get-ProfilePaths -RootDir $RootDir -ProfileId $profId
            $meta = Read-ProfileMeta -RootDir $RootDir -ProfileId $profId
            $isRunning = ($null -ne (Get-ProfileServerProcess -RootDir $RootDir -ProfileId $profId))

            $localBackupCount = 0
            [int64]$localBackupBytes = 0
            if (Test-Path -LiteralPath $pp.BackupsDir) {
                foreach ($zf in @(Get-ChildItem -LiteralPath $pp.BackupsDir -Filter "*.zip" -File -ErrorAction SilentlyContinue)) {
                    $localBackupCount++
                    $localBackupBytes += [int64]$zf.Length
                }
            }

            [int64]$savesBytes = 0
            if (Test-Path -LiteralPath $pp.SavesDir) {
                foreach ($sf in @(Get-ChildItem -LiteralPath $pp.SavesDir -File -Recurse -ErrorAction SilentlyContinue)) {
                    $savesBytes += [int64]$sf.Length
                }
            }

            $taskName = "ARK Server Auto-Backup - $profId"
            $hasBackupTask = $false
            try { $hasBackupTask = ($null -ne (Get-ScheduledTask -TaskName $taskName -ErrorAction SilentlyContinue)) } catch { $hasBackupTask = $false }

            $cloudEnabled = $false
            $cloudProviderLabel = ""
            try {
                $cc = Read-CloudStorageConfig -RootDir $RootDir
                if ($cc -and $cc.enabled) {
                    $cloudEnabled = $true
                    $cloudProviderLabel = if ($cc.providerLabel) { [string]$cc.providerLabel } elseif ($cc.provider) { [string]$cc.provider } else { "Cloud Storage" }
                }
            } catch { }

            Send-Json -Response $res -Data @{
                ok                   = $true
                profileId            = $profId
                displayName          = if ($meta.displayName) { [string]$meta.displayName } else { $profId }
                running              = $isRunning
                localBackupCount     = $localBackupCount
                localBackupBytes     = $localBackupBytes
                localBackupFormatted = (Format-StorageBytes -Bytes $localBackupBytes)
                savesBytes           = $savesBytes
                savesFormatted       = (Format-StorageBytes -Bytes $savesBytes)
                hasBackupTask        = $hasBackupTask
                cloudEnabled         = $cloudEnabled
                cloudProviderLabel   = $cloudProviderLabel
            }
            continue
        }
        if ($method -eq "POST" -and $path -eq "/api/profiles/delete") {
            $body = Read-RequestJson -Request $req
            $targetId = Sanitize-ProfileId -Value ([string]$body["profileId"]) -Fallback ""
            $deleteCloudBackups = ($body.ContainsKey("deleteCloudBackups") -and [bool]$body["deleteCloudBackups"])
            $allIds = @(Get-LocalProfileIds -RootDir $RootDir)
            if (-not $targetId -or ($allIds -notcontains $targetId)) {
                Send-Json -Response $res -Data @{ ok = $false; error = "Profile '$targetId' not found." } -StatusCode 404
                continue
            }
            if (Get-ProfileServerProcess -RootDir $RootDir -ProfileId $targetId) {
                Send-Json -Response $res -Data @{ ok = $false; error = "Stop the server for profile '$targetId' before deleting it." } -StatusCode 409
                continue
            }

            $delRes = Remove-LocalProfile -RootDir $RootDir -ProfileId $targetId

            # Switch active context away from the deleted profile immediately
            [void](Set-ActiveProfileContext -ProfileId ([string]$delRes.activeProfileId))

            # Clear in-memory per-profile state entries
            foreach ($tbl in @(
                $script:ChatHistoryByProfile,
                $script:WasRunningByProfile,
                $script:IntentionalStopByProfile,
                $script:LastPortalSyncAttemptByProfile,
                $script:LastPortalSnapshotHashByProfile,
                $script:LastPortalFullSyncAtByProfile,
                $script:LastPortalStateCheckAtByProfile,
                $script:LastPortalSyncAtByProfile,
                $script:LastPortalSyncStatusByProfile,
                $script:LastPortalSyncErrorByProfile,
                $script:LastPlayerCountAtByProfile,
                $script:CachedPlayerCountByProfile,
                $script:PendingPostRestartWipeByProfile,
                $script:MaintStatusTextByProfile,
                $script:PendingAutoStartSawRunningByProfile,
                $script:AutoStartNoticeByProfile
            )) {
                if ($null -ne $tbl -and $tbl.ContainsKey($targetId)) {
                    [void]$tbl.Remove($targetId)
                }
            }
            if ($script:PendingAutoStartAfterInstall.Contains($targetId)) {
                [void]$script:PendingAutoStartAfterInstall.Remove($targetId)
                Save-PendingAutoStartState
            }
            foreach ($varName in @("MetricsHistoryByProfile", "CpuSamplePrevByProfile", "PrevPlayersByProfile", "PlayerActivityByProfile", "PhantomLogOffsetByProfile", "PhantomTimeoutSeenByProfile", "PhantomKickCooldownByProfile")) {
                $v = Get-Variable -Scope Script -Name $varName -ErrorAction SilentlyContinue
                if ($v -and $v.Value -is [hashtable] -and $v.Value.ContainsKey($targetId)) {
                    [void]$v.Value.Remove($targetId)
                }
            }

            # Sync Boot Auto-Start scheduled task if the deleted profile was registered in it
            if ($delRes.removedFromBootAutoStart -and (Get-Command -Name "Set-BootAutoStartTask" -ErrorAction SilentlyContinue)) {
                try {
                    $stAfter = Read-ManagerState -RootDir $RootDir
                    $remBoot = @($stAfter.bootAutoStartProfiles | Where-Object { -not [string]::IsNullOrWhiteSpace([string]$_) })
                    [void](Set-BootAutoStartTask -RootDir $RootDir -Enabled ($remBoot.Count -gt 0) -AutoStartProfiles $remBoot)
                } catch { }
            }

            # Optionally delete matching cloud backups & profile bundle
            $cloudDeleted = $false
            $cloudDeletedObjects = 0
            $cloudError = $null
            if ($deleteCloudBackups) {
                try {
                    $cc = Read-CloudStorageConfig -RootDir $RootDir
                    if ($cc -and $cc.enabled) {
                        $cRes = Remove-CloudProfile -Config $cc -ProfileId $targetId
                        if ($cRes -and $cRes.ok) {
                            $cloudDeleted = $true
                            $cloudDeletedObjects = if ($null -ne $cRes.deletedObjects) { [int]$cRes.deletedObjects } else { 0 }
                            $delRes["message"] = ([string]$delRes["message"]).TrimEnd('.') + " and $cloudDeletedObjects cloud file(s)."
                        }
                        else {
                            $cloudError = if ($cRes -and $cRes.error) { [string]$cRes.error } else { "Cloud deletion failed." }
                            $delRes["message"] = ([string]$delRes["message"]) + " Cloud warning: $cloudError"
                        }
                    }
                }
                catch {
                    $cloudError = $_.Exception.Message
                    $delRes["message"] = ([string]$delRes["message"]) + " Cloud warning: $cloudError"
                }
            }
            $delRes["cloudDeleted"] = $cloudDeleted
            $delRes["cloudDeletedObjects"] = $cloudDeletedObjects
            $delRes["cloudError"] = $cloudError

            Write-MgrLog -Category "config" -Level $(if ($delRes.ok) { "warn" } else { "error" }) -ProfileId $targetId -Action "Deleted Profile" -Detail $(if ($delRes.ok) { [string]$delRes.message } else { [string]$delRes.error })
            Send-Json -Response $res -Data $delRes
            continue
        }
        if ($method -eq "POST" -and $path -eq "/api/profiles/sync-instance") {
            $body = Read-RequestJson -Request $req
            $targetId = if ($body.ContainsKey("profileId") -and $body["profileId"]) { [string]$body["profileId"] } else { $script:CurrentProfileId }
            Send-Json -Response $res -Data (Sync-ProfileInstance -RootDir $RootDir -ProfileId $targetId)
            continue
        }

        # --- Start / Stop / Restart / Priority / Update ---
        if ($method -eq "POST" -and $path -eq "/api/server/auto-start-when-ready") {
            $body = Read-RequestJson -Request $req
            $allIds = @(Get-LocalProfileIds -RootDir $RootDir)
            if ($allIds.Count -eq 0) {
                Send-Json -Response $res -Data @{ ok = $false; error = "Create a server profile first before arming auto-start." } -StatusCode 400
                continue
            }
            $targetId = if ($body.ContainsKey("profileId") -and $body["profileId"]) { Sanitize-ProfileId ([string]$body["profileId"]) $script:CurrentProfileId } else { $script:CurrentProfileId }
            if (-not $targetId -or ($allIds -notcontains $targetId)) {
                Send-Json -Response $res -Data @{ ok = $false; error = "Profile '$targetId' not found." } -StatusCode 404
                continue
            }
            $enable = if ($body.ContainsKey("enabled")) { [bool]$body["enabled"] } else { (-not $script:PendingAutoStartAfterInstall.Contains($targetId)) }
            if ($enable) {
                if (Get-CurrentServerProc -ProfileId $targetId) {
                    Send-Json -Response $res -Data @{ ok = $false; error = "Server '$targetId' is already running." } -StatusCode 409
                    continue
                }
                $portCheck = Test-ProfilePortConflicts -RootDir $RootDir -ProfileId $targetId
                if ($portCheck.hasConflict) {
                    Send-Json -Response $res -Data @{ ok = $false; error = "Port conflict: $($portCheck.message). Change ports in Server Settings first." } -StatusCode 409
                    continue
                }
                $serverExeInstalled = (Test-Path -LiteralPath (Join-Path $RootDir "server\ShooterGame\Binaries\Win64\ShooterGameServer.exe"))
                $act = Get-ArkInstallUpdateActivity -ServerExeInstalled $serverExeInstalled
                [void]$script:PendingAutoStartAfterInstall.Add($targetId)
                $script:PendingAutoStartSawRunningByProfile[$targetId] = [bool]$act.running
                if ($script:AutoStartNoticeByProfile.ContainsKey($targetId)) {
                    [void]$script:AutoStartNoticeByProfile.Remove($targetId)
                }
                Save-PendingAutoStartState
                Write-MgrLog -Category "server" -Level "info" -ProfileId $targetId -Action "Auto-Start Queued" -Detail "Queued '$targetId' to start automatically once install/update finishes."
                if (-not $act.running -and $serverExeInstalled) {
                    Invoke-PendingAutoStartCheck -Force
                }
                $stillQueued = $script:PendingAutoStartAfterInstall.Contains($targetId)
                Send-Json -Response $res -Data @{
                    ok             = $true
                    profileId      = $targetId
                    queued         = $stillQueued
                    queuedProfiles = @($script:PendingAutoStartAfterInstall)
                    message        = if ($stillQueued) { "Auto-Start armed for '$targetId' - server will launch automatically once install/update finishes." } else { "Install/update already finished - starting '$targetId' now!" }
                }
            }
            else {
                [void]$script:PendingAutoStartAfterInstall.Remove($targetId)
                if ($script:PendingAutoStartSawRunningByProfile.ContainsKey($targetId)) {
                    [void]$script:PendingAutoStartSawRunningByProfile.Remove($targetId)
                }
                Save-PendingAutoStartState
                Write-MgrLog -Category "server" -Level "info" -ProfileId $targetId -Action "Auto-Start Cancelled" -Detail "Cancelled queued auto-start for '$targetId'."
                Send-Json -Response $res -Data @{
                    ok             = $true
                    profileId      = $targetId
                    queued         = $false
                    queuedProfiles = @($script:PendingAutoStartAfterInstall)
                    message        = "Cancelled queued auto-start for '$targetId'."
                }
            }
            continue
        }

        if ($method -eq "POST" -and $path -eq "/api/server/start") {
            $body = Read-RequestJson -Request $req
            $targetId = if ($body.ContainsKey("profileId") -and $body["profileId"]) { Sanitize-ProfileId ([string]$body["profileId"]) $script:CurrentProfileId } else { $script:CurrentProfileId }
            $checkUpdatesOnStart = if ($body.ContainsKey("checkUpdatesOnStart")) { [bool]$body["checkUpdatesOnStart"] } else { $false }
            [void](Set-ActiveProfileContext -ProfileId $targetId)
            $srvExeOk = (Test-Path -LiteralPath (Join-Path $RootDir "server\ShooterGame\Binaries\Win64\ShooterGameServer.exe"))
            $actStart = Get-ArkInstallUpdateActivity -ServerExeInstalled $srvExeOk
            if ($actStart.running) {
                Send-Json -Response $res -Data @{ ok = $false; installRunning = $true; error = "ARK Server install/update is currently in progress. Click 'Auto-Start When Ready' to launch automatically once it finishes." } -StatusCode 409
                continue
            }
            if (Get-CurrentServerProc -ProfileId $targetId) {
                Send-Json -Response $res -Data @{ ok = $false; error = "Profile '$targetId' is already running." } -StatusCode 409
                continue
            }
            $portCheck = Test-ProfilePortConflicts -RootDir $RootDir -ProfileId $targetId
            if ($portCheck.hasConflict) {
                Write-MgrLog -Category "server" -Level "warn" -ProfileId $targetId -Action "Server Start Blocked" -Detail "Port conflict: $($portCheck.message)"
                Send-Json -Response $res -Data @{ ok = $false; error = "Port conflict: $($portCheck.message). Change ports in Server Settings first." } -StatusCode 409
                continue
            }
            [void](Sync-ProfileInstance -RootDir $RootDir -ProfileId $targetId)
            if (-not (Test-Path $LaunchScript)) {
                Send-Json -Response $res -Data @{ ok = $false; error = "launch-server.ps1 not found." } -StatusCode 404
                continue
            }
            if ($script:PendingAutoStartAfterInstall.Contains($targetId)) {
                [void]$script:PendingAutoStartAfterInstall.Remove($targetId)
                Save-PendingAutoStartState
            }
            if ($script:PendingAutoStartSawRunningByProfile.ContainsKey($targetId)) {
                [void]$script:PendingAutoStartSawRunningByProfile.Remove($targetId)
            }
            if (Get-Command -Name "Clear-ProfileCrashLoopState" -ErrorAction SilentlyContinue) {
                Clear-ProfileCrashLoopState -ProfileId $targetId
            }

            $outdatedMods = 0
            $needArkSrvUpd = $false
            $needMgrUpd = $false
            $mgrUpdInfo = $null
            $updNotes = [System.Collections.Generic.List[string]]::new()

            if ($checkUpdatesOnStart) {
                $arkUpd = $null
                try { $arkUpd = Invoke-UpdateCheck } catch { }
                try { $mgrUpdInfo = Invoke-ManagerUpdateCheck } catch { }
                if ($null -ne $arkUpd) {
                    $needArkSrvUpd = [bool]$arkUpd.serverUpdateAvailable
                    if ($null -ne $arkUpd.modUpdatesCount) { $outdatedMods = [int]$arkUpd.modUpdatesCount }
                }
                $needMgrUpd = ($null -ne $mgrUpdInfo -and [bool]$mgrUpdInfo.updateAvailable -and -not [bool]$mgrUpdInfo.dirty -and (Test-Path -LiteralPath $UpdateManagerScript))

                if ($needArkSrvUpd) {
                    $otherSrvs = @(Get-Process -Name "ShooterGameServer" -ErrorAction SilentlyContinue)
                    if ($otherSrvs.Count -eq 0) {
                        $cfgStartUpd = Read-ConfigBat
                        $rootScExe = Join-Path $RootDir "steamcmd\steamcmd.exe"
                        $serverRootDir = Join-Path $RootDir "server"
                        $branch = if ([string]::IsNullOrWhiteSpace($cfgStartUpd["STEAM_BRANCH"])) { "" } else { $cfgStartUpd["STEAM_BRANCH"].Trim() }
                        $betaArg = if ($branch -and $branch -ine "public") { "-beta $branch " } else { "" }
                        $escSc = $rootScExe.Replace("'", "''")
                        $escSrv = $serverRootDir.Replace("'", "''")
                        $escBat = $UpdateBat.Replace("'", "''")
                        $escRoot = $RootDir.Replace("'", "''")
                        $escBeta = $betaArg.Replace("'", "''")
                        $updScript = @"
Set-Location -LiteralPath '$escRoot'
if (Test-Path -LiteralPath '$escSc') {
    Write-Host 'Updating ARK Dedicated Server (App 376030)...' -ForegroundColor Cyan
    & '$escSc' +force_install_dir '$escSrv' +login anonymous +app_update 376030 ${escBeta}validate +quit
} elseif (Test-Path -LiteralPath '$escBat') {
    Write-Host 'Running install-or-update.bat...' -ForegroundColor Cyan
    & cmd.exe /c '"$escBat"'
} else {
    Write-Host 'Neither steamcmd.exe nor install-or-update.bat found!' -ForegroundColor Red
}
"@
                        [void]$script:PendingAutoStartAfterInstall.Add($targetId)
                        $script:PendingAutoStartSawRunningByProfile[$targetId] = $true
                        if ($script:AutoStartNoticeByProfile.ContainsKey($targetId)) {
                            [void]$script:AutoStartNoticeByProfile.Remove($targetId)
                        }
                        Save-PendingAutoStartState
                        $script:IntentionalStopByProfile[$targetId] = $false
                        [void](Write-ProfileMeta -RootDir $RootDir -ProfileId $targetId -Meta @{ expectedRunning = $true })
                        $encCmd = [Convert]::ToBase64String([System.Text.Encoding]::Unicode.GetBytes($updScript))
                        $procUpdStart = Start-Process -FilePath "powershell.exe" -ArgumentList @("-NoProfile", "-ExecutionPolicy", "Bypass", "-EncodedCommand", $encCmd) -WorkingDirectory $RootDir -PassThru
                        if ($procUpdStart -and $procUpdStart.Id) { [void]$script:ActiveInstallUpdatePids.Add([int]$procUpdStart.Id) }

                        $updNotes.Add("ARK Server update started")
                        if ($outdatedMods -gt 0) { $updNotes.Add("$outdatedMods mod update(s) after server update") }
                        if ($needMgrUpd) {
                            $uArgs = @(
                                "-NoProfile",
                                "-ExecutionPolicy", "Bypass",
                                "-File", ('"' + $UpdateManagerScript + '"'),
                                "-Repo", ('"' + $mgrUpdInfo.repo + '"'),
                                "-Branch", ('"' + $mgrUpdInfo.branch + '"'),
                                "-WaitPid", "$PID",
                                "-Relaunch"
                            )
                            Start-Process -FilePath "powershell.exe" -ArgumentList $uArgs -WorkingDirectory $RootDir | Out-Null
                            $updNotes.Add("ArkManager self-updating")
                        }
                        $msgUpd = "Pre-start update initiated (" + ($updNotes -join "; ") + "). Profile '$targetId' will auto-start as soon as the update finishes!"
                        Write-MgrLog -Category "updates" -Level "info" -ProfileId $targetId -Action "Pre-Start Update Initiated" -Detail $msgUpd
                        Send-Json -Response $res -Data @{
                            ok               = $true
                            profileId        = $targetId
                            updatingServer   = $true
                            managerUpdating  = $needMgrUpd
                            outdatedModCount = $outdatedMods
                            message          = $msgUpd
                        }
                        continue
                    }
                    else {
                        $updNotes.Add("skipped shared ARK binary update because another profile is running")
                    }
                }
                if ($outdatedMods -gt 0) { $updNotes.Add("updating $outdatedMods mod(s) before boot") }
            }

            $script:IntentionalStopByProfile[$targetId] = $false
            [void](Write-ProfileMeta -RootDir $RootDir -ProfileId $targetId -Meta @{ expectedRunning = $true })
            $launchArgs = @("-NoProfile", "-ExecutionPolicy", "Bypass", "-File", ('"' + $LaunchScript + '"'), "-ProfileId", $targetId)
            if (-not $checkUpdatesOnStart) { $launchArgs += "-SkipModUpdates" }
            Start-Process -FilePath "powershell.exe" -ArgumentList $launchArgs -WorkingDirectory $RootDir
            $script:LastPortalSyncAttemptByProfile[$targetId] = (Get-Date).AddMinutes(-5)
            $script:LastPortalStateCheckAtByProfile[$targetId] = (Get-Date).AddMinutes(-5)
            [void]$script:LastPortalSnapshotHashByProfile.Remove($targetId)

            if ($needMgrUpd) {
                $uArgs = @(
                    "-NoProfile",
                    "-ExecutionPolicy", "Bypass",
                    "-File", ('"' + $UpdateManagerScript + '"'),
                    "-Repo", ('"' + $mgrUpdInfo.repo + '"'),
                    "-Branch", ('"' + $mgrUpdInfo.branch + '"'),
                    "-WaitPid", "$PID",
                    "-Relaunch"
                )
                Start-Process -FilePath "powershell.exe" -ArgumentList $uArgs -WorkingDirectory $RootDir | Out-Null
                $updNotes.Add("ArkManager self-updating & restarting")
            }

            $noteOut = if ($updNotes.Count -gt 0) { " (" + ($updNotes -join "; ") + ")" } else { "" }
            Write-MgrLog -Category "server" -Level "ok" -ProfileId $targetId -Action "Server Start" -Detail "Launch initiated for profile '$targetId' (checkUpdatesOnStart=$checkUpdatesOnStart)$noteOut."
            Send-Json -Response $res -Data @{
                ok               = $true
                profileId        = $targetId
                updatingServer   = $false
                managerUpdating  = $needMgrUpd
                outdatedModCount = $outdatedMods
                message          = "Server launch initiated for '$targetId'!$noteOut"
            }
            continue
        }

        if ($method -eq "POST" -and $path -eq "/api/server/stop") {
            $body = Read-RequestJson -Request $req
            $targetId = if ($body.ContainsKey("profileId") -and $body["profileId"]) { Sanitize-ProfileId ([string]$body["profileId"]) $script:CurrentProfileId } else { $script:CurrentProfileId }
            [void](Set-ActiveProfileContext -ProfileId $targetId)
            $force = ($body["force"] -eq $true)
            $proc = Get-CurrentServerProc -ProfileId $targetId
            [void]$script:PendingAutoStartAfterInstall.Remove($targetId)
            if ($script:PendingAutoStartSawRunningByProfile.ContainsKey($targetId)) {
                [void]$script:PendingAutoStartSawRunningByProfile.Remove($targetId)
            }
            Save-PendingAutoStartState
            $script:IntentionalStopByProfile[$targetId] = $true
            [void](Write-ProfileMeta -RootDir $RootDir -ProfileId $targetId -Meta @{ expectedRunning = $false })
            if (-not $proc) {
                Send-Json -Response $res -Data @{ ok = $true; message = "Server '$targetId' is already stopped." }
                continue
            }
            if ($force) {
                Stop-Process -Id $proc.Id -Force -ErrorAction SilentlyContinue
                Write-MgrLog -Category "server" -Level "warn" -ProfileId $targetId -Action "Force Stop" -Detail "Killed ShooterGameServer process (PID $($proc.Id))."
                Send-Json -Response $res -Data @{ ok = $true; message = "Server '$targetId' force-stopped." }
                continue
            }
            $cfg = Read-ConfigBat
            if ($cfg["ENABLE_RCON"] -ine "true") {
                Send-Json -Response $res -Data @{ ok = $false; rconFailed = $true; error = "RCON is disabled in config.bat." }
                continue
            }
            try {
                $rconPort = [int]$cfg["RCON_PORT"]
                $rconPass = $cfg["ADMIN_PASSWORD"]
                $bdRes = Invoke-ActionBroadcastAndDelay -Cfg $cfg -ActionLabel "Server shutting down (saving world)" -NowLabel "Server shutting down - saving world!" -ActionKey "stop"
                [void][ArkRconClient]::Send("127.0.0.1", $rconPort, $rconPass, "SaveWorld")
                Start-Sleep -Seconds 2
                try { [void][ArkRconClient]::Send("127.0.0.1", $rconPort, $rconPass, "DoExit") } catch { }
                $script:LastPortalSyncAttemptByProfile[$targetId] = (Get-Date).AddMinutes(-5)
                $script:LastPortalStateCheckAtByProfile[$targetId] = (Get-Date).AddMinutes(-5)
                [void]$script:LastPortalSnapshotHashByProfile.Remove($targetId)
                $stopNote = if ($bdRes.broadcast -and $bdRes.delaySeconds -gt 0) { "Broadcast sent (waited $($bdRes.delaySeconds)s), saved world, and sent DoExit" } elseif ($bdRes.broadcast) { "Broadcast sent, saved world, and sent DoExit" } elseif ($bdRes.delaySeconds -gt 0) { "Waited $($bdRes.delaySeconds)s, saved world, and sent DoExit" } else { "Saved world and sent DoExit" }
                Write-MgrLog -Category "server" -Level "ok" -ProfileId $targetId -Action "Graceful Stop" -Detail "$stopNote via RCON."
                Send-Json -Response $res -Data @{ ok = $true; message = "$stopNote via RCON for '$targetId'." }
            }
            catch {
                Write-MgrLog -Category "server" -Level "error" -ProfileId $targetId -Action "Graceful Stop Failed" -Detail $_.Exception.Message
                Send-Json -Response $res -Data @{ ok = $false; rconFailed = $true; error = $_.Exception.Message }
            }
            continue
        }

        if ($method -eq "POST" -and $path -eq "/api/server/restart") {
            $body = Read-RequestJson -Request $req
            $targetId = if ($body.ContainsKey("profileId") -and $body["profileId"]) { Sanitize-ProfileId ([string]$body["profileId"]) $script:CurrentProfileId } else { $script:CurrentProfileId }
            [void](Set-ActiveProfileContext -ProfileId $targetId)
            $backupFirst = ($body["backupFirst"] -eq $true)
            $cfg = Read-ConfigBat
            [void]$script:PendingAutoStartAfterInstall.Remove($targetId)
            if ($script:PendingAutoStartSawRunningByProfile.ContainsKey($targetId)) {
                [void]$script:PendingAutoStartSawRunningByProfile.Remove($targetId)
            }
            Save-PendingAutoStartState
            $script:IntentionalStopByProfile[$targetId] = $true

            $proc = Get-CurrentServerProc -ProfileId $targetId
            if ($proc) {
                if ($cfg["ENABLE_RCON"] -ieq "true") {
                    try {
                        $rp = [int]$cfg["RCON_PORT"]; $pw = $cfg["ADMIN_PASSWORD"]
                        $rLabel = if ($backupFirst) { "Server restarting (saving & backing up)" } else { "Server restarting (saving world)" }
                        [void](Invoke-ActionBroadcastAndDelay -Cfg $cfg -ActionLabel $rLabel -NowLabel "$rLabel now!" -ActionKey "restart")
                        [void][ArkRconClient]::Send("127.0.0.1", $rp, $pw, "SaveWorld")
                        Start-Sleep -Seconds 2
                        try { [void][ArkRconClient]::Send("127.0.0.1", $rp, $pw, "DoExit") } catch { }
                    }
                    catch {
                        Write-MgrLog -Category "server" -Level "error" -ProfileId $targetId -Action "Graceful Restart Failed" -Detail ("RCON error: " + $_.Exception.Message)
                        Send-Json -Response $res -Data @{ ok = $false; rconFailed = $true; error = "RCON restart failed: $($_.Exception.Message)" }
                        continue
                    }
                    $waited = 0
                    while ($waited -lt 25 -and (Get-CurrentServerProc -ProfileId $targetId)) {
                        Start-Sleep -Seconds 1
                        $waited++
                    }
                }
                else {
                    Send-Json -Response $res -Data @{ ok = $false; error = "RCON must be enabled for graceful restart." }
                    continue
                }
            }
            if (Get-CurrentServerProc -ProfileId $targetId) {
                Send-Json -Response $res -Data @{ ok = $false; error = "Server did not exit within 25s. Wait or Force Stop, then Start." }
                continue
            }
            if ($backupFirst -and (Test-Path $BackupScript)) {
                $bs = Read-BackupSettings
                & powershell.exe -NoProfile -ExecutionPolicy Bypass -File $BackupScript -ProfileId $targetId -RetentionPolicy $bs.retentionPolicy -KeepDays $bs.keepDays -KeepCount $bs.keepCount -NoRconSave | Out-Null
            }
            $script:IntentionalStopByProfile[$targetId] = $false
            [void](Write-ProfileMeta -RootDir $RootDir -ProfileId $targetId -Meta @{ expectedRunning = $true })
            Start-Process -FilePath "powershell.exe" -ArgumentList @("-NoProfile", "-ExecutionPolicy", "Bypass", "-File", ('"' + $LaunchScript + '"'), "-ProfileId", $targetId) -WorkingDirectory $RootDir
            $script:LastPortalSyncAttemptByProfile[$targetId] = (Get-Date).AddMinutes(-5)
            $script:LastPortalStateCheckAtByProfile[$targetId] = (Get-Date).AddMinutes(-5)
            [void]$script:LastPortalSnapshotHashByProfile.Remove($targetId)
            Write-MgrLog -Category "server" -Level "ok" -ProfileId $targetId -Action "Graceful Restart" -Detail $(if ($backupFirst) { "Saved world, created backup, and restarted." } else { "Saved world and restarted (no backup)." })
            Send-Json -Response $res -Data @{ ok = $true; message = if ($backupFirst) { "Saved, backed up, and restarting '$targetId'!" } else { "Saved and restarting '$targetId'!" } }
            continue
        }

        if ($method -eq "POST" -and $path -eq "/api/server/priority") {
            $body = Read-RequestJson -Request $req
            $targetId = if ($body.ContainsKey("profileId") -and $body["profileId"]) { Sanitize-ProfileId ([string]$body["profileId"]) $script:CurrentProfileId } else { $script:CurrentProfileId }
            $level = [string]$body["priority"]
            if (@("Normal", "AboveNormal", "High") -notcontains $level) {
                Send-Json -Response $res -Data @{ ok = $false; error = "Priority must be Normal, AboveNormal, or High." } -StatusCode 400
                continue
            }
            $proc = Get-CurrentServerProc -ProfileId $targetId
            if (-not $proc) {
                Send-Json -Response $res -Data @{ ok = $false; error = "Server '$targetId' is not running." }
                continue
            }
            $proc.PriorityClass = [System.Diagnostics.ProcessPriorityClass]::$level
            Write-MgrLog -Category "server" -Level "info" -ProfileId $targetId -Action "CPU Priority" -Detail "Set priority to $level."
            Send-Json -Response $res -Data @{ ok = $true; priority = $level; message = "Set '$targetId' priority to $level." }
            continue
        }

        if ($method -eq "POST" -and $path -eq "/api/server/update") {
            if (Get-Process -Name "ShooterGameServer" -ErrorAction SilentlyContinue) {
                Send-Json -Response $res -Data @{ ok = $false; error = "Stop all running servers before updating shared ARK files." } -StatusCode 409
                continue
            }
            $srvExeUpd = (Test-Path -LiteralPath (Join-Path $RootDir "server\ShooterGame\Binaries\Win64\ShooterGameServer.exe"))
            $actUpd = Get-ArkInstallUpdateActivity -ServerExeInstalled $srvExeUpd
            if ($actUpd.running) {
                Send-Json -Response $res -Data @{ ok = $false; error = "An ARK Server install or update is already running." } -StatusCode 409
                continue
            }
            $procUpd = Start-Process -FilePath "cmd.exe" -ArgumentList @("/c", ('"' + $UpdateBat + '"')) -WorkingDirectory $RootDir -PassThru
            if ($procUpd -and $procUpd.Id) { [void]$script:ActiveInstallUpdatePids.Add([int]$procUpd.Id) }
            Write-MgrLog -Category "server" -Level "info" -Action "Update Server" -Detail "Launched install-or-update.bat."
            Send-Json -Response $res -Data @{ ok = $true; message = "Launched install-or-update.bat in a new console window." }
            continue
        }

        if ($method -eq "POST" -and $path -eq "/api/server/stop-and-update") {
            $body = Read-RequestJson -Request $req
            $targetId = if ($body.ContainsKey("profileId") -and $body["profileId"]) { Sanitize-ProfileId ([string]$body["profileId"]) $script:CurrentProfileId } else { $script:CurrentProfileId }
            [void](Set-ActiveProfileContext -ProfileId $targetId)
            $cfg = Read-ConfigBat
            $proc = Get-CurrentServerProc -ProfileId $targetId
            $wasRunning = ($null -ne $proc)
            $restartAfter = if ($body.ContainsKey("restartAfter")) { [bool]$body["restartAfter"] } else { $wasRunning }

            # Block if any OTHER profile's ShooterGameServer.exe is running
            $allSrvProcs = @(Get-Process -Name "ShooterGameServer" -ErrorAction SilentlyContinue)
            $otherProcs = if ($wasRunning) { @($allSrvProcs | Where-Object { $_.Id -ne $proc.Id }) } else { $allSrvProcs }
            if ($otherProcs.Count -gt 0) {
                Send-Json -Response $res -Data @{ ok = $false; error = "Stop all other running server profiles before updating shared ARK files." } -StatusCode 409
                continue
            }

            if ($wasRunning) {
                if ($cfg["ENABLE_RCON"] -ine "true") {
                    Send-Json -Response $res -Data @{ ok = $false; error = "RCON is disabled; stop the server manually first." } -StatusCode 400
                    continue
                }
                [void]$script:PendingAutoStartAfterInstall.Remove($targetId)
                if ($script:PendingAutoStartSawRunningByProfile.ContainsKey($targetId)) {
                    [void]$script:PendingAutoStartSawRunningByProfile.Remove($targetId)
                }
                Save-PendingAutoStartState
                $script:IntentionalStopByProfile[$targetId] = $true
                try {
                    $rp = [int]$cfg["RCON_PORT"]; $pw = $cfg["ADMIN_PASSWORD"]
                    try { [void][ArkRconClient]::Send("127.0.0.1", $rp, $pw, "Broadcast Server stopping for ARK update - saving world!") } catch { }
                    [void][ArkRconClient]::Send("127.0.0.1", $rp, $pw, "SaveWorld")
                    Start-Sleep -Seconds 2
                    try { [void][ArkRconClient]::Send("127.0.0.1", $rp, $pw, "DoExit") } catch { }
                }
                catch {
                    Write-MgrLog -Category "updates" -Level "error" -ProfileId $targetId -Action "Stop & Update Failed" -Detail ("RCON error: " + $_.Exception.Message)
                    Send-Json -Response $res -Data @{ ok = $false; rconFailed = $true; error = "RCON stop failed: $($_.Exception.Message)" }
                    continue
                }
                $waited = 0
                while ($waited -lt 25 -and (Get-CurrentServerProc -ProfileId $targetId)) {
                    Start-Sleep -Seconds 1
                    $waited++
                }
                if (Get-CurrentServerProc -ProfileId $targetId) {
                    Send-Json -Response $res -Data @{ ok = $false; error = "Server did not exit within 25s. Force Stop first, then update." }
                    continue
                }
            }

            $rootScExe = Join-Path $RootDir "steamcmd\steamcmd.exe"
            $serverRootDir = Join-Path $RootDir "server"
            $branch = if ([string]::IsNullOrWhiteSpace($cfg["STEAM_BRANCH"])) { "" } else { $cfg["STEAM_BRANCH"].Trim() }
            $betaArg = if ($branch -and $branch -ine "public") { "-beta $branch " } else { "" }

            if ($restartAfter) {
                [void]$script:PendingAutoStartAfterInstall.Add($targetId)
                $script:PendingAutoStartSawRunningByProfile[$targetId] = $true
                if ($script:AutoStartNoticeByProfile.ContainsKey($targetId)) {
                    [void]$script:AutoStartNoticeByProfile.Remove($targetId)
                }
                Save-PendingAutoStartState
                $script:IntentionalStopByProfile[$targetId] = $false
                [void](Write-ProfileMeta -RootDir $RootDir -ProfileId $targetId -Meta @{ expectedRunning = $true })
            }

            $escSc = $rootScExe.Replace("'", "''")
            $escSrv = $serverRootDir.Replace("'", "''")
            $escBat = $UpdateBat.Replace("'", "''")
            $escRoot = $RootDir.Replace("'", "''")
            $escBeta = $betaArg.Replace("'", "''")

            $updScript = @"
Set-Location -LiteralPath '$escRoot'
if (Test-Path -LiteralPath '$escSc') {
    Write-Host 'Updating ARK Dedicated Server (App 376030)...' -ForegroundColor Cyan
    & '$escSc' +force_install_dir '$escSrv' +login anonymous +app_update 376030 ${escBeta}validate +quit
} elseif (Test-Path -LiteralPath '$escBat') {
    Write-Host 'Running install-or-update.bat...' -ForegroundColor Cyan
    & cmd.exe /c '"$escBat"'
} else {
    Write-Host 'Neither steamcmd.exe nor install-or-update.bat found!' -ForegroundColor Red
}
"@
            $encCmd = [Convert]::ToBase64String([System.Text.Encoding]::Unicode.GetBytes($updScript))
            $procStopUpd = Start-Process -FilePath "powershell.exe" -ArgumentList @("-NoProfile", "-ExecutionPolicy", "Bypass", "-EncodedCommand", $encCmd) -WorkingDirectory $RootDir -PassThru
            if ($procStopUpd -and $procStopUpd.Id) { [void]$script:ActiveInstallUpdatePids.Add([int]$procStopUpd.Id) }
            Write-MgrLog -Category "updates" -Level "info" -ProfileId $targetId -Action "Stop & Update Server" -Detail "Started detached ARK Server update (wasRunning=$wasRunning; restartAfter=$restartAfter)."
            Send-Json -Response $res -Data @{
                ok      = $true
                queued  = [bool]$restartAfter
                message = if ($restartAfter) { "Server stopped & ARK update started in a new window. Auto-Start is armed - profile '$targetId' will relaunch automatically once finished (you can cancel from the Dashboard banner)." } else { "ARK Server update started in a new window." }
            }
            continue
        }

        # --- Players ---
        if ($method -eq "GET" -and $path -eq "/api/players") {
            $cfg = Read-ConfigBat
            $onlineRes = Get-OnlinePlayersViaRcon -Cfg $cfg
            $banned = Read-SteamIdList -Paths @($BanListSaved, $BanListBin)
            $whitelist = Read-SteamIdList -Paths @($WhitelistPath)
            $admins = Read-SteamIdList -Paths @($AdminListPath)
            Send-Json -Response $res -Data @{
                ok         = $true
                rconOnline = [bool]$onlineRes.rconOnline
                error      = $onlineRes.error
                online     = @($onlineRes.players)
                banned     = @($banned)
                whitelist  = @($whitelist)
                admins     = @($admins)
            }
            continue
        }

        if ($method -eq "POST" -and $path -eq "/api/players/action") {
            $body = Read-RequestJson -Request $req
            $action = [string]$body["action"]
            $steamId = ([string]$body["steamId"]).Trim()
            $message = ([string]$body["message"]).Trim()
            $cfg = Read-ConfigBat

            if ($steamId -notmatch '^\d{17}$') {
                Send-Json -Response $res -Data @{ ok = $false; error = "Enter a valid 17-digit Steam64 ID." } -StatusCode 400
                continue
            }

            switch ($action) {
                "kick" {
                    $out = [ArkRconClient]::Send("127.0.0.1", [int]$cfg["RCON_PORT"], $cfg["ADMIN_PASSWORD"], "KickPlayer $steamId")
                    Write-MgrLog -Category "rcon" -Level "warn" -Action "Player Action (kick)" -Detail "Target SteamID $steamId"
                    Send-Json -Response $res -Data @{ ok = $true; message = "Kicked $steamId"; output = $out }
                }
                "ban" {
                    $out = ""
                    if (Get-CurrentServerProc) {
                        try { $out = [ArkRconClient]::Send("127.0.0.1", [int]$cfg["RCON_PORT"], $cfg["ADMIN_PASSWORD"], "BanPlayer $steamId") } catch { }
                    }
                    Add-SteamIdToFile -Path $BanListSaved -SteamId $steamId
                    Write-MgrLog -Category "rcon" -Level "warn" -Action "Player Action (ban)" -Detail "Target SteamID $steamId"
                    Send-Json -Response $res -Data @{ ok = $true; message = "Banned $steamId"; output = $out }
                }
                "unban" {
                    $out = ""
                    if (Get-CurrentServerProc) {
                        try { $out = [ArkRconClient]::Send("127.0.0.1", [int]$cfg["RCON_PORT"], $cfg["ADMIN_PASSWORD"], "UnbanPlayer $steamId") } catch { }
                    }
                    Remove-SteamIdFromFile -Path $BanListSaved -SteamId $steamId
                    Remove-SteamIdFromFile -Path $BanListBin -SteamId $steamId
                    Write-MgrLog -Category "rcon" -Level "info" -Action "Player Action (unban)" -Detail "Target SteamID $steamId"
                    Send-Json -Response $res -Data @{ ok = $true; message = "Unbanned $steamId"; output = $out }
                }
                "chat" {
                    if ([string]::IsNullOrWhiteSpace($message)) {
                        Send-Json -Response $res -Data @{ ok = $false; error = "Message cannot be empty." } -StatusCode 400
                        break
                    }
                    $safeMsg = $message -replace '[\r\n"]', ' '
                    $out = [ArkRconClient]::Send("127.0.0.1", [int]$cfg["RCON_PORT"], $cfg["ADMIN_PASSWORD"], "ServerChatTo `"$steamId`" $safeMsg")
                    Write-MgrLog -Category "rcon" -Level "info" -Action "Player Action (chat)" -Detail "Target SteamID ${steamId}: $safeMsg"
                    Send-Json -Response $res -Data @{ ok = $true; message = "Sent message to $steamId"; output = $out }
                }
                "whitelist_add" {
                    Add-SteamIdToFile -Path $WhitelistPath -SteamId $steamId
                    Write-MgrLog -Category "rcon" -Level "info" -Action "Player Action (whitelist_add)" -Detail "Target SteamID $steamId"
                    Send-Json -Response $res -Data @{ ok = $true; message = "Added $steamId to whitelist." }
                }
                "whitelist_remove" {
                    Remove-SteamIdFromFile -Path $WhitelistPath -SteamId $steamId
                    Write-MgrLog -Category "rcon" -Level "info" -Action "Player Action (whitelist_remove)" -Detail "Target SteamID $steamId"
                    Send-Json -Response $res -Data @{ ok = $true; message = "Removed $steamId from whitelist." }
                }
                "admin_add" {
                    Add-SteamIdToFile -Path $AdminListPath -SteamId $steamId
                    Write-MgrLog -Category "rcon" -Level "info" -Action "Player Action (admin_add)" -Detail "Target SteamID $steamId"
                    Send-Json -Response $res -Data @{ ok = $true; message = "Added $steamId to admin list." }
                }
                "admin_remove" {
                    Remove-SteamIdFromFile -Path $AdminListPath -SteamId $steamId
                    Write-MgrLog -Category "rcon" -Level "info" -Action "Player Action (admin_remove)" -Detail "Target SteamID $steamId"
                    Send-Json -Response $res -Data @{ ok = $true; message = "Removed $steamId from admin list." }
                }
                default {
                    Send-Json -Response $res -Data @{ ok = $false; error = "Unknown player action: $action" } -StatusCode 400
                }
            }
            continue
        }

        # --- Updates & Automation ---
        if ($method -eq "GET" -and $path -eq "/api/updates/check") {
            $cached = ($req.QueryString["cached"] -eq "1")
            if ($cached -and (Test-Path $UpdateCachePath)) {
                $reconciled = Sync-UpdateCacheToConfiguredMods
                if ($null -ne $reconciled) {
                    $cfgIds = @(Get-AllConfiguredModIds -Cfg (Read-ConfigBat))
                    $cachedIds = @($reconciled.mods | ForEach-Object { [string]$_.id })
                    $missingConfigured = @($cfgIds | Where-Object { $cachedIds -notcontains $_ })
                    if ($missingConfigured.Count -eq 0) {
                        Send-Json -Response $res -Data $reconciled
                        continue
                    }
                }
            }
            Send-Json -Response $res -Data (Invoke-UpdateCheck)
            continue
        }

        if ($method -eq "GET" -and $path -eq "/api/remote-control") {
            $rc = Read-RemoteControlSettings
            if ([string]::IsNullOrWhiteSpace($rc.remoteKey)) {
                $rc.remoteKey = New-RandomRemoteKey
                Write-RemoteControlSettings -Settings $rc
            }
            $pairUrl = if ($rc.portalUrl -and $rc.remoteKey) { "$($rc.portalUrl.TrimEnd('/'))/#admin=$($rc.remoteKey)" } else { "" }
            Send-Json -Response $res -Data @{
                ok           = $true
                settings     = $rc
                pairUrl      = $pairUrl
                status       = $script:RemoteLastStatus
                adminActive  = [bool]$script:RemoteAdminActive
                lastError    = $script:RemoteLastError
                lastBeaconAt = $script:RemoteLastBeaconAt.ToString("o")
            }
            continue
        }
        if ($method -eq "POST" -and $path -eq "/api/remote-control") {
            $body = Read-RequestJson -Request $req
            $cur = Read-RemoteControlSettings
            $bakedPortalUrl = "https://arkmanager-vercel-portal.vercel.app"
            $en = if ($body.ContainsKey("enabled")) { [bool]$body["enabled"] } else { [bool]$cur.enabled }
            $pUrl = $bakedPortalUrl
            $hLbl = if ($body.ContainsKey("hostLabel") -and -not [string]::IsNullOrWhiteSpace([string]$body["hostLabel"])) { ([string]$body["hostLabel"]).Trim() } else { $cur.hostLabel }
            $rKey = if ($body.ContainsKey("remoteKey")) { ([string]$body["remoteKey"]).Trim() } else { $cur.remoteKey }
            if ($en -and $rKey.Length -lt 16) {
                Send-Json -Response $res -Data @{ ok = $false; error = "Remote Key must be at least 16 characters." } -StatusCode 400
                continue
            }
            if (-not $rKey) { $rKey = New-RandomRemoteKey }
            $nextRc = @{
                enabled   = $en
                portalUrl = $pUrl
                remoteKey = $rKey
                hostLabel = $hLbl
            }
            Write-RemoteControlSettings -Settings $nextRc
            if ($en) {
                try { Invoke-RemoteRelayTick -ForceSnapshot } catch { }
            } else {
                $script:RemoteLastStatus = "off"
                $script:RemoteAdminActive = $false
                $script:RemoteLastError = $null
            }
            try { [void](Invoke-AutoCloudConfigSync) } catch { }
            Write-MgrLog -Category "system" -Level "ok" -Action "Remote Control Updated" -Detail "Remote Phone Web Manager $(if ($en) { 'enabled' } else { 'disabled' })."
            $pairUrl = "$($pUrl.TrimEnd('/'))/#admin=$rKey"
            Send-Json -Response $res -Data @{
                ok          = $true
                settings    = $nextRc
                pairUrl     = $pairUrl
                status      = $script:RemoteLastStatus
                adminActive = [bool]$script:RemoteAdminActive
                lastError   = $script:RemoteLastError
                message     = if ($en) { "Remote Phone Web Manager enabled & synced!" } else { "Remote Phone Web Manager disabled." }
            }
            continue
        }
        if ($method -eq "POST" -and $path -eq "/api/remote-control/regenerate") {
            $cur = Read-RemoteControlSettings
            $cur.remoteKey = New-RandomRemoteKey
            Write-RemoteControlSettings -Settings $cur
            if ($cur.enabled) {
                try { Invoke-RemoteRelayTick -ForceSnapshot } catch { }
            }
            try { [void](Invoke-AutoCloudConfigSync) } catch { }
            Write-MgrLog -Category "system" -Level "warn" -Action "Remote Key Regenerated" -Detail "Generated a new Remote Phone Web Manager key (previous phones revoked)."
            $pairUrl = "$($cur.portalUrl.TrimEnd('/'))/#admin=$($cur.remoteKey)"
            Send-Json -Response $res -Data @{
                ok       = $true
                settings = $cur
                pairUrl  = $pairUrl
                status   = $script:RemoteLastStatus
                message  = "Generated new Remote Key! Re-pair your phone to reconnect."
            }
            continue
        }

        if ($method -eq "GET" -and $path -eq "/api/system/boot-autostart") {
            Send-Json -Response $res -Data @{ ok = $true; status = (Get-BootAutoStartStatus -RootDir $RootDir) }
            continue
        }
        if ($method -eq "POST" -and $path -eq "/api/system/boot-autostart") {
            $body = Read-RequestJson -Request $req
            $en = [bool]$body["enabled"]
            $profs = @(@($body["profiles"]) | Where-Object { -not [string]::IsNullOrWhiteSpace([string]$_) } | ForEach-Object { [string]$_ })
            $baRes = Set-BootAutoStartTask -RootDir $RootDir -Enabled $en -AutoStartProfiles $profs
            if ($baRes.ok) {
                Write-MgrLog -Category "system" -Level "ok" -Action "Boot Auto-Start Updated" -Detail $baRes.message
            }
            Send-Json -Response $res -Data $baRes -StatusCode $(if ($baRes.ok) { 200 } else { 500 })
            continue
        }

        if ($method -eq "POST" -and $path -eq "/api/system/boot-autostart/toggle-profile") {
            $body = Read-RequestJson -Request $req
            $profId = Sanitize-ProfileId -Value ([string]$body["profileId"]) -Fallback ""
            $enableProf = [bool]$body["enabled"]
            if (-not $profId) {
                Send-Json -Response $res -Data @{ ok = $false; error = "Profile ID is required." } -StatusCode 400
                continue
            }
            $curBa = Get-BootAutoStartStatus -RootDir $RootDir
            $set = [System.Collections.Generic.HashSet[string]]::new([System.StringComparer]::OrdinalIgnoreCase)
            foreach ($ep in @($curBa.profiles)) { if ($ep) { [void]$set.Add([string]$ep) } }
            if ($enableProf) { [void]$set.Add($profId) } else { [void]$set.Remove($profId) }
            $nextProfiles = @($set)
            $baRes = Set-BootAutoStartTask -RootDir $RootDir -Enabled ($nextProfiles.Count -gt 0) -AutoStartProfiles $nextProfiles
            if ($baRes.ok) {
                $actionTxt = if ($enableProf) { "Enabled boot auto-start task for '$profId'." } else { "Removed boot auto-start task for '$profId'." }
                Write-MgrLog -Category "system" -Level "ok" -ProfileId $profId -Action "Boot Auto-Start Updated" -Detail $actionTxt
                $baRes["message"] = $actionTxt
            }
            Send-Json -Response $res -Data $baRes -StatusCode $(if ($baRes.ok) { 200 } else { 500 })
            continue
        }

        if ($method -eq "GET" -and $path -eq "/api/automation") {
            $mTxt = if ($script:MaintStatusTextByProfile.ContainsKey($script:CurrentProfileId)) { [string]$script:MaintStatusTextByProfile[$script:CurrentProfileId] } else { "" }
            Send-Json -Response $res -Data @{
                ok                  = $true
                settings            = (Read-AutoSettings)
                watchdogHeartbeatAt = $(if ($null -ne $script:LastWatchdogHeartbeatAt) { $script:LastWatchdogHeartbeatAt.ToString("o") } else { $null })
                bootAutoStart       = $(if (Get-Command -Name "Get-BootAutoStartStatus" -ErrorAction SilentlyContinue) { Get-BootAutoStartStatus -RootDir $RootDir } else { $null })
                maintenanceStatus   = @{
                    stateText   = $mTxt
                    pendingWipe = [bool]($script:PendingPostRestartWipeByProfile.ContainsKey($script:CurrentProfileId))
                }
            }
            continue
        }
        if ($method -eq "POST" -and $path -eq "/api/automation") {
            $body = Read-RequestJson -Request $req
            $cur = Read-AutoSettings
            $autoChkEn = if ($body.ContainsKey("autoCheckUpdatesEnabled")) { [bool]$body["autoCheckUpdatesEnabled"] } else { [bool]$cur.autoCheckUpdatesEnabled }
            $chkStartup = if ($body.ContainsKey("checkUpdatesOnStartup")) { [bool]$body["checkUpdatesOnStartup"] } else { [bool]$cur.checkUpdatesOnStartup }
            $hours = if ($body.ContainsKey("autoCheckUpdatesHours")) { [int]$body["autoCheckUpdatesHours"] } else { [int]$cur.autoCheckUpdatesHours }
            if ($hours -eq 0 -and -not $body.ContainsKey("autoCheckUpdatesEnabled")) {
                $autoChkEn = $false
                $hours = 6
            }
            $crash = if ($body.ContainsKey("crashAutoRestart")) { [bool]$body["crashAutoRestart"] } else { $cur.crashAutoRestart }
            $autoUpdMgr = if ($body.ContainsKey("autoUpdateManager")) { [bool]$body["autoUpdateManager"] } else { [bool]$cur.autoUpdateManager }
            $autoUpdMods = if ($body.ContainsKey("autoUpdateMods")) { [bool]$body["autoUpdateMods"] } else { [bool]$cur.autoUpdateMods }
            $autoUpdSrv = if ($body.ContainsKey("autoUpdateServer")) { [bool]$body["autoUpdateServer"] } else { [bool]$cur.autoUpdateServer }
            $autoKickPhant = if ($body.ContainsKey("autoKickPhantomPlayers")) { [bool]$body["autoKickPhantomPlayers"] } else { [bool]$cur.autoKickPhantomPlayers }
            $actBc = if ($body.ContainsKey("actionBroadcastEnabled")) { [bool]$body["actionBroadcastEnabled"] } else { $cur.actionBroadcastEnabled }
            $actDl = if ($body.ContainsKey("actionDelayEnabled")) { [bool]$body["actionDelayEnabled"] } else { $cur.actionDelayEnabled }
            $actSec = if ($body.ContainsKey("actionDelaySeconds")) { [int]$body["actionDelaySeconds"] } else { $cur.actionDelaySeconds }
            $actTpl = if ($body.ContainsKey("actionBroadcastTemplate")) { ([string]$body["actionBroadcastTemplate"]).Trim() } else { [string]$cur.actionBroadcastTemplate }
            $defMsgs = Get-DefaultActionBroadcastMessages
            $actMsgs = @{}
            foreach ($mk in @("stop", "restart", "backup", "save", "dinoWipe", "maintenance")) {
                $actMsgs[$mk] = if ($cur.actionBroadcastMessages -and $cur.actionBroadcastMessages.ContainsKey($mk)) { [string]$cur.actionBroadcastMessages[$mk] } else { [string]$defMsgs[$mk] }
            }
            if ($body.ContainsKey("actionBroadcastMessages") -and $null -ne $body["actionBroadcastMessages"]) {
                $bm = $body["actionBroadcastMessages"]
                foreach ($mk in @("stop", "restart", "backup", "save", "dinoWipe", "maintenance")) {
                    $hasK = if ($bm -is [hashtable]) { $bm.ContainsKey($mk) } else { ($null -ne $bm.PSObject.Properties[$mk]) }
                    if ($hasK) {
                        $mv = if ($bm -is [hashtable]) { ([string]$bm[$mk]).Trim() } else { ([string]$bm.$mk).Trim() }
                        if ($mv.Length -gt 160) { $mv = $mv.Substring(0, 160) }
                        $actMsgs[$mk] = if ([string]::IsNullOrWhiteSpace($mv)) { [string]$defMsgs[$mk] } else { $mv }
                    }
                }
            }
            $mEn = if ($body.ContainsKey("maintEnabled")) { [bool]$body["maintEnabled"] } else { $cur.maintEnabled }
            $mStart = if ($body.ContainsKey("maintWindowStart")) { ([string]$body["maintWindowStart"]).Trim() } else { [string]$cur.maintWindowStart }
            $mEnd = if ($body.ContainsKey("maintWindowEnd")) { ([string]$body["maintWindowEnd"]).Trim() } else { [string]$cur.maintWindowEnd }
            $mDays = if ($body.ContainsKey("maintIntervalDays")) { [int]$body["maintIntervalDays"] } else { [int]$cur.maintIntervalDays }
            $mDelayP = if ($body.ContainsKey("maintDelayIfPlayers")) { [bool]$body["maintDelayIfPlayers"] } else { $cur.maintDelayIfPlayers }
            $mForceE = if ($body.ContainsKey("maintForceAtWindowEnd")) { [bool]$body["maintForceAtWindowEnd"] } else { $cur.maintForceAtWindowEnd }
            $mRestart = if ($body.ContainsKey("maintRestartServer")) { [bool]$body["maintRestartServer"] } else { $cur.maintRestartServer }
            $mBackup = if ($body.ContainsKey("maintBackupBeforeRestart")) { [bool]$body["maintBackupBeforeRestart"] } else { $cur.maintBackupBeforeRestart }
            $mWipe = if ($body.ContainsKey("maintWildDinoWipe")) { [bool]$body["maintWildDinoWipe"] } else { $cur.maintWildDinoWipe }
            $mUpdMods = if ($body.ContainsKey("maintUpdateMods")) { [bool]$body["maintUpdateMods"] } else { $cur.maintUpdateMods }
            $mUpdSrv = if ($body.ContainsKey("maintUpdateServer")) { [bool]$body["maintUpdateServer"] } else { $cur.maintUpdateServer }
            $mUpdSc = if ($body.ContainsKey("maintUpdateSteamCmd")) { [bool]$body["maintUpdateSteamCmd"] } else { $cur.maintUpdateSteamCmd }
            $mUpdMgr = if ($body.ContainsKey("maintUpdateManager")) { [bool]$body["maintUpdateManager"] } else { $cur.maintUpdateManager }

            if ($hours -lt 1 -or $hours -gt 168) {
                Send-Json -Response $res -Data @{ ok = $false; error = "Update check interval must be 1-168 hours." } -StatusCode 400
                continue
            }
            if ($actSec -lt 1 -or $actSec -gt 120) {
                Send-Json -Response $res -Data @{ ok = $false; error = "Delay must be between 1 and 120 seconds." } -StatusCode 400
                continue
            }
            if ($mStart -notmatch '^([01]\d|2[0-3]):[0-5]\d$' -or $mEnd -notmatch '^([01]\d|2[0-3]):[0-5]\d$') {
                Send-Json -Response $res -Data @{ ok = $false; error = "Maintenance window times must be valid HH:mm (24h)." } -StatusCode 400
                continue
            }
            if ($mDays -lt 1 -or $mDays -gt 30) {
                Send-Json -Response $res -Data @{ ok = $false; error = "Maintenance interval must be 1-30 days." } -StatusCode 400
                continue
            }
            if ($actTpl.Length -gt 160) { $actTpl = $actTpl.Substring(0, 160) }
            if ([string]::IsNullOrWhiteSpace($actTpl)) { $actTpl = "{action} in {delay}s!" }
            $s = @{
                autoCheckUpdatesEnabled  = $autoChkEn
                checkUpdatesOnStartup    = $chkStartup
                autoCheckUpdatesHours    = $hours
                autoUpdateManager        = $autoUpdMgr
                autoUpdateMods           = $autoUpdMods
                autoUpdateServer         = $autoUpdSrv
                crashAutoRestart         = $crash
                autoKickPhantomPlayers   = $autoKickPhant
                actionBroadcastEnabled   = $actBc
                actionDelayEnabled       = $actDl
                actionDelaySeconds       = $actSec
                actionBroadcastTemplate  = $actTpl
                actionBroadcastMessages  = $actMsgs
                maintEnabled             = $mEn
                maintWindowStart         = $mStart
                maintWindowEnd           = $mEnd
                maintIntervalDays        = $mDays
                maintDelayIfPlayers      = $mDelayP
                maintForceAtWindowEnd    = $mForceE
                maintRestartServer       = $mRestart
                maintBackupBeforeRestart = $mBackup
                maintWildDinoWipe        = $mWipe
                maintUpdateMods          = $mUpdMods
                maintUpdateServer        = $mUpdSrv
                maintUpdateSteamCmd      = $mUpdSc
                maintUpdateManager       = $mUpdMgr
                maintPendingWipeAt       = [string]$cur.maintPendingWipeAt
                maintLastRunAt           = [string]$cur.maintLastRunAt
            }
            Write-AutoSettings -Settings $s
            $hasMaint = (@($body.Keys | Where-Object { $_ -like 'maint*' }).Count -gt 0)
            $hasUpd = (@($body.Keys | Where-Object { $_ -like 'autoCheck*' -or $_ -eq 'checkUpdatesOnStartup' -or $_ -eq 'crashAutoRestart' }).Count -gt 0)
            $hasAct = (@($body.Keys | Where-Object { $_ -like 'action*' }).Count -gt 0)
            if ($hasMaint) {
                $mWinTxt = if ($mStart -eq $mEnd) { "at $mStart" } else { "$mStart-$mEnd" }
                Write-MgrLog -Category "maintenance" -Level "info" -Action "Maintenance Settings Updated" -Detail "Enabled=$mEn; $mWinTxt every ${mDays}d; restart=$mRestart; backup=$mBackup; wipe=$mWipe; updMods=$mUpdMods; updServer=$mUpdSrv; updSteamCmd=$mUpdSc; updManager=$mUpdMgr; delayIfPlayers=$mDelayP; forceEnd=$mForceE."
            }
            if ($hasUpd) {
                Write-MgrLog -Category "updates" -Level "info" -Action "Automation Settings Updated" -Detail "AutoCheck=$autoChkEn (every ${hours}h, onStartup=$chkStartup); crashAutoRestart=$crash."
            }
            if ($hasAct) {
                Write-MgrLog -Category "config" -Level "info" -Action "Action Broadcast Updated" -Detail "Broadcast=$actBc; delay=$actDl (${actSec}s)."
            }
            Send-Json -Response $res -Data @{ ok = $true; settings = $s; message = "Saved settings." }
            continue
        }
        if ($method -eq "POST" -and $path -eq "/api/maintenance/run-now") {
            $resMaint = Invoke-ProfileMaintenance -ProfileId $script:CurrentProfileId -Auto (Read-AutoSettings) -ForceImmediate
            Send-Json -Response $res -Data $resMaint
            if ($resMaint -and $resMaint.managerUpdating) {
                Start-Sleep -Milliseconds 450
                $Running = $false
            }
            continue
        }

        # --- Network & Connection Diagnostics (Mode-Adaptive) ---
        if ($method -eq "GET" -and $path -eq "/api/network/diagnostics") {
            $forceFresh = ($req.QueryString["fresh"] -eq "1")
            $diag = Get-NetworkDiagnostics -ProfileId $script:CurrentProfileId -ForceFresh:$forceFresh
            $diag["onboarding"] = Get-OnboardingStatus -NetworkDiag $diag -FreshFirewall:$forceFresh
            Send-Json -Response $res -Data $diag
            continue
        }
        if ($method -eq "POST" -and $path -eq "/api/network/config") {
            $body = Read-RequestJson -Request $req
            $updates = @{}
            if ($body.ContainsKey("networkMode")) {
                $nm = ([string]$body["networkMode"]).Trim().ToLowerInvariant()
                if (@("auto", "public", "vpn", "lan") -contains $nm) { $updates["networkMode"] = $nm }
            }
            if ($body.ContainsKey("vpnProvider")) {
                $vp = ([string]$body["vpnProvider"]).Trim().ToLowerInvariant()
                if (@("auto", "tailscale", "zerotier", "radmin", "hamachi", "custom") -contains $vp) { $updates["vpnProvider"] = $vp }
            }
            if ($body.ContainsKey("customHost")) {
                $updates["customHost"] = (([string]$body["customHost"]).Trim() -replace '[^a-zA-Z0-9.\-]', '')
            }
            [void](Write-ProfileMeta -RootDir $RootDir -ProfileId $script:CurrentProfileId -Meta $updates)
            $cloudSync = Invoke-AutoCloudConfigSync
            $diag = Get-NetworkDiagnostics -ProfileId $script:CurrentProfileId
            $diag["onboarding"] = Get-OnboardingStatus -NetworkDiag $diag
            $diag["message"] = "Saved network mode ($($diag.resolved.label))."
            $diag["cloudSync"] = $cloudSync
            Write-MgrLog -Category "config" -Level "info" -Action "Network Mode Updated" -Detail "Mode=$($diag.resolved.label)."
            Send-Json -Response $res -Data $diag
            continue
        }
        if ($method -eq "GET" -and $path -eq "/api/network/tailscale") {
            Send-Json -Response $res -Data (@{ ok = $true } + (Get-TailscaleDiagnostics))
            continue
        }
        if ($method -eq "POST" -and $path -eq "/api/network/ping") {
            $body = Read-RequestJson -Request $req
            $ip = ([string]$body["ip"]).Trim()
            $pMode = ([string]$body["mode"]).Trim().ToLowerInvariant()
            if ($ip -notmatch '^[a-zA-Z0-9.\-]{1,128}$') {
                Send-Json -Response $res -Data @{ ok = $false; error = "Enter a valid IPv4 address or hostname." } -StatusCode 400
                continue
            }
            if ($pMode -eq "tailscale" -or ($pMode -eq "" -and $ip -match '^100\.\d{1,3}\.\d{1,3}\.\d{1,3}$' -and (Test-Path $TailscaleExe))) {
                if (-not (Test-Path $TailscaleExe)) {
                    Send-Json -Response $res -Data @{ ok = $false; error = "Tailscale is not installed." } -StatusCode 404
                    continue
                }
                $outLines = @(& $TailscaleExe ping -c 3 --timeout=3s $ip 2>&1)
                $outText = ($outLines -join "`n")
                $routeMode = if ($outText -match 'via \d+\.\d+\.\d+\.\d+') { "direct" } elseif ($outText -match 'via DERP') { "relay" } else { "unknown" }
                Send-Json -Response $res -Data @{ ok = $true; ip = $ip; mode = $routeMode; output = $outText }
            }
            else {
                $outLines = @(& ping.exe -n 3 -w 2000 $ip 2>&1)
                $outText = ($outLines -join "`n")
                $okPing = ($LASTEXITCODE -eq 0 -or $outText -match 'TTL=')
                Send-Json -Response $res -Data @{ ok = $true; ip = $ip; mode = $(if ($okPing) { "icmp-ok" } else { "icmp-fail" }); output = $outText }
            }
            continue
        }

        # --- RCON ---
        if ($method -eq "POST" -and $path -eq "/api/rcon") {
            $body = Read-RequestJson -Request $req
            $cmd = [string]$body["command"]
            if ([string]::IsNullOrWhiteSpace($cmd)) {
                Send-Json -Response $res -Data @{ ok = $false; error = "Command cannot be empty." } -StatusCode 400
                continue
            }
            $cfg = Read-ConfigBat
            if ($cfg["ENABLE_RCON"] -ine "true") {
                Send-Json -Response $res -Data @{ ok = $false; error = "RCON is disabled in config.bat." }
                continue
            }
            if (-not (Get-CurrentServerProc)) {
                Send-Json -Response $res -Data @{ ok = $false; error = "Server is not running." }
                continue
            }
            try {
                $ct = $cmd.Trim()
                $autoNow = Read-AutoSettings
                if ($ct -imatch '^SaveWorld\b') {
                    [void](Invoke-ActionBroadcastAndDelay -Cfg $cfg -ActionLabel "Saving world" -NowLabel "Saving world..." -ActionKey "save")
                }
                if ($ct -imatch '^DestroyWildDinos\b') {
                    [void](Invoke-ActionBroadcastAndDelay -Cfg $cfg -ActionLabel "Wiping & refreshing wild dinosaurs" -NowLabel "Refreshing wild dinosaurs across the map..." -ActionKey "dinoWipe")
                }
                $output = [ArkRconClient]::Send("127.0.0.1", [int]$cfg["RCON_PORT"], $cfg["ADMIN_PASSWORD"], $ct)
                if ($ct -imatch '^SaveWorld\b' -and $autoNow.actionBroadcastEnabled) { Send-SafeBroadcast -Cfg $cfg -Message "World saved!" }
                $outTrim = (([string]$output) -replace '[\r\n]+', ' ').Trim()
                if ($outTrim.Length -gt 240) { $outTrim = $outTrim.Substring(0, 237) + "..." }
                Write-MgrLog -Category "rcon" -Level "ok" -Action "RCON Command" -Detail ("> $ct" + $(if ($outTrim) { " -> $outTrim" } else { "" }))
                Send-Json -Response $res -Data @{ ok = $true; output = $output }
            }
            catch {
                Write-MgrLog -Category "rcon" -Level "error" -Action "RCON Failed" -Detail ("> " + $cmd.Trim() + " | " + $_.Exception.Message)
                Send-Json -Response $res -Data @{ ok = $false; error = $_.Exception.Message }
            }
            continue
        }

        # --- Live Chat ---
        if ($method -eq "GET" -and $path -eq "/api/chat") {
            $cfg = Read-ConfigBat
            $isRunning = ($null -ne (Get-CurrentServerProc))
            if ($isRunning) { [void](Poll-RconChat -Cfg $cfg) }
            $chatList = Get-ProfileChatList
            Send-Json -Response $res -Data @{ ok = $true; online = $isRunning; messages = @($chatList) }
            continue
        }
        if ($method -eq "POST" -and $path -eq "/api/chat/send") {
            $body = Read-RequestJson -Request $req
            $msg = ([string]$body["message"]).Trim()
            $mode = ([string]$body["mode"]).Trim().ToLowerInvariant()
            if ([string]::IsNullOrWhiteSpace($msg)) {
                Send-Json -Response $res -Data @{ ok = $false; error = "Message cannot be empty." } -StatusCode 400
                continue
            }
            $cfg = Read-ConfigBat
            if ($cfg["ENABLE_RCON"] -ine "true") {
                Send-Json -Response $res -Data @{ ok = $false; error = "RCON is disabled in config.bat." }
                continue
            }
            if (-not (Get-CurrentServerProc)) {
                Send-Json -Response $res -Data @{ ok = $false; error = "Server is not running." }
                continue
            }
            try {
                $rCmd = if ($mode -eq "broadcast") { "Broadcast " + $msg } else { "ServerChat " + $msg }
                [void][ArkRconClient]::Send("127.0.0.1", [int]$cfg["RCON_PORT"], $cfg["ADMIN_PASSWORD"], $rCmd)
                $tag = if ($mode -eq "broadcast") { "[Broadcast] " } else { "[Admin] " }
                $chatList = Get-ProfileChatList
                $chatList.Add(@{ time = (Get-Date -Format "HH:mm:ss"); text = ($tag + $msg); isAdmin = $true })
                while ($chatList.Count -gt 100) { $chatList.RemoveAt(0) }
                Write-MgrLog -Category "rcon" -Level "info" -Action ($(if ($mode -eq "broadcast") { "Broadcast" } else { "Admin Chat" })) -Detail $msg
                Send-Json -Response $res -Data @{ ok = $true; messages = @($chatList) }
            }
            catch {
                Send-Json -Response $res -Data @{ ok = $false; error = $_.Exception.Message }
            }
            continue
        }

        # --- Logs ---
        if ($method -eq "GET" -and $path -eq "/api/logs") {
            if (-not (Test-Path $LogsDir)) {
                Send-Json -Response $res -Data @{ ok = $true; file = $null; lines = @(); note = "No log folder yet." }
                continue
            }
            $latest = Get-ChildItem -Path $LogsDir -Filter "*.log" -File -ErrorAction SilentlyContinue | Sort-Object LastWriteTime -Descending | Select-Object -First 1
            if (-not $latest) {
                Send-Json -Response $res -Data @{ ok = $true; file = $null; lines = @(); note = "No .log files found yet." }
                continue
            }
            $tail = @()
            try {
                $tail = @(Get-Content -Path $latest.FullName -Tail 200 -ErrorAction Stop)
            }
            catch {
                $fs = New-Object System.IO.FileStream($latest.FullName, [System.IO.FileMode]::Open, [System.IO.FileAccess]::Read, [System.IO.FileShare]::ReadWrite)
                $sr = New-Object System.IO.StreamReader($fs, [System.Text.Encoding]::UTF8)
                $all = $sr.ReadToEnd() -split "\r?\n"
                $sr.Close(); $fs.Close()
                $start = [math]::Max(0, $all.Length - 200)
                $tail = @($all[$start..($all.Length - 1)])
            }
            Send-Json -Response $res -Data @{
                ok = $true; file = $latest.Name; updated = $latest.LastWriteTime.ToString("yyyy-MM-dd HH:mm:ss"); lines = $tail
            }
            continue
        }

        # --- Config GET/POST ---
        if ($method -eq "GET" -and $path -eq "/api/config") {
            Send-Json -Response $res -Data @{ ok = $true; config = (Read-ConfigBat) }
            continue
        }
        if ($method -eq "POST" -and $path -eq "/api/config") {
            $body = Read-RequestJson -Request $req
            $updates = @{}
            foreach ($k in $ConfigKeys) {
                if ($body.ContainsKey($k)) {
                    $val = [string]$body[$k]
                    if ($k -eq "MAP_MOD_ID") { $val = Sanitize-ModId $val }
                    $updates[$k] = $val
                }
            }
            Write-ConfigBat -Updates $updates
            if ($updates.ContainsKey("SESSION_NAME")) {
                Set-IniKeyInSection -Path $GusPath -Section "SessionSettings" -KeyValues @{ SessionName = $updates["SESSION_NAME"] }
            }
            if ($updates.ContainsKey("MAX_PLAYERS") -and ($updates["MAX_PLAYERS"] -match '^\d+$')) {
                Set-IniKeyInSection -Path $GusPath -Section "/Script/Engine.GameSession" -KeyValues @{ MaxPlayers = $updates["MAX_PLAYERS"] }
            }
            [void](Sync-UpdateCacheToConfiguredMods)
            $cloudSync = Invoke-AutoCloudConfigSync
            $cfgKeysList = ($updates.Keys | Sort-Object) -join ", "
            Write-MgrLog -Category "config" -Level "info" -Action "Saved config.bat" -Detail "Updated $($updates.Count) key(s): $cfgKeysList"
            Send-Json -Response $res -Data @{ ok = $true; message = "Saved config.bat (restart server to apply)."; cloudSync = $cloudSync }
            continue
        }

        # --- Launch Options GET/POST ---
        if ($method -eq "GET" -and $path -eq "/api/launch-options") {
            $opts = Read-LaunchOptions
            $preview = Get-LaunchCommandPreview
            $ucDef = Get-UseCacheDeferredInfo
            Send-Json -Response $res -Data @{ ok = $true; options = $opts; preview = $preview; useCacheDeferred = $ucDef }
            continue
        }
        if ($method -eq "POST" -and $path -eq "/api/launch-options") {
            $body = Read-RequestJson -Request $req
            $flags = [ordered]@{}
            if ($body.ContainsKey("flags") -and $body["flags"]) {
                foreach ($p in $body["flags"].PSObject.Properties) {
                    $flags[$p.Name] = @{
                        enabled = [bool]$p.Value.enabled
                        value   = if ($null -ne $p.Value.value) { [string]$p.Value.value } else { "" }
                    }
                }
            }
            $urlParams = [ordered]@{}
            if ($body.ContainsKey("urlParams") -and $body["urlParams"]) {
                foreach ($p in $body["urlParams"].PSObject.Properties) {
                    $urlParams[$p.Name] = @{
                        enabled = [bool]$p.Value.enabled
                        value   = if ($null -ne $p.Value.value) { [string]$p.Value.value } else { "" }
                    }
                }
            }
            $cFlags = [System.Collections.Generic.List[object]]::new()
            if ($body.ContainsKey("customFlags") -and $body["customFlags"]) {
                foreach ($cf in @($body["customFlags"])) {
                    $nm = ([string]$cf.name).Trim()
                    if (-not $nm) { continue }
                    $cFlags.Add(@{
                            name    = $nm
                            value   = if ($null -ne $cf.value) { [string]$cf.value } else { "" }
                            enabled = [bool]$cf.enabled
                        })
                }
            }
            $cUrl = [System.Collections.Generic.List[object]]::new()
            if ($body.ContainsKey("customUrlParams") -and $body["customUrlParams"]) {
                foreach ($cu in @($body["customUrlParams"])) {
                    $nm = ([string]$cu.name).Trim()
                    if (-not $nm) { continue }
                    $cUrl.Add(@{
                            name    = $nm
                            value   = if ($null -ne $cu.value) { [string]$cu.value } else { "" }
                            enabled = [bool]$cu.enabled
                        })
                }
            }
            $optsToSave = @{
                flags           = $flags
                urlParams       = $urlParams
                customFlags     = @($cFlags)
                customUrlParams = @($cUrl)
            }
            Write-LaunchOptions -Options $optsToSave
            if ($flags.Contains("-NoBattlEye")) {
                $beVal = if ($flags["-NoBattlEye"].enabled) { "false" } else { "true" }
                Write-ConfigBat -Updates @{ USE_BATTLEYE = $beVal }
            }
            $preview = Get-LaunchCommandPreview
            $ucDef = Get-UseCacheDeferredInfo
            $cloudSync = Invoke-AutoCloudConfigSync
            Write-MgrLog -Category "config" -Level "info" -Action "Saved Launch Options" -Detail "Updated launch flags and URL parameters."
            Send-Json -Response $res -Data @{
                ok               = $true
                message          = "Saved launch options (restart server to apply)."
                options          = $optsToSave
                preview          = $preview
                useCacheDeferred = $ucDef
                cloudSync        = $cloudSync
            }
            continue
        }

        # --- Rates GET/POST ---
        if ($method -eq "GET" -and $path -eq "/api/rates") {
            $gus = @{}
            foreach ($k in $GusRateKeys) {
                $val = Get-IniKeyInSection -Path $GusPath -Section "ServerSettings" -Key $k
                if ($null -ne $val) { $gus[$k] = $val }
            }
            $game = @{}
            foreach ($k in $GameRateKeys) {
                $val = Get-IniKeyInSection -Path $GamePath -Section "/script/shootergame.shootergamemode" -Key $k
                if ($null -ne $val) { $game[$k] = $val }
            }
            Send-Json -Response $res -Data @{ ok = $true; gus = $gus; game = $game }
            continue
        }
        if ($method -eq "POST" -and $path -eq "/api/rates") {
            $body = Read-RequestJson -Request $req
            $gusUpdates = @{}; $gameUpdates = @{}
            if ($body.ContainsKey("gus") -and $body["gus"]) {
                foreach ($p in $body["gus"].PSObject.Properties) {
                    if ($GusRateKeys -contains $p.Name) { $gusUpdates[$p.Name] = [string]$p.Value }
                }
            }
            if ($body.ContainsKey("game") -and $body["game"]) {
                foreach ($p in $body["game"].PSObject.Properties) {
                    if ($GameRateKeys -contains $p.Name) { $gameUpdates[$p.Name] = [string]$p.Value }
                }
            }
            if ($gusUpdates.Count -gt 0) { Set-IniKeyInSection -Path $GusPath -Section "ServerSettings" -KeyValues $gusUpdates }
            if ($gameUpdates.Count -gt 0) { Set-IniKeyInSection -Path $GamePath -Section "/script/shootergame.shootergamemode" -KeyValues $gameUpdates }
            $cloudSync = Invoke-AutoCloudConfigSync
            Send-Json -Response $res -Data @{ ok = $true; message = "Saved rates & gameplay settings. Custom spawns & loot drops preserved."; cloudSync = $cloudSync }
            continue
        }

        # --- Mods GET/POST & Profiles / Collection / Lookup ---
        if ($method -eq "GET" -and $path -eq "/api/mods") {
            $cfg = Read-ConfigBat
            $profMeta = Read-ProfileMeta -RootDir $RootDir -ProfileId $script:CurrentProfileId
            $mapModId = Sanitize-ModId $cfg["MAP_MOD_ID"]
            $allLookup = [System.Collections.Generic.List[string]]::new()
            if ($mapModId) { $allLookup.Add($mapModId) }
            $rawIds = [System.Collections.Generic.List[string]]::new()
            if ($cfg["MOD_IDS"]) {
                foreach ($id in @($cfg["MOD_IDS"] -split ',')) {
                    $clean = Sanitize-ModId $id
                    if ($clean -and $clean -ne $mapModId -and -not $rawIds.Contains($clean)) {
                        $rawIds.Add($clean)
                        if (-not $allLookup.Contains($clean)) { $allLookup.Add($clean) }
                    }
                }
            }
            $disabledIds = [System.Collections.Generic.List[string]]::new()
            if ($profMeta.disabledMods) {
                foreach ($dm in @($profMeta.disabledMods)) {
                    $clean = Sanitize-ModId ([string]$dm)
                    if ($clean -and $clean -ne $mapModId -and -not $rawIds.Contains($clean) -and -not $disabledIds.Contains($clean)) {
                        $disabledIds.Add($clean)
                        if (-not $allLookup.Contains($clean)) { $allLookup.Add($clean) }
                    }
                }
            }
            $titles = if ($allLookup.Count -gt 0) { Resolve-ModTitles -ModIds @($allLookup) } else { @{} }
            $statusMap = if ($allLookup.Count -gt 0) { Get-ModLocalStatusMap -ModIds @($allLookup) } else { @{} }
            $modList = [System.Collections.Generic.List[object]]::new()
            foreach ($clean in $rawIds) {
                $name = if ($titles.ContainsKey($clean)) { $titles[$clean] } else { "Workshop Mod $clean" }
                $modList.Add(@{
                    id       = $clean
                    name     = $name
                    enabled  = $true
                    status   = if ($statusMap.ContainsKey($clean)) { $statusMap[$clean] } else { "missing" }
                    url      = "https://steamcommunity.com/sharedfiles/filedetails/?id=$clean"
                    steamUrl = "steam://url/CommunityFilePage/$clean"
                })
            }
            $disabledList = [System.Collections.Generic.List[object]]::new()
            foreach ($clean in $disabledIds) {
                $name = if ($titles.ContainsKey($clean)) { $titles[$clean] } else { "Workshop Mod $clean" }
                $disabledList.Add(@{
                    id       = $clean
                    name     = $name
                    enabled  = $false
                    status   = if ($statusMap.ContainsKey($clean)) { $statusMap[$clean] } else { "missing" }
                    url      = "https://steamcommunity.com/sharedfiles/filedetails/?id=$clean"
                    steamUrl = "steam://url/CommunityFilePage/$clean"
                })
            }
            $expected = @()
            if ($mapModId) { $expected += $mapModId }
            foreach ($m in $modList) { $expected += $m.id }
            $expectedStr = ($expected -join ",")
            $gusActive = ([string](Get-IniKeyInSection -Path $GusPath -Section "ServerSettings" -Key "ActiveMods")).Trim()
            $gameModIds = (@(Get-ModInstallerIds) -join ",")
            $inSync = ($gusActive -eq $expectedStr) -and ($gameModIds -eq $expectedStr)
            $mapObj = if ($mapModId) {
                $mn = if ($titles.ContainsKey($mapModId)) { $titles[$mapModId] } else { "Workshop Map $mapModId" }
                @{
                    id       = $mapModId
                    name     = $mn
                    status   = if ($statusMap.ContainsKey($mapModId)) { $statusMap[$mapModId] } else { "missing" }
                    url      = "https://steamcommunity.com/sharedfiles/filedetails/?id=$mapModId"
                    steamUrl = "steam://url/CommunityFilePage/$mapModId"
                }
            }
            else { $null }
            $colId = Sanitize-ModId $cfg["MOD_COLLECTION_ID"]
            $vaultItems = @(Get-InstalledVaultMods -RootDir $RootDir)
            $vaultIds = @($vaultItems | ForEach-Object { [string]$_.id })
            $vaultTitles = if ($vaultIds.Count -gt 0) { Resolve-ModTitles -ModIds $vaultIds } else { @{} }
            $installedLibrary = @($vaultItems | ForEach-Object {
                $vid = [string]$_.id
                @{
                    id     = $vid
                    name   = if ($vaultTitles.ContainsKey($vid)) { $vaultTitles[$vid] } else { "Workshop Mod $vid" }
                    source = [string]$_.source
                }
            } | Sort-Object { $_.name })
            Send-Json -Response $res -Data @{
                ok                 = $true
                mapMod             = $mapObj
                mods               = @($modList)
                disabledMods       = @($disabledList)
                inSync             = $inSync
                collectionId       = $colId
                collectionWebUrl   = if ($colId) { "https://steamcommunity.com/sharedfiles/filedetails/?id=$colId" } else { "" }
                collectionSteamUrl = if ($colId) { "steam://url/CommunityFilePage/$colId" } else { "" }
                knownCatalog       = @(Get-PopularModCatalog)
                installedLibrary   = @($installedLibrary)
                modSyncRunning     = (Test-ProfileModSyncRunning -ProfileId $script:CurrentProfileId)
                modSyncProgress    = $(if (Get-Command -Name "Read-ModSyncProgress" -ErrorAction SilentlyContinue) { Read-ModSyncProgress -RootDir $RootDir -ProfileId $script:CurrentProfileId } else { $null })
            }
            continue
        }
        if ($method -eq "POST" -and $path -eq "/api/mods") {
            $body = Read-RequestJson -Request $req
            $mapModId = Sanitize-ModId ([string]$body["mapModId"])
            $cleanMods = [System.Collections.Generic.List[string]]::new()
            if ($body.ContainsKey("mods") -and $body["mods"]) {
                foreach ($m in @($body["mods"])) {
                    $c = Sanitize-ModId ([string]$m)
                    if ($c -and $c -ne $mapModId -and -not $cleanMods.Contains($c)) { $cleanMods.Add($c) }
                }
            }
            $cleanDisabled = [System.Collections.Generic.List[string]]::new()
            if ($body.ContainsKey("disabledMods") -and $body["disabledMods"]) {
                foreach ($dm in @($body["disabledMods"])) {
                    $c = Sanitize-ModId ([string]$dm)
                    if ($c -and $c -ne $mapModId -and -not $cleanMods.Contains($c) -and -not $cleanDisabled.Contains($c)) {
                        $cleanDisabled.Add($c)
                    }
                }
            }
            $allIds = [System.Collections.Generic.List[string]]::new()
            if ($mapModId) { $allIds.Add($mapModId) }
            foreach ($c in $cleanMods) { $allIds.Add($c) }
            $colId = if ($body.ContainsKey("collectionId")) { Sanitize-ModId ([string]$body["collectionId"]) } else { Sanitize-ModId (Read-ConfigBat)["MOD_COLLECTION_ID"] }
            Write-ConfigBat -Updates @{ MAP_MOD_ID = $mapModId; MOD_IDS = ($cleanMods -join ","); MOD_COLLECTION_ID = $colId }
            Set-IniKeyInSection -Path $GusPath -Section "ServerSettings" -KeyValues @{ ActiveMods = ($allIds -join ",") }
            Set-ModInstallerSection -Ids @($allIds)
            [void](Write-ProfileMeta -RootDir $RootDir -ProfileId $script:CurrentProfileId -Meta @{ disabledMods = @($cleanDisabled) })
            [void](Sync-ProfileWorkshopModLinks -RootDir $RootDir -ProfileId $script:CurrentProfileId)
            [void](Sync-UpdateCacheToConfiguredMods)
            $cloudSync = Invoke-AutoCloudConfigSync
            Write-MgrLog -Category "config" -Level "info" -Action "Saved Mods" -Detail "Synced $($allIds.Count) active mod(s) ($($cleanDisabled.Count) disabled) across all 3 configs."
            Send-Json -Response $res -Data @{ ok = $true; message = "Synced $($allIds.Count) active mod(s)" + $(if ($cleanDisabled.Count -gt 0) { " ($($cleanDisabled.Count) disabled)" } else { "" }) + " across all 3 configs."; total = $allIds.Count; cloudSync = $cloudSync }
            continue
        }
        if ($method -eq "POST" -and $path -eq "/api/mods/sync-files") {
            $body = @{}
            try { $body = Read-RequestJson -Request $req } catch { $body = @{} }
            $targetId = if ($body -and $body.ContainsKey("profileId") -and $body["profileId"]) { Sanitize-ProfileId ([string]$body["profileId"]) $script:CurrentProfileId } else { $script:CurrentProfileId }
            if (-not $targetId) {
                Send-Json -Response $res -Data @{ ok = $false; error = "No active profile selected." } -StatusCode 400
                continue
            }
            if (Test-ProfileModSyncRunning -ProfileId $targetId) {
                Send-Json -Response $res -Data @{ ok = $false; running = $true; error = "Mod install/update is already running for '$targetId'." } -StatusCode 409
                continue
            }
            $syncModsScript = Join-Path $ScriptsDir "sync-mods.ps1"
            if (-not (Test-Path -LiteralPath $syncModsScript)) {
                Send-Json -Response $res -Data @{ ok = $false; error = "scripts/sync-mods.ps1 not found." } -StatusCode 404
                continue
            }
            [void](Set-ActiveProfileContext -ProfileId $targetId)
            try { [void](Invoke-UpdateCheck) } catch { }
            $sArgs = @("-NoProfile", "-ExecutionPolicy", "Bypass", "-File", ('"' + $syncModsScript + '"'), "-ProfileId", $targetId, "-PauseOnError")
            $procMs = Start-Process -FilePath "powershell.exe" -ArgumentList $sArgs -WorkingDirectory $RootDir -PassThru
            if ($procMs -and $procMs.Id) {
                $script:ActiveModSyncPidByProfile[$targetId] = [int]$procMs.Id
            }
            Write-MgrLog -Category "updates" -Level "info" -ProfileId $targetId -Action "Install / Update Mods" -Detail "Launched sync-mods.ps1 for '$targetId' in a new console window."
            Send-Json -Response $res -Data @{
                ok      = $true
                running = $true
                message = "Launched mod installer/updater window for '$targetId'!"
            }
            continue
        }
        if ($method -eq "GET" -and $path -eq "/api/mods/vault") {
            if (-not (Get-Command -Name "Get-ModVaultStorageReport" -ErrorAction SilentlyContinue)) {
                Send-Json -Response $res -Data @{ ok = $false; error = "Mod vault diagnostics module not loaded." } -StatusCode 500
                continue
            }
            Send-Json -Response $res -Data (Get-ModVaultStorageReport -RootDir $RootDir)
            continue
        }
        if ($method -eq "POST" -and $path -eq "/api/mods/vault/prune") {
            $body = @{}
            try { $body = Read-RequestJson -Request $req } catch { $body = @{} }
            $reqIds = @()
            if ($body -and $body.ContainsKey("modIds") -and $body["modIds"]) {
                $reqIds = @($body["modIds"] | ForEach-Object { [string]$_ })
            }
            $pRes = Remove-UnusedVaultMods -RootDir $RootDir -ModIds $reqIds
            if ($pRes.removedIds -and $pRes.removedIds.Count -gt 0) {
                Write-MgrLog -Category "config" -Level "ok" -Action "Mod Vault Cleaned" -Detail ("Removed $($pRes.removedIds.Count) unused mod(s) (" + ($pRes.removedIds -join ", ") + "), freeing $($pRes.freedMB) MB.")
            }
            Send-Json -Response $res -Data $pRes -StatusCode $(if ($pRes.ok) { 200 } else { 409 })
            continue
        }
        if ($method -eq "GET" -and $path -eq "/api/crash-log") {
            Send-Json -Response $res -Data (Read-LastCrashLogText -RootDir $RootDir -ProfileId $script:CurrentProfileId)
            continue
        }
        if ($method -eq "POST" -and $path -eq "/api/crash-log/dismiss") {
            $curMetaCrash = Read-ProfileMeta -RootDir $RootDir -ProfileId $script:CurrentProfileId
            if ($null -ne $curMetaCrash.lastCrash) {
                $updatedCrash = @{
                    at              = [string]$curMetaCrash.lastCrash.at
                    reason          = [string]$curMetaCrash.lastCrash.reason
                    logFile         = [string]$curMetaCrash.lastCrash.logFile
                    crashStackFound = [bool]$curMetaCrash.lastCrash.crashStackFound
                    dismissed       = $true
                }
                [void](Write-ProfileMeta -RootDir $RootDir -ProfileId $script:CurrentProfileId -Meta @{ lastCrash = $updatedCrash })
            }
            Send-Json -Response $res -Data @{ ok = $true }
            continue
        }
        if ($method -eq "POST" -and $path -eq "/api/crash-loop/resume") {
            $body = @{}
            try { $body = Read-RequestJson -Request $req } catch { $body = @{} }
            $targetId = if ($body -and $body.ContainsKey("profileId") -and $body["profileId"]) { Sanitize-ProfileId ([string]$body["profileId"]) $script:CurrentProfileId } else { $script:CurrentProfileId }
            if (Get-Command -Name "Clear-ProfileCrashLoopState" -ErrorAction SilentlyContinue) {
                Clear-ProfileCrashLoopState -ProfileId $targetId
            }
            $startNow = ($body -and $body.ContainsKey("startServer") -and [bool]$body["startServer"])
            Write-MgrLog -Category "server" -Level "info" -ProfileId $targetId -Action "Crash-Loop Guard Resumed" -Detail "Watchdog auto-restart resumed manually$(if ($startNow) { ' and server launch initiated.' } else { '.' })"
            if ($startNow -and -not (Get-CurrentServerProc -ProfileId $targetId) -and (Test-Path -LiteralPath $LaunchScript)) {
                $script:IntentionalStopByProfile[$targetId] = $false
                [void](Write-ProfileMeta -RootDir $RootDir -ProfileId $targetId -Meta @{ expectedRunning = $true })
                Start-Process -FilePath "powershell.exe" -ArgumentList @("-NoProfile", "-ExecutionPolicy", "Bypass", "-File", ('"' + $LaunchScript + '"'), "-ProfileId", $targetId) -WorkingDirectory $RootDir
            }
            Send-Json -Response $res -Data @{ ok = $true; message = "Crash-loop guard resumed for '$targetId'$(if ($startNow) { ' and starting server.' } else { '.' })" }
            continue
        }
        if ($method -eq "POST" -and $path -eq "/api/server/stop-all") {
            $savedStopCtx = $script:CurrentProfileId
            $stoppedList = [System.Collections.Generic.List[string]]::new()
            $skippedNoRcon = [System.Collections.Generic.List[string]]::new()
            try {
                foreach ($pidAll in @(Get-LocalProfileIds -RootDir $RootDir)) {
                    $prAll = Get-ProfileServerProcess -RootDir $RootDir -ProfileId $pidAll
                    if (-not $prAll) { continue }
                    [void](Set-ActiveProfileContext -ProfileId $pidAll)
                    $script:IntentionalStopByProfile[$pidAll] = $true
                    [void](Write-ProfileMeta -RootDir $RootDir -ProfileId $pidAll -Meta @{ expectedRunning = $false })
                    $cfgAll = Read-ConfigBat
                    if ($cfgAll["ENABLE_RCON"] -ieq "true" -and $cfgAll["RCON_PORT"] -match '^\d+$') {
                        try {
                            [void][ArkRconClient]::Send("127.0.0.1", [int]$cfgAll["RCON_PORT"], $cfgAll["ADMIN_PASSWORD"], "Broadcast Server shutting down - saving world!")
                            [void][ArkRconClient]::Send("127.0.0.1", [int]$cfgAll["RCON_PORT"], $cfgAll["ADMIN_PASSWORD"], "SaveWorld")
                            Start-Sleep -Seconds 2
                            [void][ArkRconClient]::Send("127.0.0.1", [int]$cfgAll["RCON_PORT"], $cfgAll["ADMIN_PASSWORD"], "DoExit")
                            $stoppedList.Add($pidAll)
                        } catch {
                            $skippedNoRcon.Add($pidAll)
                        }
                    } else {
                        $skippedNoRcon.Add($pidAll)
                    }
                }
            } finally {
                if ($savedStopCtx) { [void](Set-ActiveProfileContext -ProfileId $savedStopCtx) }
            }
            $sumAll = "Save & DoExit sent to $($stoppedList.Count) server(s)" + $(if ($skippedNoRcon.Count -gt 0) { "; $($skippedNoRcon.Count) skipped (no RCON): " + ($skippedNoRcon -join ", ") } else { "." })
            Write-MgrLog -Category "server" -Level "ok" -Action "Save & Stop All" -Detail $sumAll
            Send-Json -Response $res -Data @{
                ok            = $true
                stoppedCount  = $stoppedList.Count
                profiles      = @($stoppedList)
                skippedNoRcon = @($skippedNoRcon)
                message       = $sumAll
            }
            continue
        }
        if ($method -eq "POST" -and $path -eq "/api/mods/lookup") {
            $body = Read-RequestJson -Request $req
            $ids = [System.Collections.Generic.List[string]]::new()
            foreach ($raw in @($body["ids"])) {
                $c = Sanitize-ModId ([string]$raw)
                if ($c -match '^\d+$' -and -not $ids.Contains($c)) { $ids.Add($c) }
            }
            $titles = if ($ids.Count -gt 0) { Resolve-ModTitles -ModIds @($ids) } else { @{} }
            $statusMap = if ($ids.Count -gt 0) { Get-ModLocalStatusMap -ModIds @($ids) } else { @{} }
            $items = [System.Collections.Generic.List[object]]::new()
            foreach ($id in $ids) {
                $items.Add(@{
                    id       = $id
                    name     = if ($titles.ContainsKey($id)) { $titles[$id] } else { "Workshop Mod $id" }
                    status   = if ($statusMap.ContainsKey($id)) { $statusMap[$id] } else { "missing" }
                    url      = "https://steamcommunity.com/sharedfiles/filedetails/?id=$id"
                    steamUrl = "steam://url/CommunityFilePage/$id"
                })
            }
            Send-Json -Response $res -Data @{ ok = $true; items = @($items) }
            continue
        }
        if ($method -eq "POST" -and $path -eq "/api/mods/collection/fetch") {
            $body = Read-RequestJson -Request $req
            $colId = [string]$body["collectionId"]
            $colRes = Get-SteamCollectionDetails -CollectionId $colId
            Send-Json -Response $res -Data $colRes -StatusCode $(if ($colRes.ok) { 200 } else { 400 })
            continue
        }
        if ($method -eq "GET" -and $path -eq "/api/mods/profiles") {
            Send-Json -Response $res -Data @{
                ok      = $true
                builtin = @(Get-BuiltinModProfiles)
                custom  = @(Read-CustomModProfiles)
            }
            continue
        }
        if ($method -eq "POST" -and $path -eq "/api/mods/profiles/save") {
            $body = Read-RequestJson -Request $req
            $name = ([string]$body["name"]).Trim()
            if ([string]::IsNullOrWhiteSpace($name) -or $name.Length -gt 60) {
                Send-Json -Response $res -Data @{ ok = $false; error = "Profile name must be 1-60 characters." } -StatusCode 400
                continue
            }
            $reqId = ([string]$body["id"]).Trim().ToLowerInvariant()
            if ($reqId.StartsWith("builtin-")) {
                Send-Json -Response $res -Data @{ ok = $false; error = "Cannot overwrite a built-in preset. Save as a new profile." } -StatusCode 400
                continue
            }
            $profId = if ($reqId -and $reqId -match '^[a-z0-9-]{2,48}$') {
                $reqId
            }
            else {
                $slug = ($name.ToLowerInvariant() -replace '[^a-z0-9]+', '-').Trim('-')
                if (-not $slug) { $slug = "modpack" }
                if ($slug.Length -gt 40) { $slug = $slug.Substring(0, 40).TrimEnd('-') }
                $slug + "-" + (New-RandomHex -ByteCount 2)
            }
            $mapModId = Sanitize-ModId ([string]$body["mapModId"])
            $colId = Sanitize-ModId ([string]$body["collectionId"])
            $modsArr = [System.Collections.Generic.List[string]]::new()
            foreach ($m in @($body["mods"])) {
                $c = Sanitize-ModId ([string]$m)
                if ($c -match '^\d+$' -and $c -ne $mapModId -and -not $modsArr.Contains($c)) { $modsArr.Add($c) }
            }
            $disArr = [System.Collections.Generic.List[string]]::new()
            foreach ($dm in @($body["disabledMods"])) {
                $c = Sanitize-ModId ([string]$dm)
                if ($c -match '^\d+$' -and $c -ne $mapModId -and -not $modsArr.Contains($c) -and -not $disArr.Contains($c)) { $disArr.Add($c) }
            }
            $desc = if ($body.ContainsKey("description") -and $body["description"]) { ([string]$body["description"]).Trim() } else { "$($modsArr.Count) active mod(s)" }
            if ($desc.Length -gt 120) { $desc = $desc.Substring(0, 120) }
            $entry = @{
                id           = $profId
                name         = $name
                description  = $desc
                builtin      = $false
                mapModId     = $mapModId
                collectionId = $colId
                mods         = @($modsArr)
                disabledMods = @($disArr)
                updatedAt    = (Get-Date).ToString("yyyy-MM-dd HH:mm:ss")
            }
            $all = [System.Collections.Generic.List[object]]::new()
            $replaced = $false
            foreach ($ex in @(Read-CustomModProfiles)) {
                if ([string]$ex.id -eq $profId) {
                    $all.Add($entry)
                    $replaced = $true
                }
                else {
                    $all.Add($ex)
                }
            }
            if (-not $replaced) { $all.Add($entry) }
            Write-CustomModProfiles -Profiles @($all)
            Write-MgrLog -Category "config" -Level "info" -Action "Saved Mod Profile" -Detail "Saved global mod profile '$name' ($($modsArr.Count) active, $($disArr.Count) disabled)."
            Send-Json -Response $res -Data @{ ok = $true; profile = $entry; custom = @($all); message = "Saved mod profile '$name'." }
            continue
        }
        if ($method -eq "POST" -and $path -eq "/api/mods/profiles/delete") {
            $body = Read-RequestJson -Request $req
            $delId = ([string]$body["id"]).Trim().ToLowerInvariant()
            if (-not $delId -or $delId.StartsWith("builtin-")) {
                Send-Json -Response $res -Data @{ ok = $false; error = "Cannot delete a built-in preset." } -StatusCode 400
                continue
            }
            $kept = [System.Collections.Generic.List[object]]::new()
            $found = $false
            foreach ($ex in @(Read-CustomModProfiles)) {
                if ([string]$ex.id -eq $delId) { $found = $true; continue }
                $kept.Add($ex)
            }
            if (-not $found) {
                Send-Json -Response $res -Data @{ ok = $false; error = "Mod profile not found." } -StatusCode 404
                continue
            }
            Write-CustomModProfiles -Profiles @($kept)
            Write-MgrLog -Category "config" -Level "warn" -Action "Deleted Mod Profile" -Detail "Deleted global mod profile '$delId'."
            Send-Json -Response $res -Data @{ ok = $true; custom = @($kept); message = "Deleted mod profile." }
            continue
        }

        # --- Save History ---
        if ($method -eq "GET" -and $path -eq "/api/saves/history") {
            Send-Json -Response $res -Data (Get-SaveHistory)
            continue
        }

        # --- Backups ---
        if ($method -eq "GET" -and $path -eq "/api/backups") {
            if (-not (Test-Path $BackupDir)) {
                Send-Json -Response $res -Data @{ ok = $true; folder = $BackupDir; backups = @(); activeBackup = (Get-ActiveRestoredBackupInfo -RootDir $RootDir -ProfileId $script:CurrentProfileId) }
                continue
            }
            $list = [System.Collections.Generic.List[object]]::new()
            foreach ($f in @(Get-ChildItem -Path $BackupDir -Filter "*.zip" -File | Sort-Object LastWriteTime -Descending)) {
                $man = Get-BackupZipManifest -ZipPath $f.FullName
                $list.Add(@{
                    name            = $f.Name
                    sizeBytes       = [int64]$f.Length
                    sizeMB          = [math]::Round($f.Length / 1MB, 2)
                    created         = $f.LastWriteTime.ToString("yyyy-MM-dd HH:mm:ss")
                    includes        = if ($man.ok) { $man.includes } else { $null }
                    hasManifest     = [bool]$man.hasManifest
                    modProfileCount = [int]$man.modProfileCount
                })
            }
            Send-Json -Response $res -Data @{ ok = $true; folder = $BackupDir; backups = @($list); activeBackup = (Get-ActiveRestoredBackupInfo -RootDir $RootDir -ProfileId $script:CurrentProfileId) }
            continue
        }
        if ($method -eq "POST" -and $path -eq "/api/backups/inspect") {
            $body = Read-RequestJson -Request $req
            $source = if ($body.ContainsKey("source") -and $body["source"]) { ([string]$body["source"]).Trim().ToLowerInvariant() } else { "local" }
            $profId = if ($body.ContainsKey("profileId") -and $body["profileId"]) { Sanitize-ProfileId ([string]$body["profileId"]) $script:CurrentProfileId } else { $script:CurrentProfileId }
            $pNow = Get-ProfilePaths -RootDir $RootDir -ProfileId $profId
            if ($source -eq "local") {
                $name = ([string]$body["name"]).Trim()
                if (-not $name -or ($name -notmatch '^[A-Za-z0-9._-]+\.zip$') -or $name.Contains("..")) {
                    Send-Json -Response $res -Data @{ ok = $false; error = "Invalid backup filename." } -StatusCode 400; continue
                }
                $targetZip = Join-Path $pNow.BackupsDir $name
                if (-not (Test-Path -LiteralPath $targetZip)) {
                    Send-Json -Response $res -Data @{ ok = $false; error = "Backup zip not found." } -StatusCode 404; continue
                }
                $man = Get-BackupZipManifest -ZipPath $targetZip
                if (-not $man.ok) {
                    Send-Json -Response $res -Data @{ ok = $false; error = "Failed to inspect archive: $($man.error)" } -StatusCode 400; continue
                }
                Send-Json -Response $res -Data @{
                    ok                 = $true
                    source             = "local"
                    name               = $name
                    resolvedBackupName = $name
                    includes           = $man.includes
                    hasManifest        = [bool]$man.hasManifest
                    profileId          = $man.profileId
                    modProfileCount    = [int]$man.modProfileCount
                    entryCount         = [int]$man.entryCount
                    details            = $man.details
                }
                continue
            }
            if ($source -eq "cloud") {
                $name = ([string]$body["name"]).Trim()
                if (-not $name -or ($name -notmatch '^[A-Za-z0-9._-]+\.zip$') -or $name.Contains("..")) {
                    Send-Json -Response $res -Data @{ ok = $false; error = "Invalid backup filename." } -StatusCode 400; continue
                }
                if (-not (Test-Path -LiteralPath $pNow.BackupsDir)) { New-Item -ItemType Directory -Force -Path $pNow.BackupsDir | Out-Null }
                $localZip = Join-Path $pNow.BackupsDir $name
                if (-not (Test-Path -LiteralPath $localZip)) {
                    $cc = Read-CloudStorageConfig -RootDir $RootDir
                    if (-not $cc.enabled) {
                        Send-Json -Response $res -Data @{ ok = $false; error = "Cloud storage is disabled." } -StatusCode 400; continue
                    }
                    $dl = Download-CloudProfileBackupZip -Config $cc -ProfileId $profId -ZipName $name -DestLocalPath $localZip
                    if (-not $dl -or -not $dl.ok) {
                        Send-Json -Response $res -Data @{ ok = $false; error = "Failed to download cloud backup for inspection: $($dl.error)" } -StatusCode 502; continue
                    }
                }
                $man = Get-BackupZipManifest -ZipPath $localZip
                if (-not $man.ok) {
                    Send-Json -Response $res -Data @{ ok = $false; error = "Failed to inspect archive: $($man.error)" } -StatusCode 400; continue
                }
                try {
                    $ccIdx = Read-CloudStorageConfig -RootDir $RootDir
                    if ($ccIdx.enabled -and $ccIdx.endpoint -and $ccIdx.accessKey) {
                        Update-CloudBackupsIndexEntry -Config $ccIdx -ProfileId $profId -ZipName $name -Manifest $man
                    }
                } catch { }
                Send-Json -Response $res -Data @{
                    ok                 = $true
                    source             = "cloud"
                    name               = $name
                    resolvedBackupName = $name
                    includes           = $man.includes
                    hasManifest        = [bool]$man.hasManifest
                    profileId          = $man.profileId
                    modProfileCount    = [int]$man.modProfileCount
                    entryCount         = [int]$man.entryCount
                    details            = $man.details
                }
                continue
            }
            if ($source -eq "cloud-profile") {
                $cc = Read-CloudStorageConfig -RootDir $RootDir
                if (-not $cc.enabled) {
                    Send-Json -Response $res -Data @{ ok = $false; error = "Cloud storage is disabled." } -StatusCode 400; continue
                }
                $backupName = if ($body.ContainsKey("backupName") -and $null -ne $body["backupName"]) { ([string]$body["backupName"]).Trim() } else { "__latest__" }
                $resolvedBackup = $backupName
                if ($resolvedBackup -eq "__latest__") {
                    try {
                        $bList = @(Get-CloudProfileBackups -Config $cc -ProfileId $profId)
                        $resolvedBackup = if ($bList.Count -gt 0) { [string]$bList[0].name } else { "" }
                    } catch { $resolvedBackup = "" }
                }
                $detMgr = $false; $detGame = $false; $detSave = $false
                $hasMan = $false; $mpCnt = 0; $entryCnt = 0; $bProfId = $profId
                $tmpBundle = $null
                try {
                    if (-not [string]::IsNullOrWhiteSpace($resolvedBackup)) {
                        if (-not (Test-Path -LiteralPath $pNow.BackupsDir)) { New-Item -ItemType Directory -Force -Path $pNow.BackupsDir | Out-Null }
                        $localZip = Join-Path $pNow.BackupsDir $resolvedBackup
                        if (-not (Test-Path -LiteralPath $localZip)) {
                            [void](Download-CloudProfileBackupZip -Config $cc -ProfileId $profId -ZipName $resolvedBackup -DestLocalPath $localZip)
                        }
                        if (Test-Path -LiteralPath $localZip) {
                            $manB = Get-BackupZipManifest -ZipPath $localZip
                            if ($manB.ok) {
                                $detMgr = [bool]$manB.includes.managerConfig
                                $detGame = [bool]$manB.includes.gameConfig
                                $detSave = [bool]$manB.includes.gameSave
                                $hasMan = [bool]$manB.hasManifest
                                $mpCnt = [int]$manB.modProfileCount
                                $entryCnt += [int]$manB.entryCount
                                if ($manB.profileId) { $bProfId = [string]$manB.profileId }
                                try {
                                    Update-CloudBackupsIndexEntry -Config $cc -ProfileId $profId -ZipName $resolvedBackup -Manifest $manB
                                } catch { }
                            }
                        }
                    }
                    if (-not ($detMgr -and $detGame)) {
                        $tmpBundle = Join-Path ([System.IO.Path]::GetTempPath()) ("ark-insp-bundle-" + [Guid]::NewGuid().ToString("N") + ".zip")
                        $gotBun = Invoke-CloudDownloadFileRaw -Config $cc -SubKey "profiles/$profId/profile-bundle.zip" -LocalPath $tmpBundle
                        if ($gotBun -and (Test-Path -LiteralPath $tmpBundle)) {
                            $manBun = Get-BackupZipManifest -ZipPath $tmpBundle
                            if ($manBun.ok) {
                                if ($manBun.includes.managerConfig) { $detMgr = $true }
                                if ($manBun.includes.gameConfig) { $detGame = $true }
                                if ($manBun.hasManifest) { $hasMan = $true }
                                if ([int]$manBun.modProfileCount -gt $mpCnt) { $mpCnt = [int]$manBun.modProfileCount }
                                $entryCnt += [int]$manBun.entryCount
                            }
                        }
                    }
                } finally {
                    if ($tmpBundle -and (Test-Path -LiteralPath $tmpBundle)) { Remove-Item -LiteralPath $tmpBundle -Force -ErrorAction SilentlyContinue }
                }
                if (-not ($detMgr -or $detGame -or $detSave)) {
                    Send-Json -Response $res -Data @{ ok = $false; error = "No recognizable configs or save files found for cloud profile '$profId'." } -StatusCode 404; continue
                }
                Send-Json -Response $res -Data @{
                    ok                 = $true
                    source             = "cloud-profile"
                    name               = if ($resolvedBackup) { "$profId / $resolvedBackup" } else { "$profId (configs bundle)" }
                    resolvedBackupName = $resolvedBackup
                    includes           = @{ managerConfig = $detMgr; gameConfig = $detGame; gameSave = $detSave }
                    hasManifest        = $hasMan
                    profileId          = $bProfId
                    modProfileCount    = $mpCnt
                    entryCount         = $entryCnt
                    details            = $(if ($manB -and $manB.details) { $manB.details } else { @{ worldFile = ""; worldSizeMB = 0; playerProfileCount = 0; tribeCount = 0; iniCount = 0 } })
                }
                continue
            }
            Send-Json -Response $res -Data @{ ok = $false; error = "Invalid inspect source." } -StatusCode 400
            continue
        }
        if ($method -eq "POST" -and $path -eq "/api/backups/inspect-upload") {
            $tmpZip = Join-Path ([System.IO.Path]::GetTempPath()) ("ark-insp-up-" + [Guid]::NewGuid().ToString("N") + ".zip")
            try {
                $fs = [System.IO.File]::Create($tmpZip)
                try { $req.InputStream.CopyTo($fs) } finally { $fs.Close() }
                $fi = Get-Item -LiteralPath $tmpZip
                if ($fi.Length -lt 22) {
                    Send-Json -Response $res -Data @{ ok = $false; error = "Uploaded file is empty or not a valid ZIP archive." } -StatusCode 400
                    continue
                }
                $man = Get-BackupZipManifest -ZipPath $tmpZip
                if (-not $man.ok -or -not ($man.includes.managerConfig -or $man.includes.gameConfig -or $man.includes.gameSave)) {
                    Send-Json -Response $res -Data @{ ok = $false; error = "This .zip does not contain any recognizable ARK Manager config or world save files." } -StatusCode 400
                    continue
                }
                Send-Json -Response $res -Data @{
                    ok              = $true
                    includes        = $man.includes
                    hasManifest     = [bool]$man.hasManifest
                    profileId       = $man.profileId
                    modProfileCount = [int]$man.modProfileCount
                    entryCount      = [int]$man.entryCount
                    details         = $man.details
                }
            } finally {
                if (Test-Path -LiteralPath $tmpZip) { Remove-Item -LiteralPath $tmpZip -Force -ErrorAction SilentlyContinue }
            }
            continue
        }
        if ($method -eq "POST" -and $path -eq "/api/backups/create") {
            $body = Read-RequestJson -Request $req
            $bsNow = Read-BackupSettings
            $incMgr = if ($body -and $body.ContainsKey("includeManagerConfig")) { [bool]$body["includeManagerConfig"] } else { [bool]$bsNow.includeManagerConfig }
            $incGame = if ($body -and $body.ContainsKey("includeGameConfig")) { [bool]$body["includeGameConfig"] } else { [bool]$bsNow.includeGameConfig }
            $incSave = if ($body -and $body.ContainsKey("includeGameSave")) { [bool]$body["includeGameSave"] } else { [bool]$bsNow.includeGameSave }
            if (-not ($incMgr -or $incGame -or $incSave)) {
                Send-Json -Response $res -Data @{ ok = $false; error = "Select at least one backup category (Manager Config, Game Config, or Game Save File)." } -StatusCode 400
                continue
            }
            $cfg = Read-ConfigBat
            $curId = $script:CurrentProfileId
            $isRunning = ($null -ne (Get-CurrentServerProc -ProfileId $curId))
            if ($isRunning -and $incSave) {
                [void](Invoke-ActionBroadcastAndDelay -Cfg $cfg -ActionLabel "Creating world backup (brief lag possible)" -NowLabel "Creating world backup - brief lag possible..." -ActionKey "backup")
                if ($cfg["ENABLE_RCON"] -ieq "true") {
                    try {
                        [void][ArkRconClient]::Send("127.0.0.1", [int]$cfg["RCON_PORT"], $cfg["ADMIN_PASSWORD"], "SaveWorld")
                        Start-Sleep -Seconds 2
                    }
                    catch { }
                }
            }
            if (-not (Test-Path $BackupDir)) { New-Item -ItemType Directory -Force -Path $BackupDir | Out-Null }
            $stamp = Get-Date -Format "yyyyMMdd-HHmmss"
            $zipName = "ark-backup-$stamp.zip"
            $zipPath = Join-Path $BackupDir $zipName
            $stageDir = Join-Path $BackupDir "_stage_$stamp"
            try {
                $null = Copy-ProfileBackupStage -RootDir $RootDir -ProfileId $curId -StageDir $stageDir -IncludeManagerConfig $incMgr -IncludeGameConfig $incGame -IncludeGameSave $incSave
                if (Test-Path $zipPath) { Remove-Item -Path $zipPath -Force }
                [System.IO.Compression.ZipFile]::CreateFromDirectory($stageDir, $zipPath, [System.IO.Compression.CompressionLevel]::Optimal, $false)
                if (Get-Command -Name "Test-BackupZipIntegrity" -ErrorAction SilentlyContinue) {
                    $zipChk = Test-BackupZipIntegrity -ZipPath $zipPath
                    if (-not $zipChk.ok) {
                        Remove-Item -LiteralPath $zipPath -Force -ErrorAction SilentlyContinue
                        Write-MgrLog -Category "backups" -Level "error" -ProfileId $curId -Action "Backup Integrity Failed" -Detail "Corrupt archive $zipName removed: $($zipChk.error)"
                        Send-Json -Response $res -Data @{ ok = $false; error = "Backup integrity check failed: $($zipChk.error)" } -StatusCode 500
                        continue
                    }
                }
                $info = Get-Item $zipPath
                $sizeMB = [math]::Round($info.Length / 1MB, 2)
                $cloudUpload = $null
                $localRemoved = $false
                $bMode = "local"
                try {
                    $cc = Read-CloudStorageConfig -RootDir $RootDir
                    $metaNow = Read-ProfileMeta -RootDir $RootDir -ProfileId $curId
                    $bMode = if ($metaNow.backupMode -and @("local", "cloud", "both") -contains ([string]$metaNow.backupMode).ToLowerInvariant()) {
                        ([string]$metaNow.backupMode).ToLowerInvariant()
                    }
                    elseif ($metaNow.cloudAutoSync) { "both" }
                    else { "local" }

                    if ($bMode -ne "local") {
                        if ($cc.enabled) {
                            $cloudUpload = Upload-CloudProfileBackupZip -RootDir $RootDir -Config $cc -ProfileId $curId -LocalZipPath $zipPath
                            if ($bMode -eq "cloud" -and $cloudUpload -and $cloudUpload.ok) {
                                Remove-Item -LiteralPath $zipPath -Force -ErrorAction SilentlyContinue
                                $localRemoved = $true
                            }
                        }
                        else {
                            $cloudUpload = @{ ok = $false; error = "Cloud storage is disabled - local backup preserved." }
                        }
                    }
                }
                catch {
                    $cloudUpload = @{ ok = $false; error = $_.Exception.Message }
                }
                $storageWarnings = [System.Collections.Generic.List[object]]::new()
                if ($null -ne $cloudUpload -and $null -ne $cloudUpload.storageWarnings) {
                    foreach ($cw in @($cloudUpload.storageWarnings)) { $storageWarnings.Add($cw) }
                }
                if (-not $localRemoved) {
                    try {
                        $bsNow = Read-BackupSettings
                        [int64]$maxLocalBudget = 0
                        $lbInfo = $null
                        if ($bsNow.localAllocEnabled) {
                            try {
                                $lbInfo = Get-LocalStorageBudgetInfo -RootDir $RootDir -ProfileId $curId -AllocPercent $bsNow.localAllocPercent
                                if ($lbInfo -and $lbInfo.budgetBytes -gt 0) { $maxLocalBudget = [int64]$lbInfo.budgetBytes }
                            } catch { }
                        }
                        $localList = @(Get-ChildItem -LiteralPath $BackupDir -Filter "ark-backup-*.zip" -File)
                        $localPrune = @(Select-BackupsToPrune -Items $localList -Policy $bsNow.retentionPolicy -KeepTodayCount $bsNow.keepTodayCount -KeepPerDay $bsNow.keepPerDay -DailyDays $bsNow.keepDays -KeepPerWeek $bsNow.keepPerWeek -KeepWeeks $bsNow.keepWeeks -KeepCount $bsNow.keepCount -MaxBudgetBytes $maxLocalBudget)
                        foreach ($lfOld in $localPrune) {
                            Remove-Item -LiteralPath $lfOld.FullName -Force -ErrorAction SilentlyContinue
                        }
                        if ($bsNow.localAllocEnabled -and $maxLocalBudget -gt 0) {
                            $remLocal = @(Get-ChildItem -LiteralPath $BackupDir -Filter "*.zip" -File -ErrorAction SilentlyContinue)
                            [int64]$remBytes = 0
                            foreach ($rz in $remLocal) { $remBytes += [int64]$rz.Length }
                            [int64]$avgB = if ($remLocal.Count -gt 0) { [int64][math]::Round([double]$remBytes / [double]$remLocal.Count) } else { [int64]$info.Length }
                            foreach ($lw in @(Get-StorageBudgetWarnings -Label "Local" -UsedBytes $remBytes -BudgetBytes $maxLocalBudget -AvgBackupBytes $avgB -AllocPercent $bsNow.localAllocPercent -Enabled $true)) {
                                $storageWarnings.Add($lw)
                            }
                        }
                    } catch { }
                }
                if ($incSave) {
                    try { [void](Remove-OldArkSavedArksSnapshots -SavesDir $SavesDir) } catch { }
                }
                if ($isRunning -and $incSave -and (Read-AutoSettings).actionBroadcastEnabled) { Send-SafeBroadcast -Cfg $cfg -Message "World backup complete!" }
                $msg = if ($localRemoved) {
                    "Uploaded cloud-only backup $zipName (local copy removed)"
                }
                elseif ($bMode -eq "cloud") {
                    "Created backup $zipName (kept locally because cloud upload did not complete)"
                }
                else {
                    "Created backup $zipName"
                }
                Send-Json -Response $res -Data @{ ok = $true; name = $zipName; sizeMB = $sizeMB; backupMode = $bMode; localRemoved = $localRemoved; message = $msg; cloudUpload = $cloudUpload; storageWarnings = @($storageWarnings) }
                $cErr = ($null -ne $cloudUpload -and -not $cloudUpload.ok)
                $cTxt = if ($cErr) { " | cloud error: " + $cloudUpload.error } elseif ($null -ne $cloudUpload -and $cloudUpload.ok) { " | cloud upload OK" } else { "" }
                Write-MgrLog -Category "backups" -Level $(if ($cErr -or $storageWarnings.Count -gt 0) { "warn" } else { "ok" }) -ProfileId $curId -Action "Manual Backup" -Detail "$msg ($sizeMB MB)$cTxt"
                foreach ($sw in $storageWarnings) {
                    Write-MgrLog -Category "backups" -Level "warn" -ProfileId $curId -Action "Backup Storage Warning" -Detail $sw.message
                }
            }
            finally {
                if (Test-Path $stageDir) { Remove-Item -Path $stageDir -Recurse -Force -ErrorAction SilentlyContinue }
            }
            continue
        }
        if ($method -eq "POST" -and $path -eq "/api/backups/restore") {
            if (Get-CurrentServerProc) {
                Send-Json -Response $res -Data @{ ok = $false; error = "Stop this profile's server first before restoring a backup." } -StatusCode 409
                continue
            }
            $body = Read-RequestJson -Request $req
            $kind = ([string]$body["kind"]).Trim().ToLowerInvariant()
            $name = ([string]$body["name"]).Trim()
            $restoreConfigs = ($body["restoreConfigs"] -eq $true)
            if (($kind -ne "zip" -and $kind -ne "snapshot") -or ($name -notmatch '^[A-Za-z0-9._-]+$') -or $name.Contains("..")) {
                Send-Json -Response $res -Data @{ ok = $false; error = "Invalid restore target." } -StatusCode 400
                continue
            }
            if ($kind -eq "zip") {
                $targetZip = Join-Path $BackupDir $name
                if (-not (Test-Path $targetZip)) {
                    Send-Json -Response $res -Data @{ ok = $false; error = "Backup zip not found." } -StatusCode 404
                    continue
                }
                $hasGranular = ($body.ContainsKey("includeManagerConfig") -or $body.ContainsKey("includeGameConfig") -or $body.ContainsKey("includeGameSave"))
                $incMgr = if ($hasGranular) { [bool]$body["includeManagerConfig"] } else { $restoreConfigs }
                $incGame = if ($hasGranular) { [bool]$body["includeGameConfig"] } else { $restoreConfigs }
                $incSave = if ($hasGranular) { [bool]$body["includeGameSave"] } else { $true }
                if (-not ($incMgr -or $incGame -or $incSave)) {
                    Send-Json -Response $res -Data @{ ok = $false; error = "Select at least one category to restore." } -StatusCode 400
                    continue
                }
                $man = Get-BackupZipManifest -ZipPath $targetZip
                if (-not $man.ok) {
                    Send-Json -Response $res -Data @{ ok = $false; error = "Could not inspect backup zip: $($man.error)" } -StatusCode 400
                    continue
                }
                $effMgr = ($incMgr -and [bool]$man.includes.managerConfig)
                $effGame = ($incGame -and [bool]$man.includes.gameConfig)
                $effSave = ($incSave -and [bool]$man.includes.gameSave)
                if (-not ($effMgr -or $effGame -or $effSave)) {
                    Send-Json -Response $res -Data @{ ok = $false; error = "None of the selected categories are present in this backup archive." } -StatusCode 400
                    continue
                }
                $createSafety = if ($body.ContainsKey("createSafetyBackup")) { [bool]$body["createSafetyBackup"] } else { $true }
                $safety = if ($createSafety) { New-SafetyBackupZip -Prefix "ark-pre-restore" } else { $null }
                $extDir = Join-Path $BackupDir ("_restore_" + (Get-Date -Format "yyyyMMdd-HHmmss"))
                try {
                    New-Item -ItemType Directory -Force -Path $extDir | Out-Null
                    [System.IO.Compression.ZipFile]::ExtractToDirectory($targetZip, $extDir)
                    $rRes = Restore-BackupStageToProfile `
                        -RootDir $RootDir `
                        -ProfileId $script:CurrentProfileId `
                        -ExtractedDir $extDir `
                        -IncludeManagerConfig $effMgr `
                        -IncludeGameConfig $effGame `
                        -IncludeGameSave $effSave `
                        -AutoResolvePorts $false `
                        -PreserveProfileId $true
                    $parts = [System.Collections.Generic.List[string]]::new()
                    $restoredCats = [System.Collections.Generic.List[string]]::new()
                    if ($rRes.restoredManagerConfig) {
                        $mLbl = "Manager Config"
                        if ($rRes.mergedModProfiles -gt 0) { $mLbl += " (+$($rRes.mergedModProfiles) mod profile$(if ($rRes.mergedModProfiles -eq 1) { '' } else { 's' }) merged)" }
                        $parts.Add($mLbl)
                        $restoredCats.Add("managerConfig")
                    }
                    if ($rRes.restoredGameConfig) { $parts.Add("Game Config"); $restoredCats.Add("gameConfig") }
                    if ($rRes.restoredGameSave) { $parts.Add("Game Save File"); $restoredCats.Add("gameSave") }
                    [void](Write-ProfileMeta -RootDir $RootDir -ProfileId $script:CurrentProfileId -Meta @{
                        lastRestoredBackup = @{
                            name       = $name
                            source     = "local"
                            restoredAt = (Get-Date).ToString("o")
                            categories = @($restoredCats)
                        }
                    })
                    $activeBkpInfo = Get-ActiveRestoredBackupInfo -RootDir $RootDir -ProfileId $script:CurrentProfileId
                    $syncRes = Invoke-PostRestoreSync -ProfileId $script:CurrentProfileId -RestoredManagerConfig ([bool]$rRes.restoredManagerConfig) -RestoredGameConfig ([bool]$rRes.restoredGameConfig) -FirewallDesired ([bool]$rRes.restoredFirewallDesired) -IncludeTailscale ([bool]$rRes.restoredFirewallTailscale)
                    $summary = if ($parts.Count -gt 0) { $parts -join " + " } else { "files" }
                    $syncNote = if ($syncRes -and $syncRes.note) { $syncRes.note } else { "" }
                    $safetyLogNote = if ($safety) { "; safety: $safety" } else { "; no safety backup" }
                    $safetyMsgNote = if ($safety) { " Safety copy saved as $safety" } else { " (no safety backup)" }
                    Write-MgrLog -Category "backups" -Level "ok" -Action "Restore Backup" -Detail "Restored $name ($summary$safetyLogNote)$syncNote"
                    Send-Json -Response $res -Data @{ ok = $true; safetyBackup = $safety; activeBackup = $activeBkpInfo; osSync = $syncRes; mergedModProfiles = [int]$rRes.mergedModProfiles; message = "Restored $name ($summary)!$safetyMsgNote$syncNote" }
                }
                finally {
                    if (Test-Path $extDir) { Remove-Item -Path $extDir -Recurse -Force -ErrorAction SilentlyContinue }
                }
            }
            else {
                $snapPath = Join-Path $SavesDir $name
                if (-not (Test-Path $snapPath)) {
                    Send-Json -Response $res -Data @{ ok = $false; error = "Snapshot file not found in SavedArks." } -StatusCode 404
                    continue
                }
                $cfg = Read-ConfigBat
                $mapName = if ([string]::IsNullOrWhiteSpace($cfg["MAP_NAME"])) { "Caballus_P" } else { $cfg["MAP_NAME"].Trim() }
                $safety = New-SafetyBackupZip -Prefix "ark-pre-restore"
                Copy-Item -Path $snapPath -Destination (Join-Path $SavesDir ($mapName + ".ark")) -Force
                [void](Write-ProfileMeta -RootDir $RootDir -ProfileId $script:CurrentProfileId -Meta @{
                    lastRestoredBackup = @{
                        name       = $name
                        source     = "snapshot"
                        restoredAt = (Get-Date).ToString("o")
                        categories = @("gameSave")
                    }
                })
                $activeBkpInfo = Get-ActiveRestoredBackupInfo -RootDir $RootDir -ProfileId $script:CurrentProfileId
                Write-MgrLog -Category "backups" -Level "ok" -Action "Snapshot Rollback" -Detail "Rolled back $mapName.ark from $name (safety: $safety)"
                Send-Json -Response $res -Data @{ ok = $true; safetyBackup = $safety; activeBackup = $activeBkpInfo; message = "Rolled back $mapName.ark from $name! Safety copy saved as $safety" }
            }
            continue
        }
        if ($method -eq "POST" -and $path -eq "/api/backups/delete") {
            $body = Read-RequestJson -Request $req
            $name = [string]$body["name"]
            if ($name -notmatch '^ark-(backup|pre-restore|profile)-[0-9A-Za-z_-]+\.zip$' -or $name.Contains("..")) {
                Send-Json -Response $res -Data @{ ok = $false; error = "Invalid backup filename." } -StatusCode 400
                continue
            }
            $target = Join-Path $BackupDir $name
            if (-not (Test-Path $target)) {
                Send-Json -Response $res -Data @{ ok = $false; error = "Backup file not found." } -StatusCode 404
                continue
            }
            Remove-Item -Path $target -Force
            Write-MgrLog -Category "backups" -Level "warn" -Action "Delete Backup" -Detail "Deleted local backup $name"
            Send-Json -Response $res -Data @{ ok = $true; message = "Deleted $name" }
            continue
        }
        if ($method -eq "POST" -and $path -eq "/api/backups/open-folder") {
            if (-not (Test-Path $BackupDir)) { New-Item -ItemType Directory -Force -Path $BackupDir | Out-Null }
            $body = @{}
            try { $body = Read-RequestJson -Request $req } catch { $body = @{} }
            $name = if ($body -and $body.ContainsKey("name") -and $null -ne $body["name"]) { ([string]$body["name"]).Trim() } else { "" }
            if ($name) {
                if (($name -notmatch '^[A-Za-z0-9._-]+$') -or $name.Contains("..")) {
                    Send-Json -Response $res -Data @{ ok = $false; error = "Invalid backup filename." } -StatusCode 400
                    continue
                }
                $targetFile = Join-Path $BackupDir $name
                if (-not (Test-Path -LiteralPath $targetFile)) {
                    Send-Json -Response $res -Data @{ ok = $false; error = "Local backup '$name' not found." } -StatusCode 404
                    continue
                }
                Start-Process -FilePath "explorer.exe" -ArgumentList ('/select,"' + $targetFile + '"')
                Send-Json -Response $res -Data @{ ok = $true }
                continue
            }
            Start-Process -FilePath "explorer.exe" -ArgumentList ('"' + $BackupDir + '"')
            Send-Json -Response $res -Data @{ ok = $true }
            continue
        }
        if ($method -eq "GET" -and $path -eq "/api/backups/storage-scan") {
            $bs = Read-BackupSettings
            $skipCloud = ($req.QueryString["skipCloud"] -eq "1")
            $localInfo = $null
            try {
                $localInfo = Get-LocalStorageBudgetInfo -RootDir $RootDir -ProfileId $script:CurrentProfileId -AllocPercent $bs.localAllocPercent
            } catch {
                $localInfo = @{ error = $_.Exception.Message }
            }
            $cloudInfo = $null
            if (-not $skipCloud) {
                $cc = Read-CloudStorageConfig -RootDir $RootDir
                if ($cc.enabled -and $cc.verified -and $cc.endpoint -and $cc.accessKey) {
                    try {
                        $cloudInfo = Get-CloudStorageUsageInfo -Config $cc -ProfileId $script:CurrentProfileId
                    } catch {
                        $cloudInfo = @{ error = $_.Exception.Message }
                    }
                }
            }
            $scanWarnings = [System.Collections.Generic.List[object]]::new()
            if ($localInfo -and -not $localInfo.error -and $bs.localAllocEnabled) {
                foreach ($lw in @(Get-StorageBudgetWarnings -Label "Local" -UsedBytes $localInfo.profileUsedBytes -BudgetBytes $localInfo.budgetBytes -AvgBackupBytes $localInfo.avgBackupBytes -AllocPercent $bs.localAllocPercent -Enabled $true)) {
                    $scanWarnings.Add($lw)
                }
            }
            if ($cloudInfo -and -not $cloudInfo.error -and $bs.cloudAllocEnabled -and $cloudInfo.usableBytes -gt 0) {
                $cpct = [math]::Min(90, [math]::Max(1, [int]$bs.cloudAllocPercent))
                [int64]$cBudget = [int64][math]::Floor([double]$cloudInfo.usableBytes * ($cpct / 100.0))
                [int64]$cAvg = if ($localInfo -and $localInfo.avgBackupBytes -gt 0) { [int64]$localInfo.avgBackupBytes } else { [int64]50MB }
                foreach ($cw in @(Get-StorageBudgetWarnings -Label "Cloud" -UsedBytes $cloudInfo.profileUsedBytes -BudgetBytes $cBudget -AvgBackupBytes $cAvg -AllocPercent $cpct -Enabled $true)) {
                    $scanWarnings.Add($cw)
                }
            }
            Send-Json -Response $res -Data @{ ok = $true; local = $localInfo; cloud = $cloudInfo; settings = $bs; warnings = @($scanWarnings) }
            continue
        }
        if ($method -eq "POST" -and $path -eq "/api/backups/bulk-delete") {
            $body = Read-RequestJson -Request $req
            $profId = if ($body.ContainsKey("profileId") -and $body["profileId"]) { Sanitize-ProfileId ([string]$body["profileId"]) $script:CurrentProfileId } else { $script:CurrentProfileId }
            $scope = if ($body.ContainsKey("scope") -and $body["scope"]) { ([string]$body["scope"]).Trim().ToLowerInvariant() } else { "local" }
            if (@("local", "cloud", "both") -notcontains $scope) { $scope = "local" }
            $rawNames = @($body["names"])
            $names = @($rawNames | ForEach-Object { ([string]$_).Trim() } | Where-Object { $_ -ne "" })
            if ($names.Count -eq 0) {
                Send-Json -Response $res -Data @{ ok = $false; error = "No backups selected." } -StatusCode 400
                continue
            }
            $pNow = Get-ProfilePaths -RootDir $RootDir -ProfileId $profId
            $backupsRootFull = if (Test-Path -LiteralPath $pNow.BackupsDir) { [System.IO.Path]::GetFullPath($pNow.BackupsDir).TrimEnd('\') + '\' } else { "" }
            $cc = $null
            if ($scope -eq "cloud" -or $scope -eq "both") {
                $cc = Read-CloudStorageConfig -RootDir $RootDir
            }
            $delLocal = 0; $delCloud = 0
            $errs = [System.Collections.Generic.List[string]]::new()
            foreach ($nm in $names) {
                if ($nm -notmatch '^[A-Za-z0-9._-]+\.zip$' -or $nm.Contains("..")) {
                    $errs.Add("Invalid filename: $nm")
                    continue
                }
                if (($scope -eq "local" -or $scope -eq "both") -and $backupsRootFull) {
                    $lp = Join-Path $pNow.BackupsDir $nm
                    $lpFull = [System.IO.Path]::GetFullPath($lp)
                    if (-not $lpFull.StartsWith($backupsRootFull, [System.StringComparison]::OrdinalIgnoreCase)) {
                        $errs.Add("Blocked path: $nm")
                        continue
                    }
                    if (Test-Path -LiteralPath $lpFull) {
                        try {
                            Remove-Item -LiteralPath $lpFull -Force -ErrorAction Stop
                            $delLocal++
                        } catch {
                            $errs.Add("Local $nm`: $($_.Exception.Message)")
                        }
                    }
                }
                if ($scope -eq "cloud" -or $scope -eq "both") {
                    if ($cc -and $cc.enabled -and $cc.endpoint -and $cc.accessKey) {
                        try {
                            $cr = Remove-CloudProfileBackupZip -Config $cc -ProfileId $profId -ZipName $nm
                            if ($cr -and $cr.ok) { $delCloud++ } else { $errs.Add("Cloud $nm`: $($cr.error)") }
                        } catch {
                            $errs.Add("Cloud $nm`: $($_.Exception.Message)")
                        }
                    }
                }
            }
            $parts = [System.Collections.Generic.List[string]]::new()
            if ($delLocal -gt 0) { $parts.Add("$delLocal local") }
            if ($delCloud -gt 0) { $parts.Add("$delCloud cloud") }
            $msg = if ($parts.Count -gt 0) { "Deleted " + ($parts -join " & ") + " backup(s)." } else { "No matching backups deleted." }
            if ($errs.Count -gt 0) { $msg += " ($($errs.Count) error(s))" }
            Write-MgrLog -Category "backups" -Level $(if ($errs.Count -eq 0) { "warn" } else { "error" }) -ProfileId $profId -Action "Bulk Delete Backups" -Detail $msg
            Send-Json -Response $res -Data @{ ok = ($errs.Count -eq 0); deletedLocal = $delLocal; deletedCloud = $delCloud; errors = @($errs); message = $msg }
            continue
        }
        if ($method -eq "GET" -and $path -eq "/api/backups/schedule") {
            Send-Json -Response $res -Data @{ ok = $true; settings = (Read-BackupSettings); task = (Get-BackupTaskStatus) }
            continue
        }
        if ($method -eq "POST" -and $path -eq "/api/backups/schedule") {
            $body = Read-RequestJson -Request $req
            $current = Read-BackupSettings
            $enabled = if ($body.ContainsKey("enabled")) { [bool]$body["enabled"] } else { $current.enabled }
            $intervalMinutes = if ($body.ContainsKey("intervalMinutes")) {
                [int]$body["intervalMinutes"]
            } elseif ($body.ContainsKey("intervalHours")) {
                [int]$body["intervalHours"] * 60
            } else {
                [int]$current.intervalMinutes
            }
            $intervalHours = [math]::Max(1, [int][math]::Round($intervalMinutes / 60.0))
            $retentionPolicy = if ($body.ContainsKey("retentionPolicy")) { ([string]$body["retentionPolicy"]).Trim().ToLowerInvariant() } else { $current.retentionPolicy }
            if (@("smart", "count", "tiered") -notcontains $retentionPolicy) { $retentionPolicy = "smart" }
            $keepTodayCount = if ($body.ContainsKey("keepTodayCount")) { [int]$body["keepTodayCount"] } else { $current.keepTodayCount }
            $keepPerDay = if ($body.ContainsKey("keepPerDay")) { [int]$body["keepPerDay"] } else { $current.keepPerDay }
            $keepDays = if ($body.ContainsKey("keepDays")) { [int]$body["keepDays"] } else { $current.keepDays }
            $keepPerWeek = if ($body.ContainsKey("keepPerWeek")) { [int]$body["keepPerWeek"] } else { $current.keepPerWeek }
            $keepWeeks = if ($body.ContainsKey("keepWeeks")) { [int]$body["keepWeeks"] } else { $current.keepWeeks }
            $keepCount = if ($body.ContainsKey("keepCount")) { [int]$body["keepCount"] } else { $current.keepCount }
            $onlyIfRunning = if ($body.ContainsKey("onlyIfRunning")) { [bool]$body["onlyIfRunning"] } else { $current.onlyIfRunning }
            $localAllocEnabled = if ($body.ContainsKey("localAllocEnabled")) { [bool]$body["localAllocEnabled"] } else { $current.localAllocEnabled }
            $localAllocPercent = if ($body.ContainsKey("localAllocPercent")) { [int]$body["localAllocPercent"] } else { $current.localAllocPercent }
            $cloudAllocEnabled = if ($body.ContainsKey("cloudAllocEnabled")) { [bool]$body["cloudAllocEnabled"] } else { $current.cloudAllocEnabled }
            $cloudAllocPercent = if ($body.ContainsKey("cloudAllocPercent")) { [int]$body["cloudAllocPercent"] } else { $current.cloudAllocPercent }
            $includeManagerConfig = if ($body.ContainsKey("includeManagerConfig")) { [bool]$body["includeManagerConfig"] } else { [bool]$current.includeManagerConfig }
            $includeGameConfig = if ($body.ContainsKey("includeGameConfig")) { [bool]$body["includeGameConfig"] } else { [bool]$current.includeGameConfig }
            $includeGameSave = if ($body.ContainsKey("includeGameSave")) { [bool]$body["includeGameSave"] } else { [bool]$current.includeGameSave }
            if (-not ($includeManagerConfig -or $includeGameConfig -or $includeGameSave)) {
                Send-Json -Response $res -Data @{ ok = $false; error = "Select at least one backup category (Manager Config, Game Config, or Game Save File)." } -StatusCode 400; continue
            }
            if ($intervalMinutes -lt 15 -or $intervalMinutes -gt 10080) {
                Send-Json -Response $res -Data @{ ok = $false; error = "Interval must be between 15 minutes and 168 hours (7 days)." } -StatusCode 400; continue
            }
            if ($keepTodayCount -lt 0 -or $keepTodayCount -gt 100) {
                Send-Json -Response $res -Data @{ ok = $false; error = "Today keep count must be between 0 (all) and 100." } -StatusCode 400; continue
            }
            if ($keepPerDay -lt 1 -or $keepPerDay -gt 24) {
                Send-Json -Response $res -Data @{ ok = $false; error = "Keep per past day must be between 1 and 24." } -StatusCode 400; continue
            }
            if ($keepDays -lt 1 -or $keepDays -gt 90) {
                Send-Json -Response $res -Data @{ ok = $false; error = "Past days must be between 1 and 90." } -StatusCode 400; continue
            }
            if ($keepPerWeek -lt 1 -or $keepPerWeek -gt 10) {
                Send-Json -Response $res -Data @{ ok = $false; error = "Keep per past week must be between 1 and 10." } -StatusCode 400; continue
            }
            if ($keepWeeks -lt 0 -or $keepWeeks -gt 52) {
                Send-Json -Response $res -Data @{ ok = $false; error = "Past weeks must be between 0 and 52." } -StatusCode 400; continue
            }
            if ($keepCount -lt 0 -or $keepCount -gt 500) {
                Send-Json -Response $res -Data @{ ok = $false; error = "Keep count must be between 0 and 500." } -StatusCode 400; continue
            }
            if ($localAllocPercent -lt 1 -or $localAllocPercent -gt 90) {
                Send-Json -Response $res -Data @{ ok = $false; error = "Local storage allocation must be between 1% and 90%." } -StatusCode 400; continue
            }
            if ($cloudAllocPercent -lt 1 -or $cloudAllocPercent -gt 90) {
                Send-Json -Response $res -Data @{ ok = $false; error = "Cloud storage allocation must be between 1% and 90%." } -StatusCode 400; continue
            }
            $newSettings = @{
                enabled              = $enabled
                intervalHours        = $intervalHours
                intervalMinutes      = $intervalMinutes
                retentionPolicy      = $retentionPolicy
                keepTodayCount       = $keepTodayCount
                keepPerDay           = $keepPerDay
                keepDays             = $keepDays
                keepPerWeek          = $keepPerWeek
                keepWeeks            = $keepWeeks
                keepCount            = $keepCount
                onlyIfRunning        = $onlyIfRunning
                localAllocEnabled    = $localAllocEnabled
                localAllocPercent    = $localAllocPercent
                cloudAllocEnabled    = $cloudAllocEnabled
                cloudAllocPercent    = $cloudAllocPercent
                includeManagerConfig = $includeManagerConfig
                includeGameConfig    = $includeGameConfig
                includeGameSave      = $includeGameSave
            }
            Write-BackupSettings -Settings $newSettings
            Sync-BackupScheduledTask -Settings $newSettings
            if ($body.ContainsKey("cloudQuotaGB")) {
                try {
                    $cq = [double]$body["cloudQuotaGB"]
                    if ($cq -ge 0 -and $cq -le 100000) {
                        $ccCur = Read-CloudStorageConfig -RootDir $RootDir
                        $ccCur["quotaGB"] = [math]::Round($cq, 2)
                        [void](Write-CloudStorageConfig -RootDir $RootDir -Config $ccCur)
                    }
                } catch { }
            }
            # Mirror unified retention policy to cloud profile metadata so Local & Cloud stay in sync
            $metaUpd = @{
                cloudRetentionPolicy = $retentionPolicy
                cloudKeepTodayCount  = $keepTodayCount
                cloudKeepPerDay      = $keepPerDay
                cloudKeepDays        = $keepDays
                cloudKeepPerWeek     = $keepPerWeek
                cloudKeepWeeks       = $keepWeeks
                cloudKeepCount       = $keepCount
                cloudAllocEnabled    = $cloudAllocEnabled
                cloudAllocPercent    = $cloudAllocPercent
            }
            if ($body.ContainsKey("backupMode")) {
                $bm = ([string]$body["backupMode"]).Trim().ToLowerInvariant()
                if (@("local", "cloud", "both") -contains $bm) {
                    $metaUpd["backupMode"] = $bm
                    $metaUpd["cloudAutoSync"] = ($bm -ne "local")
                }
            }
            [void](Write-ProfileMeta -RootDir $RootDir -ProfileId $script:CurrentProfileId -Meta $metaUpd)
            $todayTxt = if ($keepTodayCount -gt 0) { "latest $keepTodayCount today" } else { "all today" }
            $retDesc = if ($retentionPolicy -eq "smart") {
                "$todayTxt + ${keepPerDay}/day for past ${keepDays}d"
            } elseif ($retentionPolicy -eq "tiered") {
                "$todayTxt + ${keepPerDay}/day ${keepDays}d" + $(if ($keepWeeks -gt 0) { " + ${keepPerWeek}/wk ${keepWeeks}w" } else { "" })
            } elseif ($keepCount -eq 0) {
                "unlimited"
            } else {
                "keeping latest $keepCount"
            }
            $capParts = [System.Collections.Generic.List[string]]::new()
            if ($localAllocEnabled) { $capParts.Add("local cap ${localAllocPercent}%") }
            if ($cloudAllocEnabled) { $capParts.Add("cloud cap ${cloudAllocPercent}%") }
            $capTxt = if ($capParts.Count -gt 0) { "; " + ($capParts -join ", ") } else { "" }
            $ivLabel = Format-BackupIntervalLabel -Minutes $intervalMinutes
            Write-MgrLog -Category "backups" -Level "info" -Action "Backup Schedule Updated" -Detail "Enabled=$enabled; every $ivLabel; $retDesc$capTxt; onlyIfRunning=$onlyIfRunning"
            Send-Json -Response $res -Data @{
                ok = $true
                message = if ($enabled) { "Auto-backup enabled (every $ivLabel; $retDesc$capTxt)." } else { "Auto-backup disabled." }
                settings = $newSettings; task = (Get-BackupTaskStatus)
            }
            continue
        }

        # --- Cloud Player Portal Sync ---
        if ($method -eq "GET" -and $path -eq "/api/portal/sync") {
            $psNow = Read-PortalSyncSettings
            $det = Get-BestHostConnection -Mode $psNow.connectionMode -CustomIp $psNow.customJoinIp
            Send-Json -Response $res -Data @{
                ok                 = $true
                settings           = $psNow
                detectedConnection = $det
                lastSyncAt         = $script:LastPortalSyncAtByProfile[$script:CurrentProfileId]
                lastSyncStatus     = $script:LastPortalSyncStatusByProfile[$script:CurrentProfileId]
                lastSyncError      = $script:LastPortalSyncErrorByProfile[$script:CurrentProfileId]
            }
            continue
        }
        if ($method -eq "POST" -and $path -eq "/api/portal/sync") {
            $body = Read-RequestJson -Request $req
            $cur = Read-PortalSyncSettings
            $sid = if ($body.ContainsKey("serverId")) { ([string]$body["serverId"]).Trim().ToLowerInvariant() } else { $cur.serverId }
            if ($sid -notmatch '^[a-z0-9-]{2,48}$') {
                Send-Json -Response $res -Data @{ ok = $false; error = "Server ID must be 2-48 lowercase letters, numbers, or hyphens." } -StatusCode 400
                continue
            }
            $cm = if ($body.ContainsKey("connectionMode")) { ([string]$body["connectionMode"]).Trim().ToLower() } else { $cur.connectionMode }
            if (@("auto", "tailscale", "public", "lan", "custom") -notcontains $cm) { $cm = "auto" }
            $cip = if ($body.ContainsKey("customJoinIp")) { ([string]$body["customJoinIp"]).Trim() -replace '[^a-zA-Z0-9\.\-]', '' } else { $cur.customJoinIp }
            $bakedPortalUrl = "https://arkmanager-vercel-portal.vercel.app"
            $isec = if ($null -ne $cur.intervalSeconds) { [int]$cur.intervalSeconds } else { 60 }
            if ($body.ContainsKey("intervalSeconds") -and $null -ne $body["intervalSeconds"] -and ([string]$body["intervalSeconds"] -match '^\d+$')) {
                $isec = [int]$body["intervalSeconds"]
            }
            if ($isec -lt 15) { $isec = 15 }
            if ($isec -gt 300) { $isec = 300 }
            $ns = @{
                enabled         = if ($body.ContainsKey("enabled")) { [bool]$body["enabled"] } else { $cur.enabled }
                portalUrl       = $bakedPortalUrl
                syncSecret      = if ($body.ContainsKey("syncSecret")) { ([string]$body["syncSecret"]).Trim() } else { $cur.syncSecret }
                serverId        = $sid
                intervalSeconds = $isec
                connectionMode  = $cm
                customJoinIp    = $cip
            }
            Write-PortalSyncSettings -Settings $ns
            $syncRes = $null
            if ($ns.enabled -and -not [string]::IsNullOrWhiteSpace($ns.portalUrl)) {
                $syncRes = Invoke-PortalSync -ForceFull
            }
            $toggleMsg = if ($ns.enabled) { "Cloud Player Portal sync ON." } else { "Cloud Player Portal sync OFF." }
            Write-MgrLog -Category "config" -Level "info" -Action "Portal Sync Updated" -Detail "Enabled=$($ns.enabled); serverId=$($ns.serverId)."
            Send-Json -Response $res -Data @{
                ok         = $true
                message    = $toggleMsg
                settings   = $ns
                syncResult = $syncRes
            }
            continue
        }
        if ($method -eq "POST" -and $path -eq "/api/portal/sync-now") {
            Send-Json -Response $res -Data (Invoke-PortalSync -ForceFull)
            continue
        }

        # --- Heatmap (Static Biome + Live Game.ini Rules, NO live dino coords) ---
        if ($method -eq "GET" -and $path -eq "/api/map/heatmap") {
            $cfg = Read-ConfigBat
            $hm = Get-HeatmapRulesFromGameIni
            Send-Json -Response $res -Data @{
                ok           = $true
                mapName      = $cfg["MAP_NAME"]
                customSpawns = @($hm.customSpawns)
                customDrops  = @($hm.customDrops)
            }
            continue
        }

        # --- BYO Cloud Storage (Global Link) & Flat Server Profiles ---
        if ($method -eq "GET" -and $path -eq "/api/cloud/config") {
            $cc = Read-CloudStorageConfig -RootDir $RootDir
            Send-Json -Response $res -Data (Build-CloudConfigResponse -Config $cc)
            continue
        }
        if ($method -eq "POST" -and $path -eq "/api/cloud/config") {
            $body = Read-RequestJson -Request $req
            $cur = Read-CloudStorageConfig -RootDir $RootDir
            $parsedFromLink = $null
            if ($body.ContainsKey("connectionLink") -and -not [string]::IsNullOrWhiteSpace([string]$body["connectionLink"])) {
                $parsedFromLink = Parse-CloudConnectionLink -Link ([string]$body["connectionLink"])
            }
            $next = @{}
            foreach ($k in @($cur.Keys)) { $next[$k] = $cur[$k] }
            $credsChanged = $false
            if ($parsedFromLink) {
                foreach ($pk in @($parsedFromLink.Keys)) {
                    if ([string]$next[$pk] -ne [string]$parsedFromLink[$pk]) { $credsChanged = $true }
                    $next[$pk] = $parsedFromLink[$pk]
                }
            }
            foreach ($k in @("enabled", "provider", "protocol", "endpoint", "bucket", "region", "accessKey", "secretKey", "basePrefix", "quotaGB")) {
                if ($body.ContainsKey($k)) {
                    if ($k -eq "enabled") { $next[$k] = [bool]$body[$k] }
                    elseif ($k -eq "quotaGB") {
                        try {
                            $qgb = [double]$body[$k]
                            if ($qgb -ge 0 -and $qgb -le 100000) { $next[$k] = [math]::Round($qgb, 2) }
                        } catch { }
                    }
                    else {
                        $nv = ([string]$body[$k]).Trim()
                        if (@("protocol", "endpoint", "bucket", "region", "accessKey", "secretKey") -contains $k -and [string]$next[$k] -ne $nv) {
                            $credsChanged = $true
                        }
                        $next[$k] = $nv
                    }
                }
            }
            if ($credsChanged) { $next["verified"] = $false }
            elseif ($body.ContainsKey("verified")) { $next["verified"] = [bool]$body["verified"] }
            $saved = Write-CloudStorageConfig -RootDir $RootDir -Config $next
            $resp = Build-CloudConfigResponse -Config $saved
            $resp["message"] = "Saved global cloud storage settings."
            Write-MgrLog -Category "config" -Level "info" -Action "Cloud Storage Updated" -Detail "Enabled=$($saved.enabled); provider=$($saved.provider); verified=$($saved.verified)."
            Send-Json -Response $res -Data $resp
            continue
        }
        if ($method -eq "POST" -and $path -eq "/api/cloud/test") {
            $body = Read-RequestJson -Request $req
            $curCfg = Read-CloudStorageConfig -RootDir $RootDir
            $testCfg = @{}
            foreach ($k in @($curCfg.Keys)) { $testCfg[$k] = $curCfg[$k] }
            if ($body.ContainsKey("connectionLink") -and -not [string]::IsNullOrWhiteSpace([string]$body["connectionLink"])) {
                $parsed = Parse-CloudConnectionLink -Link ([string]$body["connectionLink"])
                foreach ($pk in @($parsed.Keys)) { $testCfg[$pk] = $parsed[$pk] }
            }
            foreach ($k in @("provider", "protocol", "endpoint", "bucket", "region", "accessKey", "secretKey", "basePrefix", "quotaGB")) {
                if ($body.ContainsKey($k) -and $null -ne $body[$k]) {
                    if ($k -eq "quotaGB") {
                        try {
                            $qgb = [double]$body[$k]
                            if ($qgb -ge 0 -and $qgb -le 100000) { $testCfg[$k] = [math]::Round($qgb, 2) }
                        } catch { }
                    }
                    else {
                        $testCfg[$k] = ([string]$body[$k]).Trim()
                    }
                }
            }
            $testRes = Test-CloudStorageConnection -Config $testCfg
            if ($testRes -and $testRes.ok) {
                $saveOnSuccess = ($body.ContainsKey("saveOnSuccess") -and [bool]$body["saveOnSuccess"])
                if ($saveOnSuccess) {
                    $testCfg["enabled"] = $true
                    $testCfg["verified"] = $true
                    $saved = Write-CloudStorageConfig -RootDir $RootDir -Config $testCfg
                    $extra = Build-CloudConfigResponse -Config $saved
                    $testRes["config"] = $extra["config"]
                    $testRes["connectionLink"] = $extra["connectionLink"]
                    $testRes["message"] = "Verified & saved cloud storage connection!"
                    Write-MgrLog -Category "config" -Level "ok" -Action "Cloud Storage Verified" -Detail "Verified & saved provider=$($saved.provider)."
                }
                elseif ($testCfg.endpoint -eq $curCfg.endpoint -and $testCfg.bucket -eq $curCfg.bucket -and $testCfg.accessKey -eq $curCfg.accessKey) {
                    $curCfg["verified"] = $true
                    [void](Write-CloudStorageConfig -RootDir $RootDir -Config $curCfg)
                }
            }
            Send-Json -Response $res -Data $testRes
            continue
        }
        if ($method -eq "GET" -and $path -eq "/api/cloud/profiles") {
            $cc = Read-CloudStorageConfig -RootDir $RootDir
            $locals = @(Get-LocalProfileIds -RootDir $RootDir)
            $cloudProfiles = @(Get-CloudProfiles -Config $cc)
            if ($cloudProfiles.Count -gt 0) {
                Set-CloudStorageVerifiedIfNeeded -Config $cc
            }
            $merged = @($cloudProfiles | ForEach-Object {
                    $item = $_
                    $item["isLocal"] = ($locals -contains $item["profileId"])
                    $item
                })
            Send-Json -Response $res -Data @{ ok = $true; profiles = $merged; activeProfileId = (Get-ActiveProfileId -RootDir $RootDir) }
            continue
        }
        if ($method -eq "POST" -and $path -eq "/api/cloud/sync-profile") {
            $body = Read-RequestJson -Request $req
            $targetId = if ($body.ContainsKey("profileId") -and $body["profileId"]) { Sanitize-ProfileId ([string]$body["profileId"]) $script:CurrentProfileId } else { $script:CurrentProfileId }
            $cc = Read-CloudStorageConfig -RootDir $RootDir
            $syncCloudRes = Sync-CloudProfileBundle -RootDir $RootDir -Config $cc -ProfileId $targetId
            if ($syncCloudRes -and $syncCloudRes.ok) {
                Set-CloudStorageVerifiedIfNeeded -Config $cc
            }
            Send-Json -Response $res -Data $syncCloudRes
            continue
        }
        if ($method -eq "POST" -and $path -eq "/api/cloud/profiles/delete") {
            $body = Read-RequestJson -Request $req
            $profId = Sanitize-ProfileId -Value ([string]$body["profileId"]) -Fallback ""
            if (-not $profId) {
                Send-Json -Response $res -Data @{ ok = $false; error = "Profile ID is required." } -StatusCode 400
                continue
            }
            $cc = Read-CloudStorageConfig -RootDir $RootDir
            Send-Json -Response $res -Data (Remove-CloudProfile -Config $cc -ProfileId $profId)
            continue
        }
        if ($method -eq "POST" -and $path -eq "/api/cloud/download-profile") {
            $body = Read-RequestJson -Request $req
            $profId = Sanitize-ProfileId -Value ([string]$body["profileId"]) -Fallback ""
            $targetPid = if ($body.ContainsKey("targetProfileId") -and -not [string]::IsNullOrWhiteSpace([string]$body["targetProfileId"])) {
                Sanitize-ProfileId -Value ([string]$body["targetProfileId"]) -Fallback $profId
            }
            else {
                $profId
            }
            if (-not $profId) {
                Send-Json -Response $res -Data @{ ok = $false; error = "Profile ID is required." } -StatusCode 400
                continue
            }
            if (Get-ProfileServerProcess -RootDir $RootDir -ProfileId $targetPid) {
                Send-Json -Response $res -Data @{ ok = $false; error = "Stop profile '$targetPid' before overwriting it from cloud." } -StatusCode 409
                continue
            }
            $cc = Read-CloudStorageConfig -RootDir $RootDir
            $backupName = if ($body.ContainsKey("backupName") -and $null -ne $body["backupName"]) { ([string]$body["backupName"]).Trim() } else { "__latest__" }
            $applyConfigs = if ($body.ContainsKey("applyConfigs")) { [bool]$body["applyConfigs"] } else { $true }
            $autoPorts = if ($body.ContainsKey("autoResolvePorts")) { [bool]$body["autoResolvePorts"] } else { $true }
            $createSafety = if ($body.ContainsKey("createSafetyBackup")) { [bool]$body["createSafetyBackup"] } else { $true }
            [Nullable[bool]]$incMgr = if ($body.ContainsKey("includeManagerConfig")) { [bool]$body["includeManagerConfig"] } else { $null }
            [Nullable[bool]]$incGame = if ($body.ContainsKey("includeGameConfig")) { [bool]$body["includeGameConfig"] } else { $null }
            [Nullable[bool]]$incSave = if ($body.ContainsKey("includeGameSave")) { [bool]$body["includeGameSave"] } else { $null }
            $dlRes = Invoke-DownloadCloudProfile -RootDir $RootDir -Config $cc -ProfileId $profId -TargetProfileId $targetPid -BackupName $backupName -ApplyConfigs $applyConfigs -IncludeManagerConfig $incMgr -IncludeGameConfig $incGame -IncludeGameSave $incSave -AutoResolvePorts $autoPorts -CreateSafetyBackup $createSafety
            if ($dlRes.ok -and $dlRes.profileId) {
                Set-CloudStorageVerifiedIfNeeded -Config $cc
                $didMgrDl = ($dlRes.restoredCategories -and ($dlRes.restoredCategories -contains "managerConfig"))
                $didGameDl = ($dlRes.restoredCategories -and ($dlRes.restoredCategories -contains "gameConfig"))
                $syncRes = Invoke-PostRestoreSync -ProfileId ([string]$dlRes.profileId) -RestoredManagerConfig ([bool]$didMgrDl) -RestoredGameConfig ([bool]$didGameDl) -FirewallDesired ([bool]$dlRes.restoredFirewallDesired) -IncludeTailscale ([bool]$dlRes.restoredFirewallTailscale)
                if ($syncRes -and $syncRes.note) { $dlRes["message"] = ([string]$dlRes["message"]) + $syncRes.note }
                $dlRes["osSync"] = $syncRes
            }
            Write-MgrLog -Category "backups" -Level $(if ($dlRes.ok) { "ok" } else { "error" }) -ProfileId $targetPid -Action "Cloud Profile Import" -Detail $(if ($dlRes.ok) { "Imported cloud profile '$profId' ($backupName)" } else { $dlRes.error })
            Send-Json -Response $res -Data $dlRes
            continue
        }
        if ($method -eq "GET" -and $path -eq "/api/cloud/backups") {
            $cc = Read-CloudStorageConfig -RootDir $RootDir
            $profId = if ($req.QueryString["profileId"]) { Sanitize-ProfileId ([string]$req.QueryString["profileId"]) $script:CurrentProfileId } else { $script:CurrentProfileId }
            $pNow = Get-ProfilePaths -RootDir $RootDir -ProfileId $profId
            $cloudList = @()
            $cloudIdx = [hashtable]::new([System.StringComparer]::OrdinalIgnoreCase)
            if ($cc.enabled -and $cc.endpoint -and $cc.accessKey) {
                try { $cloudList = @(Get-CloudProfileBackups -Config $cc -ProfileId $profId) } catch { $cloudList = @() }
                try { $cloudIdx = Get-CloudBackupsIndex -Config $cc -ProfileId $profId } catch { $cloudIdx = [hashtable]::new([System.StringComparer]::OrdinalIgnoreCase) }
            }
            $localMap = @{}
            if (Test-Path -LiteralPath $pNow.BackupsDir) {
                foreach ($f in @(Get-ChildItem -LiteralPath $pNow.BackupsDir -Filter "*.zip" -File)) {
                    $man = Get-BackupZipManifest -ZipPath $f.FullName
                    $localMap[$f.Name] = @{
                        name            = $f.Name
                        sizeBytes       = [int64]$f.Length
                        sizeMB          = [math]::Round($f.Length / 1MB, 2)
                        created         = $f.LastWriteTime.ToString("yyyy-MM-dd HH:mm:ss")
                        includes        = if ($man.ok) { $man.includes } else { $null }
                        hasManifest     = [bool]$man.hasManifest
                        modProfileCount = [int]$man.modProfileCount
                    }
                }
            }
            $cloudNames = @{}
            $merged = [System.Collections.Generic.List[object]]::new()
            foreach ($cb in $cloudList) {
                $cloudNames[$cb.name] = $true
                $hasLocal = $localMap.ContainsKey($cb.name)
                $idxEntry = if (-not $hasLocal -and $cloudIdx.ContainsKey([string]$cb.name)) { $cloudIdx[[string]$cb.name] } else { $null }
                $merged.Add(@{
                        name            = $cb.name
                        sizeBytes       = if ($hasLocal) { [int64]$localMap[$cb.name].sizeBytes } else { [int64]$cb.sizeBytes }
                        sizeMB          = $cb.sizeMB
                        created         = if ($hasLocal) { $localMap[$cb.name].created } else { $cb.lastModified }
                        local           = $hasLocal
                        cloud           = $true
                        profileId       = $profId
                        includes        = if ($hasLocal) { $localMap[$cb.name].includes } elseif ($null -ne $idxEntry) { $idxEntry.includes } else { $null }
                        hasManifest     = if ($hasLocal) { [bool]$localMap[$cb.name].hasManifest } elseif ($null -ne $idxEntry) { [bool]$idxEntry.hasManifest } else { $false }
                        modProfileCount = if ($hasLocal) { [int]$localMap[$cb.name].modProfileCount } elseif ($null -ne $idxEntry) { [int]$idxEntry.modProfileCount } else { 0 }
                    })
            }
            foreach ($lk in @($localMap.Keys)) {
                if (-not $cloudNames.ContainsKey($lk)) {
                    $lf = $localMap[$lk]
                    $merged.Add(@{
                            name            = $lf.name
                            sizeBytes       = [int64]$lf.sizeBytes
                            sizeMB          = $lf.sizeMB
                            created         = $lf.created
                            local           = $true
                            cloud           = $false
                            profileId       = $profId
                            includes        = $lf.includes
                            hasManifest     = [bool]$lf.hasManifest
                            modProfileCount = [int]$lf.modProfileCount
                        })
                }
            }
            $sorted = @($merged | Sort-Object { $_.created } -Descending)
            Send-Json -Response $res -Data @{ ok = $true; profileId = $profId; backups = $sorted; activeBackup = (Get-ActiveRestoredBackupInfo -RootDir $RootDir -ProfileId $profId) }
            continue
        }
        if ($method -eq "POST" -and $path -eq "/api/cloud/backups/upload") {
            $body = Read-RequestJson -Request $req
            $profId = if ($body.ContainsKey("profileId") -and $body["profileId"]) { Sanitize-ProfileId ([string]$body["profileId"]) $script:CurrentProfileId } else { $script:CurrentProfileId }
            $name = ([string]$body["name"]).Trim()
            if ($name -notmatch '^[A-Za-z0-9._-]+\.zip$' -or $name.Contains("..")) {
                Send-Json -Response $res -Data @{ ok = $false; error = "Invalid backup filename." } -StatusCode 400
                continue
            }
            $pNow = Get-ProfilePaths -RootDir $RootDir -ProfileId $profId
            $localPath = Join-Path $pNow.BackupsDir $name
            $cc = Read-CloudStorageConfig -RootDir $RootDir
            $upRes = Upload-CloudProfileBackupZip -RootDir $RootDir -Config $cc -ProfileId $profId -LocalZipPath $localPath
            Write-MgrLog -Category "backups" -Level $(if ($upRes.ok) { "ok" } else { "error" }) -ProfileId $profId -Action "Cloud Backup Upload" -Detail $(if ($upRes.ok) { "Uploaded $name" } else { "Failed $name`: $($upRes.error)" })
            Send-Json -Response $res -Data $upRes
            continue
        }
        if ($method -eq "POST" -and $path -eq "/api/cloud/backups/sync-all-local") {
            $body = Read-RequestJson -Request $req
            $profId = if ($body.ContainsKey("profileId") -and $body["profileId"]) { Sanitize-ProfileId ([string]$body["profileId"]) $script:CurrentProfileId } else { $script:CurrentProfileId }
            $cc = Read-CloudStorageConfig -RootDir $RootDir
            if (-not $cc.enabled -or -not $cc.endpoint -or -not $cc.accessKey) {
                Send-Json -Response $res -Data @{ ok = $false; error = "Enable and verify Cloud Storage first." } -StatusCode 400
                continue
            }
            $pNow = Get-ProfilePaths -RootDir $RootDir -ProfileId $profId
            $cloudNames = @{}
            foreach ($cb in @(Get-CloudProfileBackups -Config $cc -ProfileId $profId)) {
                $cloudNames[[string]$cb.name] = $true
            }
            $localZips = if (Test-Path -LiteralPath $pNow.BackupsDir) {
                @(Get-ChildItem -LiteralPath $pNow.BackupsDir -Filter "ark-backup-*.zip" -File | Sort-Object LastWriteTime -Descending)
            } else { @() }
            $uploaded = 0; $skipped = 0
            $errs = [System.Collections.Generic.List[string]]::new()
            foreach ($lz in $localZips) {
                if ($cloudNames.ContainsKey($lz.Name)) { $skipped++; continue }
                try {
                    $ur = Upload-CloudProfileBackupZip -RootDir $RootDir -Config $cc -ProfileId $profId -LocalZipPath $lz.FullName
                    if ($ur -and $ur.ok) { $uploaded++ } else { $errs.Add("$($lz.Name): $($ur.error)") }
                }
                catch {
                    $errs.Add("$($lz.Name): $($_.Exception.Message)")
                }
            }
            $msg = if ($uploaded -eq 0 -and $errs.Count -eq 0) {
                "All local backups are already synced to cloud."
            } else {
                "Synced $uploaded local backup(s) to cloud" + $(if ($skipped -gt 0) { " ($skipped already uploaded)" } else { "" }) + $(if ($errs.Count -gt 0) { " | $($errs.Count) error(s)" } else { "." })
            }
            Write-MgrLog -Category "backups" -Level $(if ($errs.Count -eq 0) { "ok" } else { "warn" }) -ProfileId $profId -Action "Cloud Sync All Local" -Detail $msg
            Send-Json -Response $res -Data @{ ok = ($errs.Count -eq 0); uploaded = $uploaded; skipped = $skipped; errors = @($errs); message = $msg }
            continue
        }
        if ($method -eq "POST" -and $path -eq "/api/cloud/backups/download") {
            $body = Read-RequestJson -Request $req
            $cc = Read-CloudStorageConfig -RootDir $RootDir
            $profId = if ($body.ContainsKey("profileId") -and $body["profileId"]) { Sanitize-ProfileId ([string]$body["profileId"]) $script:CurrentProfileId } else { $script:CurrentProfileId }
            $name = ([string]$body["name"]).Trim()
            $pNow = Get-ProfilePaths -RootDir $RootDir -ProfileId $profId
            if (-not (Test-Path -LiteralPath $pNow.BackupsDir)) { New-Item -ItemType Directory -Force -Path $pNow.BackupsDir | Out-Null }
            $destPath = Join-Path $pNow.BackupsDir $name
            $dRes = Download-CloudProfileBackupZip -Config $cc -ProfileId $profId -ZipName $name -DestLocalPath $destPath
            Write-MgrLog -Category "backups" -Level $(if ($dRes.ok) { "ok" } else { "error" }) -ProfileId $profId -Action "Cloud Backup Download" -Detail $(if ($dRes.ok) { "Downloaded $name" } else { "Failed $name`: $($dRes.error)" })
            Send-Json -Response $res -Data $dRes
            continue
        }
        if ($method -eq "POST" -and $path -eq "/api/cloud/backups/restore") {
            $body = Read-RequestJson -Request $req
            $cc = Read-CloudStorageConfig -RootDir $RootDir
            $profId = if ($body.ContainsKey("profileId") -and $body["profileId"]) { Sanitize-ProfileId ([string]$body["profileId"]) $script:CurrentProfileId } else { $script:CurrentProfileId }
            [void](Set-ActiveProfileContext -ProfileId $profId)
            if (Get-CurrentServerProc -ProfileId $profId) {
                Send-Json -Response $res -Data @{ ok = $false; error = "Stop profile '$profId' first before restoring a backup." } -StatusCode 409
                continue
            }
            $name = ([string]$body["name"]).Trim()
            $restoreConfigs = ($body["restoreConfigs"] -eq $true)
            $hasGranular = ($body.ContainsKey("includeManagerConfig") -or $body.ContainsKey("includeGameConfig") -or $body.ContainsKey("includeGameSave"))
            $incMgr = if ($hasGranular) { [bool]$body["includeManagerConfig"] } else { $restoreConfigs }
            $incGame = if ($hasGranular) { [bool]$body["includeGameConfig"] } else { $restoreConfigs }
            $incSave = if ($hasGranular) { [bool]$body["includeGameSave"] } else { $true }
            if (-not ($incMgr -or $incGame -or $incSave)) {
                Send-Json -Response $res -Data @{ ok = $false; error = "Select at least one category to restore." } -StatusCode 400
                continue
            }
            if ($name -notmatch '^[A-Za-z0-9._-]+\.zip$' -or $name.Contains("..")) {
                Send-Json -Response $res -Data @{ ok = $false; error = "Invalid backup filename." } -StatusCode 400
                continue
            }
            $pNow = Get-ProfilePaths -RootDir $RootDir -ProfileId $profId
            if (-not (Test-Path -LiteralPath $pNow.BackupsDir)) { New-Item -ItemType Directory -Force -Path $pNow.BackupsDir | Out-Null }
            $localZip = Join-Path $pNow.BackupsDir $name
            if (-not (Test-Path -LiteralPath $localZip)) {
                [void](Download-CloudProfileBackupZip -Config $cc -ProfileId $profId -ZipName $name -DestLocalPath $localZip)
            }
            $man = Get-BackupZipManifest -ZipPath $localZip
            if (-not $man.ok) {
                Send-Json -Response $res -Data @{ ok = $false; error = "Could not inspect backup zip: $($man.error)" } -StatusCode 400
                continue
            }
            $effMgr = ($incMgr -and [bool]$man.includes.managerConfig)
            $effGame = ($incGame -and [bool]$man.includes.gameConfig)
            $effSave = ($incSave -and [bool]$man.includes.gameSave)
            if (-not ($effMgr -or $effGame -or $effSave)) {
                Send-Json -Response $res -Data @{ ok = $false; error = "None of the selected categories are present in this backup archive." } -StatusCode 400
                continue
            }
            $createSafety = if ($body.ContainsKey("createSafetyBackup")) { [bool]$body["createSafetyBackup"] } else { $true }
            $safety = if ($createSafety) { New-SafetyBackupZip -Prefix "ark-pre-restore" } else { $null }
            $extDir = Join-Path $pNow.BackupsDir ("_restore_" + (Get-Date -Format "yyyyMMdd-HHmmss"))
            try {
                New-Item -ItemType Directory -Force -Path $extDir | Out-Null
                [System.IO.Compression.ZipFile]::ExtractToDirectory($localZip, $extDir)
                $rRes = Restore-BackupStageToProfile `
                    -RootDir $RootDir `
                    -ProfileId $profId `
                    -ExtractedDir $extDir `
                    -IncludeManagerConfig $effMgr `
                    -IncludeGameConfig $effGame `
                    -IncludeGameSave $effSave `
                    -AutoResolvePorts $false `
                    -PreserveProfileId $true
                $parts = [System.Collections.Generic.List[string]]::new()
                $restoredCats = [System.Collections.Generic.List[string]]::new()
                if ($rRes.restoredManagerConfig) {
                    $mLbl = "Manager Config"
                    if ($rRes.mergedModProfiles -gt 0) { $mLbl += " (+$($rRes.mergedModProfiles) mod profile$(if ($rRes.mergedModProfiles -eq 1) { '' } else { 's' }) merged)" }
                    $parts.Add($mLbl)
                    $restoredCats.Add("managerConfig")
                }
                if ($rRes.restoredGameConfig) { $parts.Add("Game Config"); $restoredCats.Add("gameConfig") }
                if ($rRes.restoredGameSave) { $parts.Add("Game Save File"); $restoredCats.Add("gameSave") }
                [void](Write-ProfileMeta -RootDir $RootDir -ProfileId $profId -Meta @{
                    lastRestoredBackup = @{
                        name       = $name
                        source     = "cloud"
                        restoredAt = (Get-Date).ToString("o")
                        categories = @($restoredCats)
                    }
                })
                $activeBkpInfo = Get-ActiveRestoredBackupInfo -RootDir $RootDir -ProfileId $profId
                $syncRes = Invoke-PostRestoreSync -ProfileId $profId -RestoredManagerConfig ([bool]$rRes.restoredManagerConfig) -RestoredGameConfig ([bool]$rRes.restoredGameConfig) -FirewallDesired ([bool]$rRes.restoredFirewallDesired) -IncludeTailscale ([bool]$rRes.restoredFirewallTailscale)
                $summary = if ($parts.Count -gt 0) { $parts -join " + " } else { "files" }
                $syncNote = if ($syncRes -and $syncRes.note) { $syncRes.note } else { "" }
                $safetyLogNote = if ($safety) { "; safety: $safety" } else { "; no safety backup" }
                $safetyMsgNote = if ($safety) { " Safety copy saved as $safety" } else { " (no safety backup)" }
                Write-MgrLog -Category "backups" -Level "ok" -ProfileId $profId -Action "Cloud Backup Restore" -Detail "Restored cloud backup $name ($summary$safetyLogNote)$syncNote"
                Send-Json -Response $res -Data @{ ok = $true; safetyBackup = $safety; activeBackup = $activeBkpInfo; osSync = $syncRes; mergedModProfiles = [int]$rRes.mergedModProfiles; message = "Restored cloud backup $name ($summary)!$safetyMsgNote$syncNote" }
            }
            finally {
                if (Test-Path -LiteralPath $extDir) { Remove-Item -LiteralPath $extDir -Recurse -Force -ErrorAction SilentlyContinue }
            }
            continue
        }
        if ($method -eq "POST" -and $path -eq "/api/cloud/backups/delete") {
            $body = Read-RequestJson -Request $req
            $cc = Read-CloudStorageConfig -RootDir $RootDir
            $profId = if ($body.ContainsKey("profileId") -and $body["profileId"]) { Sanitize-ProfileId ([string]$body["profileId"]) $script:CurrentProfileId } else { $script:CurrentProfileId }
            $name = ([string]$body["name"]).Trim()
            $rmRes = Remove-CloudProfileBackupZip -Config $cc -ProfileId $profId -ZipName $name
            Write-MgrLog -Category "backups" -Level $(if ($rmRes.ok) { "warn" } else { "error" }) -ProfileId $profId -Action "Cloud Backup Delete" -Detail $(if ($rmRes.ok) { "Deleted cloud backup $name" } else { "Failed $name`: $($rmRes.error)" })
            Send-Json -Response $res -Data $rmRes
            continue
        }
        if ($method -eq "POST" -and $path -eq "/api/cloud/backups/bulk-upload") {
            $body = Read-RequestJson -Request $req
            $profId = if ($body.ContainsKey("profileId") -and $body["profileId"]) { Sanitize-ProfileId ([string]$body["profileId"]) $script:CurrentProfileId } else { $script:CurrentProfileId }
            $cc = Read-CloudStorageConfig -RootDir $RootDir
            if (-not $cc.enabled -or -not $cc.endpoint -or -not $cc.accessKey) {
                Send-Json -Response $res -Data @{ ok = $false; error = "Enable and verify Cloud Storage first." } -StatusCode 400
                continue
            }
            $names = @(@($body["names"]) | ForEach-Object { ([string]$_).Trim() } | Where-Object { $_ -ne "" })
            if ($names.Count -eq 0) {
                Send-Json -Response $res -Data @{ ok = $false; error = "No backups selected." } -StatusCode 400
                continue
            }
            $pNow = Get-ProfilePaths -RootDir $RootDir -ProfileId $profId
            $uploaded = 0; $skipped = 0
            $errs = [System.Collections.Generic.List[string]]::new()
            foreach ($nm in $names) {
                if ($nm -notmatch '^[A-Za-z0-9._-]+\.zip$' -or $nm.Contains("..")) {
                    $errs.Add("Invalid filename: $nm"); continue
                }
                $lp = Join-Path $pNow.BackupsDir $nm
                if (-not (Test-Path -LiteralPath $lp)) { $skipped++; continue }
                try {
                    $ur = Upload-CloudProfileBackupZip -RootDir $RootDir -Config $cc -ProfileId $profId -LocalZipPath $lp
                    if ($ur -and $ur.ok) { $uploaded++ } else { $errs.Add("${nm}: $($ur.error)") }
                } catch {
                    $errs.Add("${nm}: $($_.Exception.Message)")
                }
            }
            $msg = "Uploaded $uploaded backup(s) to cloud" + $(if ($skipped -gt 0) { " ($skipped missing locally)" } else { "" }) + $(if ($errs.Count -gt 0) { " | $($errs.Count) error(s)" } else { "." })
            Write-MgrLog -Category "backups" -Level $(if ($errs.Count -eq 0) { "ok" } else { "warn" }) -ProfileId $profId -Action "Bulk Cloud Upload" -Detail $msg
            Send-Json -Response $res -Data @{ ok = ($errs.Count -eq 0); uploaded = $uploaded; skipped = $skipped; errors = @($errs); message = $msg }
            continue
        }
        if ($method -eq "POST" -and $path -eq "/api/cloud/backups/bulk-download") {
            $body = Read-RequestJson -Request $req
            $profId = if ($body.ContainsKey("profileId") -and $body["profileId"]) { Sanitize-ProfileId ([string]$body["profileId"]) $script:CurrentProfileId } else { $script:CurrentProfileId }
            $cc = Read-CloudStorageConfig -RootDir $RootDir
            if (-not $cc.enabled -or -not $cc.endpoint -or -not $cc.accessKey) {
                Send-Json -Response $res -Data @{ ok = $false; error = "Enable and verify Cloud Storage first." } -StatusCode 400
                continue
            }
            $names = @(@($body["names"]) | ForEach-Object { ([string]$_).Trim() } | Where-Object { $_ -ne "" })
            if ($names.Count -eq 0) {
                Send-Json -Response $res -Data @{ ok = $false; error = "No backups selected." } -StatusCode 400
                continue
            }
            $pNow = Get-ProfilePaths -RootDir $RootDir -ProfileId $profId
            if (-not (Test-Path -LiteralPath $pNow.BackupsDir)) { New-Item -ItemType Directory -Force -Path $pNow.BackupsDir | Out-Null }
            $downloaded = 0
            $errs = [System.Collections.Generic.List[string]]::new()
            foreach ($nm in $names) {
                if ($nm -notmatch '^[A-Za-z0-9._-]+\.zip$' -or $nm.Contains("..")) {
                    $errs.Add("Invalid filename: $nm"); continue
                }
                $destPath = Join-Path $pNow.BackupsDir $nm
                try {
                    $dr = Download-CloudProfileBackupZip -Config $cc -ProfileId $profId -ZipName $nm -DestLocalPath $destPath
                    if ($dr -and $dr.ok) { $downloaded++ } else { $errs.Add("${nm}: $($dr.error)") }
                } catch {
                    $errs.Add("${nm}: $($_.Exception.Message)")
                }
            }
            $msg = "Downloaded $downloaded backup(s) from cloud" + $(if ($errs.Count -gt 0) { " | $($errs.Count) error(s)" } else { "." })
            Write-MgrLog -Category "backups" -Level $(if ($errs.Count -eq 0) { "ok" } else { "warn" }) -ProfileId $profId -Action "Bulk Cloud Download" -Detail $msg
            Send-Json -Response $res -Data @{ ok = ($errs.Count -eq 0); downloaded = $downloaded; errors = @($errs); message = $msg }
            continue
        }

        # --- Structured INI Editor (All Keys + Mod Sections) ---
        if ($method -eq "GET" -and $path -eq "/api/ini/structured") {
            $which = $req.QueryString["file"]
            $target = switch ($which) { "game" { $GamePath } "engine" { $EnginePath } default { $GusPath } }
            $label = switch ($which) { "game" { "game" } "engine" { "engine" } default { "gus" } }
            $parsed = Get-StructuredIni -Path $target
            Send-Json -Response $res -Data @{
                ok                  = $true
                file                = $label
                path                = $target
                sections            = $parsed.sections
                sectionOrder        = $parsed.sectionOrder
                preservedMultiCount = $parsed.preservedMultiCount
            }
            continue
        }
        if ($method -eq "POST" -and $path -eq "/api/ini/structured") {
            $body = Read-RequestJson -Request $req
            $which = [string]$body["file"]
            if (@("game", "gus", "engine") -notcontains $which) {
                Send-Json -Response $res -Data @{ ok = $false; error = "Invalid file target." } -StatusCode 400; continue
            }
            $target = switch ($which) { "game" { $GamePath } "engine" { $EnginePath } default { $GusPath } }
            $changes = @()
            if ($body.ContainsKey("changes") -and $body["changes"]) {
                $changes = @($body["changes"])
            }
            Apply-StructuredIniChanges -Path $target -Changes $changes
            $cloudSync = Invoke-AutoCloudConfigSync
            Write-MgrLog -Category "config" -Level "info" -Action "Saved INI" -Detail "Updated $($changes.Count) setting(s) in $(Split-Path -Leaf $target)."
            Send-Json -Response $res -Data @{
                ok        = $true
                message   = "Saved $($changes.Count) setting change(s) to $(Split-Path -Leaf $target) (backup saved as .bak)."
                cloudSync = $cloudSync
            }
            continue
        }

        # --- Raw Config & INI Editor (gus, game, engine, config.bat, launch-options.json) ---
        if ($method -eq "GET" -and $path -eq "/api/ini") {
            $which = ([string]$req.QueryString["file"]).ToLowerInvariant()
            $target = switch ($which) {
                "game" { $GamePath }
                "engine" { $EnginePath }
                "config" { $ConfigBat }
                "launch" { $LaunchJsonPath }
                default { $GusPath }
            }
            $label = switch ($which) {
                "game" { "game" }
                "engine" { "engine" }
                "config" { "config" }
                "launch" { "launch" }
                default { "gus" }
            }
            $content = if (Test-Path -LiteralPath $target) { [System.IO.File]::ReadAllText($target, [System.Text.Encoding]::UTF8) } else { "" }
            Send-Json -Response $res -Data @{ ok = $true; file = $label; path = $target; content = $content }
            continue
        }
        if ($method -eq "POST" -and $path -eq "/api/ini") {
            $body = Read-RequestJson -Request $req
            $which = ([string]$body["file"]).ToLowerInvariant()
            if (@("game", "gus", "engine", "config", "launch") -notcontains $which) {
                Send-Json -Response $res -Data @{ ok = $false; error = "Invalid file target." } -StatusCode 400; continue
            }
            $rawContent = [string]$body["content"]
            if ($which -eq "launch") {
                try { $null = $rawContent | ConvertFrom-Json } catch {
                    Send-Json -Response $res -Data @{ ok = $false; error = "Invalid JSON in launch-options.json: $($_.Exception.Message)" } -StatusCode 400
                    continue
                }
            }
            $target = switch ($which) {
                "game" { $GamePath }
                "engine" { $EnginePath }
                "config" { $ConfigBat }
                "launch" { $LaunchJsonPath }
                default { $GusPath }
            }
            if (Test-Path -LiteralPath $target) { Copy-Item -LiteralPath $target -Destination ($target + ".bak") -Force }
            Write-TextNoBom -Path $target -Content $rawContent
            if ($which -in @("config", "gus", "game")) {
                [void](Sync-UpdateCacheToConfiguredMods)
            }
            $cloudSync = Invoke-AutoCloudConfigSync
            Write-MgrLog -Category "config" -Level "info" -Action "Saved Raw File" -Detail "Updated $(Split-Path -Leaf $target)."
            Send-Json -Response $res -Data @{ ok = $true; message = "Saved $(Split-Path -Leaf $target) (backup saved as .bak)."; cloudSync = $cloudSync }
            continue
        }

        # --- Manager Activity Logs ---
        if ($method -eq "GET" -and $path -eq "/api/manager/logs") {
            $cat = if ($req.QueryString["category"]) { [string]$req.QueryString["category"] } else { "all" }
            $profF = if ($req.QueryString["profileId"]) { [string]$req.QueryString["profileId"] } else { "all" }
            $lvlF = if ($req.QueryString["level"]) { [string]$req.QueryString["level"] } else { "all" }
            $srch = if ($req.QueryString["search"]) { [string]$req.QueryString["search"] } else { "" }
            $lim = 500
            if ($req.QueryString["limit"] -match '^\d+$') { $lim = [int]$req.QueryString["limit"] }
            Send-Json -Response $res -Data (Read-ManagerActivityLogs -RootDir $RootDir -Category $cat -ProfileId $profF -Level $lvlF -Search $srch -Limit $lim)
            continue
        }
        if ($method -eq "POST" -and $path -eq "/api/manager/logs/settings") {
            $body = Read-RequestJson -Request $req
            $st = Read-ManagerState -RootDir $RootDir
            $days = if ($body.ContainsKey("logRetentionDays")) { [int]$body["logRetentionDays"] } else { [int]$st.logRetentionDays }
            $maxE = if ($body.ContainsKey("logMaxEntries")) { [int]$body["logMaxEntries"] } else { [int]$st.logMaxEntries }
            if ($days -lt 0 -or $days -gt 365) {
                Send-Json -Response $res -Data @{ ok = $false; error = "Retention days must be between 0 (unlimited) and 365." } -StatusCode 400
                continue
            }
            if ($maxE -ne 0 -and ($maxE -lt 50 -or $maxE -gt 20000)) {
                Send-Json -Response $res -Data @{ ok = $false; error = "Max entries must be 0 (unlimited) or between 50 and 20000." } -StatusCode 400
                continue
            }
            $st.logRetentionDays = $days
            $st.logMaxEntries = $maxE
            [void](Write-ManagerState -RootDir $RootDir -State $st)
            $pr = Invoke-PruneManagerActivityLog -RootDir $RootDir
            $dTxt = if ($days -eq 0) { "unlimited days" } else { "${days}d" }
            $mTxt = if ($maxE -eq 0) { "unlimited entries" } else { "max $maxE entries" }
            Write-MgrLog -Category "config" -Level "info" -ProfileId "" -Action "Log Retention Updated" -Detail "Policy: $dTxt, $mTxt (pruned $($pr.pruned) old entry(s))."
            Send-Json -Response $res -Data @{
                ok          = $true
                settings    = @{ logRetentionDays = $days; logMaxEntries = $maxE }
                pruneResult = $pr
                message     = "Saved log retention ($dTxt, $mTxt)." + $(if ($pr.pruned -gt 0) { " Pruned $($pr.pruned) old entry(s)." } else { "" })
            }
            continue
        }
        if ($method -eq "POST" -and $path -eq "/api/manager/logs/clear") {
            $body = Read-RequestJson -Request $req
            $cat = if ($body.ContainsKey("category") -and $body["category"]) { ([string]$body["category"]).Trim().ToLowerInvariant() } else { "all" }
            $cr = Clear-ManagerActivityLog -RootDir $RootDir -Category $cat
            if (-not $cr.ok) {
                Send-Json -Response $res -Data $cr -StatusCode 500
                continue
            }
            if ($cat -ne "all") {
                Write-MgrLog -Category "system" -Level "warn" -ProfileId "" -Action "Cleared Log Category" -Detail "Cleared $($cr.removed) entry(s) from '$cat' logs."
            }
            Send-Json -Response $res -Data @{
                ok        = $true
                removed   = $cr.removed
                remaining = $cr.remaining
                message   = if ($cat -eq "all") { "Cleared all $($cr.removed) manager log entry(s)." } else { "Cleared $($cr.removed) '$cat' log entry(s)." }
            }
            continue
        }

        # --- Manager GitHub Auto-Check & Self-Update ---
        if ($method -eq "GET" -and $path -eq "/api/manager/update-check") {
            if ($req.QueryString["cached"] -eq "1" -and (Test-Path -LiteralPath $ManagerUpdateCachePath)) {
                $cached = Read-ManagerUpdateCache
                if ($cached) {
                    Send-Json -Response $res -Data $cached
                    continue
                }
            }
            Send-Json -Response $res -Data (Invoke-ManagerUpdateCheck)
            continue
        }
        if ($method -eq "POST" -and $path -eq "/api/manager/self-update") {
            if (-not (Test-Path -LiteralPath $UpdateManagerScript)) {
                Send-Json -Response $res -Data @{ ok = $false; error = "scripts/update-manager.ps1 not found." } -StatusCode 404
                continue
            }
            $info = Get-ManagerRepoInfo
            $uArgs = @(
                "-NoProfile",
                "-ExecutionPolicy", "Bypass",
                "-File", ('"' + $UpdateManagerScript + '"'),
                "-Repo", ('"' + $info.repo + '"'),
                "-Branch", ('"' + $info.branch + '"'),
                "-WaitPid", "$PID",
                "-Relaunch"
            )
            Start-Process -FilePath "powershell.exe" -ArgumentList $uArgs -WorkingDirectory $RootDir | Out-Null
            Write-MgrLog -Category "updates" -Level "info" -Action "Manager Self-Update" -Detail "Updating ArkManager from GitHub ($($info.repo)@$($info.branch)) and restarting UI."
            Send-Json -Response $res -Data @{
                ok         = $true
                restarting = $true
                method     = $info.method
                repo       = $info.repo
                branch     = $info.branch
                message    = "Updating ArkManager from GitHub and restarting Manager UI (running ARK servers are untouched)..."
            }
            Start-Sleep -Milliseconds 450
            $Running = $false
            continue
        }

        # --- Shutdown Manager ---
        if ($method -eq "POST" -and $path -eq "/api/manager/shutdown") {
            Write-MgrLog -Category "system" -Level "info" -ProfileId "" -Action "Manager Stopped" -Detail "Manager UI stopped by admin (ARK servers untouched)."
            Send-Json -Response $res -Data @{ ok = $true; message = "Manager UI shutting down (ARK server is untouched)." }
            Start-Sleep -Milliseconds 450
            $Running = $false
            continue
        }

        Send-Json -Response $res -Data @{ ok = $false; error = "Route not found: $method $path" } -StatusCode 404
    }
    catch {
        $errMsg = [string]$_.Exception.Message
        $isDisconnect = ($errMsg -match '(?i)(specified network name is no longer available|nonexistent network connection|cannot access a closed|transport connection|connection was aborted|client.*disconnected|forcibly closed by the remote host)')
        if (-not $isDisconnect) {
            Write-MgrLog -Category "system" -Level "error" -Action "API Error" -Detail "$method ${path}: $errMsg"
            try { Send-Json -Response $res -Data @{ ok = $false; error = $errMsg } -StatusCode 500 } catch { }
        } else {
            try { $res.Close() } catch { }
        }
    }
}

function Test-IsClientDisconnectError {
    param([string]$Message)
    if ([string]::IsNullOrWhiteSpace($Message)) { return $false }
    return ($Message -match '(?i)(specified network name is no longer available|nonexistent network connection|cannot access a closed|transport connection|connection was aborted|client.*disconnected|forcibly closed by the remote host)')
}

try { $Listener.Stop() } catch { }
try { $Listener.Close() } catch { }
