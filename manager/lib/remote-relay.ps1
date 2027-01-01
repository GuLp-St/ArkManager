# ArkManager Remote Phone Web Manager Relay Module
# Dot-sourced by manager/server.ps1 after Write-MgrLog, profiles.ps1, and monitoring.ps1 are loaded.

$script:RemoteControlPath       = Join-Path $ScriptDir "remote-control.json"
$script:RemoteLastBeaconAt      = (Get-Date).AddMinutes(-5)
$script:RemoteLastSnapshotAt    = (Get-Date).AddMinutes(-5)
$script:RemoteAdminActive       = $false
$script:RemoteLastStatus        = "off"
$script:RemoteLastError         = $null
$script:RemoteLastLogStamp      = ""
$script:RemoteModVaultCache     = $null
$script:RemoteModVaultCacheAt   = (Get-Date).AddMinutes(-10)
$script:RemoteCloudBackupsCache = @{}
$script:RemoteCloudBackupsCacheAt = @{}
$script:RemotePendingResults    = [System.Collections.Generic.List[object]]::new()

function Get-CachedModVaultForRemote {
    param([switch]$Force)
    if (-not (Get-Command -Name "Get-ModVaultStorageReport" -ErrorAction SilentlyContinue)) {
        return $null
    }
    $now = Get-Date
    if (-not $Force -and $null -ne $script:RemoteModVaultCache -and (($now - $script:RemoteModVaultCacheAt).TotalSeconds -lt 90)) {
        return $script:RemoteModVaultCache
    }
    try {
        $rep = Get-ModVaultStorageReport -RootDir $RootDir
        $script:RemoteModVaultCache = $rep
        $script:RemoteModVaultCacheAt = $now
        return $rep
    } catch {
        return $script:RemoteModVaultCache
    }
}

function Get-CachedCloudBackupsForRemote {
    param(
        [string]$ProfileId,
        [hashtable]$CloudConfig,
        [switch]$Force
    )
    if ($null -eq $CloudConfig -or -not $CloudConfig.enabled) { return @() }
    if (-not (Get-Command -Name "Get-CloudProfileBackups" -ErrorAction SilentlyContinue)) { return @() }
    $now = Get-Date
    $lastAt = if ($script:RemoteCloudBackupsCacheAt.ContainsKey($ProfileId)) { $script:RemoteCloudBackupsCacheAt[$ProfileId] } else { $now.AddMinutes(-10) }
    if (-not $Force -and $script:RemoteCloudBackupsCache.ContainsKey($ProfileId) -and (($now - $lastAt).TotalSeconds -lt 90)) {
        return @($script:RemoteCloudBackupsCache[$ProfileId])
    }
    try {
        $cList = @(Get-CloudProfileBackups -Config $CloudConfig -ProfileId $ProfileId | Select-Object -First 30)
        $idxMap = @{}
        if (Get-Command -Name "Get-CloudBackupsIndex" -ErrorAction SilentlyContinue) {
            try {
                $idxObj = Get-CloudBackupsIndex -Config $CloudConfig -ProfileId $ProfileId
                if ($idxObj -and $idxObj.items) {
                    foreach ($prop in $idxObj.items.PSObject.Properties) {
                        $idxMap[$prop.Name] = $prop.Value
                    }
                }
            } catch { }
        }
        $out = [System.Collections.Generic.List[object]]::new()
        foreach ($cb in $cList) {
            $incObj = $null
            if ($idxMap.ContainsKey($cb.name) -and $idxMap[$cb.name] -and $idxMap[$cb.name].includes) {
                $incObj = $idxMap[$cb.name].includes
            }
            $out.Add(@{
                name         = [string]$cb.name
                sizeMB       = [double]$cb.sizeMB
                lastModified = [string]$cb.lastModified
                includes     = $incObj
            })
        }
        $arr = @($out)
        $script:RemoteCloudBackupsCache[$ProfileId] = $arr
        $script:RemoteCloudBackupsCacheAt[$ProfileId] = $now
        return $arr
    } catch {
        if ($script:RemoteCloudBackupsCache.ContainsKey($ProfileId)) {
            return @($script:RemoteCloudBackupsCache[$ProfileId])
        }
        return @()
    }
}

function Get-ManagerLogFileStamp {
    param([string]$RootDir)
    try {
        if (-not (Get-Command -Name "Get-ManagerActivityLogPath" -ErrorAction SilentlyContinue)) {
            return "none"
        }
        $logPath = Get-ManagerActivityLogPath -RootDir $RootDir
        if (-not $logPath -or -not (Test-Path -LiteralPath $logPath)) {
            return "empty"
        }
        $fi = Get-Item -LiteralPath $logPath -ErrorAction Stop
        return ("{0}:{1}" -f $fi.LastWriteTimeUtc.Ticks, $fi.Length)
    } catch {
        return "err"
    }
}

function New-RandomRemoteKey {
    $chars = "abcdefghijkmnpqrstuvwxyzABCDEFGHJKLMNPQRSTUVWXYZ23456789"
    $bytes = New-Object byte[] 28
    $rng = [System.Security.Cryptography.RNGCryptoServiceProvider]::new()
    try { $rng.GetBytes($bytes) } finally { $rng.Dispose() }
    $sb = New-Object System.Text.StringBuilder
    [void]$sb.Append("arkm_")
    foreach ($b in $bytes) {
        [void]$sb.Append($chars[$b % $chars.Length])
    }
    return $sb.ToString()
}

function Read-RemoteControlSettings {
    $bakedPortalUrl = "https://arkmanager-vercel-portal.vercel.app"
    $defaults = @{
        enabled   = $false
        portalUrl = $bakedPortalUrl
        remoteKey = ""
        hostLabel = if ($env:COMPUTERNAME) { [string]$env:COMPUTERNAME } else { "ARK Host" }
    }
    if (-not (Test-Path -LiteralPath $script:RemoteControlPath)) {
        return $defaults
    }
    try {
        $raw = ([System.IO.File]::ReadAllText($script:RemoteControlPath, [System.Text.Encoding]::UTF8)) -replace "^\uFEFF", ""
        if ([string]::IsNullOrWhiteSpace($raw)) { return $defaults }
        $obj = $raw | ConvertFrom-Json
        if ($null -ne $obj.PSObject.Properties["enabled"]) { $defaults.enabled = [bool]$obj.enabled }
        $defaults.portalUrl = $bakedPortalUrl
        if ($null -ne $obj.PSObject.Properties["remoteKey"]) { $defaults.remoteKey = ([string]$obj.remoteKey).Trim() }
        if ($obj.hostLabel) { $defaults.hostLabel = ([string]$obj.hostLabel).Trim() }
    } catch { }
    return $defaults
}

function Write-RemoteControlSettings {
    param([hashtable]$Settings)
    Write-TextNoBom -Path $script:RemoteControlPath -Content (($Settings | ConvertTo-Json -Depth 4) + "`r`n")
}

