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
$RootDir    = Split-Path -Parent $ScriptDir
$ScriptsDir = Join-Path $RootDir "scripts"
$ConfigBat  = Join-Path $ScriptsDir "config.bat"
$StartBat   = Join-Path $ScriptsDir "start-server.bat"
$UpdateBat  = Join-Path $ScriptsDir "install-or-update.bat"
$IndexHtml = Join-Path $ScriptDir "index.html"
$ArkDataJs = Join-Path $ScriptDir "ark-data.js"
$CaballusMapImg = Join-Path $ScriptDir "caballus-map.jpg"
$CaballusMapDataJs = Join-Path $ScriptDir "caballus-map-data.js"
$IconPng = Join-Path $ScriptDir "icon.png"
$FaviconIco = Join-Path $ScriptDir "favicon.ico"
$MapsDir = Join-Path $ScriptDir "maps"
$ServerDir = Join-Path $RootDir "server"
$BinDir    = Join-Path $ServerDir "ShooterGame\Binaries\Win64"
$SavedDir  = Join-Path $ServerDir "ShooterGame\Saved"
$ConfigDir = Join-Path $SavedDir "Config\WindowsServer"
$GusPath   = Join-Path $ConfigDir "GameUserSettings.ini"
$GamePath  = Join-Path $ConfigDir "Game.ini"
$EnginePath = Join-Path $ConfigDir "Engine.ini"
$LogsDir   = Join-Path $SavedDir "Logs"
$SavesDir  = Join-Path $SavedDir "SavedArks"
$ModsDir   = Join-Path $ServerDir "ShooterGame\Content\Mods"
$ManifestPath = Join-Path $ServerDir "steamapps\appmanifest_376030.acf"
$BanListSaved = Join-Path $SavedDir "BanList.txt"
$BanListBin   = Join-Path $BinDir "BanList.txt"
$WhitelistPath = Join-Path $BinDir "PlayersExclusiveJoinList.txt"
$AdminListPath = Join-Path $BinDir "AllowedCheaterAccountIDs.txt"
$BackupDir = Join-Path $RootDir "backups"
$BackupScript = Join-Path $ScriptsDir "backup-now.ps1"
$BackupSettingsPath = Join-Path $ScriptDir "backup-settings.json"
$AutoSettingsPath   = Join-Path $ScriptDir "automation-settings.json"
$PortalSyncPath     = Join-Path $ScriptDir "portal-sync.json"
$UpdateCachePath    = Join-Path $ScriptDir "last-update-check.json"
$BackupTaskName = "ARK Server Auto-Backup"
$TailscaleExe   = "C:\Program Files\Tailscale\tailscale.exe"
$Utf8NoBom = New-Object System.Text.UTF8Encoding($false)

$KnownMods = @{
    "1679826889" = "Caballus Custom Map"
    "731604991"  = "Structures Plus (S+)"
    "1609138312" = "Dino Storage v2"
    "1404697612" = "Awesome SpyGlass!"
    "1967741708" = "Lethals Reusables"
    "1428596566" = "Auto Engrams!"
    "2859999627" = "Player finder (Tribe Nametags)"
    "566885854"  = "Death Helper (Corpse Beacon)"
    "761535755"  = "Ultra Stacks"
    "889745138"  = "Awesome Teleporters!"
    "751991809"  = "Death Recovery Mod (v1.13)"
    "821530042"  = "Upgrade Station v1.8i"
    "1295978823" = "Simple Spawners"
}

$GusRateKeys = @(
    "DifficultyOffset","OverrideOfficialDifficulty","ServerPVE","AllowFlyerCarryPvE",
    "AllowAnyoneBabyImprintCuddle","AllowCaveBuildingPvE","PvEAllowStructuresAtSupplyDrops",
    "AllowRaidDinoFeeding","AllowThirdPersonPlayer","ShowMapPlayerLocation","ServerCrosshair",
    "ShowFloatingDamageText","AllowHitMarkers","AlwaysAllowStructurePickup",
    "DisableStructureDecayPvE","DisableDinoDecayPvE","AllowUnlimitedRespecs",
    "bAllowFlyerSpeedLeveling","XPMultiplier","HarvestAmountMultiplier","TamingSpeedMultiplier",
    "DayCycleSpeedScale","NightTimeSpeedScale","PlayerCharacterFoodDrainMultiplier",
    "PlayerCharacterWaterDrainMultiplier","GlobalSpoilingTimeMultiplier",
    "GlobalItemDecompositionTimeMultiplier","GlobalCorpseDecompositionTimeMultiplier",
    "SupplyCrateLootQualityMultiplier","FishingLootQualityMultiplier",
    "ResourcesRespawnPeriodMultiplier","AutoSavePeriodMinutes"
)

$GameRateKeys = @(
    "MatingIntervalMultiplier","MatingSpeedMultiplier","EggHatchSpeedMultiplier",
    "BabyMatureSpeedMultiplier","BabyCuddleIntervalMultiplier","BabyImprintAmountMultiplier",
    "BabyFoodConsumptionSpeedMultiplier","LayEggIntervalMultiplier","CropGrowthSpeedMultiplier",
    "PerLevelStatsMultiplier_Player[7]","PerLevelStatsMultiplier_Player[11]",
    "PerLevelStatsMultiplier_DinoTamed[7]","bDisableStructurePlacementCollision","bAllowUnlimitedRespecs","bUseCorpseLocator",
    "ResourceNoReplenishRadiusStructures","ResourceNoReplenishRadiusPlayers"
)

$ConfigKeys = @(
    "SESSION_NAME","MAP_NAME","MAP_MOD_ID","MOD_IDS","MOD_COLLECTION_ID","SERVER_PASSWORD","ADMIN_PASSWORD",
    "MAX_PLAYERS","GAME_PORT","QUERY_PORT","ENABLE_RCON","RCON_PORT","USE_BATTLEYE","STEAM_BRANCH"
)

# Runtime state for caching & watchdog
$script:ChatHistory = [System.Collections.Generic.List[object]]::new()
$script:WasServerRunning = ($null -ne (Get-Process -Name "ShooterGameServer" -ErrorAction SilentlyContinue))
$script:IntentionalStop  = $false
$script:LastWatchdogCheck = (Get-Date).AddMinutes(-5)
$script:LastPortalSyncAttempt = (Get-Date).AddMinutes(-5)
$script:LastPortalSyncAt = $null
$script:LastPortalSyncStatus = "idle"
$script:LastPortalSyncError = $null
$script:LastPlayerCountAt = (Get-Date).AddMinutes(-5)
$script:CachedPlayerCount = 0
$script:CachedPublicIp = $null
$script:CachedPublicIpAt = (Get-Date).AddHours(-2)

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
    } else {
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
    } else {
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
    $proc = Get-Process -Name "ShooterGameServer" -ErrorAction SilentlyContinue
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
                    index = [int]$Matches[1]
                    name = $Matches[2].Trim()
                    steamId = $sid
                    profileUrl = "https://steamcommunity.com/profiles/$sid"
                })
            }
        }
        return @{ rconOnline = $true; players = @($list) }
    } catch {
        return @{ rconOnline = $false; players = @(); error = $_.Exception.Message }
    }
}

function Read-BackupSettings {
    $defaults = @{ enabled = $true; intervalHours = 2; keepCount = 12; onlyIfRunning = $true }
    if (-not (Test-Path $BackupSettingsPath)) { return $defaults }
    try {
        $raw = ([System.IO.File]::ReadAllText($BackupSettingsPath, [System.Text.Encoding]::UTF8)) -replace "^\uFEFF", ""
        $obj = $raw | ConvertFrom-Json
        if ($null -ne $obj.enabled) { $defaults.enabled = [bool]$obj.enabled }
        if ($null -ne $obj.intervalHours) { $defaults.intervalHours = [int]$obj.intervalHours }
        if ($null -ne $obj.keepCount) { $defaults.keepCount = [int]$obj.keepCount }
        if ($null -ne $obj.onlyIfRunning) { $defaults.onlyIfRunning = [bool]$obj.onlyIfRunning }
    } catch { }
    return $defaults
}

function Write-BackupSettings {
    param([hashtable]$Settings)
    Write-TextNoBom -Path $BackupSettingsPath -Content (($Settings | ConvertTo-Json -Depth 4) + "`r`n")
}

