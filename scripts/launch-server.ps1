param(
    [string]$ProfileId = "",
    [switch]$DryRun,
    [switch]$SkipModUpdates
)

$ErrorActionPreference = 'Stop'

$ScriptDir = Split-Path -Parent $MyInvocation.MyCommand.Path
$RootDir   = Split-Path -Parent $ScriptDir
$ProfilesScript = Join-Path $ScriptDir "profiles.ps1"
. $ProfilesScript
$ExtractModScript = Join-Path $ScriptDir "extract-ark-mod.ps1"
if (Test-Path -LiteralPath $ExtractModScript) {
    . $ExtractModScript
}

if ([string]::IsNullOrWhiteSpace($ProfileId)) {
    $ProfileId = Get-ActiveProfileId -RootDir $RootDir
} else {
    [void](Initialize-ProfilesIfNeeded -RootDir $RootDir)
}

$p = Get-ProfilePaths -RootDir $RootDir -ProfileId $ProfileId
$meta = Read-ProfileMeta -RootDir $RootDir -ProfileId $p.ProfileId
$ConfigBat = if (Test-Path -LiteralPath $p.ConfigBat) { $p.ConfigBat } else { Join-Path $ScriptDir "config.bat" }
$LaunchJson = if (Test-Path -LiteralPath $p.LaunchJson) { $p.LaunchJson } else { Join-Path $ScriptDir "launch-options.json" }
$LaunchExample = Join-Path $ScriptDir "launch-options.example.json"
$ServerBin = $p.BinDir
$ServerExe = $p.ServerExe

$cfg = Read-ProfileConfigBatMap -ConfigBatPath $ConfigBat

function Get-CfgVal {
    param([string]$Key, [string]$Default = "")
    if ($cfg.ContainsKey($Key) -and $null -ne $cfg[$Key]) { return [string]$cfg[$Key] }
    return $Default
}

function Sanitize-ModIdLocal {
    param([string]$InputVal)
    if ([string]::IsNullOrWhiteSpace($InputVal)) { return "" }
    $s = $InputVal.Trim()
    if ($s -match '[?&]id=(\d+)') { return $Matches[1] }
    if ($s -match '^\d+$') { return $s }
    return ($s -replace '[^\d]', '')
}

$defaultFlags = [ordered]@{
    "-server"               = @{ enabled = $true; value = "" }
    "-log"                  = @{ enabled = $true; value = "" }
    "-usecache"                      = @{ enabled = $true; value = "" }
    "-automanagedmods"               = @{ enabled = $true; value = "" }
    "-useallavailablecores"          = @{ enabled = $true; value = "" }
    "-servergamelog"                 = @{ enabled = $true; value = "" }
    "-servergamelogincludetribelogs" = @{ enabled = $true; value = "" }
}

$flagsMap = [ordered]@{}
$urlParamsMap = [ordered]@{}
$customFlags = [System.Collections.Generic.List[object]]::new()
$customUrlParams = [System.Collections.Generic.List[object]]::new()

