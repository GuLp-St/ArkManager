$script:ArkProfilesUtf8NoBom = New-Object System.Text.UTF8Encoding($false)

function Get-ProfilesRoot {
    param([string]$RootDir)
    return (Join-Path $RootDir "profiles")
}

function Get-ClustersRoot {
    param([string]$RootDir)
    return (Join-Path $RootDir "clusters")
}

function Get-ManagerStatePath {
    param([string]$RootDir)
    return (Join-Path $RootDir "manager\manager-state.json")
}

function Sanitize-ProfileId {
    param([string]$Value, [string]$Fallback = "")
    $s = ([string]$Value).Trim().ToLowerInvariant()
    $s = ($s -replace '[^a-z0-9-]+', '-').Trim('-')
    if ($s.Length -gt 48) { $s = $s.Substring(0, 48).TrimEnd('-') }
    if ([string]::IsNullOrWhiteSpace($s)) { return $Fallback }
    return $s
}

function Read-ManagerState {
    param([string]$RootDir)
    $defaults = @{
        activeProfileId       = ""
        defaultClusterId      = "ArkManagerCluster"
        steamCmdSkipped       = $false
        serverInstallSkipped  = $false
        firewallSkipped       = $false
        tourActive            = $false
        tourStep              = 0
        tourCompleted         = $false
        logRetentionDays      = 14
        logMaxEntries         = 2000
        bootAutoStartEnabled     = $false
        bootAutoStartProfiles    = @()
        pendingAutoStartProfiles = @()
    }
    $path = Get-ManagerStatePath -RootDir $RootDir
    if (-not (Test-Path $path)) { return $defaults }
    try {
        $raw = ([System.IO.File]::ReadAllText($path, [System.Text.Encoding]::UTF8)) -replace "^\uFEFF", ""
        if ([string]::IsNullOrWhiteSpace($raw)) { return $defaults }
        $obj = $raw | ConvertFrom-Json
        if ($null -ne $obj.activeProfileId) { $defaults.activeProfileId = Sanitize-ProfileId ([string]$obj.activeProfileId) "" }
        if ($null -ne $obj.defaultClusterId -and -not [string]::IsNullOrWhiteSpace([string]$obj.defaultClusterId)) {
            $defaults.defaultClusterId = ([string]$obj.defaultClusterId).Trim()
        }
        if ($null -ne $obj.steamCmdSkipped) { $defaults.steamCmdSkipped = [bool]$obj.steamCmdSkipped }
        if ($null -ne $obj.serverInstallSkipped) { $defaults.serverInstallSkipped = [bool]$obj.serverInstallSkipped }
        if ($null -ne $obj.firewallSkipped) { $defaults.firewallSkipped = [bool]$obj.firewallSkipped }
        if ($null -ne $obj.tourActive) { $defaults.tourActive = [bool]$obj.tourActive }
        if ($null -ne $obj.tourStep) { $defaults.tourStep = [int]$obj.tourStep }
        if ($null -ne $obj.tourCompleted) { $defaults.tourCompleted = [bool]$obj.tourCompleted }
        if ($null -ne $obj.logRetentionDays) {
            $rd = [int]$obj.logRetentionDays
            if ($rd -ge 0 -and $rd -le 365) { $defaults.logRetentionDays = $rd }
        }
        if ($null -ne $obj.logMaxEntries) {
            $me = [int]$obj.logMaxEntries
            if ($me -eq 0 -or ($me -ge 50 -and $me -le 20000)) { $defaults.logMaxEntries = $me }
        }
        if ($null -ne $obj.PSObject.Properties["bootAutoStartEnabled"]) { $defaults.bootAutoStartEnabled = [bool]$obj.bootAutoStartEnabled }
        if ($null -ne $obj.PSObject.Properties["bootAutoStartProfiles"] -and $null -ne $obj.bootAutoStartProfiles) {
            $defaults.bootAutoStartProfiles = @(@($obj.bootAutoStartProfiles) | ForEach-Object { Sanitize-ProfileId ([string]$_) "" } | Where-Object { $_ } | Select-Object -Unique)
        }
        if ($null -ne $obj.PSObject.Properties["pendingAutoStartProfiles"] -and $null -ne $obj.pendingAutoStartProfiles) {
            $defaults.pendingAutoStartProfiles = @(@($obj.pendingAutoStartProfiles) | ForEach-Object { Sanitize-ProfileId ([string]$_) "" } | Where-Object { $_ } | Select-Object -Unique)
        }
    } catch { }
    return $defaults
}

function Write-ManagerState {
    param([string]$RootDir, [hashtable]$State)
    $path = Get-ManagerStatePath -RootDir $RootDir
    $parent = Split-Path -Parent $path
    if ($parent -and -not (Test-Path $parent)) { New-Item -ItemType Directory -Force -Path $parent | Out-Null }
    $clean = @{
        activeProfileId       = Sanitize-ProfileId ([string]$State.activeProfileId) ""
        defaultClusterId      = if ([string]::IsNullOrWhiteSpace([string]$State.defaultClusterId)) { "ArkManagerCluster" } else { ([string]$State.defaultClusterId).Trim() }
        steamCmdSkipped       = [bool]$State.steamCmdSkipped
        serverInstallSkipped  = [bool]$State.serverInstallSkipped
        firewallSkipped       = [bool]$State.firewallSkipped
        tourActive            = [bool]$State.tourActive
        tourStep              = if ($null -ne $State.tourStep) { [int]$State.tourStep } else { 0 }
        tourCompleted         = [bool]$State.tourCompleted
        logRetentionDays      = if ($null -ne $State.logRetentionDays) { [int]$State.logRetentionDays } else { 14 }
        logMaxEntries         = if ($null -ne $State.logMaxEntries) { [int]$State.logMaxEntries } else { 2000 }
        bootAutoStartEnabled     = [bool]$State.bootAutoStartEnabled
        bootAutoStartProfiles    = @(@($State.bootAutoStartProfiles) | ForEach-Object { Sanitize-ProfileId ([string]$_) "" } | Where-Object { $_ } | Select-Object -Unique)
        pendingAutoStartProfiles = @(@($State.pendingAutoStartProfiles) | ForEach-Object { Sanitize-ProfileId ([string]$_) "" } | Where-Object { $_ } | Select-Object -Unique)
    }
    [System.IO.File]::WriteAllText($path, (($clean | ConvertTo-Json -Depth 4) + "`r`n"), $script:ArkProfilesUtf8NoBom)
    return $clean
}

function Get-ProfilePaths {
    param([string]$RootDir, [string]$ProfileId)
    $profId = Sanitize-ProfileId -Value $ProfileId -Fallback "default"
    $profDir = Join-Path (Get-ProfilesRoot -RootDir $RootDir) $profId
    $instDir = Join-Path $profDir "instance"
    $binDir  = Join-Path $instDir "ShooterGame\Binaries\Win64"
    $savedDir = Join-Path $instDir "ShooterGame\Saved"
    $cfgDir   = Join-Path $savedDir "Config\WindowsServer"
    return @{
        ProfileId      = $profId
        ProfileDir     = $profDir
        ProfileJson    = (Join-Path $profDir "profile.json")
        ConfigBat      = (Join-Path $profDir "config.bat")
        LaunchJson     = (Join-Path $profDir "launch-options.json")
        BackupSettings = (Join-Path $profDir "backup-settings.json")
        AutoSettings   = (Join-Path $profDir "automation-settings.json")
        PortalSync     = (Join-Path $profDir "portal-sync.json")
        UpdateCache    = (Join-Path $profDir "last-update-check.json")
        PidFile        = (Join-Path $profDir "server.pid")
        BackupsDir     = (Join-Path $profDir "backups")
        InstanceDir    = $instDir
        BinDir         = $binDir
        ServerExe      = (Join-Path $binDir "ShooterGameServer.exe")
        SavedDir       = $savedDir
        ConfigDir      = $cfgDir
        GusPath        = (Join-Path $cfgDir "GameUserSettings.ini")
        GamePath       = (Join-Path $cfgDir "Game.ini")
        EnginePath     = (Join-Path $cfgDir "Engine.ini")
        LogsDir          = (Join-Path $savedDir "Logs")
        SavesDir         = (Join-Path $savedDir "SavedArks")
        ContentDir       = (Join-Path $instDir "ShooterGame\Content")
        ModsDir          = (Join-Path $instDir "ShooterGame\Content\Mods")
        WorkshopCacheDir = (Join-Path $profDir "workshop-cache")
        BanListSaved     = (Join-Path $savedDir "BanList.txt")
        BanListBin     = (Join-Path $binDir "BanList.txt")
        WhitelistPath  = (Join-Path $binDir "PlayersExclusiveJoinList.txt")
        AdminListPath  = (Join-Path $binDir "AllowedCheaterAccountIDs.txt")
    }
}

function Read-ProfileConfigBatMap {
    param([string]$ConfigBatPath)
    $map = @{}
    if (-not (Test-Path $ConfigBatPath)) { return $map }
    $raw = ([System.IO.File]::ReadAllText($ConfigBatPath, [System.Text.Encoding]::UTF8)) -replace "^\uFEFF", ""
    foreach ($line in ($raw -split "\r?\n")) {
        if ($line -match '^\s*set\s+"([^"=]+)=(.*)"\s*$') {
            $map[$Matches[1].Trim()] = $Matches[2]
        }
    }
    return $map
}