function Read-AutoSettings {
    $defaults = @{ autoCheckUpdatesHours = 6; crashAutoRestart = $true }
    if (-not (Test-Path $AutoSettingsPath)) { return $defaults }
    try {
        $raw = ([System.IO.File]::ReadAllText($AutoSettingsPath, [System.Text.Encoding]::UTF8)) -replace "^\uFEFF", ""
        $obj = $raw | ConvertFrom-Json
        if ($null -ne $obj.autoCheckUpdatesHours) { $defaults.autoCheckUpdatesHours = [int]$obj.autoCheckUpdatesHours }
        if ($null -ne $obj.crashAutoRestart) { $defaults.crashAutoRestart = [bool]$obj.crashAutoRestart }
    } catch { }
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
    } finally {
        $rng.Dispose()
    }
    return (($bytes | ForEach-Object { $_.ToString("x2") }) -join "")
}

function Read-PortalSyncSettings {
    $defaultPortalUrl = "https://arkmanager-vercel-portal.vercel.app"
    $defaults = @{ enabled = $false; portalUrl = $defaultPortalUrl; syncSecret = ""; serverId = ""; connectionMode = "auto"; customJoinIp = "" }
    $existed = Test-Path $PortalSyncPath
    if ($existed) {
        try {
            $raw = ([System.IO.File]::ReadAllText($PortalSyncPath, [System.Text.Encoding]::UTF8)) -replace "^\uFEFF", ""
            $obj = $raw | ConvertFrom-Json
            if ($null -ne $obj.enabled) { $defaults.enabled = [bool]$obj.enabled }
            if ($null -ne $obj.portalUrl) { $defaults.portalUrl = [string]$obj.portalUrl }
            if ($null -ne $obj.syncSecret) { $defaults.syncSecret = [string]$obj.syncSecret }
            if ($null -ne $obj.serverId) { $defaults.serverId = [string]$obj.serverId }
            if ($null -ne $obj.connectionMode -and @("auto","tailscale","public","lan","custom") -contains ([string]$obj.connectionMode).ToLower()) {
                $defaults.connectionMode = ([string]$obj.connectionMode).ToLower()
            }
            if ($null -ne $obj.customJoinIp) { $defaults.customJoinIp = ([string]$obj.customJoinIp).Trim() }
        } catch { }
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
    } finally {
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
                    container = $container
                    entryName = $em.Groups[1].Value
                    creatureBp = $bp
                    entryWeight = [double]$em.Groups[2].Value
                    maxPct = $pct
                })
            }
        }
        if ($trim -match '^ConfigOverrideSupplyCrateItems=' -and $trim -match 'SupplyCrateClassString="([^"]+)"') {
            $dropComp = $Matches[1]
            foreach ($im in [regex]::Matches($trim, 'ItemClassStrings=\("([^"]+)"\),ItemsWeights=\([0-9.]+\),MinQuantity=([0-9.]+),MaxQuantity=([0-9.]+)')) {
                $customDrops.Add(@{
                    dropComponent = $dropComp
                    itemClass = $im.Groups[1].Value
                    minQty = [double]$im.Groups[2].Value
                    maxQty = [double]$im.Groups[3].Value
                })
            }
        }
    }
    return @{ customSpawns = @($customSpawns); customDrops = @($customDrops) }
}

function Build-PortalSnapshot {
    param([string]$ServerId)
    $cfg = Read-ConfigBat
    $proc = Get-Process -Name "ShooterGameServer" -ErrorAction SilentlyContinue | Select-Object -First 1
    $gameOnline = ($null -ne $proc)
    $uptimeStr = $null
    $playerNames = @()
    if ($proc) {
        try {
            $ts = (Get-Date) - $proc.StartTime
            $uptimeStr = "{0}h {1}m" -f ([int][math]::Floor($ts.TotalHours)), $ts.Minutes
        } catch { }
        $pr = Get-OnlinePlayersViaRcon -Cfg $cfg
        if ($pr.rconOnline) {
            $playerNames = @($pr.players | ForEach-Object { [string]$_.name })
        }
    }
    $psCfg = Read-PortalSyncSettings
    $conn = Get-BestHostConnection -Mode $psCfg.connectionMode -CustomIp $psCfg.customJoinIp
    $qPort = if ($cfg["QUERY_PORT"]) { $cfg["QUERY_PORT"] } else { "27015" }
    $gPort = if ($cfg["GAME_PORT"]) { $cfg["GAME_PORT"] } else { "7777" }
    $joinHost = if ($conn.ip) { "$($conn.ip):$qPort" } else { "" }
    $steamUrl = if ($conn.ip) { "steam://run/346110//+connect%20$($conn.ip):$qPort" } else { "" }
    $hasPw = (-not [string]::IsNullOrWhiteSpace($cfg["SERVER_PASSWORD"]))
    $pwHash = if ($hasPw) { Get-Sha256Hex -Text $cfg["SERVER_PASSWORD"] } else { "" }

    $modIds = Get-AllConfiguredModIds -Cfg $cfg
    $mods = [System.Collections.Generic.List[object]]::new()
    foreach ($id in $modIds) {
        $name = if ($KnownMods.ContainsKey($id)) { $KnownMods[$id] } else { "Workshop Mod $id" }
        $mods.Add(@{ id = $id; name = $name; url = "https://steamcommunity.com/sharedfiles/filedetails/?id=$id" })
    }

    $rates = @{}
    foreach ($k in @("XPMultiplier","HarvestAmountMultiplier","TamingSpeedMultiplier","OverrideOfficialDifficulty","DayCycleSpeedScale","NightTimeSpeedScale","DisablePvEGamma","ServerPVE")) {
        $v = Get-IniKeyInSection -Path $GusPath -Section "ServerSettings" -Key $k
        if ($null -ne $v) { $rates[$k] = $v }
    }
    foreach ($k in @("EggHatchSpeedMultiplier","BabyMatureSpeedMultiplier","MatingIntervalMultiplier")) {
        $v = Get-IniKeyInSection -Path $GamePath -Section "/script/shootergame.shootergamemode" -Key $k
        if ($null -ne $v) { $rates[$k] = $v }
    }

    $hm = Get-HeatmapRulesFromGameIni
    return @{
        serverId = $ServerId
        sessionName = $cfg["SESSION_NAME"]
        mapName = $cfg["MAP_NAME"]
        mapModId = (Sanitize-ModId $cfg["MAP_MOD_ID"])
        gameOnline = $gameOnline
        uptime = $uptimeStr
        playersOnline = $playerNames.Count
        maxPlayers = [int]($(if ($cfg["MAX_PLAYERS"] -match '^\d+$') { $cfg["MAX_PLAYERS"] } else { 20 }))
        players = @($playerNames)
        joinHost = $joinHost
        gamePort = $gPort
        queryPort = $qPort
        steamConnectUrl = $steamUrl
        connectionType = $conn.type
        connectionLabel = $conn.label
        connectionNote = $conn.note
        hasPassword = $hasPw
        passwordHash = $pwHash
        modCollectionId = (Sanitize-ModId $cfg["MOD_COLLECTION_ID"])
        mods = @($mods)
        rates = $rates
        customSpawns = @($hm.customSpawns)
        customDrops = @($hm.customDrops)
    }
}

function Invoke-PortalSync {
    $ps = Read-PortalSyncSettings
    if ([string]::IsNullOrWhiteSpace($ps.portalUrl) -or [string]::IsNullOrWhiteSpace($ps.syncSecret)) {
        $script:LastPortalSyncStatus = "unconfigured"
        $script:LastPortalSyncError = "Portal URL or Sync Secret is blank."
        return @{ ok = $false; error = $script:LastPortalSyncError }
    }
    try {
        $endpoint = ($ps.portalUrl.TrimEnd('/')) + "/api/sync"
        $snap = Build-PortalSnapshot -ServerId $ps.serverId
        $json = $snap | ConvertTo-Json -Depth 8 -Compress
        $resp = Invoke-RestMethod -Uri $endpoint -Method POST -Headers @{ Authorization = ("Bearer " + $ps.syncSecret) } -ContentType "application/json; charset=utf-8" -Body $json -TimeoutSec 8
        $script:LastPortalSyncAt = (Get-Date -Format "yyyy-MM-dd HH:mm:ss")
        $script:LastPortalSyncStatus = "ok"
        $script:LastPortalSyncError = $null
        return @{ ok = $true; pushedAt = $script:LastPortalSyncAt; serverId = $ps.serverId; response = $resp }
    } catch {
        $script:LastPortalSyncStatus = "error"
        $script:LastPortalSyncError = $_.Exception.Message
        return @{ ok = $false; error = $script:LastPortalSyncError }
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
                name = $fi.Name
                sizeMB = [math]::Round($fi.Length / 1MB, 2)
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
                type = "snapshot"
                time = $sf.LastWriteTime.ToString("yyyy-MM-dd HH:mm:ss")
                sortKey = $sf.LastWriteTime.ToString("o")
                label = $sf.Name
                detail = ("{0:N2} MB (SavedArks)" -f ($sf.Length / 1MB))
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
                name = $zips[0].Name
                sizeMB = [math]::Round($zips[0].Length / 1MB, 2)
                created = $zips[0].LastWriteTime.ToString("yyyy-MM-dd HH:mm:ss")
            }
        }
        foreach ($zf in ($zips | Select-Object -First 15)) {
            $events.Add([PSCustomObject]@{
                type = "zip_backup"
                time = $zf.LastWriteTime.ToString("yyyy-MM-dd HH:mm:ss")
                sortKey = $zf.LastWriteTime.ToString("o")
                label = $zf.Name
                detail = ("{0:N2} MB (Full Backup)" -f ($zf.Length / 1MB))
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
                        type = "world_save"
                        time = $loc.ToString("yyyy-MM-dd HH:mm:ss")
                        sortKey = $loc.ToString("o")
                        label = "World Save Complete"
                        detail = ("Took {0:N2}s ({1})" -f $took, $lf.Name)
                    })
                }
            } catch { }
        }
    }

    $sorted = @($events | Sort-Object sortKey -Descending | Select-Object -First 25)
    $lastSaveTime = $null
    $lastWorldEv = $sorted | Where-Object { $_.type -eq "world_save" } | Select-Object -First 1
    if ($lastWorldEv) {
        $lastSaveTime = $lastWorldEv.time
    } elseif ($activeWorld) {
        $lastSaveTime = $activeWorld.updatedAt
    }

    return @{
        ok = $true
        activeWorld = $activeWorld
        profilesCount = $profilesCount
        tribesCount = $tribesCount
        zipCount = $zipCount
        lastZip = $lastZip
        lastSaveTime = $lastSaveTime
        events = @($sorted)
    }
}