$srcLaunch = if (Test-Path -LiteralPath $LaunchJson) { $LaunchJson } elseif (Test-Path -LiteralPath $LaunchExample) { $LaunchExample } else { $null }
if ($srcLaunch) {
    try {
        $raw = ([System.IO.File]::ReadAllText($srcLaunch, [System.Text.Encoding]::UTF8)) -replace "^\uFEFF", ""
        $obj = $raw | ConvertFrom-Json
        if ($obj.flags) {
            foreach ($pr in $obj.flags.PSObject.Properties) {
                $flagsMap[$pr.Name] = @{
                    enabled = if ($null -ne $pr.Value.enabled) { [bool]$pr.Value.enabled } else { $false }
                    value   = if ($null -ne $pr.Value.value) { [string]$pr.Value.value } else { "" }
                }
            }
        } else {
            foreach ($k in $defaultFlags.Keys) { $flagsMap[$k] = $defaultFlags[$k] }
        }
        if ($obj.urlParams) {
            foreach ($pr in $obj.urlParams.PSObject.Properties) {
                $urlParamsMap[$pr.Name] = @{
                    enabled = if ($null -ne $pr.Value.enabled) { [bool]$pr.Value.enabled } else { $false }
                    value   = if ($null -ne $pr.Value.value) { [string]$pr.Value.value } else { "" }
                }
            }
        }
        if ($obj.customFlags) {
            foreach ($cf in @($obj.customFlags)) {
                if ($null -eq $cf) { continue }
                $nm = ([string]$cf.name).Trim()
                if (-not $nm) { continue }
                $customFlags.Add(@{
                    name    = $nm
                    value   = if ($null -ne $cf.value) { [string]$cf.value } else { "" }
                    enabled = if ($null -ne $cf.enabled) { [bool]$cf.enabled } else { $true }
                })
            }
        }
        if ($obj.customUrlParams) {
            foreach ($cp in @($obj.customUrlParams)) {
                if ($null -eq $cp) { continue }
                $nm = ([string]$cp.name).Trim()
                if (-not $nm) { continue }
                $customUrlParams.Add(@{
                    name    = $nm
                    value   = if ($null -ne $cp.value) { [string]$cp.value } else { "" }
                    enabled = if ($null -ne $cp.enabled) { [bool]$cp.enabled } else { $true }
                })
            }
        }
    } catch {
        $flagsMap = [ordered]@{}
        foreach ($k in $defaultFlags.Keys) { $flagsMap[$k] = $defaultFlags[$k] }
    }
} else {
    foreach ($k in $defaultFlags.Keys) { $flagsMap[$k] = $defaultFlags[$k] }
}

$mapName    = Get-CfgVal "MAP_NAME" "TheIsland"
$session    = Get-CfgVal "SESSION_NAME" "MyArkServer"
$gamePort   = Get-CfgVal "GAME_PORT" "7777"
$queryPort  = Get-CfgVal "QUERY_PORT" "27015"
$maxPlayers = Get-CfgVal "MAX_PLAYERS" "20"
$adminPw    = Get-CfgVal "ADMIN_PASSWORD" "ChangeMeAdmin123"
$serverPw   = Get-CfgVal "SERVER_PASSWORD" ""
$enableRcon = (Get-CfgVal "ENABLE_RCON" "true") -ieq "true"
$rconPort   = Get-CfgVal "RCON_PORT" "27020"
$useBE      = (Get-CfgVal "USE_BATTLEYE" "true") -ine "false"
$mapModId   = Sanitize-ModIdLocal (Get-CfgVal "MAP_MOD_ID" "")
$modIdsRaw  = Get-CfgVal "MOD_IDS" ""

$allModsList = [System.Collections.Generic.List[string]]::new()
if ($mapModId) { $allModsList.Add($mapModId) }
if ($modIdsRaw) {
    foreach ($mid in ($modIdsRaw -split ',')) {
        $cm = Sanitize-ModIdLocal $mid
        if ($cm -and -not $allModsList.Contains($cm)) { $allModsList.Add($cm) }
    }
}
$allModsStr = ($allModsList -join ",")

$urlOrdered = [System.Collections.Generic.List[object]]::new()
$urlIndex = @{}
function Set-UrlArg {
    param([string]$Name, [string]$Value, [bool]$IsBare = $false)
    $k = $Name.Trim()
    if (-not $k) { return }
    $kl = $k.ToLowerInvariant()
    $entry = if ($IsBare) { $k } else { "$k=$Value" }
    if ($urlIndex.ContainsKey($kl)) {
        $urlOrdered[$urlIndex[$kl]] = $entry
    } else {
        $urlIndex[$kl] = $urlOrdered.Count
        $urlOrdered.Add($entry)
    }
}