function Build-RemoteHostSnapshot {
    param([switch]$IncludeFullLogs)
    $savedCtx = $script:CurrentProfileId
    $profilesList = [System.Collections.Generic.List[object]]::new()
    $os = $null
    $diskFreeGB = 0
    $cloudCfg = $null
    $cloudEnabled = $false
    try {
        $os = Get-CimInstance Win32_OperatingSystem -ErrorAction SilentlyContinue
        $drive = (Split-Path -Qualifier $RootDir).TrimEnd(':')
        $psDrv = Get-PSDrive -Name $drive -ErrorAction SilentlyContinue
        if ($psDrv) { $diskFreeGB = [math]::Round($psDrv.Free / 1GB, 1) }
    } catch { }
    try {
        if (Get-Command -Name "Read-CloudStorageConfig" -ErrorAction SilentlyContinue) {
            $cloudCfg = Read-CloudStorageConfig -RootDir $RootDir
            $cloudEnabled = [bool]($cloudCfg -and $cloudCfg.enabled)
        }
    } catch { $cloudEnabled = $false }

    try {
        foreach ($profId in @(Get-LocalProfileIds -RootDir $RootDir)) {
            [void](Set-ActiveProfileContext -ProfileId $profId)
            $p = Get-ProfilePaths -RootDir $RootDir -ProfileId $profId
            $meta = Read-ProfileMeta -RootDir $RootDir -ProfileId $profId
            $cfg = Read-ConfigBat
            $proc = Get-CurrentServerProc -ProfileId $profId
            $isRunning = ($null -ne $proc)
            $qPortInt = if ($cfg["QUERY_PORT"] -match '^\d+$') { [int]$cfg["QUERY_PORT"] } else { 27015 }
            $srvState = Get-ServerReadinessState -ProfileId $profId -Proc $proc -QueryPort $qPortInt

            $ramMB = 0; $srvPid = $null; $uptimeStr = $null; $players = @(); $bootStage = $null
            if ($isRunning) {
                $srvPid = $proc.Id
                try { $ramMB = [int][math]::Round($proc.WorkingSet64 / 1MB, 0) } catch { }
                try {
                    $ts = (Get-Date) - $proc.StartTime
                    $uptimeStr = "{0}h {1}m" -f ([int][math]::Floor($ts.TotalHours)), $ts.Minutes
                } catch { }
                if ($srvState -eq "online" -and $cfg["ENABLE_RCON"] -ieq "true") {
                    try {
                        $pr = Get-OnlinePlayersViaRcon -Cfg $cfg
                        if ($pr.rconOnline) {
                            $players = @($pr.players | ForEach-Object { @{ name = [string]$_.name; steamId = [string]$_.steamId } })
                        }
                    } catch { }
                }
                elseif ($srvState -eq "starting" -and (Get-Command -Name "Get-ServerBootStage" -ErrorAction SilentlyContinue)) {
                    $bootStage = Get-ServerBootStage -ProfileId $profId -Proc $proc -LogsDir $LogsDir
                }
            }

            $metrics = @()
            if (Get-Command -Name "Get-ProfileMetricsHistory" -ErrorAction SilentlyContinue) {
                $allM = @(Get-ProfileMetricsHistory -ProfileId $profId)
                $metrics = if ($allM.Count -gt 40) { @($allM[($allM.Count - 40)..($allM.Count - 1)]) } else { $allM }
            }
            $activity = @(if (Get-Command -Name "Get-PlayerActivityHistory" -ErrorAction SilentlyContinue) { Get-PlayerActivityHistory -ProfileId $profId } else { @() })

            $chat = @()
            if ($isRunning -and $srvState -eq "online" -and $cfg["ENABLE_RCON"] -ieq "true") {
                try {
                    $chResp = [ArkRconClient]::Send("127.0.0.1", [int]$cfg["RCON_PORT"], $cfg["ADMIN_PASSWORD"], "GetChat")
                    if ($chResp -and $chResp -notmatch 'Server received, But no response') {
                        foreach ($line in @($chResp -split "\r?\n" | Where-Object { -not [string]::IsNullOrWhiteSpace($_) } | Select-Object -Last 20)) {
                            $chat += $line.Trim()
                        }
                    }
                } catch { }
            }

            $bkMap = @{}
            if (Test-Path -LiteralPath $p.BackupsDir) {
                foreach ($bf in @(Get-ChildItem -LiteralPath $p.BackupsDir -Filter "*.zip" -File | Sort-Object LastWriteTime -Descending | Select-Object -First 30)) {
                    $man = Get-BackupZipManifest -ZipPath $bf.FullName
                    $bkMap[$bf.Name] = @{
                        name            = $bf.Name
                        sizeMB          = [math]::Round($bf.Length / 1MB, 2)
                        created         = $bf.LastWriteTime.ToString("yyyy-MM-dd HH:mm:ss")
                        includes        = if ($man.ok) { $man.includes } else { $null }
                        modProfileCount = if ($man.ok) { [int]$man.modProfileCount } else { 0 }
                        hasLocal        = $true
                        hasCloud        = $false
                        location        = "local"
                    }
                }
            }
            if ($cloudEnabled) {
                $cloudList = @(Get-CachedCloudBackupsForRemote -ProfileId $profId -CloudConfig $cloudCfg)
                foreach ($cb in $cloudList) {
                    $cn = [string]$cb.name
                    if (-not $cn) { continue }
                    if ($bkMap.ContainsKey($cn)) {
                        $bkMap[$cn].hasCloud = $true
                        $bkMap[$cn].location = "both"
                    } else {
                        $bkMap[$cn] = @{
                            name            = $cn
                            sizeMB          = [double]$cb.sizeMB
                            created         = [string]$cb.lastModified
                            includes        = $cb.includes
                            modProfileCount = 0
                            hasLocal        = $false
                            hasCloud        = $true
                            location        = "cloud"
                        }
                    }
                }
            }
            $backups = @($bkMap.Values | Sort-Object { [string]$_.created } -Descending | Select-Object -First 30)

            $liveServerLog = $null
            if ((Test-Path -LiteralPath $p.LogsDir) -and (Get-Command -Name "Read-TailLinesShared" -ErrorAction SilentlyContinue)) {
                try {
                    $srvLogFile = Get-ChildItem -LiteralPath $p.LogsDir -Filter "ShooterGame.log" -File -ErrorAction SilentlyContinue | Select-Object -First 1
                    if (-not $srvLogFile) {
                        $srvLogFile = Get-ChildItem -LiteralPath $p.LogsDir -Filter "ShooterGame*.log" -File -ErrorAction SilentlyContinue |
                            Sort-Object LastWriteTime -Descending | Select-Object -First 1
                    }
                    if ($srvLogFile) {
                        $rawLines = @(Read-TailLinesShared -FilePath $srvLogFile.FullName -MaxLines 100)
                        $keptLines = [System.Collections.Generic.List[string]]::new()
                        $runningChars = 0
                        for ($li = $rawLines.Count - 1; $li -ge 0; $li--) {
                            $lnStr = [string]$rawLines[$li]
                            if (($runningChars + $lnStr.Length + 1) -gt 16000) { break }
                            $keptLines.Insert(0, $lnStr)
                            $runningChars += ($lnStr.Length + 1)
                        }
                        $liveServerLog = @{
                            file    = $srvLogFile.Name
                            updated = $srvLogFile.LastWriteTime.ToString("yyyy-MM-dd HH:mm:ss")
                            lines   = @($keptLines)
                        }
                    }
                } catch { }
            }

            $gameLog = $null
            $gameLogFlagOn = $false
            $tribeLogFlagOn = $false
            try {
                if (Test-Path -LiteralPath $p.LaunchJson) {
                    $loRawG = ([System.IO.File]::ReadAllText($p.LaunchJson, [System.Text.Encoding]::UTF8)) -replace "^\uFEFF", ""
                    if (-not [string]::IsNullOrWhiteSpace($loRawG)) {
                        $loObjG = $loRawG | ConvertFrom-Json
                        if ($loObjG -and $loObjG.flags) {
                            $fG = $loObjG.flags.PSObject.Properties["-servergamelog"]
                            $fT = $loObjG.flags.PSObject.Properties["-servergamelogincludetribelogs"]
                            if ($fG -and $fG.Value -and [bool]$fG.Value.enabled) { $gameLogFlagOn = $true }
                            if ($fT -and $fT.Value -and [bool]$fT.Value.enabled) { $tribeLogFlagOn = $true }
                        }
                    }
                }
            } catch { }
            if ((Test-Path -LiteralPath $p.LogsDir) -and (Get-Command -Name "Read-TailLinesShared" -ErrorAction SilentlyContinue)) {
                try {
                    $gLogFile = Get-ChildItem -LiteralPath $p.LogsDir -Filter "ServerGame*.log" -File -ErrorAction SilentlyContinue |
                        Where-Object { $_.Name -notlike "ServerGameStasis*" } |
                        Sort-Object LastWriteTime -Descending | Select-Object -First 1
                    if ($gLogFile) {
                        $rawGLines = @(Read-TailLinesShared -FilePath $gLogFile.FullName -MaxLines 150)
                        $keptGLines = [System.Collections.Generic.List[string]]::new()
                        $runGChars = 0
                        for ($gi = $rawGLines.Count - 1; $gi -ge 0; $gi--) {
                            $gStr = [string]$rawGLines[$gi]
                            if (($runGChars + $gStr.Length + 1) -gt 18000) { break }
                            $keptGLines.Insert(0, $gStr)
                            $runGChars += ($gStr.Length + 1)
                        }
                        $gameLog = @{
                            file            = $gLogFile.Name
                            updated         = $gLogFile.LastWriteTime.ToString("yyyy-MM-dd HH:mm:ss")
                            enabled         = $gameLogFlagOn
                            tribeLogEnabled = $tribeLogFlagOn
                            lines           = @($keptGLines)
                        }
                    } else {
                        $gameLog = @{
                            file            = $null
                            updated         = $null
                            enabled         = $gameLogFlagOn
                            tribeLogEnabled = $tribeLogFlagOn
                            lines           = @()
                        }
                    }
                } catch { }
            }

            $lastCrashLog = $null
            if ($null -ne $meta.lastCrash -and -not [bool]$meta.lastCrash.dismissed -and (Get-Command -Name "Read-LastCrashLogText" -ErrorAction SilentlyContinue)) {
                try {
                    $crRes = Read-LastCrashLogText -RootDir $RootDir -ProfileId $profId -MaxLines 150
                    if ($crRes -and $crRes.ok) {
                        $crTxt = [string]$crRes.text
                        if ($crTxt.Length -gt 12000) {
                            $crTxt = "...(truncated)...`n" + $crTxt.Substring($crTxt.Length - 12000)
                        }
                        $lastCrashLog = @{
                            file = [string]$crRes.file
                            text = $crTxt
                        }
                    }
                } catch { }
            }

            $bs = Read-BackupSettings
            $auto = Read-AutoSettings
            $updSum = $null
            try { $updSum = Read-UpdateCacheSummary } catch { }
            $modIds = @(Get-AllConfiguredModIds -Cfg $cfg)

            $bannedList = @()
            $whitelistList = @()
            $adminsList = @()
            try { $bannedList = @(Read-SteamIdList -Paths @($p.BanListSaved, $p.BanListBin)) } catch { }
            try { $whitelistList = @(Read-SteamIdList -Paths @($p.WhitelistPath)) } catch { }
            try { $adminsList = @(Read-SteamIdList -Paths @($p.AdminListPath)) } catch { }

            $xpVal = $null; $hvVal = $null; $tmVal = $null; $htVal = $null; $mtVal = $null
            try {
                $xpVal = Get-IniKeyInSection -Path $p.GusPath -Section "ServerSettings" -Key "XPMultiplier"
                $hvVal = Get-IniKeyInSection -Path $p.GusPath -Section "ServerSettings" -Key "HarvestAmountMultiplier"
                $tmVal = Get-IniKeyInSection -Path $p.GusPath -Section "ServerSettings" -Key "TamingSpeedMultiplier"
                $htVal = Get-IniKeyInSection -Path $p.GamePath -Section "/script/shootergame.shootergamemode" -Key "EggHatchSpeedMultiplier"
                $mtVal = Get-IniKeyInSection -Path $p.GamePath -Section "/script/shootergame.shootergamemode" -Key "BabyMatureSpeedMultiplier"
            } catch { }

            $profilesList.Add(@{
                profileId             = $profId
                displayName           = if ($meta.displayName) { [string]$meta.displayName } else { $profId }
                sessionName           = if ($cfg["SESSION_NAME"]) { [string]$cfg["SESSION_NAME"] } else { $profId }
                mapName               = if ($cfg["MAP_NAME"]) { [string]$cfg["MAP_NAME"] } else { "Unknown" }
                maxPlayers            = if ($cfg["MAX_PLAYERS"] -match '^\d+$') { [int]$cfg["MAX_PLAYERS"] } else { 20 }
                modCount              = $modIds.Count
                running               = $isRunning
                state                 = $srvState
                pid                   = $srvPid
                ramMB                 = $ramMB
                uptime                = $uptimeStr
                playersOnline         = $players.Count
                players               = $players
                banned                = $bannedList
                whitelist             = $whitelistList
                admins                = $adminsList
                quickSettings         = @{
                    sessionName = if ($cfg["SESSION_NAME"]) { [string]$cfg["SESSION_NAME"] } else { "" }
                    maxPlayers  = if ($cfg["MAX_PLAYERS"] -match '^\d+$') { [int]$cfg["MAX_PLAYERS"] } else { 20 }
                    hasServerPw = -not [string]::IsNullOrWhiteSpace($cfg["SERVER_PASSWORD"])
                    hasAdminPw  = -not [string]::IsNullOrWhiteSpace($cfg["ADMIN_PASSWORD"])
                    xp          = if ($null -ne $xpVal -and $xpVal -ne "") { [string]$xpVal } else { "1" }
                    harvest     = if ($null -ne $hvVal -and $hvVal -ne "") { [string]$hvVal } else { "1" }
                    taming      = if ($null -ne $tmVal -and $tmVal -ne "") { [string]$tmVal } else { "1" }
                    eggHatch    = if ($null -ne $htVal -and $htVal -ne "") { [string]$htVal } else { "1" }
                    babyMature  = if ($null -ne $mtVal -and $mtVal -ne "") { [string]$mtVal } else { "1" }
                }
                bootStage             = $bootStage
                metrics               = $metrics
                recentActivity        = @($activity | Select-Object -First 15)
                recentChat            = $chat
                backups               = $backups
                backupScheduleEnabled = [bool]$bs.enabled
                backupIntervalMinutes = if ($null -ne $bs.intervalMinutes) { [int]$bs.intervalMinutes } else { ([int]$bs.intervalHours * 60) }
                maintEnabled          = [bool]$auto.maintEnabled
                maintWindow           = "$($auto.maintWindowStart)-$($auto.maintWindowEnd)"
                updates               = $updSum
                autoStartWhenReady    = $script:PendingAutoStartAfterInstall.Contains($profId)
                modSyncRunning        = (Test-ProfileModSyncRunning -ProfileId $profId)
                modSyncProgress       = $(if (Get-Command -Name "Read-ModSyncProgress" -ErrorAction SilentlyContinue) { Read-ModSyncProgress -RootDir $RootDir -ProfileId $profId } else { $null })
                lastCrash             = $meta.lastCrash
                crashLoopPaused       = $(if (Get-Command -Name "Get-ProfileCrashLoopState" -ErrorAction SilentlyContinue) { Get-ProfileCrashLoopState -ProfileId $profId } else { $null })
                lastCrashLog          = $lastCrashLog
                liveServerLog         = $liveServerLog
                gameLog               = $gameLog
            })
        }
    } finally {
        if ($savedCtx) { [void](Set-ActiveProfileContext -ProfileId $savedCtx) }
    }

    $modProfiles = @()
    try {
        $customMp = @(Read-CustomModProfiles)
        foreach ($mp in $customMp) {
            $modProfiles += @{
                id    = [string]$mp.id
                name  = [string]$mp.name
                count = @($mp.mods).Count + $(if ($mp.mapModId) { 1 } else { 0 })
            }
        }
    } catch { }

    $logs = $null
    $logMeta = $null
    if ($IncludeFullLogs) {
        try {
            if (Get-Command -Name "Read-ManagerActivityLogs" -ErrorAction SilentlyContinue) {
                $maxRetain = 2000
                try {
                    $stLogs = Read-ManagerState -RootDir $RootDir
                    if ($null -ne $stLogs.logMaxEntries -and [int]$stLogs.logMaxEntries -gt 0) {
                        $maxRetain = [math]::Min([math]::Max(2000, [int]$stLogs.logMaxEntries), 3000)
                    }
                } catch { }
                $logData = Read-ManagerActivityLogs -RootDir $RootDir -Limit $maxRetain
                $rawEntries = if ($logData -and $logData.entries) { @($logData.entries) } else { @() }
                $maxBytes = 1500000
                $wasTruncated = $false
                $packedEntries = $rawEntries
                if ($packedEntries.Count -gt 0) {
                    $estJson = ConvertTo-Json -InputObject @($packedEntries) -Depth 4 -Compress
                    $estBytes = [System.Text.Encoding]::UTF8.GetByteCount($estJson)
                    if ($estBytes -gt $maxBytes) {
                        $wasTruncated = $true
                        $kept = [System.Collections.Generic.List[object]]::new()
                        $runningBytes = 2
                        foreach ($entry in $packedEntries) {
                            $ej = ConvertTo-Json -InputObject $entry -Depth 4 -Compress
                            $eb = [System.Text.Encoding]::UTF8.GetByteCount($ej) + 1
                            if (($runningBytes + $eb) -gt $maxBytes) { break }
                            $kept.Add($entry)
                            $runningBytes += $eb
                        }
                        $packedEntries = @($kept)
                    }
                }
                $logs = @($packedEntries)
                $logMeta = @{
                    totalStored   = if ($logData) { [int]$logData.totalStored } else { $logs.Count }
                    syncedCount   = $logs.Count
                    truncated     = [bool]$wasTruncated
                    fileSizeKB    = if ($logData) { [double]$logData.fileSizeKB } else { 0.0 }
                    counts        = if ($logData -and $logData.counts) { $logData.counts } else { @{} }
                    profiles      = if ($logData -and $logData.profiles) { @($logData.profiles) } else { @() }
                    retentionDays = if ($logData -and $logData.retention) { [int]$logData.retention.days } else { 14 }
                    maxEntries    = if ($logData -and $logData.retention) { [int]$logData.retention.maxEntries } else { 2000 }
                }
            }
        } catch {
            $logs = @()
        }
    }

    $mgrUpd = $null
    try { $mgrUpd = Read-ManagerUpdateCache } catch { }

    $instAct = $null
    try {
        $srvExeOk = (Test-Path -LiteralPath (Join-Path $RootDir "server\ShooterGame\Binaries\Win64\ShooterGameServer.exe"))
        $instAct = Get-ArkInstallUpdateActivity -ServerExeInstalled $srvExeOk
    } catch { }

    $snapshotObj = @{
        generatedAt     = (Get-Date).ToString("o")
        activeProfileId = [string]$script:CurrentProfileId
        host            = @{
            ramFreeGB  = if ($os) { [math]::Round($os.FreePhysicalMemory / 1MB, 2) } else { 0 }
            ramTotalGB = if ($os) { [math]::Round($os.TotalVisibleMemorySize / 1MB, 2) } else { 0 }
            diskFreeGB = $diskFreeGB
        }
        installActivity = $instAct
        managerUpdate   = $mgrUpd
        cloudEnabled    = $cloudEnabled
        modVault        = (Get-CachedModVaultForRemote)
        modProfiles     = $modProfiles
        profiles        = @($profilesList)
    }
    if ($null -ne $logs) {
        $snapshotObj["recentLogs"] = @($logs)
    }
    if ($null -ne $logMeta) {
        $snapshotObj["managerLogMeta"] = $logMeta
    }
    return $snapshotObj
}