function Send-SafeBroadcast {
    param([hashtable]$Cfg, [string]$Message)
    if ([string]::IsNullOrWhiteSpace($Message)) { return }
    if ($Cfg["ENABLE_RCON"] -ine "true") { return }
    if (-not (Get-Process -Name "ShooterGameServer" -ErrorAction SilentlyContinue)) { return }
    try {
        [void][ArkRconClient]::Send("127.0.0.1", [int]$Cfg["RCON_PORT"], $Cfg["ADMIN_PASSWORD"], ("Broadcast " + $Message))
    } catch { }
}

function Poll-RconChat {
    param([hashtable]$Cfg)
    if ($Cfg["ENABLE_RCON"] -ine "true") { return $false }
    if (-not (Get-Process -Name "ShooterGameServer" -ErrorAction SilentlyContinue)) { return $false }
    try {
        $raw = [ArkRconClient]::Send("127.0.0.1", [int]$Cfg["RCON_PORT"], $Cfg["ADMIN_PASSWORD"], "GetChat")
        if (-not [string]::IsNullOrWhiteSpace($raw)) {
            $trimmed = $raw.Trim()
            if ($trimmed -notmatch '^Server received, But no response') {
                foreach ($line in ($trimmed -split "\r?\n")) {
                    $lt = $line.Trim()
                    if ($lt -and $lt -notmatch '^Server received, But no response') {
                        $script:ChatHistory.Add(@{ time = (Get-Date -Format "HH:mm:ss"); text = $lt; isAdmin = $false })
                    }
                }
                while ($script:ChatHistory.Count -gt 100) { $script:ChatHistory.RemoveAt(0) }
            }
        }
        return $true
    } catch { return $false }
}

function New-SafetyBackupZip {
    param([string]$Prefix = "ark-pre-restore")
    if (-not (Test-Path $BackupDir)) { New-Item -ItemType Directory -Force -Path $BackupDir | Out-Null }
    $stamp = Get-Date -Format "yyyyMMdd-HHmmss"
    $zipName = "$Prefix-$stamp.zip"
    $zipPath = Join-Path $BackupDir $zipName
    $stageDir = Join-Path $BackupDir "_stage_$stamp"
    try {
        New-Item -ItemType Directory -Force -Path $stageDir | Out-Null
        if (Test-Path $ConfigDir) { Copy-Item -Path $ConfigDir -Destination (Join-Path $stageDir "WindowsServerConfig") -Recurse -Force }
        if (Test-Path $SavesDir) { Copy-Item -Path $SavesDir -Destination (Join-Path $stageDir "SavedArks") -Recurse -Force }
        if (Test-Path $ConfigBat) { Copy-Item -Path $ConfigBat -Destination (Join-Path $stageDir "config.bat") -Force }
        if (Test-Path $zipPath) { Remove-Item -Path $zipPath -Force }
        [System.IO.Compression.ZipFile]::CreateFromDirectory($stageDir, $zipPath, [System.IO.Compression.CompressionLevel]::Optimal, $false)
        return $zipName
    } finally {
        if (Test-Path $stageDir) { Remove-Item -Path $stageDir -Recurse -Force -ErrorAction SilentlyContinue }
    }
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

function Sync-BackupScheduledTask {
    param([hashtable]$Settings)
    $psArgs = '-NoProfile -WindowStyle Hidden -ExecutionPolicy Bypass -File "' + $BackupScript + '" -KeepCount ' + $Settings.keepCount
    if ($Settings.onlyIfRunning) { $psArgs += ' -OnlyIfRunning' }
    $action = New-ScheduledTaskAction -Execute "powershell.exe" -Argument $psArgs -WorkingDirectory $RootDir
    $trigger = New-ScheduledTaskTrigger -Once -At (Get-Date).AddMinutes(2) -RepetitionInterval (New-TimeSpan -Hours $Settings.intervalHours)
    $taskSettings = New-ScheduledTaskSettingsSet -AllowStartIfOnBatteries -DontStopIfGoingOnBatteries -StartWhenAvailable -ExecutionTimeLimit (New-TimeSpan -Minutes 15)
    Register-ScheduledTask -TaskName $BackupTaskName -Action $action -Trigger $trigger -Settings $taskSettings -Description "Automatic zip backup for ARK: Survival Evolved dedicated server" -Force | Out-Null
    if ($Settings.enabled) { Enable-ScheduledTask -TaskName $BackupTaskName | Out-Null } else { Disable-ScheduledTask -TaskName $BackupTaskName | Out-Null }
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
        } else {
            $serverError = "Branch '$branch' not found in Steam metadata."
        }
    } catch {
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
        } catch {
            $modError = $_.Exception.Message
        }

        foreach ($id in $modIds) {
            $modFile = Join-Path $ModsDir ($id + ".mod")
            $localUtc = $null
            $localStr = "Missing"
            if (Test-Path $modFile) {
                $dt = (Get-Item $modFile).LastWriteTimeUtc
                $localUtc = [int64](($dt - [datetime]'1970-01-01T00:00:00Z').TotalSeconds)
                $localStr = $dt.ToLocalTime().ToString("yyyy-MM-dd HH:mm")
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
                    if ($null -eq $localUtc -or ($remoteUtc -gt ($localUtc + 60))) {
                        $updAvail = $true
                    }
                }
            }
            $modResults.Add(@{
                id = $id
                title = $title
                localUpdated = $localStr
                remoteUpdated = $remoteStr
                updateAvailable = $updAvail
                url = "https://steamcommunity.com/sharedfiles/filedetails/?id=$id"
            })
        }
    }

    $modUpdatesCount = @($modResults | Where-Object { $_.updateAvailable }).Count
    $result = @{
        ok = $true
        checkedAt = (Get-Date -Format "yyyy-MM-dd HH:mm:ss")
        server = @{
            branch = $branch
            installedBuild = $installedBuild
            latestBuild = $latestBuild
            updateAvailable = [bool]$serverUpdateAvailable
            error = $serverError
        }
        mods = @($modResults)
        modUpdatesCount = $modUpdatesCount
        modError = $modError
    }
    Write-TextNoBom -Path $UpdateCachePath -Content ($result | ConvertTo-Json -Depth 6)
    return $result
}

function Read-UpdateCacheSummary {
    if (-not (Test-Path $UpdateCachePath)) { return $null }
    try {
        $raw = ([System.IO.File]::ReadAllText($UpdateCachePath, [System.Text.Encoding]::UTF8)) -replace "^\uFEFF", ""
        $obj = $raw | ConvertFrom-Json
        return @{
            checkedAt = [string]$obj.checkedAt
            serverUpdateAvailable = [bool]$obj.server.updateAvailable
            modUpdatesCount = [int]$obj.modUpdatesCount
        }
    } catch { return $null }
}