Set-UrlArg -Name "listen" -Value "" -IsBare $true
Set-UrlArg -Name "SessionName" -Value $session
Set-UrlArg -Name "Port" -Value $gamePort
Set-UrlArg -Name "QueryPort" -Value $queryPort
Set-UrlArg -Name "MaxPlayers" -Value $maxPlayers
Set-UrlArg -Name "ServerAdminPassword" -Value $adminPw
if (-not [string]::IsNullOrEmpty($serverPw)) { Set-UrlArg -Name "ServerPassword" -Value $serverPw }
if ($enableRcon) { Set-UrlArg -Name "RCONEnabled" -Value "True"; Set-UrlArg -Name "RCONPort" -Value $rconPort }
if (-not [string]::IsNullOrEmpty($allModsStr)) { Set-UrlArg -Name "GameModIds" -Value $allModsStr }
if (-not [string]::IsNullOrEmpty($mapModId)) { Set-UrlArg -Name "MapModId" -Value $mapModId }

$coreUrlKeys = @("listen","sessionname","port","queryport","maxplayers","serveradminpassword","serverpassword","rconenabled","rconport","gamemodids","mapmodid")
foreach ($k in $urlParamsMap.Keys) {
    $item = $urlParamsMap[$k]
    if (-not $item.enabled) { continue }
    $val = ([string]$item.value).Trim()
    if (($coreUrlKeys -contains $k.ToLowerInvariant()) -and [string]::IsNullOrEmpty($val)) { continue }
    if ([string]::IsNullOrEmpty($val)) { Set-UrlArg -Name $k -Value "" -IsBare $true } else { Set-UrlArg -Name $k -Value $val }
}
foreach ($cp in $customUrlParams) {
    if (-not $cp.enabled) { continue }
    $val = ([string]$cp.value).Trim()
    if ([string]::IsNullOrEmpty($val)) { Set-UrlArg -Name $cp.name -Value "" -IsBare $true } else { Set-UrlArg -Name $cp.name -Value $val }
}

$urlArgs = $mapName + "?" + ($urlOrdered -join "?")