function Write-ProfileConfigBatMap {
    param([string]$ConfigBatPath, [hashtable]$Updates)
    $lines = [System.Collections.Generic.List[string]]::new()
    $written = @{}
    if (Test-Path $ConfigBatPath) {
        $raw = ([System.IO.File]::ReadAllText($ConfigBatPath, [System.Text.Encoding]::UTF8)) -replace "^\uFEFF", ""
        foreach ($line in ($raw -split "\r?\n")) {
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
    }
    foreach ($k in $Updates.Keys) {
        if (-not $written.ContainsKey($k)) {
            $val = ([string]$Updates[$k]) -replace '[\r\n"]', ''
            $lines.Add('set "' + $k + '=' + $val + '"')
        }
    }
    $parent = Split-Path -Parent $ConfigBatPath
    if ($parent -and -not (Test-Path $parent)) { New-Item -ItemType Directory -Force -Path $parent | Out-Null }
    $text = ($lines -join "`r`n")
    if (-not $text.EndsWith("`r`n")) { $text += "`r`n" }
    [System.IO.File]::WriteAllText($ConfigBatPath, $text, $script:ArkProfilesUtf8NoBom)
}

function Select-BackupsToPrune {
    param(
        [object[]]$Items,
        [string]$Policy = "smart",
        [int]$KeepTodayCount = 0,
        [int]$KeepPerDay = 1,
        [int]$DailyDays = 7,
        [int]$KeepPerWeek = 1,
        [int]$KeepWeeks = 4,
        [int]$KeepCount = 12,
        [int64]$MaxBudgetBytes = 0,
        [datetime]$Now = (Get-Date)
    )
    if ($null -eq $Items -or $Items.Count -le 1) { return @() }

    $parsed = [System.Collections.Generic.List[object]]::new()
    foreach ($it in $Items) {
        if ($null -eq $it) { continue }
        $name = ""
        if ($null -ne $it.PSObject.Properties["Name"]) { $name = [string]$it.Name }
        elseif ($null -ne $it.PSObject.Properties["name"]) { $name = [string]$it.name }

        $sizeBytes = [int64]0
        if ($null -ne $it.PSObject.Properties["Length"] -and $null -ne $it.Length) {
            try { $sizeBytes = [int64]$it.Length } catch { $sizeBytes = 0 }
        }
        elseif ($null -ne $it.PSObject.Properties["sizeBytes"] -and $null -ne $it.sizeBytes) {
            try { $sizeBytes = [int64]$it.sizeBytes } catch { $sizeBytes = 0 }
        }
        elseif ($null -ne $it.PSObject.Properties["sizeMB"] -and $null -ne $it.sizeMB) {
            try { $sizeBytes = [int64][math]::Round(([double]$it.sizeMB) * 1MB) } catch { $sizeBytes = 0 }
        }

        $ts = $null
        if ($name -match '^ark-backup-(\d{8})-(\d{6})\.zip$') {
            try {
                $ts = [DateTime]::ParseExact(
                    $Matches[1] + "-" + $Matches[2],
                    "yyyyMMdd-HHmmss",
                    [System.Globalization.CultureInfo]::InvariantCulture
                )
            } catch { $ts = $null }
        }
        if ($null -eq $ts -and $null -ne $it.PSObject.Properties["LastWriteTime"] -and $null -ne $it.LastWriteTime) {
            try { $ts = [datetime]$it.LastWriteTime } catch { $ts = $null }
        }
        if ($null -eq $ts -and $null -ne $it.PSObject.Properties["sortKey"] -and -not [string]::IsNullOrWhiteSpace([string]$it.sortKey)) {
            try {
                $ts = [DateTimeOffset]::Parse([string]$it.sortKey, [System.Globalization.CultureInfo]::InvariantCulture).LocalDateTime
            } catch { $ts = $null }
        }
        if ($null -eq $ts -and $null -ne $it.PSObject.Properties["lastModified"] -and -not [string]::IsNullOrWhiteSpace([string]$it.lastModified)) {
            try {
                $ts = [DateTime]::Parse([string]$it.lastModified, [System.Globalization.CultureInfo]::InvariantCulture)
            } catch { $ts = $null }
        }
        if ($null -eq $ts) { $ts = [datetime]::MinValue }
        $parsed.Add([PSCustomObject]@{ Item = $it; Name = $name; Ts = $ts; SizeBytes = $sizeBytes })
    }

    $sorted = @($parsed | Sort-Object @{ Expression = { $_.Ts }; Descending = $true }, @{ Expression = { $_.Name }; Descending = $true })
    if ($sorted.Count -le 1) { return @() }

    $pol = if ([string]::IsNullOrWhiteSpace($Policy)) { "smart" } else { $Policy.Trim().ToLowerInvariant() }
    $retained = [System.Collections.Generic.List[object]]::new()
    $toPrune = [System.Collections.Generic.List[object]]::new()

    if ($pol -eq "count") {
        for ($i = 0; $i -lt $sorted.Count; $i++) {
            if ($KeepCount -le 0 -or $i -lt $KeepCount) {
                $retained.Add($sorted[$i])
            }
            else {
                $toPrune.Add($sorted[$i].Item)
            }
        }
    }
    else {
        $today = $Now.Date
        $days = if ($DailyDays -lt 1) { 7 } else { $DailyDays }
        $weeks = if ($pol -eq "tiered" -and $KeepWeeks -gt 0) { $KeepWeeks } else { 0 }
        $todayCap = if ($KeepTodayCount -le 0) { 0 } else { $KeepTodayCount }
        $perDay = if ($KeepPerDay -lt 1) { 1 } else { $KeepPerDay }
        $perWeek = if ($KeepPerWeek -lt 1) { 1 } else { $KeepPerWeek }
        $dailyCutoff = $today.AddDays(-$days)
        $weeklyCutoff = $today.AddDays(-($days + ($weeks * 7)))
        $keptToday = 0
        $keptDays = @{}
        $keptWeeks = @{}

        for ($i = 0; $i -lt $sorted.Count; $i++) {
            $entry = $sorted[$i]
            $d = $entry.Ts.Date
            # Always retain the single newest backup overall
            if ($i -eq 0) {
                $retained.Add($entry)
                if ($d -ge $today) {
                    $keptToday++
                }
                elseif ($d -ge $dailyCutoff) {
                    $dayKey0 = $d.ToString("yyyy-MM-dd")
                    $keptDays[$dayKey0] = 1
                }
                elseif ($weeks -gt 0 -and $d -ge $weeklyCutoff) {
                    $wkKey0 = $d.AddDays(-([int]$d.DayOfWeek)).ToString("yyyy-MM-dd")
                    $keptWeeks[$wkKey0] = 1
                }
                continue
            }
            if ($d -ge $today) {
                if ($todayCap -le 0 -or $keptToday -lt $todayCap) {
                    $keptToday++
                    $retained.Add($entry)
                }
                else {
                    $toPrune.Add($entry.Item)
                }
            }
            elseif ($d -ge $dailyCutoff) {
                $dayKey = $d.ToString("yyyy-MM-dd")
                $curDay = if ($keptDays.ContainsKey($dayKey)) { [int]$keptDays[$dayKey] } else { 0 }
                if ($curDay -lt $perDay) {
                    $keptDays[$dayKey] = $curDay + 1
                    $retained.Add($entry)
                }
                else {
                    $toPrune.Add($entry.Item)
                }
            }
            elseif ($weeks -gt 0 -and $d -ge $weeklyCutoff) {
                $wkKey = $d.AddDays(-([int]$d.DayOfWeek)).ToString("yyyy-MM-dd")
                $curWk = if ($keptWeeks.ContainsKey($wkKey)) { [int]$keptWeeks[$wkKey] } else { 0 }
                if ($curWk -lt $perWeek) {
                    $keptWeeks[$wkKey] = $curWk + 1
                    $retained.Add($entry)
                }
                else {
                    $toPrune.Add($entry.Item)
                }
            }
            else {
                $toPrune.Add($entry.Item)
            }
        }
    }

    # Budget pruning pass: drop oldest retained backups until total size fits MaxBudgetBytes (always keep newest)
    if ($MaxBudgetBytes -gt 0 -and $retained.Count -gt 1) {
        [int64]$totalBytes = 0
        for ($i = 0; $i -lt $retained.Count; $i++) {
            $totalBytes += [int64]$retained[$i].SizeBytes
        }
        while ($retained.Count -gt 1 -and $totalBytes -gt $MaxBudgetBytes) {
            $oldestIdx = $retained.Count - 1
            $oldest = $retained[$oldestIdx]
            $totalBytes -= [int64]$oldest.SizeBytes
            $retained.RemoveAt($oldestIdx)
            $toPrune.Add($oldest.Item)
        }
    }

    return @($toPrune)
}

function Get-LocalStorageBudgetInfo {
    param(
        [string]$RootDir,
        [string]$ProfileId,
        [int]$AllocPercent = 10
    )
    $p = Get-ProfilePaths -RootDir $RootDir -ProfileId $ProfileId
    $probePath = if (Test-Path -LiteralPath $p.BackupsDir) {
        $p.BackupsDir
    }
    elseif (Test-Path -LiteralPath $p.ProfileDir) {
        $p.ProfileDir
    }
    else {
        $RootDir
    }
    $fullProbe = [System.IO.Path]::GetFullPath($probePath)
    $driveRoot = [System.IO.Path]::GetPathRoot($fullProbe)
    $di = [System.IO.DriveInfo]::new($driveRoot)

    [int64]$profileUsedBytes = 0
    $backupCount = 0
    if (Test-Path -LiteralPath $p.BackupsDir) {
        foreach ($zf in @(Get-ChildItem -LiteralPath $p.BackupsDir -Filter "*.zip" -File -ErrorAction SilentlyContinue)) {
            $profileUsedBytes += [int64]$zf.Length
            $backupCount++
        }
    }

    [int64]$allBackupsBytes = 0
    foreach ($lid in @(Get-LocalProfileIds -RootDir $RootDir)) {
        $lp = Get-ProfilePaths -RootDir $RootDir -ProfileId $lid
        if (Test-Path -LiteralPath $lp.BackupsDir) {
            foreach ($zf in @(Get-ChildItem -LiteralPath $lp.BackupsDir -Filter "*.zip" -File -ErrorAction SilentlyContinue)) {
                $allBackupsBytes += [int64]$zf.Length
            }
        }
    }

    [int64]$totalBytes = [int64]$di.TotalSize
    [int64]$freeBytes = [int64]$di.AvailableFreeSpace
    [int64]$usableBytes = $freeBytes + $allBackupsBytes

    [int64]$avgBackupBytes = 0
    if ($backupCount -gt 0) {
        $avgBackupBytes = [int64][math]::Round([double]$profileUsedBytes / [double]$backupCount)
    }
    else {
        [int64]$savesSize = 0
        if (Test-Path -LiteralPath $p.SavesDir) {
            foreach ($sf in @(Get-ChildItem -LiteralPath $p.SavesDir -File -Recurse -ErrorAction SilentlyContinue)) {
                $savesSize += [int64]$sf.Length
            }
        }
        if ($savesSize -gt 0) {
            $avgBackupBytes = [int64][math]::Max(25MB, [math]::Round([double]$savesSize * 0.65))
        }
        else {
            $avgBackupBytes = [int64]50MB
        }
    }

    $pct = [math]::Min(90, [math]::Max(1, $AllocPercent))
    [int64]$budgetBytes = [int64][math]::Floor([double]$usableBytes * ($pct / 100.0))

    return @{
        driveName        = $driveRoot
        totalBytes       = $totalBytes
        freeBytes        = $freeBytes
        usableBytes      = $usableBytes
        profileUsedBytes = $profileUsedBytes
        allBackupsBytes  = $allBackupsBytes
        backupCount      = $backupCount
        avgBackupBytes   = $avgBackupBytes
        allocPercent     = $pct
        budgetBytes      = $budgetBytes
    }
}

function Format-StorageBytes {
    param([int64]$Bytes)
    if ($Bytes -le 0) { return "0 B" }
    if ($Bytes -ge 1GB) { return ("{0:N2} GB" -f ($Bytes / 1GB)) }
    if ($Bytes -ge 1MB) { return ("{0:N1} MB" -f ($Bytes / 1MB)) }
    return ("{0:N0} KB" -f ($Bytes / 1KB))
}

function Get-StorageBudgetWarnings {
    param(
        [string]$Label = "Local",
        [int64]$UsedBytes = 0,
        [int64]$BudgetBytes = 0,
        [int64]$AvgBackupBytes = 0,
        [int]$AllocPercent = 10,
        [bool]$Enabled = $true
    )
    if (-not $Enabled -or $BudgetBytes -le 0) { return @() }
    $warnings = [System.Collections.Generic.List[object]]::new()
    $bTxt = Format-StorageBytes -Bytes $BudgetBytes
    $uTxt = Format-StorageBytes -Bytes $UsedBytes

    if ($AvgBackupBytes -gt 0) {
        $aTxt = Format-StorageBytes -Bytes $AvgBackupBytes
        $estCount = [int][math]::Floor([double]$BudgetBytes / [double]$AvgBackupBytes)
        if ($BudgetBytes -lt ($AvgBackupBytes * 2)) {
            $warnings.Add(@{
                level   = "err"
                code    = "budget_too_small"
                label   = $Label
                message = "$Label backup budget ($bTxt at ${AllocPercent}%) is too small to hold even 2 backups (avg $aTxt). Increase the percentage or free up space."
            })
        }
        elseif ($BudgetBytes -lt ($AvgBackupBytes * 5)) {
            $warnings.Add(@{
                level   = "warn"
                code    = "budget_tight"
                label   = $Label
                message = "$Label backup budget ($bTxt at ${AllocPercent}%) only fits ~$estCount backups (avg $aTxt). Consider increasing the percentage or freeing up space."
            })
        }
    }

    $usedPctOfBudget = [int][math]::Round(([double]$UsedBytes / [double]$BudgetBytes) * 100.0)
    if ($UsedBytes -ge $BudgetBytes) {
        $warnings.Add(@{
            level   = "err"
            code    = "budget_exceeded"
            label   = $Label
            message = "$Label backups ($uTxt) reached/exceeded your ${AllocPercent}% budget ($bTxt, ${usedPctOfBudget}%) - oldest backups will be pruned. Increase the percentage or free up space."
        })
    }
    elseif ($UsedBytes -ge [int64][math]::Floor([double]$BudgetBytes * 0.80)) {
        $warnings.Add(@{
            level   = "warn"
            code    = "budget_near_max"
            label   = $Label
            message = "$Label backups ($uTxt) are at ${usedPctOfBudget}% of your ${AllocPercent}% budget ($bTxt) - approaching max limit. Increase the percentage or free up space to keep more history."
        })
    }

    return @($warnings)
}

function Read-ProfileMeta {
    param([string]$RootDir, [string]$ProfileId)
    $p = Get-ProfilePaths -RootDir $RootDir -ProfileId $ProfileId
    $nowIso = (Get-Date).ToUniversalTime().ToString("o")
    $defaults = @{
        profileId            = $p.ProfileId
        displayName          = $p.ProfileId
        createdAt            = $nowIso
        updatedAt            = $nowIso
        backupMode           = "local"
        cloudAutoSync        = $false
        cloudRetentionPolicy = "smart"
        cloudKeepTodayCount  = 0
        cloudKeepPerDay      = 1
        cloudKeepDays        = 7
        cloudKeepPerWeek     = 1
        cloudKeepWeeks       = 4
        cloudKeepCount       = 15
        cloudAllocEnabled    = $true
        cloudAllocPercent    = 80
        clusterEnabled       = $false
        clusterId            = "ArkManagerCluster"
        networkMode          = "auto"
        vpnProvider          = "auto"
        customHost           = ""
        disabledMods         = @()
        lastRestoredBackup   = $null
        lastCrash            = $null
        bootStats            = $null
    }
    if (-not (Test-Path $p.ProfileJson)) { return $defaults }
    try {
        $raw = ([System.IO.File]::ReadAllText($p.ProfileJson, [System.Text.Encoding]::UTF8)) -replace "^\uFEFF", ""
        if ([string]::IsNullOrWhiteSpace($raw)) { return $defaults }
        $obj = $raw | ConvertFrom-Json
        if ($null -ne $obj.displayName -and -not [string]::IsNullOrWhiteSpace([string]$obj.displayName)) { $defaults.displayName = [string]$obj.displayName }
        if ($null -ne $obj.createdAt) { $defaults.createdAt = [string]$obj.createdAt }
        if ($null -ne $obj.updatedAt) { $defaults.updatedAt = [string]$obj.updatedAt }
        if ($null -ne $obj.cloudAutoSync) { $defaults.cloudAutoSync = [bool]$obj.cloudAutoSync }
        if ($null -ne $obj.backupMode -and @("local","cloud","both") -contains ([string]$obj.backupMode).ToLowerInvariant()) {
            $defaults.backupMode = ([string]$obj.backupMode).ToLowerInvariant()
            $defaults.cloudAutoSync = ($defaults.backupMode -ne "local")
        }
        else {
            $defaults.backupMode = if ($defaults.cloudAutoSync) { "both" } else { "local" }
        }
        if ($null -ne $obj.cloudKeepCount) { $defaults.cloudKeepCount = [int]$obj.cloudKeepCount }
        if ($null -ne $obj.PSObject.Properties["cloudRetentionPolicy"] -and @("smart", "count", "tiered") -contains ([string]$obj.cloudRetentionPolicy).ToLowerInvariant()) {
            $defaults.cloudRetentionPolicy = ([string]$obj.cloudRetentionPolicy).ToLowerInvariant()
        }
        if ($null -ne $obj.PSObject.Properties["cloudKeepTodayCount"]) {
            $ktc = [int]$obj.cloudKeepTodayCount
            if ($ktc -lt 0) { $ktc = 0 }
            if ($ktc -gt 100) { $ktc = 100 }
            $defaults.cloudKeepTodayCount = $ktc
        }
        if ($null -ne $obj.PSObject.Properties["cloudKeepPerDay"]) {
            $kpd = [int]$obj.cloudKeepPerDay
            if ($kpd -lt 1) { $kpd = 1 }
            if ($kpd -gt 24) { $kpd = 24 }
            $defaults.cloudKeepPerDay = $kpd
        }
        if ($null -ne $obj.PSObject.Properties["cloudKeepDays"]) {
            $kd = [int]$obj.cloudKeepDays
            if ($kd -lt 1) { $kd = 1 }
            if ($kd -gt 90) { $kd = 90 }
            $defaults.cloudKeepDays = $kd
        }
        if ($null -ne $obj.PSObject.Properties["cloudKeepPerWeek"]) {
            $kpw = [int]$obj.cloudKeepPerWeek
            if ($kpw -lt 1) { $kpw = 1 }
            if ($kpw -gt 10) { $kpw = 10 }
            $defaults.cloudKeepPerWeek = $kpw
        }
        if ($null -ne $obj.PSObject.Properties["cloudKeepWeeks"]) {
            $kw = [int]$obj.cloudKeepWeeks
            if ($kw -lt 0) { $kw = 0 }
            if ($kw -gt 52) { $kw = 52 }
            $defaults.cloudKeepWeeks = $kw
        }
        if ($null -ne $obj.PSObject.Properties["cloudAllocEnabled"]) {
            $defaults.cloudAllocEnabled = [bool]$obj.cloudAllocEnabled
        }
        if ($null -ne $obj.PSObject.Properties["cloudAllocPercent"]) {
            $cap = [int]$obj.cloudAllocPercent
            if ($cap -lt 1) { $cap = 1 }
            if ($cap -gt 90) { $cap = 90 }
            $defaults.cloudAllocPercent = $cap
        }
        if ($null -ne $obj.clusterEnabled) { $defaults.clusterEnabled = [bool]$obj.clusterEnabled }
        if ($null -ne $obj.clusterId -and -not [string]::IsNullOrWhiteSpace([string]$obj.clusterId)) { $defaults.clusterId = ([string]$obj.clusterId).Trim() }
        if ($null -ne $obj.networkMode -and @("auto","public","vpn","lan") -contains ([string]$obj.networkMode).ToLowerInvariant()) {
            $defaults.networkMode = ([string]$obj.networkMode).ToLowerInvariant()
        }
        if ($null -ne $obj.vpnProvider -and @("auto","tailscale","zerotier","radmin","hamachi","custom") -contains ([string]$obj.vpnProvider).ToLowerInvariant()) {
            $defaults.vpnProvider = ([string]$obj.vpnProvider).ToLowerInvariant()
        }
        if ($null -ne $obj.PSObject.Properties["lastCrash"] -and $null -ne $obj.lastCrash) {
            $lc = $obj.lastCrash
            if ($null -ne $lc.PSObject.Properties["at"] -and $lc.at) {
                $defaults.lastCrash = @{
                    at              = [string]$lc.at
                    reason          = if ($null -ne $lc.PSObject.Properties["reason"]) { [string]$lc.reason } else { "Server exited unexpectedly." }
                    logFile         = if ($null -ne $lc.PSObject.Properties["logFile"]) { [string]$lc.logFile } else { "" }
                    crashStackFound = if ($null -ne $lc.PSObject.Properties["crashStackFound"]) { [bool]$lc.crashStackFound } else { $false }
                    dismissed       = if ($null -ne $lc.PSObject.Properties["dismissed"]) { [bool]$lc.dismissed } else { $false }
                }
            }
        }
        if ($null -ne $obj.PSObject.Properties["bootStats"] -and $null -ne $obj.bootStats) {
            $bsObj = $obj.bootStats
            $bsSamples = @()
            if ($null -ne $bsObj.PSObject.Properties["samples"] -and $bsObj.samples) {
                $bsSamples = @(@($bsObj.samples) | ForEach-Object { try { [int]$_ } catch { 0 } } | Where-Object { $_ -gt 0 })
            }
            $bsAvg = if ($null -ne $bsObj.PSObject.Properties["avgSec"]) { [int]$bsObj.avgSec } else { 0 }
            $bsLast = if ($null -ne $bsObj.PSObject.Properties["lastSec"]) { [int]$bsObj.lastSec } else { 0 }
            if ($bsAvg -gt 0 -or $bsLast -gt 0) {
                $defaults.bootStats = @{
                    lastSec   = $bsLast
                    avgSec    = if ($bsAvg -gt 0) { $bsAvg } else { $bsLast }
                    samples   = @($bsSamples)
                    mapName   = if ($null -ne $bsObj.PSObject.Properties["mapName"]) { [string]$bsObj.mapName } else { "" }
                    modCount  = if ($null -ne $bsObj.PSObject.Properties["modCount"]) { [int]$bsObj.modCount } else { 0 }
                    updatedAt = if ($null -ne $bsObj.PSObject.Properties["updatedAt"]) { [string]$bsObj.updatedAt } else { "" }
                }
            }
        }
        if ($null -ne $obj.customHost) { $defaults.customHost = ([string]$obj.customHost).Trim() }
        if ($null -ne $obj.PSObject.Properties["disabledMods"] -and $null -ne $obj.disabledMods) {
            $dmList = [System.Collections.Generic.List[string]]::new()
            foreach ($dm in @($obj.disabledMods)) {
                $dmClean = ([string]$dm).Trim() -replace '[^\d]', ''
                if ($dmClean -match '^\d+$' -and -not $dmList.Contains($dmClean)) {
                    $dmList.Add($dmClean)
                }
            }
            $defaults.disabledMods = @($dmList)
        }
        if ($null -ne $obj.PSObject.Properties["lastRestoredBackup"] -and $null -ne $obj.lastRestoredBackup) {
            $lrb = $obj.lastRestoredBackup
            $lrbName = if ($null -ne $lrb.PSObject.Properties["name"]) { ([string]$lrb.name).Trim() } else { "" }
            if (-not [string]::IsNullOrWhiteSpace($lrbName)) {
                $lrbCats = @()
                if ($null -ne $lrb.PSObject.Properties["categories"] -and $null -ne $lrb.categories) {
                    $lrbCats = @(@($lrb.categories) | ForEach-Object { ([string]$_).Trim() } | Where-Object { $_ })
                }
                $defaults.lastRestoredBackup = @{
                    name       = $lrbName
                    source     = if ($null -ne $lrb.PSObject.Properties["source"] -and $lrb.source) { ([string]$lrb.source).Trim() } else { "local" }
                    restoredAt = if ($null -ne $lrb.PSObject.Properties["restoredAt"] -and $lrb.restoredAt) { ([string]$lrb.restoredAt).Trim() } else { "" }
                    categories = $lrbCats
                }
            }
        }
    } catch { }
    return $defaults
}

function Get-ActiveRestoredBackupInfo {
    param([string]$RootDir, [string]$ProfileId)
    $meta = Read-ProfileMeta -RootDir $RootDir -ProfileId $ProfileId
    $lrb = $meta.lastRestoredBackup
    if ($null -eq $lrb -or [string]::IsNullOrWhiteSpace([string]$lrb.name)) { return $null }

    $p = Get-ProfilePaths -RootDir $RootDir -ProfileId $ProfileId
    $liveWorldFile = ""
    $liveWorldSizeMB = 0.0
    $liveWorldModifiedAt = ""
    $modifiedSinceRestore = $false

    if (Test-Path -LiteralPath $p.SavesDir) {
        $cfg = Read-ProfileConfigBatMap -ConfigBatPath $p.ConfigBat
        $mapName = if ($cfg["MAP_NAME"]) { $cfg["MAP_NAME"].Trim() } else { "" }
        $arkFile = $null
        if ($mapName) {
            $candidate = Join-Path $p.SavesDir ($mapName + ".ark")
            if (Test-Path -LiteralPath $candidate) { $arkFile = Get-Item -LiteralPath $candidate -ErrorAction SilentlyContinue }
        }
        if ($null -eq $arkFile) {
            $arkFile = Get-ChildItem -LiteralPath $p.SavesDir -Filter "*.ark" -File -ErrorAction SilentlyContinue |
                Where-Object { -not (Test-IsRedundantArkSnapshotFile -FileName $_.Name) } |
                Sort-Object Length -Descending |
                Select-Object -First 1
        }
        if ($null -ne $arkFile) {
            $liveWorldFile = $arkFile.Name
            $liveWorldSizeMB = [math]::Round($arkFile.Length / 1MB, 2)
            $liveWorldModifiedAt = $arkFile.LastWriteTime.ToString("yyyy-MM-dd HH:mm:ss")
            if (-not [string]::IsNullOrWhiteSpace([string]$lrb.restoredAt)) {
                try {
                    $restoredUtc = [DateTimeOffset]::Parse([string]$lrb.restoredAt, [System.Globalization.CultureInfo]::InvariantCulture).UtcDateTime
                    if ($arkFile.LastWriteTimeUtc -gt $restoredUtc.AddSeconds(10)) {
                        $modifiedSinceRestore = $true
                    }
                } catch { }
            }
        }
    }

    return @{
        name                 = [string]$lrb.name
        source               = if ($lrb.source) { [string]$lrb.source } else { "local" }
        restoredAt           = [string]$lrb.restoredAt
        categories           = @($lrb.categories)
        liveWorldFile        = $liveWorldFile
        liveWorldSizeMB      = $liveWorldSizeMB
        liveWorldModifiedAt  = $liveWorldModifiedAt
        modifiedSinceRestore = $modifiedSinceRestore
    }
}

function Write-ProfileMeta {
    param([string]$RootDir, [string]$ProfileId, [hashtable]$Meta)
    $p = Get-ProfilePaths -RootDir $RootDir -ProfileId $ProfileId
    if (-not (Test-Path $p.ProfileDir)) { New-Item -ItemType Directory -Force -Path $p.ProfileDir | Out-Null }
    $cur = Read-ProfileMeta -RootDir $RootDir -ProfileId $p.ProfileId
    $hasBackupMode = $Meta.ContainsKey("backupMode") -and $null -ne $Meta["backupMode"]
    $hasCloudAuto = $Meta.ContainsKey("cloudAutoSync") -and $null -ne $Meta["cloudAutoSync"]
    foreach ($k in @($Meta.Keys)) {
        if ($k -eq "disabledMods" -and $null -ne $Meta[$k]) {
            $cur[$k] = @($Meta[$k])
        }
        elseif ($k -eq "lastCrash" -or $k -eq "bootStats") {
            $cur[$k] = $Meta[$k]
        }
        elseif ($null -ne $Meta[$k]) {
            $cur[$k] = $Meta[$k]
        }
    }
    if ($hasBackupMode) {
        $bm = ([string]$cur.backupMode).Trim().ToLowerInvariant()
        if (@("local","cloud","both") -notcontains $bm) { $bm = "local" }
        $cur.backupMode = $bm
        $cur.cloudAutoSync = ($bm -ne "local")
    }
    elseif ($hasCloudAuto) {
        if ([bool]$cur.cloudAutoSync) {
            $cur.backupMode = if ($cur.backupMode -eq "cloud") { "cloud" } else { "both" }
        }
        else {
            $cur.backupMode = "local"
        }
    }
    $cur.profileId = $p.ProfileId
    $cur.updatedAt = (Get-Date).ToUniversalTime().ToString("o")
    if ([string]::IsNullOrWhiteSpace([string]$cur.displayName)) { $cur.displayName = $p.ProfileId }
    if ([string]::IsNullOrWhiteSpace([string]$cur.clusterId)) { $cur.clusterId = "ArkManagerCluster" }
    [System.IO.File]::WriteAllText($p.ProfileJson, (($cur | ConvertTo-Json -Depth 5) + "`r`n"), $script:ArkProfilesUtf8NoBom)
    return $cur
}

function Test-IsReparsePoint {
    param([string]$Path)
    $item = Get-Item -LiteralPath $Path -Force -ErrorAction SilentlyContinue
    if ($null -eq $item) { return $false }
    return [bool]($item.Attributes -band [System.IO.FileAttributes]::ReparsePoint)
}

function New-DirectoryJunctionSafe {
    param([string]$LinkPath, [string]$TargetPath)
    if (-not (Test-Path -LiteralPath $TargetPath)) { return $false }
    $normTarget = [System.IO.Path]::GetFullPath($TargetPath).TrimEnd('\')
    $existing = Get-Item -LiteralPath $LinkPath -Force -ErrorAction SilentlyContinue
    if ($null -ne $existing) {
        if ($existing.Attributes -band [System.IO.FileAttributes]::ReparsePoint) {
            try {
                $curTargetRaw = if ($existing.Target) { [string]($existing.Target | Select-Object -First 1) } else { "" }
                $curTarget = if ($curTargetRaw) { [System.IO.Path]::GetFullPath($curTargetRaw).TrimEnd('\') } else { "" }
                if ($curTarget -ieq $normTarget -and (Test-Path -LiteralPath $curTarget)) { return $true }
            } catch { }
            [System.IO.Directory]::Delete($LinkPath, $false)
        } else {
            # Do not overwrite a real directory with a junction
            return $false
        }
    }
    $parent = Split-Path -Parent $LinkPath
    if ($parent -and -not (Test-Path -LiteralPath $parent)) {
        New-Item -ItemType Directory -Force -Path $parent | Out-Null
    }
    $null = & cmd.exe /c "mklink /J `"$LinkPath`" `"$normTarget`"" 2>&1
    $created = Get-Item -LiteralPath $LinkPath -Force -ErrorAction SilentlyContinue
    return ($LASTEXITCODE -eq 0 -and $null -ne $created -and [bool]($created.Attributes -band [System.IO.FileAttributes]::ReparsePoint))
}

function Remove-ProfileInstanceSafe {
    param([string]$InstanceDir)
    if (-not (Test-Path -LiteralPath $InstanceDir)) { return }

    # Walk directory tree WITHOUT following reparse points and unlink EVERY junction first
    $stack = [System.Collections.Generic.Stack[string]]::new()
    $junctions = [System.Collections.Generic.List[string]]::new()
    $stack.Push([System.IO.Path]::GetFullPath($InstanceDir))

    while ($stack.Count -gt 0) {
        $dir = $stack.Pop()
        $subDirs = @()
        try {
            $subDirs = [System.IO.Directory]::GetDirectories($dir)
        } catch { continue }
        foreach ($sd in $subDirs) {
            if (Test-IsReparsePoint -Path $sd) {
                $junctions.Add($sd)
            } else {
                $stack.Push($sd)
            }
        }
    }

    # Delete junctions deepest-first with non-recursive Directory.Delete(path, false)
    foreach ($j in ($junctions | Sort-Object { $_.Length } -Descending)) {
        if (Test-Path -LiteralPath $j) {
            [System.IO.Directory]::Delete($j, $false)
        }
    }

    # Verify zero reparse points remain before removing real files
    if (Test-Path -LiteralPath $InstanceDir) {
        $checkStack = [System.Collections.Generic.Stack[string]]::new()
        $checkStack.Push([System.IO.Path]::GetFullPath($InstanceDir))
        while ($checkStack.Count -gt 0) {
            $d = $checkStack.Pop()
            foreach ($sd in ([System.IO.Directory]::GetDirectories($d))) {
                if (Test-IsReparsePoint -Path $sd) {
                    throw "Aborting delete: reparse point still present at $sd"
                }
                $checkStack.Push($sd)
            }
        }
        try {
            Remove-Item -LiteralPath $InstanceDir -Recurse -Force -ErrorAction Stop
        } catch {
            $normInst = [System.IO.Path]::GetFullPath($InstanceDir).TrimEnd('\')
            $emptyDir = Join-Path ([System.IO.Path]::GetTempPath()) ("ark-empty-" + [Guid]::NewGuid().ToString("N"))
            try {
                New-Item -ItemType Directory -Force -Path $emptyDir | Out-Null
                $null = & robocopy.exe $emptyDir $normInst /MIR /XJ /R:2 /W:1 /NFL /NDL /NJH /NJS /NC /NS /NP 2>&1
                if ($LASTEXITCODE -ge 8) { throw "robocopy /MIR failed with exit code $LASTEXITCODE" }
            } finally {
                if (Test-Path -LiteralPath $emptyDir) {
                    Remove-Item -LiteralPath $emptyDir -Recurse -Force -ErrorAction SilentlyContinue
                }
            }
            if (Test-Path -LiteralPath $normInst) {
                $null = & cmd.exe /c "rd /s /q `"\\?\$normInst`"" 2>&1
            }
            if (Test-Path -LiteralPath $normInst) {
                Remove-Item -LiteralPath $normInst -Recurse -Force -ErrorAction Stop
            }
        }
    }
}

function Sync-HardlinkOrCopyFile {
    param([System.IO.FileInfo]$SrcFile, [string]$DstPath)
    $parent = Split-Path -Parent $DstPath
    if ($parent -and -not (Test-Path -LiteralPath $parent)) {
        New-Item -ItemType Directory -Force -Path $parent | Out-Null
    }
    $needsLink = $true
    if (Test-Path -LiteralPath $DstPath) {
        $di = Get-Item -LiteralPath $DstPath -Force
        if ($di.Length -eq $SrcFile.Length -and $di.LastWriteTimeUtc -eq $SrcFile.LastWriteTimeUtc) {
            $needsLink = $false
        } else {
            Remove-Item -LiteralPath $DstPath -Force -ErrorAction SilentlyContinue
        }
    }
    if ($needsLink) {
        try {
            New-Item -ItemType HardLink -Path $DstPath -Target $SrcFile.FullName -ErrorAction Stop | Out-Null
        } catch {
            Copy-Item -LiteralPath $SrcFile.FullName -Destination $DstPath -Force
        }
    }
}

function Sync-ProfileInstance {
    param([string]$RootDir, [string]$ProfileId)
    $p = Get-ProfilePaths -RootDir $RootDir -ProfileId $ProfileId
    $sharedServer = Join-Path $RootDir "server"

    foreach ($dir in @($p.ProfileDir, $p.BackupsDir, $p.InstanceDir, $p.BinDir, $p.SavedDir, $p.ConfigDir, $p.SavesDir, $p.LogsDir)) {
        if (-not (Test-Path -LiteralPath $dir)) {
            New-Item -ItemType Directory -Force -Path $dir | Out-Null
        }
    }

    if (-not (Test-Path -LiteralPath $sharedServer)) {
        return @{ ok = $true; linked = $false; note = "Shared server/ folder not populated yet." }
    }

    $hardlinkCount = 0

    # 1. Top-level items inside server\ (Engine, steamapps, etc. - keep ShooterGame separate)
    foreach ($item in @(Get-ChildItem -LiteralPath $sharedServer -Force -ErrorAction SilentlyContinue)) {
        if ($item.PSIsContainer) {
            if ($item.Name -ieq "ShooterGame") { continue }
            [void](New-DirectoryJunctionSafe -LinkPath (Join-Path $p.InstanceDir $item.Name) -TargetPath $item.FullName)
        } else {
            Sync-HardlinkOrCopyFile -SrcFile $item -DstPath (Join-Path $p.InstanceDir $item.Name)
            $hardlinkCount++
        }
    }

    # 2. Items inside server\ShooterGame\ (ShooterGame.uproject, AssetRegistry.bin, Content, Config, SeekFreeContent, Plugins, etc.)
    $sharedGameDir = Join-Path $sharedServer "ShooterGame"
    $instGameDir = Join-Path $p.InstanceDir "ShooterGame"
    if (Test-Path -LiteralPath $sharedGameDir) {
        if (-not (Test-Path -LiteralPath $instGameDir)) {
            New-Item -ItemType Directory -Force -Path $instGameDir | Out-Null
        }
        foreach ($item in @(Get-ChildItem -LiteralPath $sharedGameDir -Force -ErrorAction SilentlyContinue)) {
            if ($item.PSIsContainer) {
                if ($item.Name -ieq "Binaries" -or $item.Name -ieq "Saved" -or $item.Name -ieq "Content") { continue }
                [void](New-DirectoryJunctionSafe -LinkPath (Join-Path $instGameDir $item.Name) -TargetPath $item.FullName)
            } else {
                Sync-HardlinkOrCopyFile -SrcFile $item -DstPath (Join-Path $instGameDir $item.Name)
                $hardlinkCount++
            }
        }
    }

    # 2b. Per-profile Content\Mods isolation (junction non-Mods Content dirs; keep Mods real per profile)
    $sharedContentDir = Join-Path $sharedGameDir "Content"
    if (Test-Path -LiteralPath $sharedContentDir) {
        if (Test-Path -LiteralPath $p.ContentDir) {
            try {
                $cItem = Get-Item -LiteralPath $p.ContentDir -Force -ErrorAction Stop
                if ($cItem.Attributes -band [System.IO.FileAttributes]::ReparsePoint) {
                    # Legacy Content junction: unlink safely WITHOUT touching shared server\ShooterGame\Content
                    [System.IO.Directory]::Delete($p.ContentDir, $false)
                }
            } catch {
                throw "Failed to unlink legacy Content junction '$($p.ContentDir)'. Stop the server first and retry. ($($_.Exception.Message))"
            }
        }
        foreach ($dNew in @($p.ContentDir, $p.ModsDir)) {
            if (-not (Test-Path -LiteralPath $dNew)) {
                New-Item -ItemType Directory -Force -Path $dNew | Out-Null
            }
        }
        foreach ($item in @(Get-ChildItem -LiteralPath $sharedContentDir -Force -ErrorAction SilentlyContinue)) {
            if ($item.PSIsContainer) {
                if ($item.Name -ieq "Mods") { continue }
                [void](New-DirectoryJunctionSafe -LinkPath (Join-Path $p.ContentDir $item.Name) -TargetPath $item.FullName)
            } else {
                Sync-HardlinkOrCopyFile -SrcFile $item -DstPath (Join-Path $p.ContentDir $item.Name)
                $hardlinkCount++
            }
        }
        $sharedModsDir = Join-Path $sharedContentDir "Mods"
        if (Test-Path -LiteralPath $sharedModsDir) {
            # Junction/hardlink ONLY official/built-in DLC items (non-numeric names or Primitive Plus 111111111)
            foreach ($mItem in @(Get-ChildItem -LiteralPath $sharedModsDir -Force -ErrorAction SilentlyContinue)) {
                if ($mItem.PSIsContainer) {
                    if ($mItem.Name -notmatch '^\d+$' -or $mItem.Name -eq "111111111") {
                        [void](New-DirectoryJunctionSafe -LinkPath (Join-Path $p.ModsDir $mItem.Name) -TargetPath $mItem.FullName)
                    }
                } else {
                    $baseNoExt = [System.IO.Path]::GetFileNameWithoutExtension($mItem.Name)
                    if ($mItem.Extension -ieq ".mod" -and ($baseNoExt -notmatch '^\d+$' -or $baseNoExt -eq "111111111")) {
                        Sync-HardlinkOrCopyFile -SrcFile $mItem -DstPath (Join-Path $p.ModsDir $mItem.Name)
                        $hardlinkCount++
                    }
                }
            }
        }
    }

    # 3. Items inside server\ShooterGame\Binaries\ (ThirdParty, etc. - keep Win64 separate for per-profile lists)
    $sharedBinariesRoot = Join-Path $sharedServer "ShooterGame\Binaries"
    $instBinariesRoot = Join-Path $p.InstanceDir "ShooterGame\Binaries"
    if (Test-Path -LiteralPath $sharedBinariesRoot) {
        if (-not (Test-Path -LiteralPath $instBinariesRoot)) {
            New-Item -ItemType Directory -Force -Path $instBinariesRoot | Out-Null
        }
        foreach ($item in @(Get-ChildItem -LiteralPath $sharedBinariesRoot -Force -ErrorAction SilentlyContinue)) {
            if ($item.PSIsContainer) {
                if ($item.Name -ieq "Win64") { continue }
                [void](New-DirectoryJunctionSafe -LinkPath (Join-Path $instBinariesRoot $item.Name) -TargetPath $item.FullName)
            } else {
                Sync-HardlinkOrCopyFile -SrcFile $item -DstPath (Join-Path $instBinariesRoot $item.Name)
                $hardlinkCount++
            }
        }
    }

    # 4. Files & subdirectories inside server\ShooterGame\Binaries\Win64\ (skip per-profile ban/whitelist/admin lists & logs)
    $sharedBin = Join-Path $sharedServer "ShooterGame\Binaries\Win64"
    $excludedFiles = @("banlist.txt", "playersexclusivejoinlist.txt", "allowedcheateraccountids.txt")
    if (Test-Path -LiteralPath $sharedBin) {
        foreach ($f in @(Get-ChildItem -LiteralPath $sharedBin -File -Force -ErrorAction SilentlyContinue)) {
            $fl = $f.Name.ToLowerInvariant()
            if ($excludedFiles -contains $fl -or $fl.EndsWith(".log")) { continue }
            Sync-HardlinkOrCopyFile -SrcFile $f -DstPath (Join-Path $p.BinDir $f.Name)
            $hardlinkCount++
        }
        # Link subdirectories inside Binaries\Win64 (e.g. BattlEye)
        foreach ($sd in @(Get-ChildItem -LiteralPath $sharedBin -Directory -Force -ErrorAction SilentlyContinue)) {
            [void](New-DirectoryJunctionSafe -LinkPath (Join-Path $p.BinDir $sd.Name) -TargetPath $sd.FullName)
        }
    }

    [void](Sync-ProfileWorkshopModLinks -RootDir $RootDir -ProfileId $ProfileId)
    return @{ ok = $true; linked = $true; hardlinks = $hardlinkCount }
}

function Get-ModVaultPaths {
    param([string]$RootDir)
    $vaultRoot = Join-Path $RootDir "mods-store"
    return @{
        VaultRoot        = $vaultRoot
        ExtractedDir     = (Join-Path $vaultRoot "extracted")
        WorkshopCacheDir = (Join-Path $vaultRoot "workshop-cache")
    }
}

function Get-InstalledVaultMods {
    param([string]$RootDir)
    $vault = Get-ModVaultPaths -RootDir $RootDir
    $seen = [System.Collections.Generic.HashSet[string]]::new([System.StringComparer]::OrdinalIgnoreCase)
    $items = [System.Collections.Generic.List[object]]::new()

    $sources = @(
        @{ dir = $vault.ExtractedDir; source = "vault" },
        @{ dir = (Join-Path $RootDir "server\ShooterGame\Content\Mods"); source = "legacy" }
    )
    foreach ($src in $sources) {
        if (-not (Test-Path -LiteralPath $src.dir)) { continue }
        foreach ($d in @(Get-ChildItem -LiteralPath $src.dir -Directory -Force -ErrorAction SilentlyContinue)) {
            if ($d.Name -notmatch '^\d+$' -or $d.Name -eq "111111111") { continue }
            if ($seen.Contains($d.Name)) { continue }
            if (Test-ModFullyInstalled -ModsDir $src.dir -ModId $d.Name) {
                [void]$seen.Add($d.Name)
                $items.Add(@{ id = $d.Name; source = $src.source })
            }
        }
    }
    return @($items | Sort-Object { $_.id })
}

function Sync-ProfileWorkshopModLinks {
    param([string]$RootDir, [string]$ProfileId)
    $p = Get-ProfilePaths -RootDir $RootDir -ProfileId $ProfileId
    $vault = Get-ModVaultPaths -RootDir $RootDir
    if (-not (Test-Path -LiteralPath $p.ModsDir)) {
        New-Item -ItemType Directory -Force -Path $p.ModsDir | Out-Null
    }

    $cfgMap = Read-ProfileConfigBatMap -ConfigBatPath $p.ConfigBat
    $wantIds = [System.Collections.Generic.HashSet[string]]::new([System.StringComparer]::OrdinalIgnoreCase)
    foreach ($rawVal in @($cfgMap["MAP_MOD_ID"], $cfgMap["MOD_IDS"])) {
        if ([string]::IsNullOrWhiteSpace($rawVal)) { continue }
        foreach ($tok in @($rawVal -split ',')) {
            $t = $tok.Trim()
            if ($t -match '[?&]id=(\d+)') { $t = $Matches[1] }
            $t = ($t -replace '[^\d]', '')
            if ($t -match '^\d+$' -and $t -ne "111111111") {
                [void]$wantIds.Add($t)
            }
        }
    }

    $linkedCount = 0
    foreach ($mid in @($wantIds)) {
        if (Test-ModFullyInstalled -ModsDir $vault.ExtractedDir -ModId $mid) {
            $srcDir = Join-Path $vault.ExtractedDir $mid
            $dstDir = Join-Path $p.ModsDir $mid
            $srcFile = Join-Path $vault.ExtractedDir ($mid + ".mod")
            $dstFile = Join-Path $p.ModsDir ($mid + ".mod")

            $needLinkDir = $true
            if (Test-Path -LiteralPath $dstDir) {
                try {
                    $di = Get-Item -LiteralPath $dstDir -Force -ErrorAction Stop
                    if ($di.Attributes -band [System.IO.FileAttributes]::ReparsePoint) {
                        [System.IO.Directory]::Delete($dstDir, $false)
                    } else {
                        # Existing real per-profile directory from prior mode; leave untouched
                        $needLinkDir = $false
                    }
                } catch { $needLinkDir = $false }
            }
            if ($needLinkDir) {
                [void](New-DirectoryJunctionSafe -LinkPath $dstDir -TargetPath $srcDir)
            }
            if (Test-Path -LiteralPath $srcFile) {
                Sync-HardlinkOrCopyFile -SrcFile (Get-Item -LiteralPath $srcFile -Force) -DstPath $dstFile
            }
            $linkedCount++
        }
    }

    # Unlink/remove numeric Workshop mod links that are no longer configured on this profile
    foreach ($existing in @(Get-ChildItem -LiteralPath $p.ModsDir -Force -ErrorAction SilentlyContinue)) {
        if ($existing.PSIsContainer) {
            if ($existing.Name -match '^\d+$' -and $existing.Name -ne "111111111" -and -not $wantIds.Contains($existing.Name)) {
                if ($existing.Attributes -band [System.IO.FileAttributes]::ReparsePoint) {
                    try { [System.IO.Directory]::Delete($existing.FullName, $false) } catch { }
                }
            }
        } elseif ($existing.Extension -ieq ".mod") {
            $baseNoExt = [System.IO.Path]::GetFileNameWithoutExtension($existing.Name)
            if ($baseNoExt -match '^\d+$' -and $baseNoExt -ne "111111111" -and -not $wantIds.Contains($baseNoExt)) {
                $pairDir = Join-Path $p.ModsDir $baseNoExt
                $pairIsRealDir = $false
                if (Test-Path -LiteralPath $pairDir) {
                    try {
                        $pdi = Get-Item -LiteralPath $pairDir -Force -ErrorAction Stop
                        if (-not ($pdi.Attributes -band [System.IO.FileAttributes]::ReparsePoint)) {
                            $pairIsRealDir = $true
                        }
                    } catch { }
                }
                if (-not $pairIsRealDir) {
                    try { Remove-Item -LiteralPath $existing.FullName -Force -ErrorAction SilentlyContinue } catch { }
                }
            }
        }
    }

    return @{ ok = $true; linked = $linkedCount }
}

function Get-LocalModMarkerInfo {
    param(
        [string]$ModsDir,
        [string]$ModId
    )
    if ([string]::IsNullOrWhiteSpace($ModsDir) -or [string]::IsNullOrWhiteSpace($ModId)) {
        return @{ installed = $false; hasModFile = $false; markerPath = $null; lastWriteUtc = $null }
    }
    $cleanId = ([string]$ModId).Trim()
    $modFile = Join-Path $ModsDir ($cleanId + ".mod")
    if (Test-Path -LiteralPath $modFile) {
        try {
            $fi = Get-Item -LiteralPath $modFile -ErrorAction Stop
            return @{ installed = $true; hasModFile = $true; markerPath = $modFile; lastWriteUtc = $fi.LastWriteTimeUtc }
        } catch {
            return @{ installed = $true; hasModFile = $true; markerPath = $modFile; lastWriteUtc = $null }
        }
    }
    $modDir = Join-Path $ModsDir $cleanId
    if (Test-Path -LiteralPath $modDir) {
        try {
            $children = @(Get-ChildItem -LiteralPath $modDir -Force -ErrorAction SilentlyContinue)
            if ($children.Count -gt 0) {
                $marker = $modDir
                $modInfo = Join-Path $modDir "mod.info"
                $modMeta = Join-Path $modDir "modmeta.info"
                if (Test-Path -LiteralPath $modInfo) { $marker = $modInfo }
                elseif (Test-Path -LiteralPath $modMeta) { $marker = $modMeta }
                $mi = Get-Item -LiteralPath $marker -Force -ErrorAction SilentlyContinue
                return @{
                    installed    = $true
                    hasModFile   = $false
                    markerPath   = $marker
                    lastWriteUtc = if ($mi) { $mi.LastWriteTimeUtc } else { $null }
                }
            }
        } catch { }
    }
    return @{ installed = $false; hasModFile = $false; markerPath = $null; lastWriteUtc = $null }
}

function Test-ModFullyInstalled {
    param(
        [string]$ModsDir,
        [string]$ModId
    )
    if ([string]::IsNullOrWhiteSpace($ModsDir) -or [string]::IsNullOrWhiteSpace($ModId)) {
        return $false
    }
    $cleanId = ([string]$ModId).Trim()
    $modFile = Join-Path $ModsDir ($cleanId + ".mod")
    $modDir = Join-Path $ModsDir $cleanId

    if (-not (Test-Path -LiteralPath $modFile)) { return $false }
    try {
        $mf = Get-Item -LiteralPath $modFile -Force -ErrorAction Stop
        if ($mf.Length -le 0) { return $false }
    } catch { return $false }

    if (-not (Test-Path -LiteralPath $modDir)) { return $false }
    try {
        $children = @(Get-ChildItem -LiteralPath $modDir -Force -ErrorAction Stop)
        if ($children.Count -le 0) { return $false }
    } catch { return $false }

    return $true
}

function Get-LocalProfileIds {
    param([string]$RootDir)
    $proot = Get-ProfilesRoot -RootDir $RootDir
    if (-not (Test-Path -LiteralPath $proot)) { return @() }
    $ids = [System.Collections.Generic.List[string]]::new()
    foreach ($d in @(Get-ChildItem -LiteralPath $proot -Directory -ErrorAction SilentlyContinue)) {
        $pj = Join-Path $d.FullName "profile.json"
        $cb = Join-Path $d.FullName "config.bat"
        if ((Test-Path -LiteralPath $pj) -or (Test-Path -LiteralPath $cb)) {
            $ids.Add($d.Name.ToLowerInvariant())
        }
    }
    return @($ids | Sort-Object)
}

function Set-SimpleIniKey {
    param([string]$Path, [string]$Section, [string]$Key, [string]$Value)
    $lines = [System.Collections.Generic.List[string]]::new()
    if (Test-Path -LiteralPath $Path) {
        $raw = ([System.IO.File]::ReadAllText($Path, [System.Text.Encoding]::UTF8)) -replace "^\uFEFF", ""
        foreach ($l in ($raw -split "\r?\n")) { $lines.Add($l) }
    }
    $header = "[" + $Section.ToLowerInvariant() + "]"
    $kl = $Key.ToLowerInvariant()
    $sStart = -1; $sEnd = $lines.Count
    for ($i = 0; $i -lt $lines.Count; $i++) {
        $t = $lines[$i].Trim()
        if ($t -match '^\[.+\]$') {
            if ($sStart -ge 0) { $sEnd = $i; break }
            if ($t.ToLowerInvariant() -eq $header) { $sStart = $i }
        }
    }
    if ($sStart -ge 0) {
        $found = $false
        for ($i = $sStart + 1; $i -lt $sEnd; $i++) {
            $t = $lines[$i].Trim()
            $eq = $t.IndexOf('=')
            if ($eq -gt 0 -and $t.Substring(0, $eq).Trim().ToLowerInvariant() -eq $kl) {
                $lines[$i] = "$Key=$Value"
                $found = $true
                break
            }
        }
        if (-not $found) {
            $ins = $sEnd
            while ($ins -gt ($sStart + 1) -and $lines[$ins - 1].Trim() -eq "") { $ins-- }
            $lines.Insert($ins, "$Key=$Value")
        }
    } else {
        if ($lines.Count -gt 0 -and $lines[$lines.Count - 1].Trim() -ne "") { $lines.Add("") }
        $lines.Add("[$Section]")
        $lines.Add("$Key=$Value")
    }
    $parent = Split-Path -Parent $Path
    if ($parent -and -not (Test-Path -LiteralPath $parent)) { New-Item -ItemType Directory -Force -Path $parent | Out-Null }
    $out = ($lines -join "`r`n")
    if (-not $out.EndsWith("`r`n")) { $out += "`r`n" }
    [System.IO.File]::WriteAllText($Path, $out, $script:ArkProfilesUtf8NoBom)
}

function Initialize-ProfilesIfNeeded {
    param([string]$RootDir)
    $existing = @(Get-LocalProfileIds -RootDir $RootDir)
    if ($existing.Count -gt 0) {
        $st = Read-ManagerState -RootDir $RootDir
        if (-not $st.activeProfileId -or -not ($existing -contains $st.activeProfileId)) {
            $st.activeProfileId = $existing[0]
            [void](Write-ManagerState -RootDir $RootDir -State $st)
        }
        return $st.activeProfileId
    }

    # Auto-migrate legacy single-server layout ONLY if real legacy config or saves exist
    $legacyCfg = Join-Path $RootDir "scripts\config.bat"
    $legacySavesCheck = Join-Path $RootDir "server\ShooterGame\Saved\SavedArks"
    $hasLegacySaves = (Test-Path -LiteralPath $legacySavesCheck) -and (@(Get-ChildItem -LiteralPath $legacySavesCheck -File -ErrorAction SilentlyContinue).Count -gt 0)
    if (-not (Test-Path -LiteralPath $legacyCfg) -and -not $hasLegacySaves) {
        return ""
    }
    $exampleCfg = Join-Path $RootDir "scripts\config.example.bat"
    $legacyCfgSrc = if (Test-Path $legacyCfg) { $legacyCfg } elseif (Test-Path $exampleCfg) { $exampleCfg } else { $null }
    $cfgMap = if ($legacyCfgSrc) { Read-ProfileConfigBatMap -ConfigBatPath $legacyCfgSrc } else { @{} }
    $sessName = if ($cfgMap.ContainsKey("SESSION_NAME") -and $cfgMap["SESSION_NAME"]) { $cfgMap["SESSION_NAME"] } else { "Default Server" }
    $profId = Sanitize-ProfileId -Value $sessName -Fallback "default"

    $p = Get-ProfilePaths -RootDir $RootDir -ProfileId $profId
    foreach ($dir in @($p.ProfileDir, $p.BackupsDir, $p.InstanceDir, $p.BinDir, $p.SavedDir, $p.ConfigDir, $p.SavesDir, $p.LogsDir)) {
        New-Item -ItemType Directory -Force -Path $dir | Out-Null
    }

    if ($legacyCfgSrc) { Copy-Item -LiteralPath $legacyCfgSrc -Destination $p.ConfigBat -Force }

    $legacyLaunch = Join-Path $RootDir "scripts\launch-options.json"
    $exampleLaunch = Join-Path $RootDir "scripts\launch-options.example.json"
    if (Test-Path $legacyLaunch) { Copy-Item -LiteralPath $legacyLaunch -Destination $p.LaunchJson -Force }
    elseif (Test-Path $exampleLaunch) { Copy-Item -LiteralPath $exampleLaunch -Destination $p.LaunchJson -Force }

    foreach ($pair in @(
        @{ Src = (Join-Path $RootDir "manager\backup-settings.json"); Dst = $p.BackupSettings },
        @{ Src = (Join-Path $RootDir "manager\automation-settings.json"); Dst = $p.AutoSettings },
        @{ Src = (Join-Path $RootDir "manager\portal-sync.json"); Dst = $p.PortalSync }
    )) {
        if (Test-Path $pair.Src) { Copy-Item -LiteralPath $pair.Src -Destination $pair.Dst -Force }
    }

    $legacyWinCfg = Join-Path $RootDir "server\ShooterGame\Saved\Config\WindowsServer"
    $templateWinCfg = Join-Path $RootDir "templates\WindowsServer"
    if (Test-Path $legacyWinCfg) {
        Copy-Item -Path (Join-Path $legacyWinCfg "*") -Destination $p.ConfigDir -Recurse -Force -ErrorAction SilentlyContinue
    }
    if (Test-Path $templateWinCfg) {
        foreach ($f in @("GameUserSettings.ini", "Game.ini", "Engine.ini")) {
            $dst = Join-Path $p.ConfigDir $f
            $src = Join-Path $templateWinCfg $f
            if (-not (Test-Path $dst) -and (Test-Path $src)) {
                Copy-Item -LiteralPath $src -Destination $dst -Force
            }
        }
    }

    $legacySaves = Join-Path $RootDir "server\ShooterGame\Saved\SavedArks"
    if (Test-Path $legacySaves) {
        Copy-Item -Path (Join-Path $legacySaves "*") -Destination $p.SavesDir -Recurse -Force -ErrorAction SilentlyContinue
    }

    $legacyBackups = Join-Path $RootDir "backups"
    if (Test-Path $legacyBackups) {
        Get-ChildItem -LiteralPath $legacyBackups -Filter "*.zip" -File -ErrorAction SilentlyContinue | ForEach-Object {
            Copy-Item -LiteralPath $_.FullName -Destination (Join-Path $p.BackupsDir $_.Name) -Force
        }
    }

    foreach ($pair in @(
        @{ Src = (Join-Path $RootDir "server\ShooterGame\Saved\BanList.txt"); Dst = $p.BanListSaved },
        @{ Src = (Join-Path $RootDir "server\ShooterGame\Binaries\Win64\BanList.txt"); Dst = $p.BanListBin },
        @{ Src = (Join-Path $RootDir "server\ShooterGame\Binaries\Win64\PlayersExclusiveJoinList.txt"); Dst = $p.WhitelistPath },
        @{ Src = (Join-Path $RootDir "server\ShooterGame\Binaries\Win64\AllowedCheaterAccountIDs.txt"); Dst = $p.AdminListPath }
    )) {
        if (Test-Path $pair.Src) { Copy-Item -LiteralPath $pair.Src -Destination $pair.Dst -Force }
    }

    [void](Write-ProfileMeta -RootDir $RootDir -ProfileId $profId -Meta @{
        profileId   = $profId
        displayName = $sessName
    })
    [void](Sync-ProfileInstance -RootDir $RootDir -ProfileId $profId)

    $st = Read-ManagerState -RootDir $RootDir
    $st.activeProfileId = $profId
    [void](Write-ManagerState -RootDir $RootDir -State $st)
    return $profId
}

function Get-ActiveProfileId {
    param([string]$RootDir)
    return (Initialize-ProfilesIfNeeded -RootDir $RootDir)
}

function Get-NextFreePorts {
    param([string]$RootDir)
    $usedGame = [System.Collections.Generic.HashSet[int]]::new()
    $usedQuery = [System.Collections.Generic.HashSet[int]]::new()
    $usedRcon = [System.Collections.Generic.HashSet[int]]::new()

    foreach ($id in @(Get-LocalProfileIds -RootDir $RootDir)) {
        $p = Get-ProfilePaths -RootDir $RootDir -ProfileId $id
        $m = Read-ProfileConfigBatMap -ConfigBatPath $p.ConfigBat
        if ($m["GAME_PORT"] -match '^\d+$') {
            $gp = [int]$m["GAME_PORT"]
            [void]$usedGame.Add($gp); [void]$usedGame.Add($gp + 1)
        }
        if ($m["QUERY_PORT"] -match '^\d+$') { [void]$usedQuery.Add([int]$m["QUERY_PORT"]) }
        if ($m["RCON_PORT"] -match '^\d+$') { [void]$usedRcon.Add([int]$m["RCON_PORT"]) }
    }

    $gpCandidate = 7777
    while ($usedGame.Contains($gpCandidate) -or $usedGame.Contains($gpCandidate + 1)) { $gpCandidate += 2 }
    $qpCandidate = 27015
    while ($usedQuery.Contains($qpCandidate)) { $qpCandidate += 1 }
    $rpCandidate = 27020
    while ($usedRcon.Contains($rpCandidate)) { $rpCandidate += 1 }

    return @{
        gamePort  = $gpCandidate
        queryPort = $qpCandidate
        rconPort  = $rpCandidate
    }
}

function New-LocalProfile {
    param(
        [string]$RootDir,
        [string]$ProfileId,
        [string]$DisplayName = "",
        [string]$CloneFromProfileId = "",
        [string]$SessionName = "",
        [string]$MapName = "",
        [string]$MapModId = "",
        [string]$AdminPassword = "",
        [bool]$CopySaves = $false
    )
    $profId = Sanitize-ProfileId -Value $ProfileId -Fallback ""
    if (-not $profId -or $profId.Length -lt 2) {
        throw "Profile ID must be 2-48 lowercase letters, numbers, or hyphens."
    }
    $p = Get-ProfilePaths -RootDir $RootDir -ProfileId $profId
    if ((Test-Path -LiteralPath $p.ProfileJson) -or (Test-Path -LiteralPath $p.ConfigBat)) {
        throw "Profile '$profId' already exists."
    }

    $ports = Get-NextFreePorts -RootDir $RootDir
    foreach ($dir in @($p.ProfileDir, $p.BackupsDir, $p.InstanceDir, $p.BinDir, $p.SavedDir, $p.ConfigDir, $p.SavesDir, $p.LogsDir)) {
        New-Item -ItemType Directory -Force -Path $dir | Out-Null
    }

    $cloneId = Sanitize-ProfileId -Value $CloneFromProfileId -Fallback ""
    if ($cloneId) {
        $src = Get-ProfilePaths -RootDir $RootDir -ProfileId $cloneId
        if (Test-Path $src.ConfigBat) { Copy-Item -LiteralPath $src.ConfigBat -Destination $p.ConfigBat -Force }
        if (Test-Path $src.LaunchJson) { Copy-Item -LiteralPath $src.LaunchJson -Destination $p.LaunchJson -Force }
        if (Test-Path $src.BackupSettings) { Copy-Item -LiteralPath $src.BackupSettings -Destination $p.BackupSettings -Force }
        if (Test-Path $src.AutoSettings) { Copy-Item -LiteralPath $src.AutoSettings -Destination $p.AutoSettings -Force }
        if (Test-Path $src.ConfigDir) { Copy-Item -Path (Join-Path $src.ConfigDir "*") -Destination $p.ConfigDir -Recurse -Force -ErrorAction SilentlyContinue }
        if ($CopySaves -and (Test-Path $src.SavesDir)) {
            Copy-Item -Path (Join-Path $src.SavesDir "*") -Destination $p.SavesDir -Recurse -Force -ErrorAction SilentlyContinue
        }
    } else {
        $exCfg = Join-Path $RootDir "scripts\config.example.bat"
        $exLaunch = Join-Path $RootDir "scripts\launch-options.example.json"
        $tplDir = Join-Path $RootDir "templates\WindowsServer"
        if (Test-Path $exCfg) { Copy-Item -LiteralPath $exCfg -Destination $p.ConfigBat -Force }
        if (Test-Path $exLaunch) { Copy-Item -LiteralPath $exLaunch -Destination $p.LaunchJson -Force }
        if (Test-Path $tplDir) {
            Copy-Item -Path (Join-Path $tplDir "*") -Destination $p.ConfigDir -Recurse -Force -ErrorAction SilentlyContinue
        }
    }

    $dName = if ([string]::IsNullOrWhiteSpace($DisplayName)) { $profId } else { $DisplayName.Trim() }
    $sess = if ([string]::IsNullOrWhiteSpace($SessionName)) { $dName } else { $SessionName.Trim() }
    $updates = @{
        SESSION_NAME = $sess
        GAME_PORT    = [string]$ports.gamePort
        QUERY_PORT   = [string]$ports.queryPort
        RCON_PORT    = [string]$ports.rconPort
    }
    if (-not [string]::IsNullOrWhiteSpace($MapName)) {
        $updates["MAP_NAME"] = $MapName.Trim()
        $updates["MAP_MOD_ID"] = $MapModId.Trim()
    } elseif (-not $cloneId) {
        $updates["MAP_NAME"] = "TheIsland"
        $updates["MAP_MOD_ID"] = ""
    }
    if (-not [string]::IsNullOrWhiteSpace($AdminPassword)) {
        $updates["ADMIN_PASSWORD"] = $AdminPassword.Trim()
    }
    Write-ProfileConfigBatMap -ConfigBatPath $p.ConfigBat -Updates $updates
    Set-SimpleIniKey -Path $p.GusPath -Section "SessionSettings" -Key "SessionName" -Value $sess
    Set-SimpleIniKey -Path $p.GusPath -Section "ServerSettings" -Key "RCONPort" -Value ([string]$ports.rconPort)
    if (-not [string]::IsNullOrWhiteSpace($AdminPassword)) {
        Set-SimpleIniKey -Path $p.GusPath -Section "ServerSettings" -Key "ServerAdminPassword" -Value ($AdminPassword.Trim())
    }

    $meta = Write-ProfileMeta -RootDir $RootDir -ProfileId $profId -Meta @{
        profileId   = $profId
        displayName = $dName
    }
    [void](Sync-ProfileInstance -RootDir $RootDir -ProfileId $profId)
    return @{
        ok      = $true
        profile = $meta
        ports   = $ports
        message = "Created profile '$dName' ($profId) on ports $($ports.gamePort)/$($ports.queryPort)/$($ports.rconPort)."
    }
}

function Get-ProfileServerProcess {
    param([string]$RootDir, [string]$ProfileId)
    $p = Get-ProfilePaths -RootDir $RootDir -ProfileId $ProfileId
    $instNorm = ([System.IO.Path]::GetFullPath($p.InstanceDir)).ToLowerInvariant()
    $flagNeedle = "-arkprofile=" + $p.ProfileId.ToLowerInvariant()

    $cimProcs = @()
    try {
        $cimProcs = @(Get-CimInstance Win32_Process -Filter "Name='ShooterGameServer.exe'" -ErrorAction SilentlyContinue)
    } catch { return $null }
    if ($cimProcs.Count -eq 0) { return $null }

    $matchedPid = $null
    foreach ($cp in $cimProcs) {
        $exe = ([string]$cp.ExecutablePath).ToLowerInvariant()
        $cmd = ([string]$cp.CommandLine).ToLowerInvariant()
        if ($exe.StartsWith($instNorm) -or $cmd.Contains($flagNeedle)) {
            $matchedPid = [int]$cp.ProcessId
            break
        }
    }

    if ($null -eq $matchedPid -and (Test-Path -LiteralPath $p.PidFile)) {
        try {
            $stored = ([System.IO.File]::ReadAllText($p.PidFile, [System.Text.Encoding]::UTF8)).Trim()
            if ($stored -match '^\d+$') {
                $sp = [int]$stored
                if ($cimProcs | Where-Object { [int]$_.ProcessId -eq $sp }) {
                    $matchedPid = $sp
                }
            }
        } catch { }
    }

    # Legacy fallback: only when single profile exists and exe runs from shared server\
    if ($null -eq $matchedPid) {
        $allIds = @(Get-LocalProfileIds -RootDir $RootDir)
        if ($allIds.Count -eq 1) {
            $sharedBinNorm = ([System.IO.Path]::GetFullPath((Join-Path $RootDir "server\ShooterGame\Binaries\Win64"))).ToLowerInvariant()
            foreach ($cp in $cimProcs) {
                $exe = ([string]$cp.ExecutablePath).ToLowerInvariant()
                if ($exe.StartsWith($sharedBinNorm) -or $true) {
                    $matchedPid = [int]$cp.ProcessId
                    break
                }
            }
        }
    }

    if ($null -eq $matchedPid) { return $null }
    try {
        return (Get-Process -Id $matchedPid -ErrorAction Stop)
    } catch {
        return $null
    }
}

function Test-ProfilePortConflicts {
    param([string]$RootDir, [string]$ProfileId)
    $p = Get-ProfilePaths -RootDir $RootDir -ProfileId $ProfileId
    $cfg = Read-ProfileConfigBatMap -ConfigBatPath $p.ConfigBat
    $gp = if ($cfg["GAME_PORT"] -match '^\d+$') { [int]$cfg["GAME_PORT"] } else { 7777 }
    $qp = if ($cfg["QUERY_PORT"] -match '^\d+$') { [int]$cfg["QUERY_PORT"] } else { 27015 }
    $rp = if ($cfg["ENABLE_RCON"] -ieq "true" -and $cfg["RCON_PORT"] -match '^\d+$') { [int]$cfg["RCON_PORT"] } else { 0 }

    $myPorts = @{
        "GamePort"    = $gp
        "RawGamePort" = ($gp + 1)
        "QueryPort"   = $qp
    }
    if ($rp -gt 0) { $myPorts["RCONPort"] = $rp }

    $conflicts = [System.Collections.Generic.List[string]]::new()
    foreach ($otherId in @(Get-LocalProfileIds -RootDir $RootDir)) {
        if ($otherId -eq $p.ProfileId) { continue }
        $otherProc = Get-ProfileServerProcess -RootDir $RootDir -ProfileId $otherId
        if (-not $otherProc) { continue }
        $op = Get-ProfilePaths -RootDir $RootDir -ProfileId $otherId
        $ocfg = Read-ProfileConfigBatMap -ConfigBatPath $op.ConfigBat
        $ogp = if ($ocfg["GAME_PORT"] -match '^\d+$') { [int]$ocfg["GAME_PORT"] } else { 7777 }
        $oqp = if ($ocfg["QUERY_PORT"] -match '^\d+$') { [int]$ocfg["QUERY_PORT"] } else { 27015 }
        $orp = if ($ocfg["ENABLE_RCON"] -ieq "true" -and $ocfg["RCON_PORT"] -match '^\d+$') { [int]$ocfg["RCON_PORT"] } else { 0 }
        $otherSet = [System.Collections.Generic.HashSet[int]]::new()
        [void]$otherSet.Add($ogp); [void]$otherSet.Add($ogp + 1); [void]$otherSet.Add($oqp)
        if ($orp -gt 0) { [void]$otherSet.Add($orp) }
        foreach ($lbl in $myPorts.Keys) {
            if ($otherSet.Contains($myPorts[$lbl])) {
                $conflicts.Add("$lbl $($myPorts[$lbl]) collides with running profile '$otherId'")
            }
        }
    }
    return @{
        hasConflict = ($conflicts.Count -gt 0)
        conflicts   = @($conflicts)
        message     = if ($conflicts.Count -gt 0) { ($conflicts -join "; ") } else { "No port conflicts." }
    }
}

function Remove-LocalProfile {
    param([string]$RootDir, [string]$ProfileId)
    $profId = Sanitize-ProfileId -Value $ProfileId -Fallback ""
    $all = @(Get-LocalProfileIds -RootDir $RootDir)
    if ($all -notcontains $profId) { throw "Profile '$profId' not found." }
    if (Get-ProfileServerProcess -RootDir $RootDir -ProfileId $profId) {
        throw "Stop the server for profile '$profId' before deleting it."
    }

    $p = Get-ProfilePaths -RootDir $RootDir -ProfileId $profId
    $removedBackupsCount = 0
    if (Test-Path -LiteralPath $p.BackupsDir) {
        $removedBackupsCount = @(Get-ChildItem -LiteralPath $p.BackupsDir -Filter "*.zip" -File -ErrorAction SilentlyContinue).Count
    }

    # Unregister per-profile backup task if present
    $taskName = "ARK Server Auto-Backup - $profId"
    try { Unregister-ScheduledTask -TaskName $taskName -Confirm:$false -ErrorAction SilentlyContinue } catch { }

    # Safely unlink junctions BEFORE deleting profile folder
    Remove-ProfileInstanceSafe -InstanceDir $p.InstanceDir
    if (Test-Path -LiteralPath $p.ProfileDir) {
        try {
            Remove-Item -LiteralPath $p.ProfileDir -Recurse -Force -ErrorAction Stop
        } catch {
            $normProf = [System.IO.Path]::GetFullPath($p.ProfileDir).TrimEnd('\')
            $emptyDir = Join-Path ([System.IO.Path]::GetTempPath()) ("ark-empty-" + [Guid]::NewGuid().ToString("N"))
            try {
                New-Item -ItemType Directory -Force -Path $emptyDir | Out-Null
                $null = & robocopy.exe $emptyDir $normProf /MIR /XJ /R:2 /W:1 /NFL /NDL /NJH /NJS /NC /NS /NP 2>&1
                if ($LASTEXITCODE -ge 8) { throw "robocopy /MIR failed with exit code $LASTEXITCODE" }
            } finally {
                if (Test-Path -LiteralPath $emptyDir) {
                    Remove-Item -LiteralPath $emptyDir -Recurse -Force -ErrorAction SilentlyContinue
                }
            }
            if (Test-Path -LiteralPath $normProf) {
                $null = & cmd.exe /c "rd /s /q `"\\?\$normProf`"" 2>&1
            }
            if (Test-Path -LiteralPath $normProf) {
                Remove-Item -LiteralPath $normProf -Recurse -Force -ErrorAction Stop
            }
        }
    }

    $remaining = @(Get-LocalProfileIds -RootDir $RootDir)
    $st = Read-ManagerState -RootDir $RootDir
    $stateChanged = $false

    $existingBoot = @($st.bootAutoStartProfiles | Where-Object { -not [string]::IsNullOrWhiteSpace([string]$_) })
    $filteredBoot = @($existingBoot | Where-Object { (Sanitize-ProfileId ([string]$_) "") -ne $profId })
    $wasInBoot = ($filteredBoot.Count -ne $existingBoot.Count)
    if ($wasInBoot) {
        $st.bootAutoStartProfiles = $filteredBoot
        $stateChanged = $true
    }

    if ($remaining.Count -eq 0) {
        if ($st.activeProfileId -ne "") {
            $st.activeProfileId = ""
            $stateChanged = $true
        }
    }
    elseif ($st.activeProfileId -eq $profId) {
        $st.activeProfileId = $remaining[0]
        $stateChanged = $true
    }

    if ($stateChanged) {
        [void](Write-ManagerState -RootDir $RootDir -State $st)
    }

    $bkpNote = if ($removedBackupsCount -gt 0) { " (including $removedBackupsCount local backup(s))" } else { "" }
    return @{
        ok                       = $true
        deleted                  = $profId
        activeProfileId          = $st.activeProfileId
        remainingCount           = $remaining.Count
        removedBackupsCount      = $removedBackupsCount
        removedFromBootAutoStart = $wasInBoot
        message                  = "Deleted profile '$profId'$bkpNote."
    }
}

function Get-CustomModProfileCountFromFile {
    param([string]$Path)
    if (-not (Test-Path -LiteralPath $Path)) { return 0 }
    try {
        $raw = ([System.IO.File]::ReadAllText($Path, [System.Text.Encoding]::UTF8)) -replace "^\uFEFF", ""
        if ([string]::IsNullOrWhiteSpace($raw)) { return 0 }
        $parsed = $raw | ConvertFrom-Json
        $cnt = 0
        foreach ($item in @($parsed)) {
            if ($null -eq $item -or -not $item.id -or -not $item.name) { continue }
            $idStr = ([string]$item.id).Trim().ToLowerInvariant()
            if (-not $idStr -or $idStr.StartsWith("builtin-")) { continue }
            $cnt++
        }
        return $cnt
    } catch { return 0 }
}

function Test-IsRedundantArkSnapshotFile {
    param([string]$FileName)
    if ([string]::IsNullOrWhiteSpace($FileName)) { return $false }
    if ($FileName -imatch '_\d{2}\.\d{2}\.\d{4}_\d{2}\.\d{2}\.\d{2}\.ark$') { return $true }
    if ($FileName -imatch '\.(bak|profilebak|tribebak)$') { return $true }
    return $false
}

function Remove-OldArkSavedArksSnapshots {
    param([string]$SavesDir)
    if (-not $SavesDir -or -not (Test-Path -LiteralPath $SavesDir)) { return 0 }
    $removed = 0
    foreach ($f in @(Get-ChildItem -LiteralPath $SavesDir -File -ErrorAction SilentlyContinue)) {
        if ($f.Name -imatch '_\d{2}\.\d{2}\.\d{4}_\d{2}\.\d{2}\.\d{2}\.ark$') {
            try {
                Remove-Item -LiteralPath $f.FullName -Force -ErrorAction Stop
                $removed++
            } catch { }
        }
    }
    return $removed
}

function Test-ProfileFirewallConfigured {
    param(
        [int]$GamePort = 7777,
        [int]$QueryPort = 27015,
        [int]$RconPort = 27020,
        [bool]$EnableRcon = $true
    )
    $res = @{ firewallRulesEnabled = $false; firewallIncludeTailscale = $false }
    try {
        $rules = @(Get-NetFirewallRule -DisplayName "*ARK*" -ErrorAction SilentlyContinue | Where-Object {
            $_.Direction -eq "Inbound" -and $_.Action -eq "Allow" -and $_.Enabled -eq "True"
        })
        if ($rules.Count -eq 0) { return $res }
        $covered = [System.Collections.Generic.List[object]]::new()
        foreach ($r in $rules) {
            try {
                $pf = $r | Get-NetFirewallPortFilter -ErrorAction SilentlyContinue
                if (-not $pf -or -not $pf.LocalPort) { continue }
                $proto = ([string]$pf.Protocol).ToUpperInvariant()
                foreach ($lp in @($pf.LocalPort)) {
                    $s = [string]$lp
                    if ($s -eq "Any") {
                        $covered.Add(@{ Proto = $proto; Start = 1; End = 65535 })
                    } elseif ($s -match '^(\d+)-(\d+)$') {
                        $covered.Add(@{ Proto = $proto; Start = [int]$Matches[1]; End = [int]$Matches[2] })
                    } elseif ($s -match '^\d+$') {
                        $pNum = [int]$s
                        $covered.Add(@{ Proto = $proto; Start = $pNum; End = $pNum })
                    }
                }
            } catch { }
        }
        $isCov = {
            param([int]$PortNum, [string]$Proto)
            foreach ($c in $covered) {
                if (($c.Proto -eq $Proto -or $c.Proto -eq "ANY") -and $PortNum -ge $c.Start -and $PortNum -le $c.End) {
                    return $true
                }
            }
            return $false
        }
        $okG1 = & $isCov $GamePort "UDP"
        $okG2 = & $isCov ($GamePort + 1) "UDP"
        $okQ  = & $isCov $QueryPort "UDP"
        $okR  = if ($EnableRcon -and $RconPort -gt 0) { & $isCov $RconPort "TCP" } else { $true }
        $res.firewallRulesEnabled = ($okG1 -and $okG2 -and $okQ -and $okR)
        $res.firewallIncludeTailscale = (& $isCov 41641 "UDP")
    } catch { }
    return $res
}

function Copy-ProfileBackupStage {
    param(
        [string]$RootDir,
        [string]$ProfileId,
        [string]$StageDir,
        [bool]$IncludeManagerConfig = $true,
        [bool]$IncludeGameConfig = $true,
        [bool]$IncludeGameSave = $true
    )
    if (-not ($IncludeManagerConfig -or $IncludeGameConfig -or $IncludeGameSave)) {
        throw "Select at least one backup category (Manager Config, Game Config, or Game Save File)."
    }
    $p = Get-ProfilePaths -RootDir $RootDir -ProfileId $ProfileId
    if (-not (Test-Path -LiteralPath $StageDir)) {
        New-Item -ItemType Directory -Force -Path $StageDir | Out-Null
    }

    $hasMgr = $false
    $hasGame = $false
    $hasSave = $false
    $modProfileCount = 0

    if ($IncludeManagerConfig) {
        foreach ($pair in @(
            @{ Src = $p.ProfileJson; Dst = "profile.json" },
            @{ Src = $p.LaunchJson; Dst = "launch-options.json" },
            @{ Src = $p.BackupSettings; Dst = "backup-settings.json" },
            @{ Src = $p.AutoSettings; Dst = "automation-settings.json" },
            @{ Src = $p.PortalSync; Dst = "portal-sync.json" }
        )) {
            if (Test-Path -LiteralPath $pair.Src) {
                Copy-Item -LiteralPath $pair.Src -Destination (Join-Path $StageDir $pair.Dst) -Force
                $hasMgr = $true
            }
        }
        $modProfilesSrc = Join-Path $RootDir "manager\mod-profiles.json"
        if (Test-Path -LiteralPath $modProfilesSrc) {
            Copy-Item -LiteralPath $modProfilesSrc -Destination (Join-Path $StageDir "mod-profiles.json") -Force
            $modProfileCount = Get-CustomModProfileCountFromFile -Path $modProfilesSrc
            $hasMgr = $true
        }
        $remoteCtrlSrc = Join-Path $RootDir "manager\remote-control.json"
        if (Test-Path -LiteralPath $remoteCtrlSrc) {
            Copy-Item -LiteralPath $remoteCtrlSrc -Destination (Join-Path $StageDir "remote-control.json") -Force
            $hasMgr = $true
        }
        $mgrState = Read-ManagerState -RootDir $RootDir
        $bootList = @($mgrState.bootAutoStartProfiles | Where-Object { -not [string]::IsNullOrWhiteSpace([string]$_) })
        $cloudQuotaVal = 0.0
        $cloudCfgPath = Join-Path $RootDir "manager\cloud-storage.json"
        if (Test-Path -LiteralPath $cloudCfgPath) {
            try {
                $ccRaw = ([System.IO.File]::ReadAllText($cloudCfgPath, [System.Text.Encoding]::UTF8)) -replace "^\uFEFF", ""
                if (-not [string]::IsNullOrWhiteSpace($ccRaw)) {
                    $ccObj = $ccRaw | ConvertFrom-Json
                    if ($null -ne $ccObj.PSObject.Properties["quotaGB"] -and $null -ne $ccObj.quotaGB) {
                        $cloudQuotaVal = [double]$ccObj.quotaGB
                    }
                }
            } catch { }
        }
        $cfgForFw = Read-ProfileConfigBatMap -ConfigBatPath $p.ConfigBat
        $fwGp = if ($cfgForFw["GAME_PORT"] -match '^\d+$') { [int]$cfgForFw["GAME_PORT"] } else { 7777 }
        $fwQp = if ($cfgForFw["QUERY_PORT"] -match '^\d+$') { [int]$cfgForFw["QUERY_PORT"] } else { 27015 }
        $fwRp = if ($cfgForFw["RCON_PORT"] -match '^\d+$') { [int]$cfgForFw["RCON_PORT"] } else { 27020 }
        $fwEnRcon = ($cfgForFw["ENABLE_RCON"] -ine "false")
        $fwState = Test-ProfileFirewallConfigured -GamePort $fwGp -QueryPort $fwQp -RconPort $fwRp -EnableRcon $fwEnRcon

        $mgrPrefs = [ordered]@{
            logRetentionDays         = [int]$mgrState.logRetentionDays
            logMaxEntries            = [int]$mgrState.logMaxEntries
            defaultClusterId         = [string]$mgrState.defaultClusterId
            bootAutoStartForProfile  = ($bootList -contains $p.ProfileId)
            cloudQuotaGB             = $cloudQuotaVal
            firewallRulesEnabled     = [bool]$fwState.firewallRulesEnabled
            firewallIncludeTailscale = [bool]$fwState.firewallIncludeTailscale
        }
        [System.IO.File]::WriteAllText((Join-Path $StageDir "manager-prefs.json"), (($mgrPrefs | ConvertTo-Json -Depth 4) + "`r`n"), $script:ArkProfilesUtf8NoBom)
        $hasMgr = $true
    }

    if ($IncludeGameConfig) {
        if (Test-Path -LiteralPath $p.ConfigDir) {
            $dstCfg = Join-Path $StageDir "WindowsServerConfig"
            Copy-Item -Path $p.ConfigDir -Destination $dstCfg -Recurse -Force
            $cfgFiles = @(Get-ChildItem -LiteralPath $dstCfg -Recurse -File -ErrorAction SilentlyContinue)
            if ($cfgFiles.Count -gt 0) { $hasGame = $true }
        }
        if (Test-Path -LiteralPath $p.ConfigBat) {
            Copy-Item -LiteralPath $p.ConfigBat -Destination (Join-Path $StageDir "config.bat") -Force
            $hasGame = $true
        }
        $listsDir = Join-Path $StageDir "PlayerLists"
        New-Item -ItemType Directory -Force -Path $listsDir | Out-Null
        foreach ($lf in @(
            @{ Src = $p.BanListSaved; Dst = "Saved_BanList.txt" },
            @{ Src = $p.BanListBin; Dst = "Bin_BanList.txt" },
            @{ Src = $p.WhitelistPath; Dst = "PlayersExclusiveJoinList.txt" },
            @{ Src = $p.AdminListPath; Dst = "AllowedCheaterAccountIDs.txt" }
        )) {
            if (Test-Path -LiteralPath $lf.Src) {
                Copy-Item -LiteralPath $lf.Src -Destination (Join-Path $listsDir $lf.Dst) -Force
                $hasGame = $true
            }
        }
    }

    if ($IncludeGameSave) {
        if (Test-Path -LiteralPath $p.SavesDir) {
            $dstSaves = Join-Path $StageDir "SavedArks"
            New-Item -ItemType Directory -Force -Path $dstSaves | Out-Null
            $srcSavesFull = [System.IO.Path]::GetFullPath($p.SavesDir).TrimEnd('\') + '\'
            $copiedSaves = 0
            foreach ($sf in @(Get-ChildItem -LiteralPath $p.SavesDir -Recurse -File -ErrorAction SilentlyContinue)) {
                if (Test-IsRedundantArkSnapshotFile -FileName $sf.Name) { continue }
                $sfFull = [System.IO.Path]::GetFullPath($sf.FullName)
                $rel = if ($sfFull.StartsWith($srcSavesFull, [System.StringComparison]::OrdinalIgnoreCase)) {
                    $sfFull.Substring($srcSavesFull.Length)
                } else {
                    $sf.Name
                }
                $destPath = Join-Path $dstSaves $rel
                $destParent = Split-Path -Parent $destPath
                if ($destParent -and -not (Test-Path -LiteralPath $destParent)) {
                    New-Item -ItemType Directory -Force -Path $destParent | Out-Null
                }
                Copy-Item -LiteralPath $sf.FullName -Destination $destPath -Force
                $copiedSaves++
            }
            if ($copiedSaves -gt 0) { $hasSave = $true }
        }
    }

    $manifest = @{
        schemaVersion   = 2
        createdAt       = (Get-Date).ToString("o")
        profileId       = $p.ProfileId
        includes        = @{
            managerConfig = $hasMgr
            gameConfig    = $hasGame
            gameSave      = $hasSave
        }
        modProfileCount = $modProfileCount
    }
    $manifestPath = Join-Path $StageDir "backup-manifest.json"
    [System.IO.File]::WriteAllText($manifestPath, (($manifest | ConvertTo-Json -Depth 4) + "`r`n"), $script:ArkProfilesUtf8NoBom)
    return $manifest
}

function Get-BackupZipManifest {
    param([string]$ZipPath)
    Add-Type -AssemblyName System.IO.Compression.FileSystem
    if (-not $ZipPath -or -not (Test-Path -LiteralPath $ZipPath)) {
        return @{
            ok              = $false
            error           = "ZIP file not found."
            hasManifest     = $false
            profileId       = ""
            createdAt       = ""
            modProfileCount = 0
            entryCount      = 0
            includes        = @{ managerConfig = $false; gameConfig = $false; gameSave = $false }
            details         = @{ worldFile = ""; worldSizeMB = 0; playerProfileCount = 0; tribeCount = 0; iniCount = 0 }
        }
    }

    $zip = $null
    try {
        $zip = [System.IO.Compression.ZipFile]::OpenRead($ZipPath)
        $hasManifest = $false
        $profileId = ""
        $createdAt = ""
        $modProfileCount = 0
        $incMgr = $false
        $incGame = $false
        $incSave = $false
        $entryCount = 0
        $manifestEntry = $null
        $modProfilesEntry = $null
        $worldFile = ""
        $worldSizeMB = 0.0
        $worldIsExactLive = $false
        $playerProfileCount = 0
        $tribeCount = 0
        $iniCount = 0

        foreach ($entry in $zip.Entries) {
            $norm = ([string]$entry.FullName).Replace('\', '/')
            if ($norm.EndsWith('/')) { continue }
            $entryCount++
            if ($norm -ieq "backup-manifest.json") {
                $manifestEntry = $entry
            }
            if ($norm -ieq "mod-profiles.json") {
                $modProfilesEntry = $entry
            }
            if ($norm -imatch '^(profile\.json|launch-options\.json|backup-settings\.json|automation-settings\.json|portal-sync\.json|mod-profiles\.json|remote-control\.json|manager-prefs\.json)$') {
                $incMgr = $true
            }
            if ($norm -imatch '^(config\.bat|WindowsServerConfig/.+|PlayerLists/.+)$') {
                $incGame = $true
                if ($norm -imatch '^WindowsServerConfig/[^/]+\.ini$') { $iniCount++ }
            }
            if ($norm -imatch '^SavedArks/.+$') {
                $incSave = $true
                $baseName = [System.IO.Path]::GetFileName($norm)
                if ($baseName -imatch '\.arkprofile$') { $playerProfileCount++ }
                elseif ($baseName -imatch '\.arktribe$') { $tribeCount++ }
                elseif ($baseName -imatch '\.ark$') {
                    $isSnap = ($baseName -imatch '_\d{2}\.\d{2}\.\d{4}_\d{2}\.\d{2}\.\d{2}\.ark$')
                    if ((-not $isSnap) -and (-not $worldIsExactLive -or $entry.Length -gt ($worldSizeMB * 1MB))) {
                        $worldFile = $baseName
                        $worldSizeMB = [math]::Round($entry.Length / 1MB, 2)
                        $worldIsExactLive = $true
                    } elseif (-not $worldFile) {
                        $worldFile = $baseName
                        $worldSizeMB = [math]::Round($entry.Length / 1MB, 2)
                    }
                }
            }
        }

        if ($null -ne $manifestEntry) {
            $sr = $null
            try {
                $sr = New-Object System.IO.StreamReader($manifestEntry.Open(), [System.Text.Encoding]::UTF8)
                $raw = ($sr.ReadToEnd()) -replace "^\uFEFF", ""
                $mObj = $raw | ConvertFrom-Json
                if ($mObj -and $mObj.includes) {
                    $hasManifest = $true
                    $incMgr = [bool]$mObj.includes.managerConfig
                    $incGame = [bool]$mObj.includes.gameConfig
                    $incSave = [bool]$mObj.includes.gameSave
                    if ($mObj.profileId) { $profileId = [string]$mObj.profileId }
                    if ($mObj.createdAt) { $createdAt = [string]$mObj.createdAt }
                    if ($null -ne $mObj.PSObject.Properties["modProfileCount"]) {
                        $modProfileCount = [int]$mObj.modProfileCount
                    }
                }
            } catch {
                $hasManifest = $false
            } finally {
                if ($null -ne $sr) { $sr.Dispose() }
            }
        }

        if ($null -ne $modProfilesEntry -and $modProfileCount -le 0) {
            $sr2 = $null
            try {
                $sr2 = New-Object System.IO.StreamReader($modProfilesEntry.Open(), [System.Text.Encoding]::UTF8)
                $rawMp = ($sr2.ReadToEnd()) -replace "^\uFEFF", ""
                if (-not [string]::IsNullOrWhiteSpace($rawMp)) {
                    $parsedMp = $rawMp | ConvertFrom-Json
                    $cntMp = 0
                    foreach ($item in @($parsedMp)) {
                        if ($null -eq $item -or -not $item.id -or -not $item.name) { continue }
                        $idStr = ([string]$item.id).Trim().ToLowerInvariant()
                        if (-not $idStr -or $idStr.StartsWith("builtin-")) { continue }
                        $cntMp++
                    }
                    $modProfileCount = $cntMp
                }
            } catch { } finally {
                if ($null -ne $sr2) { $sr2.Dispose() }
            }
        }

        return @{
            ok              = $true
            hasManifest     = $hasManifest
            profileId       = $profileId
            createdAt       = $createdAt
            modProfileCount = $modProfileCount
            entryCount      = $entryCount
            includes        = @{
                managerConfig = [bool]$incMgr
                gameConfig    = [bool]$incGame
                gameSave      = [bool]$incSave
            }
            details         = @{
                worldFile          = $worldFile
                worldSizeMB        = $worldSizeMB
                playerProfileCount = $playerProfileCount
                tribeCount         = $tribeCount
                iniCount           = $iniCount
            }
        }
    } catch {
        return @{
            ok              = $false
            error           = $_.Exception.Message
            hasManifest     = $false
            profileId       = ""
            createdAt       = ""
            modProfileCount = 0
            entryCount      = 0
            includes        = @{ managerConfig = $false; gameConfig = $false; gameSave = $false }
            details         = @{ worldFile = ""; worldSizeMB = 0; playerProfileCount = 0; tribeCount = 0; iniCount = 0 }
        }
    } finally {
        if ($null -ne $zip) { $zip.Dispose() }
    }
}

function Merge-ModProfilesFromFile {
    param(
        [string]$RootDir,
        [string]$SourcePath
    )
    if (-not $SourcePath -or -not (Test-Path -LiteralPath $SourcePath)) { return 0 }
    $targetPath = Join-Path $RootDir "manager\mod-profiles.json"

    $incomingRaw = ""
    try {
        $incomingRaw = ([System.IO.File]::ReadAllText($SourcePath, [System.Text.Encoding]::UTF8)) -replace "^\uFEFF", ""
    } catch { return 0 }
    if ([string]::IsNullOrWhiteSpace($incomingRaw)) { return 0 }

    $incomingItems = @()
    try {
        $parsedIn = $incomingRaw | ConvertFrom-Json
        foreach ($item in @($parsedIn)) {
            if ($null -eq $item -or -not $item.id -or -not $item.name) { continue }
            $idStr = ([string]$item.id).Trim().ToLowerInvariant()
            if (-not $idStr -or $idStr.StartsWith("builtin-")) { continue }
            $incomingItems += @{
                id           = $idStr
                name         = ([string]$item.name).Trim()
                description  = if ($item.description) { ([string]$item.description).Trim() } else { "" }
                builtin      = $false
                mapModId     = if ($item.mapModId) { ([string]$item.mapModId) -replace '[^\d]', '' } else { "" }
                collectionId = if ($item.collectionId) { ([string]$item.collectionId) -replace '[^\d]', '' } else { "" }
                mods         = @(@($item.mods) | ForEach-Object { ([string]$_) -replace '[^\d]', '' } | Where-Object { $_ -match '^\d+$' })
                disabledMods = @(@($item.disabledMods) | ForEach-Object { ([string]$_) -replace '[^\d]', '' } | Where-Object { $_ -match '^\d+$' })
                updatedAt    = if ($item.updatedAt) { [string]$item.updatedAt } else { (Get-Date).ToString("yyyy-MM-dd HH:mm:ss") }
            }
        }
    } catch { return 0 }
    if ($incomingItems.Count -eq 0) { return 0 }

    $merged = [System.Collections.Generic.List[object]]::new()
    $indexById = @{}

    if (Test-Path -LiteralPath $targetPath) {
        try {
            $existingRaw = ([System.IO.File]::ReadAllText($targetPath, [System.Text.Encoding]::UTF8)) -replace "^\uFEFF", ""
            if (-not [string]::IsNullOrWhiteSpace($existingRaw)) {
                $parsedEx = $existingRaw | ConvertFrom-Json
                foreach ($item in @($parsedEx)) {
                    if ($null -eq $item -or -not $item.id -or -not $item.name) { continue }
                    $idStr = ([string]$item.id).Trim().ToLowerInvariant()
                    if (-not $idStr -or $idStr.StartsWith("builtin-")) { continue }
                    if ($indexById.ContainsKey($idStr)) { continue }
                    $normEx = @{
                        id           = $idStr
                        name         = ([string]$item.name).Trim()
                        description  = if ($item.description) { ([string]$item.description).Trim() } else { "" }
                        builtin      = $false
                        mapModId     = if ($item.mapModId) { ([string]$item.mapModId) -replace '[^\d]', '' } else { "" }
                        collectionId = if ($item.collectionId) { ([string]$item.collectionId) -replace '[^\d]', '' } else { "" }
                        mods         = @(@($item.mods) | ForEach-Object { ([string]$_) -replace '[^\d]', '' } | Where-Object { $_ -match '^\d+$' })
                        disabledMods = @(@($item.disabledMods) | ForEach-Object { ([string]$_) -replace '[^\d]', '' } | Where-Object { $_ -match '^\d+$' })
                        updatedAt    = if ($item.updatedAt) { [string]$item.updatedAt } else { "" }
                    }
                    $indexById[$idStr] = $merged.Count
                    $merged.Add($normEx)
                }
            }
        } catch { }
    }

    foreach ($inc in $incomingItems) {
        $idKey = [string]$inc.id
        if ($indexById.ContainsKey($idKey)) {
            $merged[[int]$indexById[$idKey]] = $inc
        } else {
            $indexById[$idKey] = $merged.Count
            $merged.Add($inc)
        }
    }

    $targetDir = Split-Path -Parent $targetPath
    if ($targetDir -and -not (Test-Path -LiteralPath $targetDir)) {
        New-Item -ItemType Directory -Force -Path $targetDir | Out-Null
    }
    $outArr = @($merged)
    $json = if ($outArr.Count -gt 0) { ConvertTo-Json -InputObject $outArr -Depth 5 } else { "[]" }
    [System.IO.File]::WriteAllText($targetPath, ($json + "`r`n"), $script:ArkProfilesUtf8NoBom)
    return $incomingItems.Count
}

function Restore-BackupStageToProfile {
    param(
        [string]$RootDir,
        [string]$ProfileId,
        [string]$ExtractedDir,
        [bool]$IncludeManagerConfig = $true,
        [bool]$IncludeGameConfig = $true,
        [bool]$IncludeGameSave = $true,
        [bool]$AutoResolvePorts = $false,
        [bool]$PreserveProfileId = $true
    )
    $p = Get-ProfilePaths -RootDir $RootDir -ProfileId $ProfileId
    foreach ($dir in @($p.ProfileDir, $p.BackupsDir, $p.InstanceDir, $p.BinDir, $p.SavedDir, $p.ConfigDir, $p.SavesDir, $p.LogsDir)) {
        if (-not (Test-Path -LiteralPath $dir)) {
            New-Item -ItemType Directory -Force -Path $dir | Out-Null
        }
    }

    $restoredMgr = $false
    $restoredGame = $false
    $restoredSave = $false
    $restoredBootAutoStart = $false
    $restoredBackupSettings = $false
    $restoredRemoteControl = $false
    $restoredFirewallDesired = $false
    $restoredFirewallTailscale = $false
    $mergedModProfiles = 0
    $portNote = ""

    if ($IncludeManagerConfig) {
        $copiedProfileJson = $false
        foreach ($pair in @(
            @{ Src = "profile.json"; Dst = $p.ProfileJson },
            @{ Src = "launch-options.json"; Dst = $p.LaunchJson },
            @{ Src = "backup-settings.json"; Dst = $p.BackupSettings },
            @{ Src = "automation-settings.json"; Dst = $p.AutoSettings },
            @{ Src = "portal-sync.json"; Dst = $p.PortalSync }
        )) {
            $sp = Join-Path $ExtractedDir $pair.Src
            if (Test-Path -LiteralPath $sp) {
                Copy-Item -LiteralPath $sp -Destination $pair.Dst -Force
                $restoredMgr = $true
                if ($pair.Src -eq "profile.json") { $copiedProfileJson = $true }
                if ($pair.Src -eq "backup-settings.json") { $restoredBackupSettings = $true }
            }
        }
        if ($copiedProfileJson) {
            $metaFix = @{ expectedRunning = $false }
            if ($PreserveProfileId) { $metaFix["profileId"] = $p.ProfileId }
            [void](Write-ProfileMeta -RootDir $RootDir -ProfileId $p.ProfileId -Meta $metaFix)
        }
        $srcModProfiles = Join-Path $ExtractedDir "mod-profiles.json"
        if (Test-Path -LiteralPath $srcModProfiles) {
            $mergedModProfiles = Merge-ModProfilesFromFile -RootDir $RootDir -SourcePath $srcModProfiles
            $restoredMgr = $true
        }
        $srcRemoteCtrl = Join-Path $ExtractedDir "remote-control.json"
        if (Test-Path -LiteralPath $srcRemoteCtrl) {
            $dstRemoteCtrl = Join-Path $RootDir "manager\remote-control.json"
            $rcParent = Split-Path -Parent $dstRemoteCtrl
            if ($rcParent -and -not (Test-Path -LiteralPath $rcParent)) { New-Item -ItemType Directory -Force -Path $rcParent | Out-Null }
            Copy-Item -LiteralPath $srcRemoteCtrl -Destination $dstRemoteCtrl -Force
            $restoredRemoteControl = $true
            $restoredMgr = $true
        }
        $srcMgrPrefs = Join-Path $ExtractedDir "manager-prefs.json"
        if (Test-Path -LiteralPath $srcMgrPrefs) {
            try {
                $mpRaw = ([System.IO.File]::ReadAllText($srcMgrPrefs, [System.Text.Encoding]::UTF8)) -replace "^\uFEFF", ""
                if (-not [string]::IsNullOrWhiteSpace($mpRaw)) {
                    $mpObj = $mpRaw | ConvertFrom-Json
                    $stCur = Read-ManagerState -RootDir $RootDir
                    if ($null -ne $mpObj.PSObject.Properties["logRetentionDays"]) {
                        $rd = [int]$mpObj.logRetentionDays
                        if ($rd -ge 0 -and $rd -le 365) { $stCur.logRetentionDays = $rd }
                    }
                    if ($null -ne $mpObj.PSObject.Properties["logMaxEntries"]) {
                        $me = [int]$mpObj.logMaxEntries
                        if ($me -eq 0 -or ($me -ge 50 -and $me -le 20000)) { $stCur.logMaxEntries = $me }
                    }
                    if ($null -ne $mpObj.PSObject.Properties["defaultClusterId"] -and -not [string]::IsNullOrWhiteSpace([string]$mpObj.defaultClusterId)) {
                        $stCur.defaultClusterId = ([string]$mpObj.defaultClusterId).Trim()
                    }
                    if ($null -ne $mpObj.PSObject.Properties["bootAutoStartForProfile"]) {
                        $bootSet = [System.Collections.Generic.HashSet[string]]::new([System.StringComparer]::OrdinalIgnoreCase)
                        foreach ($bp in @($stCur.bootAutoStartProfiles)) {
                            $bClean = Sanitize-ProfileId ([string]$bp) ""
                            if ($bClean) { [void]$bootSet.Add($bClean) }
                        }
                        if ([bool]$mpObj.bootAutoStartForProfile) { [void]$bootSet.Add($p.ProfileId) }
                        else { [void]$bootSet.Remove($p.ProfileId) }
                        $stCur.bootAutoStartProfiles = @($bootSet)
                        $stCur.bootAutoStartEnabled = ($bootSet.Count -gt 0)
                        $restoredBootAutoStart = $true
                    }
                    [void](Write-ManagerState -RootDir $RootDir -State $stCur)

                    if ($null -ne $mpObj.PSObject.Properties["cloudQuotaGB"]) {
                        $cloudCfgPath = Join-Path $RootDir "manager\cloud-storage.json"
                        if (Test-Path -LiteralPath $cloudCfgPath) {
                            try {
                                $ccRaw = ([System.IO.File]::ReadAllText($cloudCfgPath, [System.Text.Encoding]::UTF8)) -replace "^\uFEFF", ""
                                if (-not [string]::IsNullOrWhiteSpace($ccRaw)) {
                                    $ccObj = $ccRaw | ConvertFrom-Json
                                    $qVal = [math]::Max(0.0, [double]$mpObj.cloudQuotaGB)
                                    $ccObj | Add-Member -NotePropertyName quotaGB -NotePropertyValue $qVal -Force
                                    [System.IO.File]::WriteAllText($cloudCfgPath, (($ccObj | ConvertTo-Json -Depth 6) + "`r`n"), $script:ArkProfilesUtf8NoBom)
                                }
                            } catch { }
                        }
                    }
                    if ($null -ne $mpObj.PSObject.Properties["firewallRulesEnabled"]) {
                        $restoredFirewallDesired = [bool]$mpObj.firewallRulesEnabled
                    }
                    if ($null -ne $mpObj.PSObject.Properties["firewallIncludeTailscale"]) {
                        $restoredFirewallTailscale = [bool]$mpObj.firewallIncludeTailscale
                    }
                    $restoredMgr = $true
                }
            } catch { }
        }
    }

    if ($IncludeGameConfig) {
        $srcWinCfg = Join-Path $ExtractedDir "WindowsServerConfig"
        if (Test-Path -LiteralPath $srcWinCfg) {
            Copy-Item -Path (Join-Path $srcWinCfg "*") -Destination $p.ConfigDir -Recurse -Force
            $restoredGame = $true
        }
        $srcCfgBat = Join-Path $ExtractedDir "config.bat"
        $copiedCfgBat = $false
        if (Test-Path -LiteralPath $srcCfgBat) {
            Copy-Item -LiteralPath $srcCfgBat -Destination $p.ConfigBat -Force
            $restoredGame = $true
            $copiedCfgBat = $true
        }
        $srcLists = Join-Path $ExtractedDir "PlayerLists"
        if (Test-Path -LiteralPath $srcLists) {
            foreach ($lp in @(
                @{ Src = "Saved_BanList.txt"; Dst = $p.BanListSaved },
                @{ Src = "Bin_BanList.txt"; Dst = $p.BanListBin },
                @{ Src = "PlayersExclusiveJoinList.txt"; Dst = $p.WhitelistPath },
                @{ Src = "AllowedCheaterAccountIDs.txt"; Dst = $p.AdminListPath }
            )) {
                $sp = Join-Path $srcLists $lp.Src
                if (Test-Path -LiteralPath $sp) {
                    $lpParent = Split-Path -Parent $lp.Dst
                    if ($lpParent -and -not (Test-Path -LiteralPath $lpParent)) {
                        New-Item -ItemType Directory -Force -Path $lpParent | Out-Null
                    }
                    Copy-Item -LiteralPath $sp -Destination $lp.Dst -Force
                    $restoredGame = $true
                }
            }
        }
        if ($AutoResolvePorts -and $copiedCfgBat -and (Test-Path -LiteralPath $p.ConfigBat)) {
            $myCfg = Read-ProfileConfigBatMap -ConfigBatPath $p.ConfigBat
            $usedByOthers = [System.Collections.Generic.HashSet[int]]::new()
            foreach ($oid in @(Get-LocalProfileIds -RootDir $RootDir)) {
                if ($oid -eq $p.ProfileId) { continue }
                $oc = Read-ProfileConfigBatMap -ConfigBatPath (Get-ProfilePaths -RootDir $RootDir -ProfileId $oid).ConfigBat
                if ($oc["GAME_PORT"] -match '^\d+$') { [void]$usedByOthers.Add([int]$oc["GAME_PORT"]); [void]$usedByOthers.Add([int]$oc["GAME_PORT"] + 1) }
                if ($oc["QUERY_PORT"] -match '^\d+$') { [void]$usedByOthers.Add([int]$oc["QUERY_PORT"]) }
                if ($oc["RCON_PORT"] -match '^\d+$') { [void]$usedByOthers.Add([int]$oc["RCON_PORT"]) }
            }
            $myGp = if ($myCfg["GAME_PORT"] -match '^\d+$') { [int]$myCfg["GAME_PORT"] } else { 7777 }
            $myQp = if ($myCfg["QUERY_PORT"] -match '^\d+$') { [int]$myCfg["QUERY_PORT"] } else { 27015 }
            $myRp = if ($myCfg["RCON_PORT"] -match '^\d+$') { [int]$myCfg["RCON_PORT"] } else { 27020 }
            if ($usedByOthers.Contains($myGp) -or $usedByOthers.Contains($myGp + 1) -or $usedByOthers.Contains($myQp) -or $usedByOthers.Contains($myRp)) {
                $free = Get-NextFreePorts -RootDir $RootDir
                Write-ProfileConfigBatMap -ConfigBatPath $p.ConfigBat -Updates @{
                    GAME_PORT  = [string]$free.gamePort
                    QUERY_PORT = [string]$free.queryPort
                    RCON_PORT  = [string]$free.rconPort
                }
                Set-SimpleIniKey -Path $p.GusPath -Section "ServerSettings" -Key "RCONPort" -Value ([string]$free.rconPort)
                $portNote = " Ports auto-assigned to $($free.gamePort)/$($free.queryPort)/$($free.rconPort) to avoid conflicts."
            }
        }
    }

    if ($IncludeGameSave) {
        $srcSaves = Join-Path $ExtractedDir "SavedArks"
        if (Test-Path -LiteralPath $srcSaves) {
            Get-ChildItem -LiteralPath $p.SavesDir -Force -ErrorAction SilentlyContinue | Remove-Item -Recurse -Force
            $items = @(Get-ChildItem -LiteralPath $srcSaves -Force -ErrorAction SilentlyContinue)
            if ($items.Count -gt 0) {
                Copy-Item -Path (Join-Path $srcSaves "*") -Destination $p.SavesDir -Recurse -Force
            }
            $restoredSave = $true
        }
    }

    return @{
        restoredManagerConfig     = $restoredMgr
        restoredGameConfig        = $restoredGame
        restoredGameSave          = $restoredSave
        restoredBootAutoStart     = $restoredBootAutoStart
        restoredBackupSettings    = $restoredBackupSettings
        restoredRemoteControl     = $restoredRemoteControl
        restoredFirewallDesired   = $restoredFirewallDesired
        restoredFirewallTailscale = $restoredFirewallTailscale
        mergedModProfiles         = $mergedModProfiles
        portNote                  = $portNote
    }
}

function Export-LocalProfileZip {
    param(
        [string]$RootDir,
        [string]$ProfileId,
        [string]$DestZipPath,
        [bool]$IncludeManagerConfig = $true,
        [bool]$IncludeGameConfig = $true,
        [Nullable[bool]]$IncludeGameSave = $null,
        [bool]$IncludeSave = $true
    )
    Add-Type -AssemblyName System.IO.Compression.FileSystem
    $profId = Sanitize-ProfileId -Value $ProfileId -Fallback ""
    if (-not $profId) { throw "Profile ID is required." }
    $p = Get-ProfilePaths -RootDir $RootDir -ProfileId $profId
    if (-not (Test-Path -LiteralPath $p.ProfileDir)) { throw "Profile '$profId' not found." }

    $effectiveSave = if ($null -ne $IncludeGameSave) { [bool]$IncludeGameSave } else { $IncludeSave }
    if (-not ($IncludeManagerConfig -or $IncludeGameConfig -or $effectiveSave)) {
        throw "Select at least one category to export (Manager Config, Game Config, or Game Save File)."
    }

    $parent = Split-Path -Parent $DestZipPath
    if ($parent -and -not (Test-Path -LiteralPath $parent)) { New-Item -ItemType Directory -Force -Path $parent | Out-Null }
    $stageDir = Join-Path ([System.IO.Path]::GetTempPath()) ("ark-export-" + [Guid]::NewGuid().ToString("N"))
    try {
        $manifest = Copy-ProfileBackupStage -RootDir $RootDir -ProfileId $profId -StageDir $stageDir -IncludeManagerConfig $IncludeManagerConfig -IncludeGameConfig $IncludeGameConfig -IncludeGameSave $effectiveSave
        if (Test-Path -LiteralPath $DestZipPath) { Remove-Item -LiteralPath $DestZipPath -Force }
        [System.IO.Compression.ZipFile]::CreateFromDirectory($stageDir, $DestZipPath, [System.IO.Compression.CompressionLevel]::Optimal, $false)
        $fi = Get-Item -LiteralPath $DestZipPath
        return @{
            ok        = $true
            path      = $DestZipPath
            zipPath   = $DestZipPath
            zipName   = $fi.Name
            profileId = $profId
            sizeMB    = [math]::Round($fi.Length / 1MB, 2)
            includes  = $manifest.includes
        }
    }
    finally {
        if (Test-Path -LiteralPath $stageDir) { Remove-Item -LiteralPath $stageDir -Recurse -Force -ErrorAction SilentlyContinue }
    }
}

function Import-LocalProfileZip {
    param(
        [string]$RootDir,
        [string]$ZipPath,
        [string]$TargetProfileId = "",
        [bool]$OverwriteExisting = $false,
        [bool]$ApplyConfigs = $true,
        [Nullable[bool]]$IncludeManagerConfig = $null,
        [Nullable[bool]]$IncludeGameConfig = $null,
        [Nullable[bool]]$IncludeGameSave = $null,
        [bool]$AutoResolvePorts = $true,
        [bool]$CreateSafetyBackup = $true
    )
    Add-Type -AssemblyName System.IO.Compression.FileSystem
    if (-not (Test-Path -LiteralPath $ZipPath)) { throw "ZIP file not found." }

    $inspect = Get-BackupZipManifest -ZipPath $ZipPath
    if (-not $inspect.ok) {
        throw "Could not read ZIP archive: $($inspect.error)"
    }
    $detMgr = [bool]$inspect.includes.managerConfig
    $detGame = [bool]$inspect.includes.gameConfig
    $detSave = [bool]$inspect.includes.gameSave
    if (-not ($detMgr -or $detGame -or $detSave)) {
        throw "ZIP does not contain any recognizable ARK Manager config or world save files."
    }

    $wantMgr = if ($null -ne $IncludeManagerConfig) { [bool]$IncludeManagerConfig } else { ($ApplyConfigs -and $detMgr) }
    $wantGame = if ($null -ne $IncludeGameConfig) { [bool]$IncludeGameConfig } else { ($ApplyConfigs -and $detGame) }
    $wantSave = if ($null -ne $IncludeGameSave) { [bool]$IncludeGameSave } else { $detSave }

    $effMgr = ($wantMgr -and $detMgr)
    $effGame = ($wantGame -and $detGame)
    $effSave = ($wantSave -and $detSave)
    if (-not ($effMgr -or $effGame -or $effSave)) {
        throw "None of the selected categories are present in this archive."
    }

    $extDir = Join-Path ([System.IO.Path]::GetTempPath()) ("ark-import-" + [Guid]::NewGuid().ToString("N"))
    try {
        New-Item -ItemType Directory -Force -Path $extDir | Out-Null
        [System.IO.Compression.ZipFile]::ExtractToDirectory($ZipPath, $extDir)

        $hasProfJson = Test-Path -LiteralPath (Join-Path $extDir "profile.json")
        $requestedPid = Sanitize-ProfileId -Value $TargetProfileId -Fallback ""
        $profId = $requestedPid
        if (-not $profId -and $inspect.profileId) {
            $profId = Sanitize-ProfileId -Value ([string]$inspect.profileId) -Fallback ""
        }
        if (-not $profId -and $hasProfJson) {
            try {
                $pr = ([System.IO.File]::ReadAllText((Join-Path $extDir "profile.json"), [System.Text.Encoding]::UTF8)) -replace "^\uFEFF", ""
                $po = $pr | ConvertFrom-Json
                if ($po -and $po.profileId) { $profId = Sanitize-ProfileId -Value ([string]$po.profileId) -Fallback "" }
            } catch { }
        }
        if (-not $profId) {
            $baseName = [System.IO.Path]::GetFileNameWithoutExtension($ZipPath)
            $profId = Sanitize-ProfileId -Value ($baseName -replace '^ark-(profile|backup)-', '') -Fallback "imported-server"
        }
        if ($profId.Length -lt 2) { $profId = "imported-server" }

        $locals = @(Get-LocalProfileIds -RootDir $RootDir)
        if (-not $OverwriteExisting -and ($locals -contains $profId)) {
            if ($requestedPid) {
                throw "Profile '$profId' already exists locally. Pick a different Profile ID or import from Backups to overwrite it."
            }
            $suffix = 2
            while ($locals -contains ("$profId-$suffix")) { $suffix++ }
            $profId = "$profId-$suffix"
        }

        $p = Get-ProfilePaths -RootDir $RootDir -ProfileId $profId
        $existed = ($locals -contains $profId)
        $safetyBackup = $null
        if ($CreateSafetyBackup -and $existed -and $OverwriteExisting) {
            if (Get-ProfileServerProcess -RootDir $RootDir -ProfileId $profId) {
                throw "Stop the server for profile '$profId' before overwriting it."
            }
            try {
                $stamp = Get-Date -Format "yyyyMMdd-HHmmss"
                $safetyBackup = "ark-pre-import-$stamp.zip"
                if (-not (Test-Path -LiteralPath $p.BackupsDir)) { New-Item -ItemType Directory -Force -Path $p.BackupsDir | Out-Null }
                [void](Export-LocalProfileZip -RootDir $RootDir -ProfileId $profId -DestZipPath (Join-Path $p.BackupsDir $safetyBackup) -IncludeManagerConfig $true -IncludeGameConfig $true -IncludeGameSave $true)
            } catch { $safetyBackup = $null }
        }

        $restoreRes = Restore-BackupStageToProfile `
            -RootDir $RootDir `
            -ProfileId $profId `
            -ExtractedDir $extDir `
            -IncludeManagerConfig $effMgr `
            -IncludeGameConfig $effGame `
            -IncludeGameSave $effSave `
            -AutoResolvePorts $AutoResolvePorts `
            -PreserveProfileId $true

        # Ensure profile.json exists even for newly created profiles when Manager Config wasn't selected
        if (-not (Test-Path -LiteralPath $p.ProfileJson)) {
            [void](Write-ProfileMeta -RootDir $RootDir -ProfileId $profId -Meta @{ profileId = $profId })
        }

        [void](Sync-ProfileInstance -RootDir $RootDir -ProfileId $profId)
        $st = Read-ManagerState -RootDir $RootDir
        $st.activeProfileId = $profId
        [void](Write-ManagerState -RootDir $RootDir -State $st)

        $parts = [System.Collections.Generic.List[string]]::new()
        $restoredCats = [System.Collections.Generic.List[string]]::new()
        if ($restoreRes.restoredManagerConfig) {
            $mLabel = "Manager Config"
            if ($restoreRes.mergedModProfiles -gt 0) { $mLabel += " (+$($restoreRes.mergedModProfiles) mod profile$(if ($restoreRes.mergedModProfiles -eq 1) { '' } else { 's' }) merged)" }
            $parts.Add($mLabel)
            $restoredCats.Add("managerConfig")
        }
        if ($restoreRes.restoredGameConfig) { $parts.Add("Game Config"); $restoredCats.Add("gameConfig") }
        if ($restoreRes.restoredGameSave) {
            $parts.Add("Game Save File")
            $restoredCats.Add("gameSave")
            [void](Write-ProfileMeta -RootDir $RootDir -ProfileId $profId -Meta @{
                lastRestoredBackup = @{
                    name       = [System.IO.Path]::GetFileName($ZipPath)
                    source     = "import"
                    restoredAt = (Get-Date).ToString("o")
                    categories = @($restoredCats)
                }
            })
        }
        $summary = if ($parts.Count -gt 0) { $parts -join " + " } else { "files" }
        $safetyNote = if ($safetyBackup) { " Safety copy: $safetyBackup." } else { "" }
        return @{
            ok                        = $true
            profileId                 = $profId
            safetyBackup              = $safetyBackup
            restoredSave              = [bool]$restoreRes.restoredGameSave
            restoredConfigs           = [bool]($restoreRes.restoredManagerConfig -or $restoreRes.restoredGameConfig)
            restoredCategories        = @($restoredCats)
            restoredFirewallDesired   = [bool]$restoreRes.restoredFirewallDesired
            restoredFirewallTailscale = [bool]$restoreRes.restoredFirewallTailscale
            mergedModProfiles         = [int]$restoreRes.mergedModProfiles
            detectedIncludes          = $inspect.includes
            message                   = "Imported profile '$profId' ($summary)!$($restoreRes.portNote)$safetyNote"
        }
    }
    finally {
        if (Test-Path -LiteralPath $extDir) { Remove-Item -LiteralPath $extDir -Recurse -Force -ErrorAction SilentlyContinue }
    }
}

$script:ArkLogWriteCounter = 0

function Get-ManagerActivityLogPath {
    param([string]$RootDir)
    return (Join-Path $RootDir "manager\activity-log.jsonl")
}

function Invoke-PruneManagerActivityLog {
    param([string]$RootDir)
    $logPath = Get-ManagerActivityLogPath -RootDir $RootDir
    if (-not (Test-Path -LiteralPath $logPath)) {
        return @{ ok = $true; before = 0; after = 0; pruned = 0 }
    }
    $st = Read-ManagerState -RootDir $RootDir
    $days = if ($null -ne $st.logRetentionDays) { [int]$st.logRetentionDays } else { 14 }
    $maxEntries = if ($null -ne $st.logMaxEntries) { [int]$st.logMaxEntries } else { 2000 }
    if ($days -le 0 -and $maxEntries -le 0) {
        return @{ ok = $true; before = 0; after = 0; pruned = 0 }
    }

    $mtx = $null
    $acquired = $false
    try {
        $mtx = New-Object System.Threading.Mutex($false, "Local\ArkManagerActivityLog")
        try { $acquired = $mtx.WaitOne(2000) } catch [System.Threading.AbandonedMutexException] { $acquired = $true }
        if (-not $acquired) { return @{ ok = $false; before = 0; after = 0; pruned = 0 } }
        if (-not (Test-Path -LiteralPath $logPath)) {
            return @{ ok = $true; before = 0; after = 0; pruned = 0 }
        }
        $raw = [System.IO.File]::ReadAllText($logPath, [System.Text.Encoding]::UTF8)
        $lines = @($raw -split "\r?\n" | Where-Object { -not [string]::IsNullOrWhiteSpace($_) })
        $before = $lines.Count
        if ($before -eq 0) {
            return @{ ok = $true; before = 0; after = 0; pruned = 0 }
        }

        $cutoff = if ($days -gt 0) { (Get-Date).AddDays(-$days) } else { [datetime]::MinValue }
        $kept = [System.Collections.Generic.List[string]]::new()
        foreach ($ln in $lines) {
            if ($days -gt 0) {
                $keepLine = $true
                try {
                    $obj = $ln | ConvertFrom-Json
                    $dtStr = if ($obj.iso) { [string]$obj.iso } else { [string]$obj.ts }
                    if (-not [string]::IsNullOrWhiteSpace($dtStr)) {
                        $dt = [datetime]::Parse($dtStr)
                        if ($dt -lt $cutoff) { $keepLine = $false }
                    }
                } catch { $keepLine = $true }
                if ($keepLine) { $kept.Add($ln) }
            }
            else {
                $kept.Add($ln)
            }
        }

        if ($maxEntries -gt 0 -and $kept.Count -gt $maxEntries) {
            $startIdx = $kept.Count - $maxEntries
            $trimmed = [System.Collections.Generic.List[string]]::new()
            for ($i = $startIdx; $i -lt $kept.Count; $i++) { $trimmed.Add($kept[$i]) }
            $kept = $trimmed
        }

        $after = $kept.Count
        if ($after -ne $before) {
            $outText = if ($after -gt 0) { ($kept -join "`n") + "`n" } else { "" }
            [System.IO.File]::WriteAllText($logPath, $outText, $script:ArkProfilesUtf8NoBom)
        }
        return @{ ok = $true; before = $before; after = $after; pruned = ($before - $after) }
    }
    catch {
        return @{ ok = $false; before = 0; after = 0; pruned = 0; error = $_.Exception.Message }
    }
    finally {
        if ($acquired -and $mtx) { try { $mtx.ReleaseMutex() } catch { } }
        if ($mtx) { try { $mtx.Dispose() } catch { } }
    }
}

function Write-ManagerActivityLog {
    param(
        [string]$RootDir,
        [string]$Category = "system",
        [string]$Action = "",
        [string]$Detail = "",
        [string]$Level = "info",
        [string]$ProfileId = ""
    )
    try {
        $validCats = @("server", "backups", "maintenance", "rcon", "updates", "config", "system")
        $cat = ([string]$Category).Trim().ToLowerInvariant()
        if ($validCats -notcontains $cat) { $cat = "system" }

        $validLvls = @("info", "ok", "warn", "error")
        $lvl = ([string]$Level).Trim().ToLowerInvariant()
        if ($validLvls -notcontains $lvl) { $lvl = "info" }

        $act = (([string]$Action) -replace '[\r\n]+', ' ').Trim()
        if ($act.Length -gt 120) { $act = $act.Substring(0, 120) }

        $det = (([string]$Detail) -replace '[\r\n]+', ' ').Trim()
        if ($det.Length -gt 600) { $det = $det.Substring(0, 597) + "..." }

        $pidClean = if ([string]::IsNullOrWhiteSpace($ProfileId)) { "" } else { Sanitize-ProfileId -Value $ProfileId -Fallback "" }

        $now = Get-Date
        $entry = [ordered]@{
            ts        = $now.ToString("yyyy-MM-dd HH:mm:ss")
            iso       = $now.ToString("o")
            category  = $cat
            level     = $lvl
            action    = $act
            profileId = $pidClean
            detail    = $det
        }
        $jsonLine = ($entry | ConvertTo-Json -Compress -Depth 3) + "`n"

        $logPath = Get-ManagerActivityLogPath -RootDir $RootDir
        $parent = Split-Path -Parent $logPath
        if ($parent -and -not (Test-Path -LiteralPath $parent)) {
            New-Item -ItemType Directory -Force -Path $parent | Out-Null
        }

        $mtx = $null
        $acquired = $false
        $needPrune = $false
        try {
            $mtx = New-Object System.Threading.Mutex($false, "Local\ArkManagerActivityLog")
            try { $acquired = $mtx.WaitOne(2000) } catch [System.Threading.AbandonedMutexException] { $acquired = $true }
            if ($acquired) {
                $fs = New-Object System.IO.FileStream($logPath, [System.IO.FileMode]::Append, [System.IO.FileAccess]::Write, [System.IO.FileShare]::ReadWrite)
                try {
                    $bytes = $script:ArkProfilesUtf8NoBom.GetBytes($jsonLine)
                    $fs.Write($bytes, 0, $bytes.Length)
                    $fs.Flush()
                }
                finally {
                    $fs.Close()
                }
                $script:ArkLogWriteCounter++
                $fiLen = if (Test-Path -LiteralPath $logPath) { (Get-Item -LiteralPath $logPath).Length } else { 0 }
                if (($script:ArkLogWriteCounter % 50) -eq 0 -or $fiLen -gt 2097152) {
                    $needPrune = $true
                }
            }
        }
        finally {
            if ($acquired -and $mtx) { try { $mtx.ReleaseMutex() } catch { } }
            if ($mtx) { try { $mtx.Dispose() } catch { } }
        }
        if ($needPrune) {
            [void](Invoke-PruneManagerActivityLog -RootDir $RootDir)
        }
    }
    catch { }
}

function Read-ManagerActivityLogs {
    param(
        [string]$RootDir,
        [string]$Category = "all",
        [string]$ProfileId = "all",
        [string]$Level = "all",
        [string]$Search = "",
        [int]$Limit = 500
    )
    $st = Read-ManagerState -RootDir $RootDir
    $logPath = Get-ManagerActivityLogPath -RootDir $RootDir
    $counts = [ordered]@{
        all         = 0
        server      = 0
        backups     = 0
        maintenance = 0
        rcon        = 0
        updates     = 0
        config      = 0
        system      = 0
    }
    $sizeKB = 0.0
    $allEntries = [System.Collections.Generic.List[object]]::new()
    $profileSet = [System.Collections.Generic.HashSet[string]]::new([System.StringComparer]::OrdinalIgnoreCase)

    if (Test-Path -LiteralPath $logPath) {
        try {
            $fi = Get-Item -LiteralPath $logPath
            $sizeKB = [math]::Round($fi.Length / 1KB, 1)
            $fs = New-Object System.IO.FileStream($logPath, [System.IO.FileMode]::Open, [System.IO.FileAccess]::Read, [System.IO.FileShare]::ReadWrite)
            $sr = New-Object System.IO.StreamReader($fs, [System.Text.Encoding]::UTF8)
            try {
                $content = $sr.ReadToEnd()
            }
            finally {
                $sr.Close()
                $fs.Close()
            }
            foreach ($ln in ($content -split "\r?\n")) {
                if ([string]::IsNullOrWhiteSpace($ln)) { continue }
                try {
                    $obj = $ln | ConvertFrom-Json
                    $c = if ($obj.category) { ([string]$obj.category).ToLowerInvariant() } else { "system" }
                    if (-not $counts.Contains($c)) { $c = "system" }
                    $lv = if ($obj.level) { ([string]$obj.level).ToLowerInvariant() } else { "info" }
                    $pf = if ($obj.profileId) { [string]$obj.profileId } else { "" }
                    if ($pf) { [void]$profileSet.Add($pf) }
                    $item = [ordered]@{
                        ts        = [string]$obj.ts
                        iso       = [string]$obj.iso
                        category  = $c
                        level     = $lv
                        action    = [string]$obj.action
                        profileId = $pf
                        detail    = [string]$obj.detail
                    }
                    $allEntries.Add($item)
                    $counts["all"] = [int]$counts["all"] + 1
                    $counts[$c] = [int]$counts[$c] + 1
                }
                catch { }
            }
        }
        catch { }
    }

    $catFilter = ([string]$Category).Trim().ToLowerInvariant()
    if ([string]::IsNullOrWhiteSpace($catFilter)) { $catFilter = "all" }
    $profFilter = ([string]$ProfileId).Trim().ToLowerInvariant()
    if ([string]::IsNullOrWhiteSpace($profFilter)) { $profFilter = "all" }
    $lvlFilter = ([string]$Level).Trim().ToLowerInvariant()
    if ([string]::IsNullOrWhiteSpace($lvlFilter)) { $lvlFilter = "all" }
    $q = ([string]$Search).Trim().ToLowerInvariant()
    if ($Limit -lt 1) { $Limit = 1 }
    if ($Limit -gt 5000) { $Limit = 5000 }

    $filtered = [System.Collections.Generic.List[object]]::new()
    for ($i = $allEntries.Count - 1; $i -ge 0; $i--) {
        $e = $allEntries[$i]
        if ($catFilter -ne "all" -and $e.category -ne $catFilter) { continue }
        if ($profFilter -ne "all") {
            if ($profFilter -eq "__global__") {
                if (-not [string]::IsNullOrWhiteSpace($e.profileId)) { continue }
            }
            elseif ($e.profileId.ToLowerInvariant() -ne $profFilter) { continue }
        }
        if ($lvlFilter -ne "all" -and $e.level -ne $lvlFilter) { continue }
        if ($q) {
            $hay = ($e.action + " " + $e.detail + " " + $e.profileId + " " + $e.category + " " + $e.level).ToLowerInvariant()
            if (-not $hay.Contains($q)) { continue }
        }
        $filtered.Add($e)
    }

    $matched = $filtered.Count
    $sliced = if ($matched -gt $Limit) { @($filtered.GetRange(0, $Limit)) } else { @($filtered) }
    $sortedProfiles = @($profileSet | Sort-Object)

    return @{
        ok          = $true
        entries     = @($sliced)
        matched     = $matched
        totalStored = $allEntries.Count
        counts      = $counts
        profiles    = @($sortedProfiles)
        fileSizeKB  = $sizeKB
        retention   = @{
            days       = if ($null -ne $st.logRetentionDays) { [int]$st.logRetentionDays } else { 14 }
            maxEntries = if ($null -ne $st.logMaxEntries) { [int]$st.logMaxEntries } else { 2000 }
        }
    }
}

function Clear-ManagerActivityLog {
    param(
        [string]$RootDir,
        [string]$Category = "all"
    )
    $logPath = Get-ManagerActivityLogPath -RootDir $RootDir
    if (-not (Test-Path -LiteralPath $logPath)) {
        return @{ ok = $true; removed = 0; remaining = 0 }
    }
    $cat = ([string]$Category).Trim().ToLowerInvariant()
    if ([string]::IsNullOrWhiteSpace($cat)) { $cat = "all" }

    $mtx = $null
    $acquired = $false
    try {
        $mtx = New-Object System.Threading.Mutex($false, "Local\ArkManagerActivityLog")
        try { $acquired = $mtx.WaitOne(2000) } catch [System.Threading.AbandonedMutexException] { $acquired = $true }
        if (-not $acquired) { return @{ ok = $false; removed = 0; remaining = 0; error = "Log file busy." } }

        $raw = [System.IO.File]::ReadAllText($logPath, [System.Text.Encoding]::UTF8)
        $lines = @($raw -split "\r?\n" | Where-Object { -not [string]::IsNullOrWhiteSpace($_) })
        $before = $lines.Count
        if ($cat -eq "all") {
            [System.IO.File]::WriteAllText($logPath, "", $script:ArkProfilesUtf8NoBom)
            return @{ ok = $true; removed = $before; remaining = 0 }
        }

        $kept = [System.Collections.Generic.List[string]]::new()
        foreach ($ln in $lines) {
            $drop = $false
            try {
                $obj = $ln | ConvertFrom-Json
                $c = if ($obj.category) { ([string]$obj.category).ToLowerInvariant() } else { "system" }
                if ($c -eq $cat) { $drop = $true }
            } catch { $drop = $false }
            if (-not $drop) { $kept.Add($ln) }
        }
        $outText = if ($kept.Count -gt 0) { ($kept -join "`n") + "`n" } else { "" }
        [System.IO.File]::WriteAllText($logPath, $outText, $script:ArkProfilesUtf8NoBom)
        return @{ ok = $true; removed = ($before - $kept.Count); remaining = $kept.Count }
    }
    catch {
        return @{ ok = $false; removed = 0; remaining = 0; error = $_.Exception.Message }
    }
    finally {
        if ($acquired -and $mtx) { try { $mtx.ReleaseMutex() } catch { } }
        if ($mtx) { try { $mtx.Dispose() } catch { } }
    }
}