function Get-TailscaleDiagnostics {
    $res = @{
        installed = (Test-Path $TailscaleExe)
        self = $null
        peers = @()
        firewall41641 = $false
        engineTuned = $false
        serverPriority = $null
    }
    $fw = Get-NetFirewallRule -DisplayName "ARK Server - Tailscale Direct UDP (41641)" -ErrorAction SilentlyContinue
    if ($fw -and $fw.Enabled -eq "True") { $res.firewall41641 = $true }
    if (Test-Path $EnginePath) {
        $engText = [System.IO.File]::ReadAllText($EnginePath, [System.Text.Encoding]::UTF8)
        if ($engText -match 'MaxClientRate=100000') { $res.engineTuned = $true }
    }
    $proc = Get-Process -Name "ShooterGameServer" -ErrorAction SilentlyContinue | Select-Object -First 1
    if ($proc) { $res.serverPriority = [string]$proc.PriorityClass }

    if ($res.installed) {
        try {
            $raw = & $TailscaleExe status --json 2>$null
            if ($LASTEXITCODE -eq 0 -and $raw) {
                $j = ($raw -join "`n") | ConvertFrom-Json
                if ($j.Self) {
                    $res.self = @{
                        hostName = [string]$j.Self.HostName
                        ip = if ($j.Self.TailscaleIPs) { [string]$j.Self.TailscaleIPs[0] } else { $null }
                        online = [bool]$j.Self.Online
                    }
                }
                $plist = [System.Collections.Generic.List[object]]::new()
                if ($j.Peer) {
                    foreach ($prop in $j.Peer.PSObject.Properties) {
                        $v = $prop.Value
                        $cur = [string]$v.CurAddr
                        $plist.Add(@{
                            hostName = [string]$v.HostName
                            ip = if ($v.TailscaleIPs) { [string]$v.TailscaleIPs[0] } else { "" }
                            online = [bool]$v.Online
                            active = [bool]$v.Active
                            direct = (-not [string]::IsNullOrWhiteSpace($cur))
                            curAddr = $cur
                            relay = [string]$v.Relay
                            os = [string]$v.OS
                        })
                    }
                }
                $res.peers = @($plist)
            }
        } catch { }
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
    } catch { }
    return $null
}

function Get-LocalIp {
    try {
        return (Get-NetIPConfiguration | Where-Object { $_.IPv4DefaultGateway -ne $null } | Select-Object -First 1).IPv4Address.IPAddress
    } catch { return $null }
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
    } catch { }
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
    } catch { }
    return $null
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

function Invoke-Watchdog {
    $now = Get-Date
    if (($now - $script:LastPortalSyncAttempt).TotalSeconds -ge 30) {
        $script:LastPortalSyncAttempt = $now
        $ps = Read-PortalSyncSettings
        if ($ps.enabled -and -not [string]::IsNullOrWhiteSpace($ps.portalUrl) -and -not [string]::IsNullOrWhiteSpace($ps.syncSecret)) {
            try { [void](Invoke-PortalSync) } catch { }
        }
    }
    if (($now - $script:LastWatchdogCheck).TotalSeconds -lt 60) { return }
    $script:LastWatchdogCheck = $now

    $auto = Read-AutoSettings
    $proc = Get-Process -Name "ShooterGameServer" -ErrorAction SilentlyContinue
    if ($proc) {
        $script:WasServerRunning = $true
    } elseif ($auto.crashAutoRestart -and $script:WasServerRunning -and -not $script:IntentionalStop) {
        Write-Host ("[WATCHDOG {0}] ShooterGameServer exited unexpectedly - auto-restarting..." -f $now.ToString("HH:mm:ss")) -ForegroundColor Yellow
        $script:IntentionalStop = $false
        if (Test-Path $StartBat) {
            Start-Process -FilePath "cmd.exe" -ArgumentList @("/c", ('"' + $StartBat + '"')) -WorkingDirectory $RootDir
        }
        $script:WasServerRunning = $false
    }

    if ($auto.autoCheckUpdatesHours -gt 0) {
        $needCheck = $true
        if (Test-Path $UpdateCachePath) {
            $ageHours = ($now - (Get-Item $UpdateCachePath).LastWriteTime).TotalHours
            if ($ageHours -lt $auto.autoCheckUpdatesHours) { $needCheck = $false }
        }
        if ($needCheck) {
            try { [void](Invoke-UpdateCheck) } catch { }
        }
    }
}