$cliFlagsList = [System.Collections.Generic.List[string]]::new()
$seenFlags = @{}
function Add-CliFlag {
    param([string]$FlagName, [string]$Value = "")
    $fn = $FlagName.Trim()
    if (-not $fn) { return }
    if (-not $fn.StartsWith("-") -and -not $fn.StartsWith("/")) { $fn = "-" + $fn }
    $fl = $fn.ToLowerInvariant()
    if ($seenFlags.ContainsKey($fl)) { return }
    $seenFlags[$fl] = $true
    $val = ([string]$Value).Trim()
    if (-not [string]::IsNullOrEmpty($val)) {
        if ($val -match '\s' -and -not ($val.StartsWith('"') -and $val.EndsWith('"'))) {
            $cliFlagsList.Add("${fn}=`"$val`"")
        } else {
            $cliFlagsList.Add("${fn}=${val}")
        }
    } else {
        $cliFlagsList.Add($fn)
    }
}

foreach ($k in $flagsMap.Keys) {
    $item = $flagsMap[$k]
    if (-not $item.enabled) { continue }
    Add-CliFlag -FlagName $k -Value ([string]$item.value)
}
if (-not $useBE -and -not $seenFlags.ContainsKey("-nobattleye")) {
    Add-CliFlag -FlagName "-NoBattlEye"
}
foreach ($cf in $customFlags) {
    if (-not $cf.enabled) { continue }
    Add-CliFlag -FlagName $cf.name -Value ([string]$cf.value)
}

# Cross-ARK Cluster flags (shared <RootDir>\clusters\ folder)
$clustersDir = Get-ClustersRoot -RootDir $RootDir
if ($meta.clusterEnabled) {
    if (-not $DryRun -and -not (Test-Path -LiteralPath $clustersDir)) {
        New-Item -ItemType Directory -Force -Path $clustersDir | Out-Null
    }
    $cid = if ([string]::IsNullOrWhiteSpace([string]$meta.clusterId)) { "ArkManagerCluster" } else { ([string]$meta.clusterId).Trim() }
    Add-CliFlag -FlagName "-clusterid" -Value $cid
    Add-CliFlag -FlagName "-ClusterDirOverride" -Value $clustersDir
    Add-CliFlag -FlagName "-NoTransferFromFiltering" -Value ""
}

# Always tag process with profile ID for reliable multi-server PID tracking
Add-CliFlag -FlagName "-ArkProfile" -Value $p.ProfileId

# Detect missing/incomplete local mods strictly (.mod > 0 bytes AND non-empty extracted folder)
$profileModsDir = $p.ModsDir
$vaultPaths = Get-ModVaultPaths -RootDir $RootDir
$missingMods = @()
if ($allModsList.Count -gt 0) {
    $missingMods = @($allModsList | Where-Object {
        (-not (Test-ModFullyInstalled -ModsDir $profileModsDir -ModId $_)) -and
        (-not (Test-ModFullyInstalled -ModsDir $vaultPaths.ExtractedDir -ModId $_))
    })
}
$useCacheDeferred = $false
if ($missingMods.Count -gt 0 -and $seenFlags.ContainsKey("-usecache")) {
    $filteredFlags = [System.Collections.Generic.List[string]]::new()
    foreach ($fl in $cliFlagsList) {
        if ($fl -notmatch '^-usecache(=|$)') { $filteredFlags.Add($fl) }
    }
    $cliFlagsList = $filteredFlags
    [void]$seenFlags.Remove("-usecache")
    $useCacheDeferred = $true
}

$fullArgList = @("`"$urlArgs`"") + @($cliFlagsList)
$commandLine = "ShooterGameServer.exe " + ($fullArgList -join " ")

if ($DryRun) {
    $result = @{
        ok               = $true
        profileId        = $p.ProfileId
        exe              = $ServerExe
        urlArgs          = $urlArgs
        flags            = @($cliFlagsList)
        commandLine      = $commandLine
        useCacheDeferred = $useCacheDeferred
        missingModCount  = $missingMods.Count
    }
    Write-Output ($result | ConvertTo-Json -Depth 4)
    exit 0
}

# Verify no port conflict with other running profiles
$portCheck = Test-ProfilePortConflicts -RootDir $RootDir -ProfileId $p.ProfileId
if ($portCheck.hasConflict) {
    Write-Host "[ERROR] Port conflict detected: $($portCheck.message)" -ForegroundColor Red
    exit 1
}

# Ensure NTFS junctions & hardlinks are synced
[void](Sync-ProfileInstance -RootDir $RootDir -ProfileId $p.ProfileId)

if (-not (Test-Path -LiteralPath $ServerExe)) {
    Write-Host "[ERROR] Server executable not found:" -ForegroundColor Red
    Write-Host "        $ServerExe"
    Write-Host "[INFO]  Run install-or-update.bat first to download the shared ARK server."
    exit 1
}

# Self-healing pre-launch mod & SteamCMD checks (prevents silent 5-second empty startups on fresh PCs)
if ($allModsList.Count -gt 0) {
    $utf8NoBom = New-Object System.Text.UTF8Encoding($false)

    # a) Auto-sync Game.ini [ModInstaller] and GameUserSettings.ini ActiveMods so -automanagedmods sees every configured mod
    if (-not (Test-Path -LiteralPath $p.ConfigDir)) {
        New-Item -ItemType Directory -Force -Path $p.ConfigDir | Out-Null
    }
    $gameIniPath = $p.GamePath
    $expectedModLines = @($allModsList | ForEach-Object { "ModIDS=$_" })
    $curGameIni = if (Test-Path -LiteralPath $gameIniPath) { [System.IO.File]::ReadAllText($gameIniPath, [System.Text.Encoding]::UTF8) -replace "^\uFEFF", "" } else { "" }
    $existingModIds = [System.Collections.Generic.List[string]]::new()
    $inModSec = $false
    foreach ($ln in ($curGameIni -split "\r?\n")) {
        $tr = $ln.Trim()
        if ($tr -match '^\[([^\]]+)\]$') {
            $inModSec = ($Matches[1] -ieq "ModInstaller")
            continue
        }
        if ($inModSec -and $tr -match '^ModIDS\s*=\s*(\d+)') {
            $existingModIds.Add($Matches[1])
        }
    }
    $modInstallerMatches = (($existingModIds -join ",") -eq $allModsStr)
    if (-not $modInstallerMatches) {
        $outLines = [System.Collections.Generic.List[string]]::new()
        $skipSec = $false
        foreach ($ln in ($curGameIni -split "\r?\n")) {
            $tr = $ln.Trim()
            if ($tr -match '^\[([^\]]+)\]$') {
                $skipSec = ($Matches[1] -ieq "ModInstaller")
                if ($skipSec) { continue }
            }
            if (-not $skipSec) { $outLines.Add($ln) }
        }
        while ($outLines.Count -gt 0 -and [string]::IsNullOrWhiteSpace($outLines[$outLines.Count - 1])) {
            $outLines.RemoveAt($outLines.Count - 1)
        }
        if ($outLines.Count -gt 0) { $outLines.Add("") }
        $outLines.Add("[ModInstaller]")
        foreach ($ml in $expectedModLines) { $outLines.Add($ml) }
        [System.IO.File]::WriteAllText($gameIniPath, (($outLines -join "`r`n") + "`r`n"), $utf8NoBom)
        Write-Host "[INFO] Auto-synced [ModInstaller] in Game.ini ($($allModsList.Count) mod(s))." -ForegroundColor Cyan
    }
    if (Test-Path -LiteralPath $p.GusPath) {
        $curGus = [System.IO.File]::ReadAllText($p.GusPath, [System.Text.Encoding]::UTF8) -replace "^\uFEFF", ""
        if ($curGus -match '(?m)^ActiveMods=(.*)$') {
            if ($Matches[1].Trim() -ne $allModsStr) {
                Set-SimpleIniKey -Path $p.GusPath -Section "ServerSettings" -Key "ActiveMods" -Value $allModsStr
                Write-Host "[INFO] Auto-synced ActiveMods in GameUserSettings.ini." -ForegroundColor Cyan
            }
        } else {
            Set-SimpleIniKey -Path $p.GusPath -Section "ServerSettings" -Key "ActiveMods" -Value $allModsStr
            Write-Host "[INFO] Added ActiveMods to GameUserSettings.ini." -ForegroundColor Cyan
        }
    }

    # b) Strict 4-step Pre-Start Mod Gate via shared Mod Vault engine (scripts/sync-mods.ps1)
    $syncModsScript = Join-Path $ScriptDir "sync-mods.ps1"
    if (Test-Path -LiteralPath $syncModsScript) {
        if ($useCacheDeferred) {
            Write-Host "[INFO] Fresh/missing mods ($($missingMods.Count)) - -usecache disabled for this launch (auto-enables once verified)." -ForegroundColor Yellow
        }
        & $syncModsScript -ProfileId $p.ProfileId -SkipModUpdates:$SkipModUpdates -PauseOnError
        if ($LASTEXITCODE -ne 0) {
            try { [void](Write-ProfileMeta -RootDir $RootDir -ProfileId $p.ProfileId -Meta @{ expectedRunning = $false }) } catch { }
            exit 1
        }
    } else {
        Write-Host "[ERROR] scripts/sync-mods.ps1 not found - cannot verify mods!" -ForegroundColor Red
        try { [void](Write-ProfileMeta -RootDir $RootDir -ProfileId $p.ProfileId -Meta @{ expectedRunning = $false }) } catch { }
        Start-Sleep -Seconds 5
        exit 1
    }

    # c) Ensure generous client join/load timeouts in Engine.ini for modded servers (never overwrites custom values)
    if (Test-Path -LiteralPath $p.EnginePath) {
        try {
            $curEng = [System.IO.File]::ReadAllText($p.EnginePath, [System.Text.Encoding]::UTF8) -replace "^\uFEFF", ""
            $addedTimeouts = @()
            if ($curEng -notmatch '(?mi)^\s*InitialConnectTimeout\s*=') {
                Set-SimpleIniKey -Path $p.EnginePath -Section "/script/onlinesubsystemutils.ipnetdriver" -Key "InitialConnectTimeout" -Value "300.0"
                $addedTimeouts += "InitialConnectTimeout=300.0"
            }
            if ($curEng -notmatch '(?mi)^\s*ConnectionTimeout\s*=') {
                Set-SimpleIniKey -Path $p.EnginePath -Section "/script/onlinesubsystemutils.ipnetdriver" -Key "ConnectionTimeout" -Value "180.0"
                $addedTimeouts += "ConnectionTimeout=180.0"
            }
            if ($addedTimeouts.Count -gt 0) {
                Write-Host ("[INFO] Applied modded join timeout defaults to Engine.ini: " + ($addedTimeouts -join ", ")) -ForegroundColor Cyan
            }
        } catch { }
    }

    # All mods passed final verification - strip -automanagedmods so ARK skips its slow 260-char extractor
    if ($seenFlags.ContainsKey("-automanagedmods")) {
        $filteredFlags2 = [System.Collections.Generic.List[string]]::new()
        foreach ($fl in $cliFlagsList) {
            if ($fl -notmatch '^-automanagedmods(=|$)') { $filteredFlags2.Add($fl) }
        }
        $cliFlagsList = $filteredFlags2
        [void]$seenFlags.Remove("-automanagedmods")
        $fullArgList = @("`"$urlArgs`"") + @($cliFlagsList)
        $commandLine = "ShooterGameServer.exe " + ($fullArgList -join " ")
    }
}

Write-Host "============================================================" -ForegroundColor Cyan
Write-Host "Starting ARK Dedicated Server [$($meta.displayName)]" -ForegroundColor Green
Write-Host "------------------------------------------------------------"
Write-Host "  Profile ID   : $($p.ProfileId)"
Write-Host "  Session Name : $session"
Write-Host "  Map          : $mapName"
if ($mapModId) { Write-Host "  Map Mod ID   : $mapModId" }
if ($allModsStr) { Write-Host "  Loaded Mods  : $allModsStr" } else { Write-Host "  Loaded Mods  : none" }
Write-Host "  Ports        : Game UDP $gamePort (+1), Query UDP $queryPort"
if ($enableRcon) { Write-Host "  RCON         : Enabled - TCP $rconPort" } else { Write-Host "  RCON         : Disabled" }
Write-Host "  BattlEye     : $(if ($seenFlags.ContainsKey('-nobattleye')) { 'Disabled (-NoBattlEye)' } else { 'Enabled' })"
if ($meta.clusterEnabled) { Write-Host "  Cluster      : Enabled ($($meta.clusterId) -> $clustersDir)" }
Write-Host "  CLI Flags    : $($cliFlagsList -join ' ')"
if ($adminPw -eq "ChangeMeAdmin123") {
    Write-Host "  [WARNING] Using default ADMIN_PASSWORD - change it in Server Settings." -ForegroundColor Yellow
}
Write-Host "============================================================" -ForegroundColor Cyan

$proc = Start-Process -FilePath $ServerExe -ArgumentList ($fullArgList -join " ") -WorkingDirectory $ServerBin -WindowStyle Normal -PassThru
if ($proc) {
    [System.IO.File]::WriteAllText($p.PidFile, [string]$proc.Id, (New-Object System.Text.UTF8Encoding($false)))
}
exit 0
