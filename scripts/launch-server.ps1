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
    "-usecache"             = @{ enabled = $true; value = "" }
    "-automanagedmods"      = @{ enabled = $true; value = "" }
    "-useallavailablecores" = @{ enabled = $true; value = "" }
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
$legacySharedModsDir = Join-Path $RootDir "server\ShooterGame\Content\Mods"
$missingMods = @()
if ($allModsList.Count -gt 0) {
    $missingMods = @($allModsList | Where-Object {
        -not (Test-ModFullyInstalled -ModsDir $profileModsDir -ModId $_)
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

    # a2) One-time zero-redownload migration from legacy shared server\ShooterGame\Content\Mods into profile ModsDir
    if (-not (Test-Path -LiteralPath $profileModsDir)) {
        New-Item -ItemType Directory -Force -Path $profileModsDir | Out-Null
    }
    foreach ($midMig in $allModsList) {
        if (-not (Test-ModFullyInstalled -ModsDir $profileModsDir -ModId $midMig) -and (Test-ModFullyInstalled -ModsDir $legacySharedModsDir -ModId $midMig)) {
            try {
                $srcModFile = Join-Path $legacySharedModsDir ($midMig + ".mod")
                $dstModFile = Join-Path $profileModsDir ($midMig + ".mod")
                $srcModDir = Join-Path $legacySharedModsDir $midMig
                $dstModDir = Join-Path $profileModsDir $midMig
                if (Test-Path -LiteralPath $srcModFile) {
                    Copy-Item -LiteralPath $srcModFile -Destination $dstModFile -Force -ErrorAction Stop
                }
                if (Test-Path -LiteralPath $srcModDir) {
                    if (-not (Test-Path -LiteralPath $dstModDir)) { New-Item -ItemType Directory -Force -Path $dstModDir | Out-Null }
                    $null = & robocopy.exe $srcModDir $dstModDir /E /NFL /NDL /NJH /NJS /NC /NS /NP /R:2 /W:1 2>&1
                    if ($LASTEXITCODE -ge 8) { throw "robocopy exited with code $LASTEXITCODE" }
                }
                Write-Host "[MIGRATE] Copied mod $midMig from legacy shared server/Mods into profile '$($p.ProfileId)'." -ForegroundColor Cyan
            } catch {
                Write-Host "[WARNING] Could not migrate mod $midMig from legacy shared Mods folder: $($_.Exception.Message)" -ForegroundColor Yellow
            }
        }
    }
    $missingMods = @($allModsList | Where-Object {
        -not (Test-ModFullyInstalled -ModsDir $profileModsDir -ModId $_)
    })

    # b) Strict 4-step Pre-Start Mod Gate (runs on EVERY start with configured mods):
    #    1. Check -> 2. Install & Extract -> 3. Re-Check (+ clean recovery pass) -> 4. Launch Gate
    $rootSteamCmdDir = Join-Path $RootDir "steamcmd"
    $rootSteamCmdExe = Join-Path $rootSteamCmdDir "steamcmd.exe"
    $tpSteamCmdDir = Join-Path $RootDir "server\Engine\Binaries\ThirdParty\SteamCMD\Win64"
    $tpSteamCmdExe = Join-Path $tpSteamCmdDir "steamcmd.exe"
    $workshopRootDir = $p.WorkshopCacheDir
    $modLog = Join-Path $p.LogsDir "mod-download.log"

    $okInitial = @($allModsList | Where-Object { Test-ModFullyInstalled -ModsDir $profileModsDir -ModId $_ })
    Write-Host ("[MOD CHECK] Step 1/4: {0}/{1} configured mod(s) verified in profile ModsDir (.mod + extracted assets)." -f $okInitial.Count, $allModsList.Count) -ForegroundColor Cyan

    $modsToSync = [System.Collections.Generic.List[string]]::new()
    foreach ($mid in $missingMods) {
        if (-not $modsToSync.Contains($mid)) { $modsToSync.Add($mid) }
    }
    if (-not $SkipModUpdates -and (Test-Path -LiteralPath $p.UpdateCache)) {
        try {
            $ucRaw = ([System.IO.File]::ReadAllText($p.UpdateCache, [System.Text.Encoding]::UTF8)) -replace "^\uFEFF", ""
            $ucObj = $ucRaw | ConvertFrom-Json
            if ($ucObj -and $ucObj.mods) {
                foreach ($um in @($ucObj.mods)) {
                    $uid = [string]$um.id
                    $isMiss = if ($null -ne $um.PSObject.Properties["missingLocal"]) { [bool]$um.missingLocal } else { $false }
                    if ($uid -and ($allModsList -contains $uid) -and [bool]$um.updateAvailable -and -not $isMiss) {
                        if (-not $modsToSync.Contains($uid)) { $modsToSync.Add($uid) }
                    }
                }
            }
        } catch { }
    }

    if ($modsToSync.Count -gt 0) {
        if (-not (Test-Path -LiteralPath $rootSteamCmdExe) -and -not (Test-Path -LiteralPath $tpSteamCmdExe)) {
            Write-Host "[INFO] Downloading SteamCMD..." -ForegroundColor Cyan
            $zipTmp = Join-Path $RootDir "steamcmd.zip"
            New-Item -ItemType Directory -Force -Path $rootSteamCmdDir | Out-Null
            Invoke-WebRequest -Uri "https://steamcdn-a.akamaihd.net/client/installer/steamcmd.zip" -OutFile $zipTmp -UseBasicParsing
            Expand-Archive -Path $zipTmp -DestinationPath $rootSteamCmdDir -Force
            Remove-Item -LiteralPath $zipTmp -Force -ErrorAction SilentlyContinue
        }
        $activeSteamCmdDir = if (Test-Path -LiteralPath $rootSteamCmdExe) { $rootSteamCmdDir } else { $tpSteamCmdDir }
        $activeSteamCmdExe = if (Test-Path -LiteralPath $rootSteamCmdExe) { $rootSteamCmdExe } else { $tpSteamCmdExe }
        $activeSteamClient = Join-Path $activeSteamCmdDir "steamclient64.dll"
        if ((Test-Path -LiteralPath $activeSteamCmdExe) -and -not (Test-Path -LiteralPath $activeSteamClient)) {
            Write-Host "[INFO] Bootstrapping SteamCMD (first-time self-update)..." -ForegroundColor Cyan
            & $activeSteamCmdExe +quit
        }

        if (-not (Test-Path -LiteralPath $workshopRootDir)) {
            New-Item -ItemType Directory -Force -Path $workshopRootDir | Out-Null
        }

        if ($useCacheDeferred) {
            Write-Host "[INFO] Fresh/missing mods ($($missingMods.Count)) - -usecache disabled for this launch (auto-enables once verified)." -ForegroundColor Yellow
        }
        if (Test-Path -LiteralPath $activeSteamCmdExe) {
            if (-not (Test-Path -LiteralPath $p.LogsDir)) {
                New-Item -ItemType Directory -Force -Path $p.LogsDir | Out-Null
            }
            $consoleLogPath = Join-Path $activeSteamCmdDir "logs\console_log.txt"
            $workshopDir = Join-Path $workshopRootDir "steamapps\workshop"
            $activeWorkshopDirFallback = Join-Path $activeSteamCmdDir "steamapps\workshop"
            $allLogText = [System.Text.StringBuilder]::new()

            function Find-WorkshopModSourceDir {
                param([string]$ModId)
                foreach ($cDir in @(
                    (Join-Path $workshopRootDir ("steamapps\workshop\content\346110\" + $ModId)),
                    (Join-Path $activeSteamCmdDir ("steamapps\workshop\content\346110\" + $ModId)),
                    (Join-Path $tpSteamCmdDir ("steamapps\workshop\content\346110\" + $ModId))
                )) {
                    if (Test-Path -LiteralPath $cDir) {
                        try {
                            if (@(Get-ChildItem -LiteralPath $cDir -Force -ErrorAction SilentlyContinue).Count -gt 0) {
                                return $cDir
                            }
                        } catch { }
                    }
                }
                return $null
            }

            function Test-WorkshopModDownloaded {
                param([string]$ModId)
                return ($null -ne (Find-WorkshopModSourceDir -ModId $ModId))
            }

            function Invoke-SteamCmdWorkshopDownload {
                param(
                    [string[]]$ModIds,
                    [switch]$Validate,
                    [string]$Label = "batch"
                )
                $startOffset = 0L
                if (Test-Path -LiteralPath $consoleLogPath) {
                    try { $startOffset = (Get-Item -LiteralPath $consoleLogPath).Length } catch { $startOffset = 0L }
                }
                $scArgs = [System.Collections.Generic.List[string]]::new()
                $scArgs.Add("+force_install_dir")
                $scArgs.Add('"' + $workshopRootDir + '"')
                $scArgs.Add("+login")
                $scArgs.Add("anonymous")
                foreach ($mid in $ModIds) {
                    $scArgs.Add("+workshop_download_item")
                    $scArgs.Add("346110")
                    $scArgs.Add($mid)
                    if ($Validate) { $scArgs.Add("validate") }
                }
                $scArgs.Add("+quit")

                $doneIds = @{}
                $scExit = $null
                $finalText = ""
                try {
                    $scProc = Start-Process -FilePath $activeSteamCmdExe -ArgumentList ($scArgs -join " ") -WorkingDirectory $activeSteamCmdDir -NoNewWindow -PassThru
                    $null = $scProc.Handle
                    $lastMb = -1.0
                    $lastMod = ""
                    $lastBeat = Get-Date
                    $curId = $ModIds[0]
                    while (-not $scProc.HasExited) {
                        Start-Sleep -Seconds 5
                        if ($scProc.HasExited) { break }
                        $newText = ""
                        if (Test-Path -LiteralPath $consoleLogPath) {
                            try {
                                $fs = [System.IO.File]::Open($consoleLogPath, [System.IO.FileMode]::Open, [System.IO.FileAccess]::Read, [System.IO.FileShare]::ReadWrite)
                                try {
                                    if ($fs.Length -lt $startOffset) { $startOffset = 0L }
                                    if ($fs.Length -gt $startOffset) {
                                        $fs.Seek($startOffset, [System.IO.SeekOrigin]::Begin) | Out-Null
                                        $sr = New-Object System.IO.StreamReader($fs, [System.Text.Encoding]::UTF8)
                                        $newText = $sr.ReadToEnd()
                                        $sr.Dispose()
                                    }
                                } finally {
                                    $fs.Dispose()
                                }
                            } catch { }
                        }
                        if ($newText) {
                            $dlMatches = [regex]::Matches($newText, 'Downloading item (\d+)')
                            if ($dlMatches.Count -gt 0) {
                                $curId = $dlMatches[$dlMatches.Count - 1].Groups[1].Value
                            }
                            foreach ($sm in [regex]::Matches($newText, 'Success\. Downloaded item (\d+)')) {
                                $doneIds[$sm.Groups[1].Value] = $true
                            }
                        }
                        $totalBytes = 0L
                        $wsScanDir = if (Test-Path -LiteralPath $workshopDir) { $workshopDir } elseif (Test-Path -LiteralPath $activeWorkshopDirFallback) { $activeWorkshopDirFallback } else { $null }
                        if ($wsScanDir) {
                            try {
                                $wsFiles = Get-ChildItem -LiteralPath $wsScanDir -Recurse -File -ErrorAction SilentlyContinue
                                foreach ($wf in $wsFiles) { $totalBytes += $wf.Length }
                            } catch { }
                        }
                        $mb = [math]::Round($totalBytes / 1MB, 1)
                        $elapsedBeat = ((Get-Date) - $lastBeat).TotalSeconds
                        if ($mb -ne $lastMb -or $curId -ne $lastMod -or $elapsedBeat -ge 15) {
                            Write-Host ("[PROGRESS] [{0}] Mod {1} ({2}/{3} done) - {4} MB downloaded so far..." -f $Label, $curId, $doneIds.Count, $ModIds.Count, $mb) -ForegroundColor DarkCyan
                            $lastMb = $mb
                            $lastMod = $curId
                            $lastBeat = Get-Date
                        }
                    }
                    $scProc.WaitForExit()
                    if (Test-Path -LiteralPath $consoleLogPath) {
                        try {
                            $fs2 = [System.IO.File]::Open($consoleLogPath, [System.IO.FileMode]::Open, [System.IO.FileAccess]::Read, [System.IO.FileShare]::ReadWrite)
                            try {
                                if ($fs2.Length -lt $startOffset) { $startOffset = 0L }
                                if ($fs2.Length -gt $startOffset) {
                                    $fs2.Seek($startOffset, [System.IO.SeekOrigin]::Begin) | Out-Null
                                    $sr2 = New-Object System.IO.StreamReader($fs2, [System.Text.Encoding]::UTF8)
                                    $finalText = $sr2.ReadToEnd()
                                    $sr2.Dispose()
                                }
                            } finally {
                                $fs2.Dispose()
                            }
                        } catch { }
                    }
                    if ($finalText) {
                        foreach ($sm in [regex]::Matches($finalText, 'Success\. Downloaded item (\d+)')) {
                            $doneIds[$sm.Groups[1].Value] = $true
                        }
                        [void]$allLogText.AppendLine("=== [$Label] $(Get-Date -Format 'yyyy-MM-dd HH:mm:ss') ===")
                        [void]$allLogText.AppendLine($finalText)
                    }
                    $scExit = $scProc.ExitCode
                } catch {
                    [void]$allLogText.AppendLine("=== [$Label ERROR] $($_.Exception.Message) ===")
                    Write-Host "[WARNING] SteamCMD [$Label] error: $($_.Exception.Message)" -ForegroundColor Yellow
                }
                return @{
                    exitCode     = $scExit
                    succeededIds = $doneIds
                    logText      = $finalText
                }
            }

            Write-Host ("[MOD INSTALL] Step 2/4: Installing/updating {0} mod(s)..." -f $modsToSync.Count) -ForegroundColor Cyan

            $modsUpdateFlagged = @{}
            if (-not $SkipModUpdates -and (Test-Path -LiteralPath $p.UpdateCache)) {
                try {
                    $ucRaw2 = ([System.IO.File]::ReadAllText($p.UpdateCache, [System.Text.Encoding]::UTF8)) -replace "^\uFEFF", ""
                    $ucObj2 = $ucRaw2 | ConvertFrom-Json
                    if ($ucObj2 -and $ucObj2.mods) {
                        foreach ($um2 in @($ucObj2.mods)) {
                            $uid2 = [string]$um2.id
                            $isMiss2 = if ($null -ne $um2.PSObject.Properties["missingLocal"]) { [bool]$um2.missingLocal } else { $false }
                            if ($uid2 -and [bool]$um2.updateAvailable -and -not $isMiss2) {
                                $modsUpdateFlagged[$uid2] = $true
                            }
                        }
                    }
                } catch { }
            }

            $modsToDownload = @($modsToSync | Where-Object {
                $modsUpdateFlagged.ContainsKey($_) -or (-not (Test-WorkshopModDownloaded -ModId $_))
            })
            $modsCachedOnly = @($modsToSync | Where-Object { $modsToDownload -notcontains $_ })

            if ($modsCachedOnly.Count -gt 0) {
                Write-Host "[INFO] $($modsCachedOnly.Count) mod(s) already cached in Workshop folder - skipping SteamCMD download & extracting directly: $($modsCachedOnly -join ', ')" -ForegroundColor Cyan
            }

            $allSucceeded = @{}
            if ($modsToDownload.Count -gt 0) {
                Write-Host "[INFO] Downloading $($modsToDownload.Count) Workshop mod(s): $($modsToDownload -join ', ')..." -ForegroundColor Cyan
                Write-Host "       Log: $modLog"
                $batchRes = Invoke-SteamCmdWorkshopDownload -ModIds @($modsToDownload) -Label "batch"
                foreach ($k in $batchRes.succeededIds.Keys) { $allSucceeded[$k] = $true }

                $failedMods = @($modsToDownload | Where-Object {
                    (-not $allSucceeded.ContainsKey($_)) -or (-not (Test-WorkshopModDownloaded -ModId $_))
                })
                if ($failedMods.Count -gt 0) {
                    Write-Host "[WARNING] $($failedMods.Count) mod(s) did not finish in batch (common SteamCMD timeout): $($failedMods -join ', ')" -ForegroundColor Yellow
                    foreach ($mid in $failedMods) {
                        $modOk = $false
                        for ($attempt = 1; $attempt -le 3; $attempt++) {
                            Write-Host ("[RETRY] Downloading mod {0} individually (attempt {1}/3)..." -f $mid, $attempt) -ForegroundColor Yellow
                            Start-Sleep -Seconds 3
                            $rRes = Invoke-SteamCmdWorkshopDownload -ModIds @($mid) -Validate -Label "retry $mid #$attempt"
                            if ($rRes.succeededIds.ContainsKey($mid) -and (Test-WorkshopModDownloaded -ModId $mid)) {
                                $allSucceeded[$mid] = $true
                                $modOk = $true
                                Write-Host "[OK] Mod $mid downloaded on retry #$attempt!" -ForegroundColor Green
                                break
                            }
                            if ($attempt -lt 3) {
                                Write-Host "[WARNING] Retry #$attempt for mod $mid did not complete (exit $($rRes.exitCode)). Retrying..." -ForegroundColor Yellow
                            }
                        }
                        if (-not $modOk) {
                            Write-Host "[WARNING] Mod $mid failed after 3 individual retries." -ForegroundColor Yellow
                        }
                    }
                } else {
                    Write-Host "[OK] SteamCMD batch download finished for all $($modsToDownload.Count) mod(s)." -ForegroundColor Green
                }
            } else {
                Write-Host "[OK] All $($modsToSync.Count) mod(s) already cached in SteamCMD Workshop folder - no download needed." -ForegroundColor Green
            }

            # Extract each synced mod using long-path (\\?\) extractor
            if (Get-Command Invoke-ExtractArkMod -ErrorAction SilentlyContinue) {
                $idx = 0
                foreach ($mid in $modsToSync) {
                    $idx++
                    $wsModDir = Find-WorkshopModSourceDir -ModId $mid
                    if (-not $wsModDir) {
                        Write-Host "[WARNING] Workshop folder not found for mod $mid - skipping extraction." -ForegroundColor Yellow
                        continue
                    }
                    Write-Host ("[INFO] Extracting mod {0} ({1}/{2}) with long-path support..." -f $mid, $idx, $modsToSync.Count) -ForegroundColor Cyan
                    $sw = [System.Diagnostics.Stopwatch]::StartNew()
                    $extRes = Invoke-ExtractArkMod -WorkshopModDir $wsModDir -ModsOutputDir $profileModsDir -ModId $mid
                    $sw.Stop()
                    if ($extRes -and $extRes.Ok) {
                        $totalFiles = $extRes.ExtractedFiles + $extRes.CopiedFiles + $extRes.SkippedFiles
                        $extMb = [math]::Round($extRes.TotalBytes / 1MB, 1)
                        $sec = [math]::Round($sw.Elapsed.TotalSeconds, 1)
                        if ($extRes.SkippedFiles -gt 0) {
                            Write-Host ("[OK] Extracted mod {0} ({1} files, {2} reused, {3} MB in {4}s) -> {0}.mod" -f $mid, $totalFiles, $extRes.SkippedFiles, $extMb, $sec) -ForegroundColor Green
                        } else {
                            Write-Host ("[OK] Extracted mod {0} ({1} files, {2} MB in {3}s) -> {0}.mod" -f $mid, $totalFiles, $extMb, $sec) -ForegroundColor Green
                        }
                    } else {
                        $errMsg = if ($extRes) { $extRes.Error } else { "Unknown error" }
                        Write-Host ("[WARNING] Failed to extract mod {0}: {1}" -f $mid, $errMsg) -ForegroundColor Yellow
                    }
                }
            }

            # Step 3: Mandatory Post-Install Re-Check (+ 1 clean validate & re-extract recovery pass)
            Write-Host "[MOD RE-CHECK] Step 3/4: Re-verifying all $($allModsList.Count) configured mod(s)..." -ForegroundColor Cyan
            $failedAfterPass1 = @($allModsList | Where-Object { -not (Test-ModFullyInstalled -ModsDir $profileModsDir -ModId $_) })
            if ($failedAfterPass1.Count -gt 0) {
                Write-Host "[MOD RE-CHECK] $($failedAfterPass1.Count) mod(s) failed verification ($($failedAfterPass1 -join ', ')) - running clean validate & re-extract recovery pass..." -ForegroundColor Yellow
                foreach ($fmid in $failedAfterPass1) {
                    $recDlOk = $false
                    for ($rTry = 1; $rTry -le 2; $rTry++) {
                        Write-Host ("[RECOVERY] Force-validating mod {0} (attempt {1}/2)..." -f $fmid, $rTry) -ForegroundColor Yellow
                        $recRes = Invoke-SteamCmdWorkshopDownload -ModIds @($fmid) -Validate -Label "recovery $fmid #$rTry"
                        if ($recRes.succeededIds.ContainsKey($fmid) -and (Test-WorkshopModDownloaded -ModId $fmid)) {
                            $recDlOk = $true
                            break
                        }
                        Start-Sleep -Seconds 3
                    }
                    if ($recDlOk -and (Get-Command Invoke-ExtractArkMod -ErrorAction SilentlyContinue)) {
                        $wsRec = Find-WorkshopModSourceDir -ModId $fmid
                        if ($wsRec) {
                            Write-Host "[RECOVERY] Re-extracting mod $fmid with long-path support..." -ForegroundColor Cyan
                            $null = Invoke-ExtractArkMod -WorkshopModDir $wsRec -ModsOutputDir $profileModsDir -ModId $fmid
                        }
                    }
                }
            }

            if ($allLogText.Length -gt 0) {
                [System.IO.File]::WriteAllText($modLog, $allLogText.ToString(), $utf8NoBom)
            }
        } else {
            Write-Host "[ERROR] steamcmd.exe not found at $activeSteamCmdExe - cannot install missing mods." -ForegroundColor Red
        }
    }

    # Step 4: Strict Launch Gate — NEVER start ShooterGameServer.exe if any mod is incomplete
    $stillNotReady = @($allModsList | Where-Object { -not (Test-ModFullyInstalled -ModsDir $profileModsDir -ModId $_) })
    if ($stillNotReady.Count -gt 0) {
        Write-Host ""
        Write-Host "============================================================" -ForegroundColor Red
        Write-Host "  [BLOCKED] SERVER START ABORTED - MODS NOT READY" -ForegroundColor Red
        Write-Host "============================================================" -ForegroundColor Red
        Write-Host "  The following $($stillNotReady.Count) mod(s) failed final verification:" -ForegroundColor Red
        foreach ($badId in $stillNotReady) {
            $mFile = Join-Path $profileModsDir ($badId + ".mod")
            $mDir = Join-Path $profileModsDir $badId
            $hasFile = (Test-Path -LiteralPath $mFile) -and ((Get-Item -LiteralPath $mFile -Force -ErrorAction SilentlyContinue).Length -gt 0)
            $hasDir = (Test-Path -LiteralPath $mDir) -and (@(Get-ChildItem -LiteralPath $mDir -Force -ErrorAction SilentlyContinue).Count -gt 0)
            $why = if (-not $hasFile -and -not $hasDir) { "missing .mod file & extracted folder" } elseif (-not $hasFile) { "missing or empty .mod file" } else { "missing or empty extracted folder" }
            Write-Host "    - Mod $badId ($why)" -ForegroundColor Yellow
        }
        Write-Host ""
        Write-Host "  Starting without all mods can corrupt your world or wipe modded structures/beds." -ForegroundColor Yellow
        Write-Host "  Check log: $modLog" -ForegroundColor Gray
        Write-Host "============================================================" -ForegroundColor Red

        try { [void](Write-ProfileMeta -RootDir $RootDir -ProfileId $p.ProfileId -Meta @{ expectedRunning = $false }) } catch { }
        try {
            Write-ManagerActivityLog -RootDir $RootDir -Category "server" -Level "error" -ProfileId $p.ProfileId -Action "Mod Install Gate Blocked Start" -Detail ("Blocked start: incomplete mod(s): " + ($stillNotReady -join ", ") + ". See mod-download.log.")
        } catch { }
        Start-Sleep -Seconds 5
        exit 1
    }

    # All mods passed final verification — strip -automanagedmods so ARK skips its slow 260-char extractor
    Write-Host ("[OK] Step 4/4: Mod Re-Check PASSED ({0}/{0} mod(s) verified: .mod + extracted assets). Starting ARK server!" -f $allModsList.Count) -ForegroundColor Green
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