function Invoke-RemoteRelayCommand {
    param([object]$Command)
    $cmdId = [string]$Command.id
    $action = ([string]$Command.action).Trim().ToLowerInvariant()
    $targetId = if ($Command.profile_id) { Sanitize-ProfileId -Value ([string]$Command.profile_id) -Fallback $script:CurrentProfileId } else { $script:CurrentProfileId }
    $payload = if ($Command.payload) { $Command.payload } else { @{} }
    $savedCtx = $script:CurrentProfileId

    function _GetP($Key, $Default = $null) {
        if ($null -eq $payload) { return $Default }
        if ($payload -is [hashtable]) { if ($payload.ContainsKey($Key)) { return $payload[$Key] } else { return $Default } }
        $prop = $payload.PSObject.Properties[$Key]
        if ($null -ne $prop) { return $prop.Value }
        return $Default
    }

    try {
        [void](Set-ActiveProfileContext -ProfileId $targetId)
        $cfg = Read-ConfigBat
        Write-MgrLog -Category "system" -Level "info" -ProfileId $targetId -Action "Remote Command" -Detail "Executing '$action' from Remote Phone Web Manager."

        switch ($action) {
            "start" {
                $srvExeOkStart = (Test-Path -LiteralPath (Join-Path $RootDir "server\ShooterGame\Binaries\Win64\ShooterGameServer.exe"))
                $actStart = Get-ArkInstallUpdateActivity -ServerExeInstalled $srvExeOkStart
                if ($actStart.running) {
                    return @{ status = "error"; result = @{ ok = $false; error = "Install/update in progress. Use 'Auto-Start When Ready' instead." } }
                }
                if (Get-CurrentServerProc -ProfileId $targetId) {
                    return @{ status = "error"; result = @{ ok = $false; error = "Server '$targetId' is already running." } }
                }
                $pc = Test-ProfilePortConflicts -RootDir $RootDir -ProfileId $targetId
                if ($pc.hasConflict) {
                    return @{ status = "error"; result = @{ ok = $false; error = "Port conflict: $($pc.message)" } }
                }
                $checkUpd = [bool](_GetP "checkUpdates" $false)
                [void](Sync-ProfileInstance -RootDir $RootDir -ProfileId $targetId)
                if ($script:PendingAutoStartAfterInstall.Contains($targetId)) {
                    [void]$script:PendingAutoStartAfterInstall.Remove($targetId)
                    Save-PendingAutoStartState
                }
                $script:IntentionalStopByProfile[$targetId] = $false
                [void](Write-ProfileMeta -RootDir $RootDir -ProfileId $targetId -Meta @{ expectedRunning = $true })
                $lArgs = @("-NoProfile", "-ExecutionPolicy", "Bypass", "-File", ('"' + $LaunchScript + '"'), "-ProfileId", $targetId)
                if (-not $checkUpd) { $lArgs += "-SkipModUpdates" }
                Start-Process -FilePath "powershell.exe" -ArgumentList $lArgs -WorkingDirectory $RootDir
                return @{ status = "done"; result = @{ ok = $true; message = "Started launch for '$targetId'$(if ($checkUpd) { ' (with pre-start update check)' } else { '' })." } }
            }
            "auto_start_when_ready" {
                $enableAuto = _GetP "enabled" $null
                $isOn = $script:PendingAutoStartAfterInstall.Contains($targetId)
                $nextOn = if ($null -ne $enableAuto) { [bool]$enableAuto } else { -not $isOn }
                if ($nextOn) {
                    [void]$script:PendingAutoStartAfterInstall.Add($targetId)
                    $srvExeAuto = (Test-Path -LiteralPath (Join-Path $RootDir "server\ShooterGame\Binaries\Win64\ShooterGameServer.exe"))
                    $actAuto = Get-ArkInstallUpdateActivity -ServerExeInstalled $srvExeAuto
                    if ($actAuto.running) { $script:PendingAutoStartSawRunningByProfile[$targetId] = $true }
                } else {
                    [void]$script:PendingAutoStartAfterInstall.Remove($targetId)
                    if ($script:PendingAutoStartSawRunningByProfile.ContainsKey($targetId)) {
                        [void]$script:PendingAutoStartSawRunningByProfile.Remove($targetId)
                    }
                }
                Save-PendingAutoStartState
                return @{ status = "done"; result = @{ ok = $true; autoStartWhenReady = $nextOn; message = "Auto-Start When Ready $(if ($nextOn) { 'enabled' } else { 'cancelled' }) for '$targetId'." } }
            }
            "mods_sync_files" {
                if (Test-ProfileModSyncRunning -ProfileId $targetId) {
                    return @{ status = "error"; result = @{ ok = $false; error = "Mod install/update is already running for '$targetId'." } }
                }
                $syncModsScript = Join-Path $ScriptsDir "sync-mods.ps1"
                if (-not (Test-Path -LiteralPath $syncModsScript)) {
                    return @{ status = "error"; result = @{ ok = $false; error = "scripts/sync-mods.ps1 not found." } }
                }
                $sArgs = @("-NoProfile", "-ExecutionPolicy", "Bypass", "-File", ('"' + $syncModsScript + '"'), "-ProfileId", $targetId, "-PauseOnError")
                $procMs = Start-Process -FilePath "powershell.exe" -ArgumentList $sArgs -WorkingDirectory $RootDir -PassThru
                if ($procMs -and $procMs.Id) {
                    $script:ActiveModSyncPidByProfile[$targetId] = [int]$procMs.Id
                }
                $script:RemoteModVaultCacheAt = (Get-Date).AddMinutes(-10)
                return @{ status = "done"; result = @{ ok = $true; message = "Started mod install/update for '$targetId' on host PC!" } }
            }
            "refresh_mod_vault" {
                $mv = Get-CachedModVaultForRemote -Force
                if (-not $mv) { return @{ status = "error"; result = @{ ok = $false; error = "Mod Vault diagnostics unavailable." } } }
                return @{ status = "done"; result = @{ ok = $true; message = "Mod Vault refreshed ($($mv.mods.Count) mods, $($mv.unusedCount) unused)." } }
            }
            "prune_mod_vault" {
                if (-not (Get-Command -Name "Remove-UnusedVaultMods" -ErrorAction SilentlyContinue)) {
                    return @{ status = "error"; result = @{ ok = $false; error = "Mod Vault cleanup helper unavailable." } }
                }
                $rawIds = _GetP "modIds" $null
                $reqIds = @()
                if ($null -ne $rawIds) {
                    $reqIds = @($rawIds | ForEach-Object { [string]$_ })
                }
                $prRes = Remove-UnusedVaultMods -RootDir $RootDir -ModIds $reqIds
                $script:RemoteModVaultCacheAt = (Get-Date).AddMinutes(-10)
                [void](Get-CachedModVaultForRemote -Force)
                if ($prRes.removedIds -and $prRes.removedIds.Count -gt 0) {
                    Write-MgrLog -Category "config" -Level "ok" -Action "Remote Mod Vault Cleaned" -Detail ("Removed $($prRes.removedIds.Count) unused mod(s) (" + ($prRes.removedIds -join ", ") + "), freeing $($prRes.freedMB) MB.")
                }
                if (-not $prRes.ok) {
                    return @{ status = "error"; result = @{ ok = $false; error = if ($prRes.error) { $prRes.error } else { ($prRes.errors -join "; ") } } }
                }
                $rcCnt = @($prRes.removedIds).Count
                return @{ status = "done"; result = @{ ok = $true; message = if ($rcCnt -gt 0) { "Removed $rcCnt unused mod(s), freeing $($prRes.freedMB) MB!" } else { "No unused mods needed removal." } } }
            }
            "dismiss_crash" {
                $curMetaCr = Read-ProfileMeta -RootDir $RootDir -ProfileId $targetId
                if ($null -ne $curMetaCr.lastCrash) {
                    $updCr = @{
                        at              = [string]$curMetaCr.lastCrash.at
                        reason          = [string]$curMetaCr.lastCrash.reason
                        logFile         = [string]$curMetaCr.lastCrash.logFile
                        crashStackFound = [bool]$curMetaCr.lastCrash.crashStackFound
                        dismissed       = $true
                    }
                    [void](Write-ProfileMeta -RootDir $RootDir -ProfileId $targetId -Meta @{ lastCrash = $updCr })
                }
                return @{ status = "done"; result = @{ ok = $true; message = "Last crash alert dismissed." } }
            }
            "resume_crash_watchdog" {
                if (Get-Command -Name "Clear-ProfileCrashLoopState" -ErrorAction SilentlyContinue) {
                    Clear-ProfileCrashLoopState -ProfileId $targetId
                }
                $startNow = [bool](_GetP "startServer" $false)
                if ($startNow -and -not (Get-CurrentServerProc -ProfileId $targetId) -and (Test-Path -LiteralPath $LaunchScript)) {
                    $script:IntentionalStopByProfile[$targetId] = $false
                    [void](Write-ProfileMeta -RootDir $RootDir -ProfileId $targetId -Meta @{ expectedRunning = $true })
                    Start-Process -FilePath "powershell.exe" -ArgumentList @("-NoProfile", "-ExecutionPolicy", "Bypass", "-File", ('"' + $LaunchScript + '"'), "-ProfileId", $targetId) -WorkingDirectory $RootDir
                }
                Write-MgrLog -Category "server" -Level "info" -ProfileId $targetId -Action "Remote Crash-Loop Resumed" -Detail "Crash-loop guard resumed from Remote Admin$(if ($startNow) { ' and server started.' } else { '.' })"
                return @{ status = "done"; result = @{ ok = $true; message = "Crash-loop guard resumed for '$targetId'$(if ($startNow) { ' and starting server.' } else { '.' })" } }
            }
            "stop_all_servers" {
                $stoppedAll = [System.Collections.Generic.List[string]]::new()
                $skippedAll = [System.Collections.Generic.List[string]]::new()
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
                            $stoppedAll.Add($pidAll)
                        } catch {
                            $skippedAll.Add($pidAll)
                        }
                    } else {
                        $skippedAll.Add($pidAll)
                    }
                }
                $msgAll = "Save & DoExit sent to $($stoppedAll.Count) server(s)" + $(if ($skippedAll.Count -gt 0) { "; $($skippedAll.Count) skipped (no RCON)." } else { "." })
                Write-MgrLog -Category "server" -Level "ok" -Action "Remote Save & Stop All" -Detail $msgAll
                return @{ status = "done"; result = @{ ok = $true; message = $msgAll } }
            }
            "stop" {
                $proc = Get-CurrentServerProc -ProfileId $targetId
                $script:IntentionalStopByProfile[$targetId] = $true
                [void](Write-ProfileMeta -RootDir $RootDir -ProfileId $targetId -Meta @{ expectedRunning = $false })
                if (-not $proc) { return @{ status = "done"; result = @{ ok = $true; message = "Server is already stopped." } } }
                if ($cfg["ENABLE_RCON"] -ieq "true") {
                    try { [void][ArkRconClient]::Send("127.0.0.1", [int]$cfg["RCON_PORT"], $cfg["ADMIN_PASSWORD"], "Broadcast Server shutting down - saving world!") } catch { }
                    [void][ArkRconClient]::Send("127.0.0.1", [int]$cfg["RCON_PORT"], $cfg["ADMIN_PASSWORD"], "SaveWorld")
                    Start-Sleep -Seconds 2
                    try { [void][ArkRconClient]::Send("127.0.0.1", [int]$cfg["RCON_PORT"], $cfg["ADMIN_PASSWORD"], "DoExit") } catch { }
                    return @{ status = "done"; result = @{ ok = $true; message = "Saved world & sent DoExit to '$targetId'." } }
                }
                return @{ status = "error"; result = @{ ok = $false; error = "RCON is disabled; use Force Stop." } }
            }
            "force_stop" {
                $proc = Get-CurrentServerProc -ProfileId $targetId
                $script:IntentionalStopByProfile[$targetId] = $true
                [void](Write-ProfileMeta -RootDir $RootDir -ProfileId $targetId -Meta @{ expectedRunning = $false })
                if ($proc) { Stop-Process -Id $proc.Id -Force -ErrorAction SilentlyContinue }
                return @{ status = "done"; result = @{ ok = $true; message = "Force-stopped '$targetId'." } }
            }
            "restart" {
                $backupFirst = [bool](_GetP "backupFirst" $false)
                $script:IntentionalStopByProfile[$targetId] = $true
                $proc = Get-CurrentServerProc -ProfileId $targetId
                if ($proc -and $cfg["ENABLE_RCON"] -ieq "true") {
                    try { [void][ArkRconClient]::Send("127.0.0.1", [int]$cfg["RCON_PORT"], $cfg["ADMIN_PASSWORD"], "Broadcast Server restarting - saving world!") } catch { }
                    try { [void][ArkRconClient]::Send("127.0.0.1", [int]$cfg["RCON_PORT"], $cfg["ADMIN_PASSWORD"], "SaveWorld") } catch { }
                    Start-Sleep -Seconds 2
                    try { [void][ArkRconClient]::Send("127.0.0.1", [int]$cfg["RCON_PORT"], $cfg["ADMIN_PASSWORD"], "DoExit") } catch { }
                    $w = 0; while ($w -lt 25 -and (Get-CurrentServerProc -ProfileId $targetId)) { Start-Sleep -Seconds 1; $w++ }
                }
                if ($backupFirst -and (Test-Path -LiteralPath $BackupScript)) {
                    & powershell.exe -NoProfile -ExecutionPolicy Bypass -File $BackupScript -ProfileId $targetId -NoRconSave | Out-Null
                }
                $script:IntentionalStopByProfile[$targetId] = $false
                [void](Write-ProfileMeta -RootDir $RootDir -ProfileId $targetId -Meta @{ expectedRunning = $true })
                Start-Process -FilePath "powershell.exe" -ArgumentList @("-NoProfile", "-ExecutionPolicy", "Bypass", "-File", ('"' + $LaunchScript + '"'), "-ProfileId", $targetId) -WorkingDirectory $RootDir
                return @{ status = "done"; result = @{ ok = $true; message = "Restart initiated for '$targetId'$(if ($backupFirst) { ' (backup created first)' } else { '' })." } }
            }
            "save_world" {
                if ($cfg["ENABLE_RCON"] -ine "true") { return @{ status = "error"; result = @{ ok = $false; error = "RCON is disabled." } } }
                $r = [ArkRconClient]::Send("127.0.0.1", [int]$cfg["RCON_PORT"], $cfg["ADMIN_PASSWORD"], "SaveWorld")
                return @{ status = "done"; result = @{ ok = $true; message = "SaveWorld sent!"; output = [string]$r } }
            }
            "dino_wipe" {
                if ($cfg["ENABLE_RCON"] -ine "true") { return @{ status = "error"; result = @{ ok = $false; error = "RCON is disabled." } } }
                $r = [ArkRconClient]::Send("127.0.0.1", [int]$cfg["RCON_PORT"], $cfg["ADMIN_PASSWORD"], "DestroyWildDinos")
                return @{ status = "done"; result = @{ ok = $true; message = "Wild Dino Wipe executed!"; output = [string]$r } }
            }
            "rcon" {
                $cmdText = ([string](_GetP "command" "")).Trim()
                if (-not $cmdText) { return @{ status = "error"; result = @{ ok = $false; error = "Command cannot be empty." } } }
                if ($cfg["ENABLE_RCON"] -ine "true") { return @{ status = "error"; result = @{ ok = $false; error = "RCON is disabled." } } }
                $out = [ArkRconClient]::Send("127.0.0.1", [int]$cfg["RCON_PORT"], $cfg["ADMIN_PASSWORD"], $cmdText)
                return @{ status = "done"; result = @{ ok = $true; output = [string]$out; message = "RCON executed." } }
            }
            "chat" {
                $msg = ([string](_GetP "message" "")).Trim()
                if (-not $msg) { return @{ status = "error"; result = @{ ok = $false; error = "Message is empty." } } }
                [void][ArkRconClient]::Send("127.0.0.1", [int]$cfg["RCON_PORT"], $cfg["ADMIN_PASSWORD"], "ServerChat $msg")
                return @{ status = "done"; result = @{ ok = $true; message = "Chat sent!" } }
            }
            "broadcast" {
                $msg = ([string](_GetP "message" "")).Trim()
                if (-not $msg) { return @{ status = "error"; result = @{ ok = $false; error = "Message is empty." } } }
                [void][ArkRconClient]::Send("127.0.0.1", [int]$cfg["RCON_PORT"], $cfg["ADMIN_PASSWORD"], "Broadcast $msg")
                return @{ status = "done"; result = @{ ok = $true; message = "Broadcast sent!" } }
            }
            "player_kick" {
                $sid = ([string](_GetP "steamId" "")).Trim()
                if ($sid -notmatch '^\d{10,20}$') { return @{ status = "error"; result = @{ ok = $false; error = "Invalid Steam64 ID." } } }
                [void][ArkRconClient]::Send("127.0.0.1", [int]$cfg["RCON_PORT"], $cfg["ADMIN_PASSWORD"], "KickPlayer $sid")
                return @{ status = "done"; result = @{ ok = $true; message = "Kicked $sid." } }
            }
            "player_ban" {
                $sid = ([string](_GetP "steamId" "")).Trim()
                if ($sid -notmatch '^\d{17}$') { return @{ status = "error"; result = @{ ok = $false; error = "Enter a valid 17-digit Steam64 ID." } } }
                if ((Get-CurrentServerProc -ProfileId $targetId) -and $cfg["ENABLE_RCON"] -ieq "true") {
                    try { [void][ArkRconClient]::Send("127.0.0.1", [int]$cfg["RCON_PORT"], $cfg["ADMIN_PASSWORD"], "BanPlayer $sid") } catch { }
                }
                Add-SteamIdToFile -Path $BanListSaved -SteamId $sid
                return @{ status = "done"; result = @{ ok = $true; message = "Banned $sid." } }
            }
            "player_unban" {
                $sid = ([string](_GetP "steamId" "")).Trim()
                if ($sid -notmatch '^\d{17}$') { return @{ status = "error"; result = @{ ok = $false; error = "Enter a valid 17-digit Steam64 ID." } } }
                if ((Get-CurrentServerProc -ProfileId $targetId) -and $cfg["ENABLE_RCON"] -ieq "true") {
                    try { [void][ArkRconClient]::Send("127.0.0.1", [int]$cfg["RCON_PORT"], $cfg["ADMIN_PASSWORD"], "UnbanPlayer $sid") } catch { }
                }
                Remove-SteamIdFromFile -Path $BanListSaved -SteamId $sid
                Remove-SteamIdFromFile -Path $BanListBin -SteamId $sid
                return @{ status = "done"; result = @{ ok = $true; message = "Unbanned $sid." } }
            }
            "whitelist_add" {
                $sid = ([string](_GetP "steamId" "")).Trim()
                if ($sid -notmatch '^\d{17}$') { return @{ status = "error"; result = @{ ok = $false; error = "Enter a valid 17-digit Steam64 ID." } } }
                Add-SteamIdToFile -Path $WhitelistPath -SteamId $sid
                return @{ status = "done"; result = @{ ok = $true; message = "Added $sid to whitelist." } }
            }
            "whitelist_remove" {
                $sid = ([string](_GetP "steamId" "")).Trim()
                if ($sid -notmatch '^\d{17}$') { return @{ status = "error"; result = @{ ok = $false; error = "Enter a valid 17-digit Steam64 ID." } } }
                Remove-SteamIdFromFile -Path $WhitelistPath -SteamId $sid
                return @{ status = "done"; result = @{ ok = $true; message = "Removed $sid from whitelist." } }
            }
            "admin_add" {
                $sid = ([string](_GetP "steamId" "")).Trim()
                if ($sid -notmatch '^\d{17}$') { return @{ status = "error"; result = @{ ok = $false; error = "Enter a valid 17-digit Steam64 ID." } } }
                Add-SteamIdToFile -Path $AdminListPath -SteamId $sid
                return @{ status = "done"; result = @{ ok = $true; message = "Added $sid to admin list." } }
            }
            "admin_remove" {
                $sid = ([string](_GetP "steamId" "")).Trim()
                if ($sid -notmatch '^\d{17}$') { return @{ status = "error"; result = @{ ok = $false; error = "Enter a valid 17-digit Steam64 ID." } } }
                Remove-SteamIdFromFile -Path $AdminListPath -SteamId $sid
                return @{ status = "done"; result = @{ ok = $true; message = "Removed $sid from admin list." } }
            }
            "update_quick_settings" {
                $cfgUpdates = @{}
                $gusUpdates = @{}
                $gameUpdates = @{}
                $inv = [System.Globalization.CultureInfo]::InvariantCulture

                $sn = _GetP "sessionName" $null
                if ($null -ne $sn) {
                    $cleanSn = (([string]$sn) -replace '[\r\n"?]', '').Trim()
                    if ($cleanSn) {
                        $cfgUpdates["SESSION_NAME"] = $cleanSn
                        $gusUpdates["SessionName"] = $cleanSn
                    }
                }
                $mp = _GetP "maxPlayers" $null
                if ($null -ne $mp -and ([string]$mp).Trim() -match '^\d+$') {
                    $mpInt = [int]([string]$mp).Trim()
                    if ($mpInt -lt 1) { $mpInt = 1 }
                    if ($mpInt -gt 200) { $mpInt = 200 }
                    $cfgUpdates["MAX_PLAYERS"] = [string]$mpInt
                }
                $clearPw = [bool](_GetP "clearServerPassword" $false)
                $newSrvPw = _GetP "serverPassword" $null
                if ($clearPw) {
                    $cfgUpdates["SERVER_PASSWORD"] = ""
                } elseif ($null -ne $newSrvPw -and -not [string]::IsNullOrEmpty(([string]$newSrvPw).Trim())) {
                    $cfgUpdates["SERVER_PASSWORD"] = (([string]$newSrvPw) -replace '[\r\n"?]', '').Trim()
                }
                $newAdmPw = _GetP "adminPassword" $null
                if ($null -ne $newAdmPw -and -not [string]::IsNullOrEmpty(([string]$newAdmPw).Trim())) {
                    $cfgUpdates["ADMIN_PASSWORD"] = (([string]$newAdmPw) -replace '[\r\n"?]', '').Trim()
                }

                $rateMapGus = @{ xp = "XPMultiplier"; harvest = "HarvestAmountMultiplier"; taming = "TamingSpeedMultiplier" }
                foreach ($rk in $rateMapGus.Keys) {
                    $rv = _GetP $rk $null
                    if ($null -ne $rv -and ([string]$rv).Trim() -ne "") {
                        $parsed = 0.0
                        if ([double]::TryParse(([string]$rv).Trim(), [System.Globalization.NumberStyles]::Float, $inv, [ref]$parsed) -and $parsed -gt 0 -and $parsed -le 1000) {
                            $gusUpdates[$rateMapGus[$rk]] = $parsed.ToString($inv)
                        }
                    }
                }
                $rateMapGame = @{ eggHatch = "EggHatchSpeedMultiplier"; babyMature = "BabyMatureSpeedMultiplier" }
                foreach ($rk in $rateMapGame.Keys) {
                    $rv = _GetP $rk $null
                    if ($null -ne $rv -and ([string]$rv).Trim() -ne "") {
                        $parsed = 0.0
                        if ([double]::TryParse(([string]$rv).Trim(), [System.Globalization.NumberStyles]::Float, $inv, [ref]$parsed) -and $parsed -gt 0 -and $parsed -le 1000) {
                            $gameUpdates[$rateMapGame[$rk]] = $parsed.ToString($inv)
                        }
                    }
                }

                if ($cfgUpdates.Count -gt 0) {
                    Write-ConfigBat -Updates $cfgUpdates
                    if ($cfgUpdates.ContainsKey("SESSION_NAME")) {
                        Set-IniKeyInSection -Path $GusPath -Section "SessionSettings" -KeyValues @{ SessionName = $cfgUpdates["SESSION_NAME"] }
                    }
                    if ($cfgUpdates.ContainsKey("MAX_PLAYERS")) {
                        Set-IniKeyInSection -Path $GusPath -Section "/Script/Engine.GameSession" -KeyValues @{ MaxPlayers = $cfgUpdates["MAX_PLAYERS"] }
                    }
                }
                [void]$gusUpdates.Remove("SessionName")
                if ($gusUpdates.Count -gt 0) {
                    Set-IniKeyInSection -Path $GusPath -Section "ServerSettings" -KeyValues $gusUpdates
                }
                if ($gameUpdates.Count -gt 0) {
                    Set-IniKeyInSection -Path $GamePath -Section "/script/shootergame.shootergamemode" -KeyValues $gameUpdates
                }
                try { [void](Invoke-AutoCloudConfigSync) } catch { }
                try { [void]$script:LastPortalSnapshotHashByProfile.Remove($targetId) } catch { }

                $summaryParts = [System.Collections.Generic.List[string]]::new()
                if ($cfgUpdates.ContainsKey("SESSION_NAME")) { $summaryParts.Add("name") }
                if ($cfgUpdates.ContainsKey("MAX_PLAYERS")) { $summaryParts.Add("maxPlayers") }
                if ($cfgUpdates.ContainsKey("SERVER_PASSWORD")) { $summaryParts.Add("serverPassword") }
                if ($cfgUpdates.ContainsKey("ADMIN_PASSWORD")) { $summaryParts.Add("adminPassword") }
                if ($gusUpdates.Count -gt 0 -or $gameUpdates.Count -gt 0) { $summaryParts.Add("rates") }
                $summaryText = if ($summaryParts.Count -gt 0) { ($summaryParts -join ", ") } else { "no changes" }
                Write-MgrLog -Category "config" -Level "info" -ProfileId $targetId -Action "Remote Quick Settings" -Detail "Updated: $summaryText (passwords redacted)."

                $restartAfter = [bool](_GetP "restartAfter" $false)
                if ($restartAfter) {
                    $proc = Get-CurrentServerProc -ProfileId $targetId
                    $script:IntentionalStopByProfile[$targetId] = $true
                    if ($proc -and $cfg["ENABLE_RCON"] -ieq "true") {
                        try { [void][ArkRconClient]::Send("127.0.0.1", [int]$cfg["RCON_PORT"], $cfg["ADMIN_PASSWORD"], "Broadcast Server restarting to apply settings - saving world!") } catch { }
                        try { [void][ArkRconClient]::Send("127.0.0.1", [int]$cfg["RCON_PORT"], $cfg["ADMIN_PASSWORD"], "SaveWorld") } catch { }
                        Start-Sleep -Seconds 2
                        try { [void][ArkRconClient]::Send("127.0.0.1", [int]$cfg["RCON_PORT"], $cfg["ADMIN_PASSWORD"], "DoExit") } catch { }
                        $w = 0; while ($w -lt 25 -and (Get-CurrentServerProc -ProfileId $targetId)) { Start-Sleep -Seconds 1; $w++ }
                    }
                    $script:IntentionalStopByProfile[$targetId] = $false
                    [void](Write-ProfileMeta -RootDir $RootDir -ProfileId $targetId -Meta @{ expectedRunning = $true })
                    Start-Process -FilePath "powershell.exe" -ArgumentList @("-NoProfile", "-ExecutionPolicy", "Bypass", "-File", ('"' + $LaunchScript + '"'), "-ProfileId", $targetId) -WorkingDirectory $RootDir
                    return @{ status = "done"; result = @{ ok = $true; message = "Saved ($summaryText) & initiated restart for '$targetId'!" } }
                }
                return @{ status = "done"; result = @{ ok = $true; message = "Saved ($summaryText). Restart server to apply." } }
            }
            "player_whisper" {
                $sid = ([string](_GetP "steamId" "")).Trim()
                $msg = ([string](_GetP "message" "")).Trim()
                if ($sid -notmatch '^\d{10,20}$' -or -not $msg) { return @{ status = "error"; result = @{ ok = $false; error = "Steam64 ID and message required." } } }
                [void][ArkRconClient]::Send("127.0.0.1", [int]$cfg["RCON_PORT"], $cfg["ADMIN_PASSWORD"], "ServerChatTo $sid $msg")
                return @{ status = "done"; result = @{ ok = $true; message = "Whisper sent to $sid." } }
            }
            "backup_create" {
                if (-not (Test-Path -LiteralPath $BackupScript)) { return @{ status = "error"; result = @{ ok = $false; error = "backup-now.ps1 not found." } } }
                & powershell.exe -NoProfile -ExecutionPolicy Bypass -File $BackupScript -ProfileId $targetId | Out-Null
                [void]$script:RemoteCloudBackupsCacheAt.Remove($targetId)
                return @{ status = "done"; result = @{ ok = $true; message = "Backup created for '$targetId'!" } }
            }
            "refresh_cloud_backups" {
                $ccRef = Read-CloudStorageConfig -RootDir $RootDir
                if (-not $ccRef -or -not $ccRef.enabled) {
                    return @{ status = "error"; result = @{ ok = $false; error = "Cloud storage is disabled on host PC." } }
                }
                $listRef = @(Get-CachedCloudBackupsForRemote -ProfileId $targetId -CloudConfig $ccRef -Force)
                return @{ status = "done"; result = @{ ok = $true; message = "Refreshed cloud backups ($($listRef.Count) found)." } }
            }
            "backup_upload_cloud" {
                $bName = ([string](_GetP "name" "")).Trim()
                if ($bName -notmatch '^[A-Za-z0-9._-]+\.zip$' -or $bName.Contains("..")) {
                    return @{ status = "error"; result = @{ ok = $false; error = "Invalid backup filename." } }
                }
                $zipPath = Join-Path $BackupDir $bName
                if (-not (Test-Path -LiteralPath $zipPath)) { return @{ status = "error"; result = @{ ok = $false; error = "Local backup '$bName' not found." } } }
                $ccUp = Read-CloudStorageConfig -RootDir $RootDir
                if (-not $ccUp -or -not $ccUp.enabled) { return @{ status = "error"; result = @{ ok = $false; error = "Cloud storage is disabled on host PC." } } }
                $upRes = Upload-CloudProfileBackupZip -RootDir $RootDir -Config $ccUp -ProfileId $targetId -LocalZipPath $zipPath
                [void]$script:RemoteCloudBackupsCacheAt.Remove($targetId)
                return @{ status = if ($upRes.ok) { "done" } else { "error" }; result = $upRes }
            }
            "backup_delete_cloud" {
                $bName = ([string](_GetP "name" "")).Trim()
                if ($bName -notmatch '^[A-Za-z0-9._-]+\.zip$' -or $bName.Contains("..")) {
                    return @{ status = "error"; result = @{ ok = $false; error = "Invalid backup filename." } }
                }
                $ccDel = Read-CloudStorageConfig -RootDir $RootDir
                if (-not $ccDel -or -not $ccDel.enabled) { return @{ status = "error"; result = @{ ok = $false; error = "Cloud storage is disabled on host PC." } } }
                $dRes = Remove-CloudProfileBackupZip -Config $ccDel -ProfileId $targetId -ZipName $bName
                [void]$script:RemoteCloudBackupsCacheAt.Remove($targetId)
                return @{ status = "done"; result = $dRes }
            }
            "backup_restore" {
                $bName = ([string](_GetP "name" "")).Trim()
                $srcHint = ([string](_GetP "source" "local")).Trim().ToLowerInvariant()
                if ($bName -notmatch '^[A-Za-z0-9._-]+\.zip$' -or $bName.Contains("..")) {
                    return @{ status = "error"; result = @{ ok = $false; error = "Invalid backup filename." } }
                }
                if (Get-CurrentServerProc -ProfileId $targetId) {
                    return @{ status = "error"; result = @{ ok = $false; error = "Stop '$targetId' first before restoring a backup." } }
                }
                $zipPath = Join-Path $BackupDir $bName
                $tmpCloudZip = $null
                if (-not (Test-Path -LiteralPath $zipPath) -or ($srcHint -eq "cloud" -and -not (Test-Path -LiteralPath $zipPath))) {
                    $ccRes = Read-CloudStorageConfig -RootDir $RootDir
                    if (-not $ccRes -or -not $ccRes.enabled) {
                        return @{ status = "error"; result = @{ ok = $false; error = "Backup zip not found locally and cloud storage is disabled." } }
                    }
                    $tmpCloudZip = Join-Path $BackupDir ("_rem_dl_" + (Get-Date -Format "yyyyMMdd-HHmmss") + "_" + $bName)
                    [void](Download-CloudProfileBackupZip -Config $ccRes -ProfileId $targetId -ZipName $bName -DestLocalPath $tmpCloudZip)
                    $zipPath = $tmpCloudZip
                }
                $reqSafety = _GetP "createSafetyBackup" $null
                $doSafety = if ($null -ne $reqSafety) { [bool]$reqSafety } else { $true }
                $safety = if ($doSafety) { New-SafetyBackupZip -Prefix "ark-pre-restore" } else { $null }
                $extDir = Join-Path $BackupDir ("_rem_restore_" + (Get-Date -Format "yyyyMMdd-HHmmss"))
                try {
                    New-Item -ItemType Directory -Force -Path $extDir | Out-Null
                    [System.IO.Compression.ZipFile]::ExtractToDirectory($zipPath, $extDir)
                    $man = Get-BackupZipManifest -ZipPath $zipPath
                    $availMgr = [bool]$man.includes.managerConfig
                    $availGame = [bool]$man.includes.gameConfig
                    $availSave = [bool]$man.includes.gameSave
                    $reqMgr = _GetP "includeManagerConfig" $null
                    $reqGame = _GetP "includeGameConfig" $null
                    $reqSave = _GetP "includeGameSave" $null
                    $doMgr = if ($null -ne $reqMgr) { $availMgr -and [bool]$reqMgr } else { $availMgr }
                    $doGame = if ($null -ne $reqGame) { $availGame -and [bool]$reqGame } else { $availGame }
                    $doSave = if ($null -ne $reqSave) { $availSave -and [bool]$reqSave } else { $availSave }
                    if (-not ($doMgr -or $doGame -or $doSave)) {
                        return @{ status = "error"; result = @{ ok = $false; error = "Select at least one available backup category to restore." } }
                    }
                    $rRes = Restore-BackupStageToProfile -RootDir $RootDir -ProfileId $targetId -ExtractedDir $extDir -IncludeManagerConfig $doMgr -IncludeGameConfig $doGame -IncludeGameSave $doSave -PreserveProfileId $true
                    $restoredList = @()
                    if ($doMgr) { $restoredList += "Mgr" }
                    if ($doGame) { $restoredList += "Game" }
                    if ($doSave) { $restoredList += "Save" }
                    $sNote = if ($safety) { " Safety copy: $safety" } else { " (no safety backup)" }
                    $cNote = if ($tmpCloudZip) { " (from cloud)" } else { "" }
                    return @{ status = "done"; result = @{ ok = $true; message = "Restored $bName$cNote [$($restoredList -join ', ')]!$sNote" } }
                } finally {
                    if (Test-Path -LiteralPath $extDir) { Remove-Item -LiteralPath $extDir -Recurse -Force -ErrorAction SilentlyContinue }
                    if ($tmpCloudZip -and (Test-Path -LiteralPath $tmpCloudZip)) { Remove-Item -LiteralPath $tmpCloudZip -Force -ErrorAction SilentlyContinue }
                }
            }
            "backup_delete" {
                $bName = ([string](_GetP "name" "")).Trim()
                $scope = ([string](_GetP "scope" "local")).Trim().ToLowerInvariant()
                if ($bName -notmatch '^[A-Za-z0-9._-]+\.zip$' -or $bName.Contains("..")) {
                    return @{ status = "error"; result = @{ ok = $false; error = "Invalid backup filename." } }
                }
                $zipPath = Join-Path $BackupDir $bName
                $partsDel = @()
                if (($scope -eq "local" -or $scope -eq "both") -and (Test-Path -LiteralPath $zipPath)) {
                    Remove-Item -LiteralPath $zipPath -Force
                    $partsDel += "local"
                }
                if ($scope -eq "cloud" -or $scope -eq "both") {
                    $ccDelB = Read-CloudStorageConfig -RootDir $RootDir
                    if ($ccDelB -and $ccDelB.enabled) {
                        [void](Remove-CloudProfileBackupZip -Config $ccDelB -ProfileId $targetId -ZipName $bName)
                        [void]$script:RemoteCloudBackupsCacheAt.Remove($targetId)
                        $partsDel += "cloud"
                    } elseif ($scope -eq "cloud") {
                        return @{ status = "error"; result = @{ ok = $false; error = "Cloud storage is disabled on host PC." } }
                    }
                }
                $lblDel = if ($partsDel.Count -gt 0) { " (" + ($partsDel -join " + ") + ")" } else { "" }
                return @{ status = "done"; result = @{ ok = $true; message = "Deleted $bName$lblDel." } }
            }
            "update_server" {
                if (Get-CurrentServerProc -ProfileId $targetId) {
                    return @{ status = "error"; result = @{ ok = $false; error = "Stop '$targetId' before updating the server." } }
                }
                if (-not (Test-Path -LiteralPath $UpdateBat)) { return @{ status = "error"; result = @{ ok = $false; error = "install-or-update.bat not found." } } }
                Start-Process -FilePath "cmd.exe" -ArgumentList @("/c", ('"' + $UpdateBat + '"')) -WorkingDirectory $RootDir
                return @{ status = "done"; result = @{ ok = $true; message = "Server update started." } }
            }
            "check_updates" {
                $u1 = Invoke-UpdateCheck
                $u2 = Invoke-ManagerUpdateCheck
                return @{ status = "done"; result = @{ ok = $true; message = "Update check complete."; serverUpdates = $u1; managerUpdate = $u2 } }
            }
            "run_maintenance" {
                $autoNow = Read-AutoSettings
                $mr = Invoke-ProfileMaintenance -ProfileId $targetId -Auto $autoNow -ForceImmediate
                if ($mr -and $mr.managerUpdating) { $script:Running = $false }
                return @{ status = if ($mr.ok) { "done" } else { "error" }; result = $mr }
            }
            "update_manager" {
                if (-not (Test-Path -LiteralPath $UpdateManagerScript)) { return @{ status = "error"; result = @{ ok = $false; error = "update-manager.ps1 not found." } } }
                Start-Process -FilePath "powershell.exe" -ArgumentList @("-NoProfile", "-ExecutionPolicy", "Bypass", "-File", ('"' + $UpdateManagerScript + '"'), "-WaitPid", [string]$PID, "-Relaunch") -WorkingDirectory $RootDir
                $script:Running = $false
                return @{ status = "done"; result = @{ ok = $true; message = "ArkManager UI updating & restarting..." } }
            }
            "toggle_backup_schedule" {
                $en = [bool](_GetP "enabled" $true)
                $bsCur = Read-BackupSettings
                $bsCur["enabled"] = $en
                Write-BackupSettings -Settings $bsCur
                Sync-BackupScheduledTask -Settings $bsCur
                return @{ status = "done"; result = @{ ok = $true; message = "Auto-backup schedule $(if ($en) { 'enabled' } else { 'disabled' })." } }
            }
            "load_mod_profile" {
                $mpId = ([string](_GetP "modProfileId" "")).Trim().ToLowerInvariant()
                $mp = @(Read-CustomModProfiles | Where-Object { $_.id -eq $mpId }) | Select-Object -First 1
                if (-not $mp) { return @{ status = "error"; result = @{ ok = $false; error = "Mod Profile '$mpId' not found." } } }
                $updates = @{
                    MOD_IDS           = (@($mp.mods) -join ",")
                    MAP_MOD_ID        = [string]$mp.mapModId
                    MOD_COLLECTION_ID = [string]$mp.collectionId
                }
                Write-ProfileConfigBatMap -ConfigBatPath (Get-ProfilePaths -RootDir $RootDir -ProfileId $targetId).ConfigBat -Updates $updates
                [void](Write-ProfileMeta -RootDir $RootDir -ProfileId $targetId -Meta @{ disabledMods = @($mp.disabledMods) })
                return @{ status = "done"; result = @{ ok = $true; message = "Applied Mod Profile '$($mp.name)' to '$targetId'. Restart server to load new mods." } }
            }
            default {
                return @{ status = "error"; result = @{ ok = $false; error = "Unknown action '$action'." } }
            }
        }
    } catch {
        return @{ status = "error"; result = @{ ok = $false; error = $_.Exception.Message } }
    } finally {
        if ($savedCtx) { [void](Set-ActiveProfileContext -ProfileId $savedCtx) }
    }
}