$Port = 8787
$Prefix = "http://localhost:$Port/"
$Listener = New-Object System.Net.HttpListener
$Listener.Prefixes.Add($Prefix)
$Listener.Start()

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
        } catch { break }
    }

    $signaled = $Pending.AsyncWaitHandle.WaitOne(2000)
    if (-not $signaled) {
        continue
    }

    $ctx = $null
    try {
        $ctx = $Listener.EndGetContext($Pending)
        $Pending = $null
    } catch {
        $Pending = $null
        continue
    }

    $req = $ctx.Request
    $res = $ctx.Response
    $path = $req.Url.AbsolutePath.TrimEnd('/')
    if ($path -eq "") { $path = "/" }
    $method = $req.HttpMethod.ToUpperInvariant()

    try {
        if ($method -eq "GET" -and $path -eq "/") {
            if (Test-Path $IndexHtml) {
                $html = [System.IO.File]::ReadAllText($IndexHtml, [System.Text.Encoding]::UTF8)
                Send-Text -Response $res -Text $html -ContentType "text/html; charset=utf-8"
            } else {
                Send-Text -Response $res -Text "manager/index.html not found" -StatusCode 404
            }
            continue
        }

        if ($method -eq "GET" -and $path -eq "/ark-data.js") {
            if (Test-Path $ArkDataJs) {
                $js = [System.IO.File]::ReadAllText($ArkDataJs, [System.Text.Encoding]::UTF8)
                Send-Text -Response $res -Text $js -ContentType "application/javascript; charset=utf-8"
            } else {
                Send-Text -Response $res -Text "manager/ark-data.js not found" -StatusCode 404
            }
            continue
        }

        if ($method -eq "GET" -and $path -eq "/caballus-map-data.js") {
            if (Test-Path $CaballusMapDataJs) {
                $js = [System.IO.File]::ReadAllText($CaballusMapDataJs, [System.Text.Encoding]::UTF8)
                Send-Text -Response $res -Text $js -ContentType "application/javascript; charset=utf-8"
            } else {
                Send-Text -Response $res -Text "manager/caballus-map-data.js not found" -StatusCode 404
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
            } else {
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
            } else {
                Send-Text -Response $res -Text "manager/favicon.ico not found" -StatusCode 404
            }
            continue
        }

        if ($method -eq "GET" -and $path -eq "/caballus-map.jpg") {
            if (Test-Path $CaballusMapImg) {
                $imgBytes = [System.IO.File]::ReadAllBytes($CaballusMapImg)
                $res.StatusCode = 200
                $res.ContentType = "image/jpeg"
                $res.ContentLength64 = $imgBytes.Length
                $res.Headers.Add("Cache-Control", "public, max-age=86400")
                $res.OutputStream.Write($imgBytes, 0, $imgBytes.Length)
                $res.Close()
            } else {
                Send-Text -Response $res -Text "manager/caballus-map.jpg not found" -StatusCode 404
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
            } else {
                Send-Text -Response $res -Text "Map asset not found" -StatusCode 404
            }
            continue
        }

        if ($method -eq "GET" -and $path -eq "/api/health") {
            Send-Json -Response $res -Data @{ ok = $true; port = $Port; version = 2 }
            continue
        }

        # --- Status ---
        if ($method -eq "GET" -and $path -eq "/api/status") {
            $proc = Get-Process -Name "ShooterGameServer" -ErrorAction SilentlyContinue | Select-Object -First 1
            $cfg = Read-ConfigBat
            $os = Get-CimInstance Win32_OperatingSystem
            $disk = Get-PSDrive -Name C -ErrorAction SilentlyContinue
            $allMods = Get-AllConfiguredModIds -Cfg $cfg

            $uptimeStr = $null; $startTimeStr = $null; $ramMB = 0; $srvPid = $null; $priority = $null; $isRunning = $false
            if ($proc) {
                $isRunning = $true
                $script:WasServerRunning = $true
                $srvPid = $proc.Id
                $ramMB = [math]::Round($proc.WorkingSet64 / 1MB, 0)
                try { $priority = [string]$proc.PriorityClass } catch { }
                try {
                    $ts = (Get-Date) - $proc.StartTime
                    $uptimeStr = "{0}h {1}m {2}s" -f ([int][math]::Floor($ts.TotalHours)), $ts.Minutes, $ts.Seconds
                    $startTimeStr = $proc.StartTime.ToString("yyyy-MM-dd HH:mm:ss")
                } catch { }
                if (((Get-Date) - $script:LastPlayerCountAt).TotalSeconds -ge 10) {
                    $pr = Get-OnlinePlayersViaRcon -Cfg $cfg
                    if ($pr.rconOnline) { $script:CachedPlayerCount = @($pr.players).Count }
                    $script:LastPlayerCountAt = Get-Date
                }
            } else {
                $script:CachedPlayerCount = 0
            }

            $tsIp = Get-TailscaleIp
            $peersOnline = 0
            if (Test-Path $TailscaleExe) {
                try {
                    $tj = (& $TailscaleExe status --json 2>$null) -join "`n"
                    if ($tj) {
                        $tobj = $tj | ConvertFrom-Json
                        if ($tobj.Peer) {
                            foreach ($pp in $tobj.Peer.PSObject.Properties) {
                                if ($pp.Value.Online) { $peersOnline++ }
                            }
                        }
                    }
                } catch { }
            }

            Send-Json -Response $res -Data @{
                ok = $true
                server = @{
                    running = $isRunning
                    pid = $srvPid
                    ramMB = $ramMB
                    uptime = $uptimeStr
                    startTime = $startTimeStr
                    priority = $priority
                    playersOnline = $script:CachedPlayerCount
                }
                host = @{
                    ramFreeGB = [math]::Round($os.FreePhysicalMemory / 1MB, 2)
                    ramTotalGB = [math]::Round($os.TotalVisibleMemorySize / 1MB, 2)
                    diskFreeGB = if ($disk) { [math]::Round($disk.Free / 1GB, 1) } else { 0 }
                    localIp = (Get-LocalIp)
                    tailscaleIp = $tsIp
                    tailscalePeersOnline = $peersOnline
                    tailscaleInstalled = (Test-Path $TailscaleExe)
                }
                config = @{
                    sessionName = $cfg["SESSION_NAME"]
                    mapName = $cfg["MAP_NAME"]
                    mapModId = (Sanitize-ModId $cfg["MAP_MOD_ID"])
                    maxPlayers = $cfg["MAX_PLAYERS"]
                    gamePort = $cfg["GAME_PORT"]
                    queryPort = $cfg["QUERY_PORT"]
                    rconPort = $cfg["RCON_PORT"]
                    rconEnabled = ($cfg["ENABLE_RCON"] -ieq "true")
                    useBattlEye = ($cfg["USE_BATTLEYE"] -ine "false")
                    modCount = $allMods.Count
                    usingDefaultAdminPassword = ($cfg["ADMIN_PASSWORD"] -eq "ChangeMeAdmin123")
                }
                updates = (Read-UpdateCacheSummary)
            }
            continue
        }

        # --- Start / Stop / Restart / Priority / Update ---
        if ($method -eq "POST" -and $path -eq "/api/server/start") {
            if (Get-Process -Name "ShooterGameServer" -ErrorAction SilentlyContinue) {
                Send-Json -Response $res -Data @{ ok = $false; error = "Server is already running." } -StatusCode 409
                continue
            }
            if (-not (Test-Path $StartBat)) {
                Send-Json -Response $res -Data @{ ok = $false; error = "start-server.bat not found." } -StatusCode 404
                continue
            }
            $script:IntentionalStop = $false
            Start-Process -FilePath "cmd.exe" -ArgumentList @("/c", ('"' + $StartBat + '"')) -WorkingDirectory $RootDir
            $script:LastPortalSyncAttempt = (Get-Date).AddMinutes(-5)
            Send-Json -Response $res -Data @{ ok = $true; message = "Server launch initiated!" }
            continue
        }

        if ($method -eq "POST" -and $path -eq "/api/server/stop") {
            $body = Read-RequestJson -Request $req
            $force = ($body["force"] -eq $true)
            $procs = @(Get-Process -Name "ShooterGameServer" -ErrorAction SilentlyContinue)
            $script:IntentionalStop = $true
            if ($procs.Count -eq 0) {
                Send-Json -Response $res -Data @{ ok = $true; message = "Server is already stopped." }
                continue
            }
            if ($force) {
                $procs | Stop-Process -Force
                Send-Json -Response $res -Data @{ ok = $true; message = "Server force-stopped." }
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
                Send-SafeBroadcast -Cfg $cfg -Message "Server shutting down in 5 seconds - saving world!"
                Start-Sleep -Seconds 5
                [void][ArkRconClient]::Send("127.0.0.1", $rconPort, $rconPass, "SaveWorld")
                Start-Sleep -Seconds 2
                try { [void][ArkRconClient]::Send("127.0.0.1", $rconPort, $rconPass, "DoExit") } catch { }
                $script:LastPortalSyncAttempt = (Get-Date).AddMinutes(-5)
                Send-Json -Response $res -Data @{ ok = $true; message = "Broadcast sent, saved world, and sent DoExit via RCON." }
            } catch {
                Send-Json -Response $res -Data @{ ok = $false; rconFailed = $true; error = $_.Exception.Message }
            }
            continue
        }

        if ($method -eq "POST" -and $path -eq "/api/server/restart") {
            $body = Read-RequestJson -Request $req
            $backupFirst = ($body["backupFirst"] -eq $true)
            $cfg = Read-ConfigBat
            $script:IntentionalStop = $true

            $procs = @(Get-Process -Name "ShooterGameServer" -ErrorAction SilentlyContinue)
            if ($procs.Count -gt 0) {
                if ($cfg["ENABLE_RCON"] -ieq "true") {
                    try {
                        $rp = [int]$cfg["RCON_PORT"]; $pw = $cfg["ADMIN_PASSWORD"]
                        $rMsg = if ($backupFirst) { "Server restarting in 5 seconds - saving world and creating backup!" } else { "Server restarting in 5 seconds - saving world!" }
                        Send-SafeBroadcast -Cfg $cfg -Message $rMsg
                        Start-Sleep -Seconds 5
                        [void][ArkRconClient]::Send("127.0.0.1", $rp, $pw, "SaveWorld")
                        Start-Sleep -Seconds 2
                        try { [void][ArkRconClient]::Send("127.0.0.1", $rp, $pw, "DoExit") } catch { }
                    } catch {
                        Send-Json -Response $res -Data @{ ok = $false; rconFailed = $true; error = "RCON restart failed: $($_.Exception.Message)" }
                        continue
                    }
                    $waited = 0
                    while ($waited -lt 25 -and (Get-Process -Name "ShooterGameServer" -ErrorAction SilentlyContinue)) {
                        Start-Sleep -Seconds 1
                        $waited++
                    }
                } else {
                    Send-Json -Response $res -Data @{ ok = $false; error = "RCON must be enabled for graceful restart." }
                    continue
                }
            }
            if (Get-Process -Name "ShooterGameServer" -ErrorAction SilentlyContinue) {
                Send-Json -Response $res -Data @{ ok = $false; error = "Server did not exit within 25s. Wait or Force Stop, then Start." }
                continue
            }
            if ($backupFirst -and (Test-Path $BackupScript)) {
                $bs = Read-BackupSettings
                & powershell.exe -NoProfile -ExecutionPolicy Bypass -File $BackupScript -KeepCount $bs.keepCount -NoRconSave | Out-Null
            }
            $script:IntentionalStop = $false
            Start-Process -FilePath "cmd.exe" -ArgumentList @("/c", ('"' + $StartBat + '"')) -WorkingDirectory $RootDir
            $script:LastPortalSyncAttempt = (Get-Date).AddMinutes(-5)
            Send-Json -Response $res -Data @{ ok = $true; message = if ($backupFirst) { "Saved, backed up, and restarting server!" } else { "Saved and restarting server!" } }
            continue
        }

        if ($method -eq "POST" -and $path -eq "/api/server/priority") {
            $body = Read-RequestJson -Request $req
            $level = [string]$body["priority"]
            if (@("Normal","AboveNormal","High") -notcontains $level) {
                Send-Json -Response $res -Data @{ ok = $false; error = "Priority must be Normal, AboveNormal, or High." } -StatusCode 400
                continue
            }
            $procs = @(Get-Process -Name "ShooterGameServer" -ErrorAction SilentlyContinue)
            if ($procs.Count -eq 0) {
                Send-Json -Response $res -Data @{ ok = $false; error = "Server is not running." }
                continue
            }
            foreach ($p in $procs) {
                $p.PriorityClass = [System.Diagnostics.ProcessPriorityClass]::$level
            }
            Send-Json -Response $res -Data @{ ok = $true; priority = $level; message = "Set ShooterGameServer priority to $level." }
            continue
        }

        if ($method -eq "POST" -and $path -eq "/api/server/update") {
            if (Get-Process -Name "ShooterGameServer" -ErrorAction SilentlyContinue) {
                Send-Json -Response $res -Data @{ ok = $false; error = "Stop the server before updating." } -StatusCode 409
                continue
            }
            Start-Process -FilePath "cmd.exe" -ArgumentList @("/k", ('"' + $UpdateBat + '"')) -WorkingDirectory $RootDir
            Send-Json -Response $res -Data @{ ok = $true; message = "Launched install-or-update.bat in a new console window." }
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
                ok = $true
                rconOnline = [bool]$onlineRes.rconOnline
                error = $onlineRes.error
                online = @($onlineRes.players)
                banned = @($banned)
                whitelist = @($whitelist)
                admins = @($admins)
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
                    Send-Json -Response $res -Data @{ ok = $true; message = "Kicked $steamId"; output = $out }
                }
                "ban" {
                    $out = ""
                    if (Get-Process -Name "ShooterGameServer" -ErrorAction SilentlyContinue) {
                        try { $out = [ArkRconClient]::Send("127.0.0.1", [int]$cfg["RCON_PORT"], $cfg["ADMIN_PASSWORD"], "BanPlayer $steamId") } catch { }
                    }
                    Add-SteamIdToFile -Path $BanListSaved -SteamId $steamId
                    Send-Json -Response $res -Data @{ ok = $true; message = "Banned $steamId"; output = $out }
                }
                "unban" {
                    $out = ""
                    if (Get-Process -Name "ShooterGameServer" -ErrorAction SilentlyContinue) {
                        try { $out = [ArkRconClient]::Send("127.0.0.1", [int]$cfg["RCON_PORT"], $cfg["ADMIN_PASSWORD"], "UnbanPlayer $steamId") } catch { }
                    }
                    Remove-SteamIdFromFile -Path $BanListSaved -SteamId $steamId
                    Remove-SteamIdFromFile -Path $BanListBin -SteamId $steamId
                    Send-Json -Response $res -Data @{ ok = $true; message = "Unbanned $steamId"; output = $out }
                }
                "chat" {
                    if ([string]::IsNullOrWhiteSpace($message)) {
                        Send-Json -Response $res -Data @{ ok = $false; error = "Message cannot be empty." } -StatusCode 400
                        break
                    }
                    $safeMsg = $message -replace '[\r\n"]', ' '
                    $out = [ArkRconClient]::Send("127.0.0.1", [int]$cfg["RCON_PORT"], $cfg["ADMIN_PASSWORD"], "ServerChatTo `"$steamId`" $safeMsg")
                    Send-Json -Response $res -Data @{ ok = $true; message = "Sent message to $steamId"; output = $out }
                }
                "whitelist_add" {
                    Add-SteamIdToFile -Path $WhitelistPath -SteamId $steamId
                    Send-Json -Response $res -Data @{ ok = $true; message = "Added $steamId to whitelist." }
                }
                "whitelist_remove" {
                    Remove-SteamIdFromFile -Path $WhitelistPath -SteamId $steamId
                    Send-Json -Response $res -Data @{ ok = $true; message = "Removed $steamId from whitelist." }
                }
                "admin_add" {
                    Add-SteamIdToFile -Path $AdminListPath -SteamId $steamId
                    Send-Json -Response $res -Data @{ ok = $true; message = "Added $steamId to admin list." }
                }
                "admin_remove" {
                    Remove-SteamIdFromFile -Path $AdminListPath -SteamId $steamId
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
                $raw = ([System.IO.File]::ReadAllText($UpdateCachePath, [System.Text.Encoding]::UTF8)) -replace "^\uFEFF", ""
                Send-Text -Response $res -Text $raw -ContentType "application/json; charset=utf-8"
                continue
            }
            Send-Json -Response $res -Data (Invoke-UpdateCheck)
            continue
        }

        if ($method -eq "GET" -and $path -eq "/api/automation") {
            Send-Json -Response $res -Data @{ ok = $true; settings = (Read-AutoSettings) }
            continue
        }
        if ($method -eq "POST" -and $path -eq "/api/automation") {
            $body = Read-RequestJson -Request $req
            $hours = if ($body.ContainsKey("autoCheckUpdatesHours")) { [int]$body["autoCheckUpdatesHours"] } else { 6 }
            $crash = if ($body.ContainsKey("crashAutoRestart")) { [bool]$body["crashAutoRestart"] } else { $false }
            if ($hours -lt 0 -or $hours -gt 168) {
                Send-Json -Response $res -Data @{ ok = $false; error = "Update check interval must be 0-168 hours (0 = off)." } -StatusCode 400
                continue
            }
            $s = @{ autoCheckUpdatesHours = $hours; crashAutoRestart = $crash }
            Write-AutoSettings -Settings $s
            Send-Json -Response $res -Data @{ ok = $true; settings = $s; message = "Saved automation settings." }
            continue
        }

        # --- Network / Tailscale Diagnostics ---
        if ($method -eq "GET" -and $path -eq "/api/network/tailscale") {
            Send-Json -Response $res -Data (@{ ok = $true } + (Get-TailscaleDiagnostics))
            continue
        }
        if ($method -eq "POST" -and $path -eq "/api/network/ping") {
            $body = Read-RequestJson -Request $req
            $ip = ([string]$body["ip"]).Trim()
            if ($ip -notmatch '^100\.\d{1,3}\.\d{1,3}\.\d{1,3}$') {
                Send-Json -Response $res -Data @{ ok = $false; error = "Invalid Tailscale IPv4 address." } -StatusCode 400
                continue
            }
            if (-not (Test-Path $TailscaleExe)) {
                Send-Json -Response $res -Data @{ ok = $false; error = "Tailscale is not installed." } -StatusCode 404
                continue
            }
            $outLines = @(& $TailscaleExe ping -c 3 --timeout=3s $ip 2>&1)
            $outText = ($outLines -join "`n")
            $mode = if ($outText -match 'via \d+\.\d+\.\d+\.\d+') { "direct" } elseif ($outText -match 'via DERP') { "relay" } else { "unknown" }
            Send-Json -Response $res -Data @{ ok = $true; ip = $ip; mode = $mode; output = $outText }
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
            if (-not (Get-Process -Name "ShooterGameServer" -ErrorAction SilentlyContinue)) {
                Send-Json -Response $res -Data @{ ok = $false; error = "Server is not running." }
                continue
            }
            try {
                $ct = $cmd.Trim()
                if ($ct -imatch '^SaveWorld\b') { Send-SafeBroadcast -Cfg $cfg -Message "Saving world..." }
                if ($ct -imatch '^DestroyWildDinos\b') { Send-SafeBroadcast -Cfg $cfg -Message "Refreshing wild dinosaurs across the map..." }
                $output = [ArkRconClient]::Send("127.0.0.1", [int]$cfg["RCON_PORT"], $cfg["ADMIN_PASSWORD"], $ct)
                if ($ct -imatch '^SaveWorld\b') { Send-SafeBroadcast -Cfg $cfg -Message "World saved!" }
                Send-Json -Response $res -Data @{ ok = $true; output = $output }
            } catch {
                Send-Json -Response $res -Data @{ ok = $false; error = $_.Exception.Message }
            }
            continue
        }

        # --- Live Chat ---
        if ($method -eq "GET" -and $path -eq "/api/chat") {
            $cfg = Read-ConfigBat
            $isRunning = ($null -ne (Get-Process -Name "ShooterGameServer" -ErrorAction SilentlyContinue))
            if ($isRunning) { [void](Poll-RconChat -Cfg $cfg) }
            Send-Json -Response $res -Data @{ ok = $true; online = $isRunning; messages = @($script:ChatHistory) }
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
            if (-not (Get-Process -Name "ShooterGameServer" -ErrorAction SilentlyContinue)) {
                Send-Json -Response $res -Data @{ ok = $false; error = "Server is not running." }
                continue
            }
            try {
                $rCmd = if ($mode -eq "broadcast") { "Broadcast " + $msg } else { "ServerChat " + $msg }
                [void][ArkRconClient]::Send("127.0.0.1", [int]$cfg["RCON_PORT"], $cfg["ADMIN_PASSWORD"], $rCmd)
                $tag = if ($mode -eq "broadcast") { "[Broadcast] " } else { "[Admin] " }
                $script:ChatHistory.Add(@{ time = (Get-Date -Format "HH:mm:ss"); text = ($tag + $msg); isAdmin = $true })
                while ($script:ChatHistory.Count -gt 100) { $script:ChatHistory.RemoveAt(0) }
                Send-Json -Response $res -Data @{ ok = $true; messages = @($script:ChatHistory) }
            } catch {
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
            } catch {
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
            Send-Json -Response $res -Data @{ ok = $true; message = "Saved config.bat (restart server to apply)." }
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
            Send-Json -Response $res -Data @{ ok = $true; message = "Saved rates & gameplay settings. Custom spawns & loot drops preserved." }
            continue
        }

        # --- Mods GET/POST ---
        if ($method -eq "GET" -and $path -eq "/api/mods") {
            $cfg = Read-ConfigBat
            $mapModId = Sanitize-ModId $cfg["MAP_MOD_ID"]
            $modList = [System.Collections.Generic.List[object]]::new()
            if ($cfg["MOD_IDS"]) {
                foreach ($id in @($cfg["MOD_IDS"] -split ',')) {
                    $clean = Sanitize-ModId $id
                    if ($clean) {
                        $name = if ($KnownMods.ContainsKey($clean)) { $KnownMods[$clean] } else { "Workshop Mod $clean" }
                        $modList.Add(@{ id = $clean; name = $name; url = "https://steamcommunity.com/sharedfiles/filedetails/?id=$clean"; steamUrl = "steam://url/CommunityFilePage/$clean" })
                    }
                }
            }
            $expected = @()
            if ($mapModId) { $expected += $mapModId }
            foreach ($m in $modList) { $expected += $m.id }
            $expectedStr = ($expected -join ",")
            $gusActive = Get-IniKeyInSection -Path $GusPath -Section "ServerSettings" -Key "ActiveMods"
            $gameModIds = (@(Get-ModInstallerIds) -join ",")
            $inSync = ($gusActive -eq $expectedStr) -and ($gameModIds -eq $expectedStr)
            $mapObj = if ($mapModId) {
                $mn = if ($KnownMods.ContainsKey($mapModId)) { $KnownMods[$mapModId] } else { "Workshop Map $mapModId" }
                @{ id = $mapModId; name = $mn; url = "https://steamcommunity.com/sharedfiles/filedetails/?id=$mapModId"; steamUrl = "steam://url/CommunityFilePage/$mapModId" }
            } else { $null }
            $colId = Sanitize-ModId $cfg["MOD_COLLECTION_ID"]
            Send-Json -Response $res -Data @{
                ok = $true; mapMod = $mapObj; mods = @($modList); inSync = $inSync
                collectionId = $colId
                collectionWebUrl = if ($colId) { "https://steamcommunity.com/sharedfiles/filedetails/?id=$colId" } else { "" }
                collectionSteamUrl = if ($colId) { "steam://url/CommunityFilePage/$colId" } else { "" }
                knownCatalog = @(
                    @{ id = "731604991";  name = "Structures Plus (S+)" },
                    @{ id = "1609138312"; name = "Dino Storage v2" },
                    @{ id = "1404697612"; name = "Awesome SpyGlass!" },
                    @{ id = "1967741708"; name = "Lethals Reusables" },
                    @{ id = "1428596566"; name = "Auto Engrams!" },
                    @{ id = "2859999627"; name = "Player finder (Tribe Nametags)" },
                    @{ id = "566885854";  name = "Death Helper (Corpse Beacon)" },
                    @{ id = "761535755";  name = "Ultra Stacks" },
                    @{ id = "889745138";  name = "Awesome Teleporters!" },
                    @{ id = "751991809";  name = "Death Recovery Mod (v1.13)" },
                    @{ id = "821530042";  name = "Upgrade Station v1.8i" },
                    @{ id = "1295978823"; name = "Simple Spawners" }
                )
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
            $allIds = [System.Collections.Generic.List[string]]::new()
            if ($mapModId) { $allIds.Add($mapModId) }
            foreach ($c in $cleanMods) { $allIds.Add($c) }
            $colId = if ($body.ContainsKey("collectionId")) { Sanitize-ModId ([string]$body["collectionId"]) } else { Sanitize-ModId (Read-ConfigBat)["MOD_COLLECTION_ID"] }
            Write-ConfigBat -Updates @{ MAP_MOD_ID = $mapModId; MOD_IDS = ($cleanMods -join ","); MOD_COLLECTION_ID = $colId }
            Set-IniKeyInSection -Path $GusPath -Section "ServerSettings" -KeyValues @{ ActiveMods = ($allIds -join ",") }
            Set-ModInstallerSection -Ids @($allIds)
            Send-Json -Response $res -Data @{ ok = $true; message = "Synced $($allIds.Count) mod(s) across all 3 configs."; total = $allIds.Count }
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
                Send-Json -Response $res -Data @{ ok = $true; folder = $BackupDir; backups = @() }
                continue
            }
            $list = [System.Collections.Generic.List[object]]::new()
            foreach ($f in @(Get-ChildItem -Path $BackupDir -Filter "*.zip" -File | Sort-Object LastWriteTime -Descending)) {
                $list.Add(@{ name = $f.Name; sizeMB = [math]::Round($f.Length / 1MB, 2); created = $f.LastWriteTime.ToString("yyyy-MM-dd HH:mm:ss") })
            }
            Send-Json -Response $res -Data @{ ok = $true; folder = $BackupDir; backups = @($list) }
            continue
        }
        if ($method -eq "POST" -and $path -eq "/api/backups/create") {
            $cfg = Read-ConfigBat
            $isRunning = ($null -ne (Get-Process -Name "ShooterGameServer" -ErrorAction SilentlyContinue))
            if ($isRunning) {
                Send-SafeBroadcast -Cfg $cfg -Message "Creating world backup - brief lag possible..."
                if ($cfg["ENABLE_RCON"] -ieq "true") {
                    try {
                        [void][ArkRconClient]::Send("127.0.0.1", [int]$cfg["RCON_PORT"], $cfg["ADMIN_PASSWORD"], "SaveWorld")
                        Start-Sleep -Seconds 2
                    } catch { }
                }
            }
            if (-not (Test-Path $BackupDir)) { New-Item -ItemType Directory -Force -Path $BackupDir | Out-Null }
            $stamp = Get-Date -Format "yyyyMMdd-HHmmss"
            $zipName = "ark-backup-$stamp.zip"
            $zipPath = Join-Path $BackupDir $zipName
            $stageDir = Join-Path $BackupDir "_stage_$stamp"
            try {
                New-Item -ItemType Directory -Force -Path $stageDir | Out-Null
                if (Test-Path $ConfigDir) { Copy-Item -Path $ConfigDir -Destination (Join-Path $stageDir "WindowsServerConfig") -Recurse -Force }
                if (Test-Path $SavesDir) { Copy-Item -Path $SavesDir -Destination (Join-Path $stageDir "SavedArks") -Recurse -Force }
                if (Test-Path $ConfigBat) { Copy-Item -Path $ConfigBat -Destination (Join-Path $stageDir "config.bat") -Force }
                if (Test-Path $zipPath) { Remove-Item -Path $zipPath -Force }
                [System.IO.Compression.ZipFile]::CreateFromDirectory($stageDir, $zipPath, [System.IO.Compression.CompressionLevel]::Optimal, $false)
                $info = Get-Item $zipPath
                if ($isRunning) { Send-SafeBroadcast -Cfg $cfg -Message "World backup complete!" }
                Send-Json -Response $res -Data @{ ok = $true; name = $zipName; sizeMB = [math]::Round($info.Length / 1MB, 2); message = "Created backup $zipName" }
            } finally {
                if (Test-Path $stageDir) { Remove-Item -Path $stageDir -Recurse -Force -ErrorAction SilentlyContinue }
            }
            continue
        }
        if ($method -eq "POST" -and $path -eq "/api/backups/restore") {
            if (Get-Process -Name "ShooterGameServer" -ErrorAction SilentlyContinue) {
                Send-Json -Response $res -Data @{ ok = $false; error = "Stop the server first before restoring a backup." } -StatusCode 409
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
                $safety = New-SafetyBackupZip -Prefix "ark-pre-restore"
                $extDir = Join-Path $BackupDir ("_restore_" + (Get-Date -Format "yyyyMMdd-HHmmss"))
                try {
                    New-Item -ItemType Directory -Force -Path $extDir | Out-Null
                    [System.IO.Compression.ZipFile]::ExtractToDirectory($targetZip, $extDir)
                    $extSaves = Join-Path $extDir "SavedArks"
                    if (-not (Test-Path $extSaves)) {
                        Send-Json -Response $res -Data @{ ok = $false; error = "Backup zip does not contain a SavedArks folder." } -StatusCode 400
                        continue
                    }
                    if (-not (Test-Path $SavesDir)) { New-Item -ItemType Directory -Force -Path $SavesDir | Out-Null }
                    Get-ChildItem -Path $SavesDir -Force -ErrorAction SilentlyContinue | Remove-Item -Recurse -Force
                    Copy-Item -Path (Join-Path $extSaves "*") -Destination $SavesDir -Recurse -Force
                    $extCfg = Join-Path $extDir "WindowsServerConfig"
                    if ($restoreConfigs -and (Test-Path $extCfg)) {
                        if (-not (Test-Path $ConfigDir)) { New-Item -ItemType Directory -Force -Path $ConfigDir | Out-Null }
                        Copy-Item -Path (Join-Path $extCfg "*") -Destination $ConfigDir -Recurse -Force
                    }
                    Send-Json -Response $res -Data @{ ok = $true; safetyBackup = $safety; message = "Restored $name! Safety copy saved as $safety" }
                } finally {
                    if (Test-Path $extDir) { Remove-Item -Path $extDir -Recurse -Force -ErrorAction SilentlyContinue }
                }
            } else {
                $snapPath = Join-Path $SavesDir $name
                if (-not (Test-Path $snapPath)) {
                    Send-Json -Response $res -Data @{ ok = $false; error = "Snapshot file not found in SavedArks." } -StatusCode 404
                    continue
                }
                $cfg = Read-ConfigBat
                $mapName = if ([string]::IsNullOrWhiteSpace($cfg["MAP_NAME"])) { "Caballus_P" } else { $cfg["MAP_NAME"].Trim() }
                $safety = New-SafetyBackupZip -Prefix "ark-pre-restore"
                Copy-Item -Path $snapPath -Destination (Join-Path $SavesDir ($mapName + ".ark")) -Force
                Send-Json -Response $res -Data @{ ok = $true; safetyBackup = $safety; message = "Rolled back $mapName.ark from $name! Safety copy saved as $safety" }
            }
            continue
        }
        if ($method -eq "POST" -and $path -eq "/api/backups/delete") {
            $body = Read-RequestJson -Request $req
            $name = [string]$body["name"]
            if ($name -notmatch '^ark-backup-[0-9A-Za-z_-]+\.zip$') {
                Send-Json -Response $res -Data @{ ok = $false; error = "Invalid backup filename." } -StatusCode 400
                continue
            }
            $target = Join-Path $BackupDir $name
            if (-not (Test-Path $target)) {
                Send-Json -Response $res -Data @{ ok = $false; error = "Backup file not found." } -StatusCode 404
                continue
            }
            Remove-Item -Path $target -Force
            Send-Json -Response $res -Data @{ ok = $true; message = "Deleted $name" }
            continue
        }
        if ($method -eq "POST" -and $path -eq "/api/backups/open-folder") {
            if (-not (Test-Path $BackupDir)) { New-Item -ItemType Directory -Force -Path $BackupDir | Out-Null }
            Start-Process -FilePath "explorer.exe" -ArgumentList ('"' + $BackupDir + '"')
            Send-Json -Response $res -Data @{ ok = $true }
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
            $intervalHours = if ($body.ContainsKey("intervalHours")) { [int]$body["intervalHours"] } else { $current.intervalHours }
            $keepCount = if ($body.ContainsKey("keepCount")) { [int]$body["keepCount"] } else { $current.keepCount }
            $onlyIfRunning = if ($body.ContainsKey("onlyIfRunning")) { [bool]$body["onlyIfRunning"] } else { $current.onlyIfRunning }
            if ($intervalHours -lt 1 -or $intervalHours -gt 168) {
                Send-Json -Response $res -Data @{ ok = $false; error = "Interval must be between 1 and 168 hours." } -StatusCode 400; continue
            }
            if ($keepCount -lt 1 -or $keepCount -gt 100) {
                Send-Json -Response $res -Data @{ ok = $false; error = "Keep count must be between 1 and 100." } -StatusCode 400; continue
            }
            $newSettings = @{ enabled = $enabled; intervalHours = $intervalHours; keepCount = $keepCount; onlyIfRunning = $onlyIfRunning }
            Write-BackupSettings -Settings $newSettings
            Sync-BackupScheduledTask -Settings $newSettings
            Send-Json -Response $res -Data @{
                ok = $true
                message = if ($enabled) { "Auto-backup enabled (every ${intervalHours}h, keeping latest $keepCount)." } else { "Auto-backup disabled." }
                settings = $newSettings; task = (Get-BackupTaskStatus)
            }
            continue
        }

        # --- Cloud Player Portal Sync ---
        if ($method -eq "GET" -and $path -eq "/api/portal/sync") {
            $psNow = Read-PortalSyncSettings
            $det = Get-BestHostConnection -Mode $psNow.connectionMode -CustomIp $psNow.customJoinIp
            Send-Json -Response $res -Data @{
                ok = $true
                settings = $psNow
                detectedConnection = $det
                lastSyncAt = $script:LastPortalSyncAt
                lastSyncStatus = $script:LastPortalSyncStatus
                lastSyncError = $script:LastPortalSyncError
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
            if (@("auto","tailscale","public","lan","custom") -notcontains $cm) { $cm = "auto" }
            $cip = if ($body.ContainsKey("customJoinIp")) { ([string]$body["customJoinIp"]).Trim() -replace '[^a-zA-Z0-9\.\-]', '' } else { $cur.customJoinIp }
            $ns = @{
                enabled = if ($body.ContainsKey("enabled")) { [bool]$body["enabled"] } else { $cur.enabled }
                portalUrl = if ($body.ContainsKey("portalUrl")) { ([string]$body["portalUrl"]).Trim() } else { $cur.portalUrl }
                syncSecret = if ($body.ContainsKey("syncSecret")) { ([string]$body["syncSecret"]).Trim() } else { $cur.syncSecret }
                serverId = $sid
                connectionMode = $cm
                customJoinIp = $cip
            }
            Write-PortalSyncSettings -Settings $ns
            $syncRes = $null
            if ($ns.enabled -and -not [string]::IsNullOrWhiteSpace($ns.portalUrl)) {
                $syncRes = Invoke-PortalSync
            }
            Send-Json -Response $res -Data @{
                ok = $true
                message = "Saved Cloud Portal sync settings."
                settings = $ns
                syncResult = $syncRes
            }
            continue
        }
        if ($method -eq "POST" -and $path -eq "/api/portal/sync-now") {
            Send-Json -Response $res -Data (Invoke-PortalSync)
            continue
        }

        # --- Heatmap (Static Biome + Live Game.ini Rules, NO live dino coords) ---
        if ($method -eq "GET" -and $path -eq "/api/map/heatmap") {
            $cfg = Read-ConfigBat
            $hm = Get-HeatmapRulesFromGameIni
            Send-Json -Response $res -Data @{
                ok = $true
                mapName = $cfg["MAP_NAME"]
                customSpawns = @($hm.customSpawns)
                customDrops = @($hm.customDrops)
            }
            continue
        }

        # --- Raw INI Editor ---
        if ($method -eq "GET" -and $path -eq "/api/ini") {
            $which = $req.QueryString["file"]
            $target = switch ($which) { "game" { $GamePath } "engine" { $EnginePath } default { $GusPath } }
            $label = switch ($which) { "game" { "game" } "engine" { "engine" } default { "gus" } }
            $content = if (Test-Path $target) { [System.IO.File]::ReadAllText($target, [System.Text.Encoding]::UTF8) } else { "" }
            Send-Json -Response $res -Data @{ ok = $true; file = $label; path = $target; content = $content }
            continue
        }
        if ($method -eq "POST" -and $path -eq "/api/ini") {
            $body = Read-RequestJson -Request $req
            $which = [string]$body["file"]
            if (@("game","gus","engine") -notcontains $which) {
                Send-Json -Response $res -Data @{ ok = $false; error = "Invalid file target." } -StatusCode 400; continue
            }
            $target = switch ($which) { "game" { $GamePath } "engine" { $EnginePath } default { $GusPath } }
            if (Test-Path $target) { Copy-Item -Path $target -Destination ($target + ".bak") -Force }
            Write-TextNoBom -Path $target -Content ([string]$body["content"])
            Send-Json -Response $res -Data @{ ok = $true; message = "Saved $(Split-Path -Leaf $target) (backup saved as .bak)." }
            continue
        }

        # --- Shutdown Manager ---
        if ($method -eq "POST" -and $path -eq "/api/manager/shutdown") {
            Send-Json -Response $res -Data @{ ok = $true; message = "Manager UI shutting down (ARK server is untouched)." }
            $Running = $false
            continue
        }

        Send-Json -Response $res -Data @{ ok = $false; error = "Route not found: $method $path" } -StatusCode 404
    } catch {
        try { Send-Json -Response $res -Data @{ ok = $false; error = $_.Exception.Message } -StatusCode 500 } catch { }
    }
}

try { $Listener.Stop() } catch { }
try { $Listener.Close() } catch { }
