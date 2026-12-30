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

# Detect missing local mod files so -usecache is automatically deferred on fresh installs
$sharedModsDir = Join-Path $RootDir "server\ShooterGame\Content\Mods"
$missingMods = @()
if ($allModsList.Count -gt 0) {
    $missingMods = @($allModsList | Where-Object {
        $info = Get-LocalModMarkerInfo -ModsDir $sharedModsDir -ModId $_
        (-not $info.installed) -or (-not $info.hasModFile)
    })
}
$useCacheDeferred = $false
if ($missingMods.Count -gt 0 -and $seenFlags.ContainsKey("-automanagedmods") -and $seenFlags.ContainsKey("-usecache")) {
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

    # b) Ensure ThirdParty\SteamCMD\Win64\steamcmd.exe exists and is bootstrapped when -automanagedmods is active
    if ($seenFlags.ContainsKey("-automanagedmods")) {
        $rootSteamCmdDir = Join-Path $RootDir "steamcmd"
        $rootSteamCmdExe = Join-Path $rootSteamCmdDir "steamcmd.exe"
        $tpSteamCmdDir = Join-Path $RootDir "server\Engine\Binaries\ThirdParty\SteamCMD\Win64"
        $tpSteamCmdExe = Join-Path $tpSteamCmdDir "steamcmd.exe"
        $tpSteamClient = Join-Path $tpSteamCmdDir "steamclient64.dll"

        if (-not (Test-Path -LiteralPath $tpSteamCmdExe)) {
            if (-not (Test-Path -LiteralPath $rootSteamCmdExe)) {
                Write-Host "[INFO] Downloading SteamCMD..." -ForegroundColor Cyan
                $zipTmp = Join-Path $RootDir "steamcmd.zip"
                New-Item -ItemType Directory -Force -Path $rootSteamCmdDir | Out-Null
                Invoke-WebRequest -Uri "https://steamcdn-a.akamaihd.net/client/installer/steamcmd.zip" -OutFile $zipTmp -UseBasicParsing
                Expand-Archive -Path $zipTmp -DestinationPath $rootSteamCmdDir -Force
                Remove-Item -LiteralPath $zipTmp -Force -ErrorAction SilentlyContinue
            }
            if (Test-Path -LiteralPath $rootSteamCmdExe) {
                New-Item -ItemType Directory -Force -Path $tpSteamCmdDir | Out-Null
                Copy-Item -LiteralPath $rootSteamCmdExe -Destination $tpSteamCmdExe -Force
                Write-Host "[INFO] Copied steamcmd.exe into server\Engine\Binaries\ThirdParty\SteamCMD\Win64." -ForegroundColor Cyan
            }
        }
        if ((Test-Path -LiteralPath $tpSteamCmdExe) -and -not (Test-Path -LiteralPath $tpSteamClient)) {
            Write-Host "[INFO] Bootstrapping ARK's internal SteamCMD (first-time self-update)..." -ForegroundColor Cyan
            & $tpSteamCmdExe +quit
        }

        # c) Defer -usecache on fresh installs, pre-download missing/outdated mods via SteamCMD,
        #    and unpack with long-path support (bypasses ARK's 260-char MAX_PATH bug).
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
            if ($useCacheDeferred) {
                Write-Host "[INFO] Fresh install ($($missingMods.Count) mod(s) missing locally) - -usecache is disabled for first launch and will auto-enable on your next launch." -ForegroundColor Yellow
            }
            if (Test-Path -LiteralPath $tpSteamCmdExe) {
                if (-not (Test-Path -LiteralPath $p.LogsDir)) {
                    New-Item -ItemType Directory -Force -Path $p.LogsDir | Out-Null
                }
                $modLog = Join-Path $p.LogsDir "mod-download.log"
                $consoleLogPath = Join-Path $tpSteamCmdDir "logs\console_log.txt"
                $workshopDir = Join-Path $tpSteamCmdDir "steamapps\workshop"
                $allLogText = [System.Text.StringBuilder]::new()

                function Test-WorkshopModDownloaded {
                    param([string]$ModId)
                    $wsDir = Join-Path $tpSteamCmdDir ("steamapps\workshop\content\346110\" + $ModId)
                    if (-not (Test-Path -LiteralPath $wsDir)) { return $false }
                    try {
                        return (@(Get-ChildItem -LiteralPath $wsDir -Force -ErrorAction SilentlyContinue).Count -gt 0)
                    } catch {
                        return $false
                    }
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
                        $scProc = Start-Process -FilePath $tpSteamCmdExe -ArgumentList ($scArgs -join " ") -WorkingDirectory $tpSteamCmdDir -NoNewWindow -PassThru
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
                            if (Test-Path -LiteralPath $workshopDir) {
                                try {
                                    $wsFiles = Get-ChildItem -LiteralPath $workshopDir -Recurse -File -ErrorAction SilentlyContinue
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

                # Pass 1: Partition mods — skip SteamCMD completely when Workshop cache already exists & no update is flagged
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

                    # Pass 2: Retry any timed-out / dropped mods individually (up to 3 attempts each)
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
                                Write-Host "[WARNING] Mod $mid failed after 3 individual retries. Check $modLog (ARK's -automanagedmods will try once more on boot)." -ForegroundColor Yellow
                            }
                        }
                    } else {
                        Write-Host "[OK] SteamCMD batch download finished for all $($modsToDownload.Count) mod(s)." -ForegroundColor Green
                    }
                } else {
                    Write-Host "[OK] All $($modsToSync.Count) mod(s) already cached in SteamCMD Workshop folder - no download needed." -ForegroundColor Green
                }

                if ($allLogText.Length -gt 0) {
                    [System.IO.File]::WriteAllText($modLog, $allLogText.ToString(), $utf8NoBom)
                }

                # Extract each synced mod using long-path (\\?\) extractor
                if (Get-Command Invoke-ExtractArkMod -ErrorAction SilentlyContinue) {
                    $idx = 0
                    foreach ($mid in $modsToSync) {
                        $idx++
                        $wsModDir = Join-Path $tpSteamCmdDir ("steamapps\workshop\content\346110\" + $mid)
                        if (-not (Test-WorkshopModDownloaded -ModId $mid)) {
                            Write-Host "[WARNING] Workshop folder not found for mod $mid ($wsModDir) - skipping extraction." -ForegroundColor Yellow
                            continue
                        }
                        Write-Host ("[INFO] Extracting mod {0} ({1}/{2}) with long-path support..." -f $mid, $idx, $modsToSync.Count) -ForegroundColor Cyan
                        $sw = [System.Diagnostics.Stopwatch]::StartNew()
                        $extRes = Invoke-ExtractArkMod -WorkshopModDir $wsModDir -ModsOutputDir $sharedModsDir -ModId $mid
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
            } else {
                Write-Host "[WARNING] steamcmd.exe not found at $tpSteamCmdExe - cannot pre-download missing mods." -ForegroundColor Yellow
            }
        }

        # Bypass ARK's built-in 260-char path-limited extractor when every mod has a valid .mod file extracted cleanly
        $stillMissing = @($allModsList | Where-Object {
            $mInfo = Get-LocalModMarkerInfo -ModsDir $sharedModsDir -ModId $_
            -not $mInfo.hasModFile
        })
        if ($stillMissing.Count -eq 0 -and $seenFlags.ContainsKey("-automanagedmods")) {
            $filteredFlags2 = [System.Collections.Generic.List[string]]::new()
            foreach ($fl in $cliFlagsList) {
                if ($fl -notmatch '^-automanagedmods(=|$)') { $filteredFlags2.Add($fl) }
            }
            $cliFlagsList = $filteredFlags2
            [void]$seenFlags.Remove("-automanagedmods")
            $fullArgList = @("`"$urlArgs`"") + @($cliFlagsList)
            $commandLine = "ShooterGameServer.exe " + ($fullArgList -join " ")
            Write-Host "[INFO] All $($allModsList.Count) mod(s) verified & extracted locally - bypassing ARK's built-in 260-char path-limited extractor." -ForegroundColor Green
        } elseif ($stillMissing.Count -gt 0) {
            Write-Host "[WARNING] $($stillMissing.Count) mod(s) still missing .mod file ($($stillMissing -join ', ')). Starting without structure mods (e.g. S+) can permanently remove modded structures/beds if ARK loads the world before finishing mod extraction!" -ForegroundColor Red
        }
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