function Invoke-RemoteRelayTick {
    param([switch]$ForceSnapshot)
    $rc = Read-RemoteControlSettings
    if (-not $rc.enabled -or [string]::IsNullOrWhiteSpace($rc.portalUrl) -or ([string]$rc.remoteKey).Length -lt 16) {
        $script:RemoteLastStatus = "off"
        $script:RemoteAdminActive = $false
        return
    }
    $now = Get-Date
    $intervalSec = if ($script:RemoteAdminActive) { 3 } else { 15 }
    if (-not $ForceSnapshot -and (($now - $script:RemoteLastBeaconAt).TotalSeconds -lt $intervalSec)) {
        return
    }

    $sendFull = $ForceSnapshot -or (($now - $script:RemoteLastSnapshotAt).TotalSeconds -ge 15) -or ($script:RemotePendingResults.Count -gt 0)
    $script:RemoteLastBeaconAt = $now
    $curLogStamp = Get-ManagerLogFileStamp -RootDir $RootDir
    $logsChanged = ($ForceSnapshot -or [string]::IsNullOrEmpty($script:RemoteLastLogStamp) -or ($curLogStamp -ne $script:RemoteLastLogStamp))

    $bodyObj = @{
        hostLabel = $rc.hostLabel
        pollOnly  = (-not $sendFull)
        completed = @($script:RemotePendingResults)
    }
    if ($sendFull) {
        $bodyObj["snapshot"] = (Build-RemoteHostSnapshot -IncludeFullLogs:$logsChanged)
        $bodyObj["logsUnchanged"] = (-not $logsChanged)
        $script:RemoteLastSnapshotAt = $now
    }

    $uri = ($rc.portalUrl.TrimEnd('/')) + "/api/remote-beacon"
    $headers = @{ Authorization = "Bearer $($rc.remoteKey)" }
    try {
        $jsonBody = ConvertTo-Json -InputObject $bodyObj -Depth 8 -Compress
        $resp = Invoke-RestMethod -Uri $uri -Method POST -Headers $headers -Body ([System.Text.Encoding]::UTF8.GetBytes($jsonBody)) -ContentType "application/json; charset=utf-8" -TimeoutSec 10
        $script:RemotePendingResults.Clear()
        $script:RemoteLastStatus = "ok"
        $script:RemoteLastError = $null
        $script:RemoteAdminActive = [bool]($resp.adminActive)
        if ($sendFull -and $logsChanged) {
            $script:RemoteLastLogStamp = $curLogStamp
        }
        if (($resp.needsSnapshot -eq $true -or $resp.needsFullLogs -eq $true) -and -not $ForceSnapshot) {
            if ($resp.needsFullLogs -eq $true) { $script:RemoteLastLogStamp = "" }
            Invoke-RemoteRelayTick -ForceSnapshot
            return
        }
        $cmds = @($resp.commands)
        if ($cmds.Count -gt 0) {
            foreach ($cmd in $cmds) {
                $execRes = Invoke-RemoteRelayCommand -Command $cmd
                $script:RemotePendingResults.Add(@{
                    id     = [string]$cmd.id
                    status = [string]$execRes.status
                    result = $execRes.result
                })
            }
            # Immediately push updated snapshot + command results
            Invoke-RemoteRelayTick -ForceSnapshot
        }
    } catch {
        $script:RemoteLastStatus = "error"
        $script:RemoteLastError = $_.Exception.Message
    }
}
