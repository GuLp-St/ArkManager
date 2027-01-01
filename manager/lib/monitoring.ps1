# ArkManager Monitoring, Boot-Stage Progress, Metrics History, Player Activity & Boot Auto-Start Helpers
# Dot-sourced by manager/server.ps1 after Write-MgrLog and profiles.ps1 are loaded.

$script:MetricsHistoryByProfile    = @{}
$script:CpuSamplePrevByProfile     = @{}
$script:PrevPlayersByProfile       = @{}
$script:PlayerActivityByProfile    = @{}
$script:LastWatchdogHeartbeatAt    = $null
$script:LastFastWatchdogCheck      = (Get-Date).AddMinutes(-5)
$script:LastMetricsSampleAt        = (Get-Date).AddMinutes(-5)
$script:BootAutoStartTaskName      = "ARK Server Manager Auto-Start"
$script:PhantomLogOffsetByProfile  = @{}
$script:PhantomTimeoutSeenByProfile = @{}
$script:PhantomKickCooldownByProfile = @{}
$script:BootSawStartingPidByProfile = @{}
$script:BootRecordedPidByProfile    = @{}

function Format-BootDurationShort {
    param([int]$Seconds)
    if ($Seconds -lt 0) { $Seconds = 0 }
    $m = [int][math]::Floor($Seconds / 60)
    $s = $Seconds % 60
    if ($m -gt 0) { return ("{0}m {1:D2}s" -f $m, $s) }
    return ("{0}s" -f $s)
}

function Get-ProfileBootFingerprint {
    param(
        [string]$RootDir,
        [string]$ProfileId
    )
    $p = Get-ProfilePaths -RootDir $RootDir -ProfileId $ProfileId
    $cfg = Read-ProfileConfigBatMap -ConfigBatPath $p.ConfigBat
    $curMap = if ($cfg["MAP_NAME"]) { ([string]$cfg["MAP_NAME"]).Trim() } else { "" }
    $modIds = [System.Collections.Generic.HashSet[string]]::new([System.StringComparer]::OrdinalIgnoreCase)
    foreach ($rv in @($cfg["MAP_MOD_ID"], $cfg["MOD_IDS"])) {
        if ([string]::IsNullOrWhiteSpace($rv)) { continue }
        foreach ($tok in @($rv -split ',')) {
            $t = ($tok.Trim() -replace '[^\d]', '')
            if ($t -and $t -ne "111111111") { [void]$modIds.Add($t) }
        }
    }
    $sortedMods = @($modIds | Sort-Object)
    $machine = if ($env:COMPUTERNAME) { [string]$env:COMPUTERNAME } else { "local" }
    return @{
        mapName      = $curMap
        modSignature = ($sortedMods -join ",")
        modCount     = $sortedMods.Count
        machineName  = $machine
    }
}

function Read-LocalBootStats {
    param(
        [string]$RootDir,
        [string]$ProfileId
    )
    if ([string]::IsNullOrWhiteSpace($RootDir) -or [string]::IsNullOrWhiteSpace($ProfileId)) { return $null }
    try {
        $p = Get-ProfilePaths -RootDir $RootDir -ProfileId $ProfileId
        $statsPath = Join-Path $p.ProfileDir "boot-stats.local.json"
        if (-not (Test-Path -LiteralPath $statsPath)) { return $null }
        $raw = ([System.IO.File]::ReadAllText($statsPath, [System.Text.Encoding]::UTF8)) -replace "^\uFEFF", ""
        if ([string]::IsNullOrWhiteSpace($raw)) { return $null }
        $obj = $raw | ConvertFrom-Json
        if ($null -eq $obj) { return $null }

        $fp = Get-ProfileBootFingerprint -RootDir $RootDir -ProfileId $ProfileId
        $recMap = if ($null -ne $obj.PSObject.Properties["mapName"]) { [string]$obj.mapName } else { "" }
        $recModSig = if ($null -ne $obj.PSObject.Properties["modSignature"]) { [string]$obj.modSignature } else { "" }
        $recMachine = if ($null -ne $obj.PSObject.Properties["machineName"]) { [string]$obj.machineName } else { "" }

        # Invalidate cleanly whenever map, loaded mod set, or host machine changes
        if ($recMap -ine $fp.mapName) { return $null }
        if ($recModSig -ne $fp.modSignature) { return $null }
        if ($recMachine -ine $fp.machineName) { return $null }

        $samples = @()
        if ($null -ne $obj.PSObject.Properties["samples"] -and $obj.samples) {
            $samples = @(@($obj.samples) | ForEach-Object { try { [int]$_ } catch { 0 } } | Where-Object { $_ -ge 8 -and $_ -le 1800 })
        }
        $avgSec = if ($null -ne $obj.PSObject.Properties["avgSec"]) { [int]$obj.avgSec } else { 0 }
        $lastSec = if ($null -ne $obj.PSObject.Properties["lastSec"]) { [int]$obj.lastSec } else { 0 }
        if ($avgSec -le 0 -and $lastSec -le 0) { return $null }
        return @{
            lastSec      = $lastSec
            avgSec       = if ($avgSec -gt 0) { $avgSec } else { $lastSec }
            samples      = @($samples)
            mapName      = $recMap
            modSignature = $recModSig
            modCount     = [int]$fp.modCount
            machineName  = $recMachine
            updatedAt    = if ($null -ne $obj.PSObject.Properties["updatedAt"]) { [string]$obj.updatedAt } else { "" }
        }
    } catch {
        return $null
    }
}

function Write-LocalBootStats {
    param(
        [string]$RootDir,
        [string]$ProfileId,
        [hashtable]$Stats
    )
    $p = Get-ProfilePaths -RootDir $RootDir -ProfileId $ProfileId
    if (-not (Test-Path -LiteralPath $p.ProfileDir)) {
        New-Item -ItemType Directory -Force -Path $p.ProfileDir | Out-Null
    }
    $statsPath = Join-Path $p.ProfileDir "boot-stats.local.json"
    $utf8 = New-Object System.Text.UTF8Encoding($false)
    $json = ($Stats | ConvertTo-Json -Depth 4) + "`r`n"
    $tmp = $statsPath + ".tmp." + [guid]::NewGuid().ToString("N").Substring(0, 6)
    [System.IO.File]::WriteAllText($tmp, $json, $utf8)
    if (Test-Path -LiteralPath $statsPath) {
        try { [System.IO.File]::Replace($tmp, $statsPath, $null); return }
        catch { Move-Item -LiteralPath $tmp -Destination $statsPath -Force; return }
    }
    Move-Item -LiteralPath $tmp -Destination $statsPath -Force
}

function Record-ProfileBootDuration {
    param(
        [string]$RootDir,
        [string]$ProfileId,
        $Proc
    )
    if ([string]::IsNullOrWhiteSpace($ProfileId) -or $null -eq $Proc) { return $null }
    $procId = 0
    try { $procId = [int]$Proc.Id } catch { return $null }
    if ($procId -le 0) { return $null }
    if ($script:BootRecordedPidByProfile.ContainsKey($ProfileId) -and [int]$script:BootRecordedPidByProfile[$ProfileId] -eq $procId) {
        return $null
    }
    # Only record if we actually saw this PID in "starting" state (never pollute on manager UI restart!)
    if (-not $script:BootSawStartingPidByProfile.ContainsKey($ProfileId) -or [int]$script:BootSawStartingPidByProfile[$ProfileId] -ne $procId) {
        return $null
    }
    $script:BootRecordedPidByProfile[$ProfileId] = $procId

    $sec = 0
    try {
        $sec = [int][math]::Round(((Get-Date) - $Proc.StartTime).TotalSeconds)
    } catch { return $null }
    if ($sec -lt 8 -or $sec -gt 1800) {
        return $null
    }

    try {
        $fp = Get-ProfileBootFingerprint -RootDir $RootDir -ProfileId $ProfileId
        $prev = Read-LocalBootStats -RootDir $RootDir -ProfileId $ProfileId
        $samples = [System.Collections.Generic.List[int]]::new()
        if ($null -ne $prev -and $prev.samples) {
            foreach ($sv in @($prev.samples)) {
                $si = [int]$sv
                if ($si -ge 8 -and $si -le 1800) { $samples.Add($si) }
            }
        }
        $samples.Add($sec)
        while ($samples.Count -gt 5) { $samples.RemoveAt(0) }

        $sum = 0
        foreach ($sv in $samples) { $sum += $sv }
        $avgSec = [int][math]::Round([double]$sum / [double]$samples.Count)

        $newStats = @{
            lastSec      = $sec
            avgSec       = $avgSec
            samples      = @($samples)
            mapName      = $fp.mapName
            modSignature = $fp.modSignature
            modCount     = $fp.modCount
            machineName  = $fp.machineName
            updatedAt    = (Get-Date).ToUniversalTime().ToString("o")
        }
        Write-LocalBootStats -RootDir $RootDir -ProfileId $ProfileId -Stats $newStats
        if (Get-Command -Name "Write-MgrLog" -ErrorAction SilentlyContinue) {
            $durStr = Format-BootDurationShort -Seconds $sec
            $avgStr = Format-BootDurationShort -Seconds $avgSec
            Write-MgrLog -Category "server" -Level "ok" -ProfileId $ProfileId -Action "Server Ready" -Detail "Server became joinable in $durStr (local avg: $avgStr across $($samples.Count) boot(s), excluding updates)."
        }
        return $newStats
    } catch {
        return $null
    }
}

function Invoke-PhantomPlayerCheck {
    param(
        [string]$ProfileId,
        [hashtable]$Cfg,
        [string]$LogsDir,
        [array]$OnlinePlayers = @()
    )
    if ([string]::IsNullOrWhiteSpace($ProfileId) -or -not $Cfg -or $Cfg["ENABLE_RCON"] -ine "true") { return 0 }
    if (-not $LogsDir) { return 0 }
    $logPath = Join-Path $LogsDir "ShooterGame.log"
    if (-not (Test-Path -LiteralPath $logPath)) { return 0 }

    if (-not $script:PhantomTimeoutSeenByProfile.ContainsKey($ProfileId)) {
        $script:PhantomTimeoutSeenByProfile[$ProfileId] = @{}
    }
    if (-not $script:PhantomKickCooldownByProfile.ContainsKey($ProfileId)) {
        $script:PhantomKickCooldownByProfile[$ProfileId] = @{}
    }
    $timeoutMap = $script:PhantomTimeoutSeenByProfile[$ProfileId]
    $coolMap = $script:PhantomKickCooldownByProfile[$ProfileId]
    $now = Get-Date
    $kicked = 0

    $onlineIds = [System.Collections.Generic.HashSet[string]]::new()
    foreach ($op in @($OnlinePlayers)) {
        $sid = ""
        if ($op -is [hashtable] -and $op.ContainsKey("steamId")) { $sid = [string]$op["steamId"] }
        elseif ($null -ne $op -and $null -ne $op.PSObject.Properties["steamId"]) { $sid = [string]$op.steamId }
        if ($sid -match '^7656119\d{10}$') { [void]$onlineIds.Add($sid) }
    }

    function _TryKickPhantom([string]$SteamId, [string]$Reason) {
        if ($SteamId -notmatch '^7656119\d{10}$') { return $false }
        if ($coolMap.ContainsKey($SteamId) -and (($now - $coolMap[$SteamId]).TotalSeconds -lt 60)) { return $false }
        try {
            if ("ArkRconClient" -as [type]) {
                [void][ArkRconClient]::Send("127.0.0.1", [int]$Cfg["RCON_PORT"], $Cfg["ADMIN_PASSWORD"], "KickPlayer $SteamId")
            } else {
                return $false
            }
            $coolMap[$SteamId] = $now
            if ($timeoutMap.ContainsKey($SteamId)) { $timeoutMap.Remove($SteamId) }
            if (Get-Command -Name "Write-MgrLog" -ErrorAction SilentlyContinue) {
                Write-MgrLog -Category "server" -Level "warn" -ProfileId $ProfileId -Action "Auto-Kicked Phantom Player" -Detail "Kicked Steam64 $SteamId ($Reason)."
            }
            return $true
        } catch {
            return $false
        }
    }

    try {
        $fi = Get-Item -LiteralPath $logPath -ErrorAction Stop
        $len = [int64]$fi.Length
        if (-not $script:PhantomLogOffsetByProfile.ContainsKey($ProfileId) -or $len -lt [int64]$script:PhantomLogOffsetByProfile[$ProfileId]) {
            # First run or log rotated: start at EOF so old log entries never trigger kicks
            $script:PhantomLogOffsetByProfile[$ProfileId] = $len
            return 0
        }
        $prevOffset = [int64]$script:PhantomLogOffsetByProfile[$ProfileId]
        if ($len -gt $prevOffset) {
            $fs = [System.IO.FileStream]::new($logPath, [System.IO.FileMode]::Open, [System.IO.FileAccess]::Read, [System.IO.FileShare]::ReadWrite)
            $chunk = ""
            try {
                [void]$fs.Seek($prevOffset, [System.IO.SeekOrigin]::Begin)
                $toRead = [int][math]::Min(65536, ($len - $prevOffset))
                $buf = New-Object byte[] $toRead
                $read = $fs.Read($buf, 0, $toRead)
                $chunk = [System.Text.Encoding]::UTF8.GetString($buf, 0, $read)
                $script:PhantomLogOffsetByProfile[$ProfileId] = ($prevOffset + $read)
            } finally {
                $fs.Dispose()
            }

            foreach ($line in ($chunk -split "\r?\n")) {
                if ([string]::IsNullOrWhiteSpace($line)) { continue }
                $idMatch = [regex]::Match($line, '\b(7656119\d{10})\b')
                if (-not $idMatch.Success) { continue }
                $sid = $idMatch.Groups[1].Value
                if ($line -match '(?i)(already connected|already logged in|join failure|duplicate|already exists)') {
                    if (_TryKickPhantom -SteamId $sid -Reason "duplicate/already-connected phantom rejection") {
                        $kicked++
                    }
                }
                elseif ($line -match '(?i)(Connection TIMED OUT|UNetConnection::Close)') {
                    $timeoutMap[$sid] = $now
                }
            }
        }
    } catch { }

    # Check any timed-out players still stuck as phantoms in online list after 15s (up to 180s)
    foreach ($tsid in @($timeoutMap.Keys)) {
        $seenAt = $timeoutMap[$tsid]
        $ageSec = ($now - $seenAt).TotalSeconds
        if ($ageSec -gt 180 -or -not $onlineIds.Contains($tsid)) {
            $timeoutMap.Remove($tsid)
            continue
        }
        if ($ageSec -ge 15) {
            if (_TryKickPhantom -SteamId $tsid -Reason "stuck phantom after connection timeout") {
                $kicked++
            }
        }
    }

    return $kicked
}

function Get-ServerBootStage {
    param(
        [string]$ProfileId,
        $Proc,
        [string]$LogsDir
    )
    if ($null -eq $Proc) { return $null }
    $elapsedSec = 0
    $procStart = (Get-Date).AddSeconds(-1)
    try {
        $procStart = $Proc.StartTime
        $elapsedSec = [math]::Max(0, [int][math]::Floor(((Get-Date) - $procStart).TotalSeconds))
    } catch { }

    $stageKey = "initializing"
    $stageLabel = "Initializing ShooterGameServer..."
    $step = 2
    $totalSteps = 5

    $estSec = $null
    $lastBootSec = $null
    $bootSamples = 0
    try {
        if ($ProfileId -and $RootDir) {
            $bsData = Read-LocalBootStats -RootDir $RootDir -ProfileId $ProfileId
            if ($null -ne $bsData) {
                if ([int]$bsData.avgSec -gt 0) { $estSec = [int]$bsData.avgSec }
                if ([int]$bsData.lastSec -gt 0) { $lastBootSec = [int]$bsData.lastSec }
                if ($bsData.samples) { $bootSamples = @($bsData.samples).Count }
            }
        }
    } catch { }

    $startedAtUtc = $procStart.ToUniversalTime().ToString("o")
    $remSec = if ($null -ne $estSec -and $estSec -gt 0) { [math]::Max(0, $estSec - $elapsedSec) } else { $null }

    $logPath = if ($LogsDir) { Join-Path $LogsDir "ShooterGame.log" } else { "" }
    if (-not $logPath -or -not (Test-Path -LiteralPath $logPath)) {
        $pctPrep = if ($null -ne $estSec -and $estSec -gt 0) { [math]::Min(95, [math]::Max(4, [int][math]::Round(($elapsedSec / [double]$estSec) * 100.0))) } else { 20 }
        return @{
            stageKey         = "preparing"
            stageLabel       = "Preparing server launch..."
            step             = 1
            totalSteps       = $totalSteps
            elapsedSec       = $elapsedSec
            startedAtUtc     = $startedAtUtc
            estimatedBootSec = $estSec
            lastBootSec      = $lastBootSec
            bootSamples      = $bootSamples
            remainingSec     = $remSec
            progressPct      = $pctPrep
        }
    }

    try {
        $fi = Get-Item -LiteralPath $logPath -ErrorAction Stop
        if ($fi.LastWriteTime -lt $procStart.AddSeconds(-5)) {
            $pctPrep2 = if ($null -ne $estSec -and $estSec -gt 0) { [math]::Min(95, [math]::Max(4, [int][math]::Round(($elapsedSec / [double]$estSec) * 100.0))) } else { 20 }
            return @{
                stageKey         = "preparing"
                stageLabel       = "Preparing server launch..."
                step             = 1
                totalSteps       = $totalSteps
                elapsedSec       = $elapsedSec
                startedAtUtc     = $startedAtUtc
                estimatedBootSec = $estSec
                lastBootSec      = $lastBootSec
                bootSamples      = $bootSamples
                remainingSec     = $remSec
                progressPct      = $pctPrep2
            }
        }
        $fs = [System.IO.FileStream]::new($logPath, [System.IO.FileMode]::Open, [System.IO.FileAccess]::Read, [System.IO.FileShare]::ReadWrite)
        $tailText = ""
        try {
            $maxBytes = 24576
            if ($fs.Length -gt $maxBytes) { [void]$fs.Seek(-$maxBytes, [System.IO.SeekOrigin]::End) }
            $sr = New-Object System.IO.StreamReader($fs, [System.Text.Encoding]::UTF8)
            try { $tailText = $sr.ReadToEnd() } finally { $sr.Dispose() }
        } finally {
            $fs.Dispose()
        }

        if ($tailText -match '(?i)has successfully started!|Full Startup:') {
            $stageKey = "almost_ready"
            $stageLabel = "Server initialized - waiting for Steam query..."
            $step = 5
        }
        elseif ($tailText -match '(?i)Primal Game Data Took|BattlEye|SteamSocketsOpenSource') {
            $stageKey = "battleye"
            $stageLabel = "Starting BattlEye & networking..."
            $step = 4
        }
        elseif ($tailText -match '(?i)New Save Format|ARK Version:|LogMemory:') {
            $stageKey = "loading_data"
            $stageLabel = "Loading Primal Game Data & map..."
            $step = 3
        }
    } catch { }

    $progressPct = if ($null -ne $estSec -and $estSec -gt 0) {
        $pCalc = [math]::Min(98, [math]::Max(4, [int][math]::Round(($elapsedSec / [double]$estSec) * 100.0)))
        if ($step -ge 5 -and $pCalc -lt 92) { 92 } else { $pCalc }
    } else {
        [int][math]::Round(($step / [double]$totalSteps) * 100.0)
    }

    return @{
        stageKey         = $stageKey
        stageLabel       = $stageLabel
        step             = $step
        totalSteps       = $totalSteps
        elapsedSec       = $elapsedSec
        startedAtUtc     = $startedAtUtc
        estimatedBootSec = $estSec
        lastBootSec      = $lastBootSec
        bootSamples      = $bootSamples
        remainingSec     = $remSec
        progressPct      = $progressPct
    }
}

function Sample-ProfileMetrics {
    param(
        [string]$ProfileId,
        $Proc,
        [int]$PlayersOnline = 0
    )
    if ([string]::IsNullOrWhiteSpace($ProfileId)) { return }
    if (-not $script:MetricsHistoryByProfile.ContainsKey($ProfileId)) {
        $script:MetricsHistoryByProfile[$ProfileId] = [System.Collections.Generic.List[object]]::new()
    }
    $list = $script:MetricsHistoryByProfile[$ProfileId]
    $now = Get-Date
    $ramMB = 0
    $cpuPct = 0.0

    if ($null -ne $Proc) {
        try { $ramMB = [int][math]::Round($Proc.WorkingSet64 / 1MB, 0) } catch { }
        try {
            $curCpuSec = $Proc.TotalProcessorTime.TotalSeconds
            $curPid = $Proc.Id
            if ($script:CpuSamplePrevByProfile.ContainsKey($ProfileId)) {
                $prev = $script:CpuSamplePrevByProfile[$ProfileId]
                $dt = ($now - $prev.at).TotalSeconds
                if ($prev.pid -eq $curPid -and $dt -ge 1) {
                    $dCpu = [math]::Max(0.0, ($curCpuSec - $prev.cpuSec))
                    $cores = [math]::Max(1, [Environment]::ProcessorCount)
                    $cpuPct = [math]::Min(100.0, [math]::Round(($dCpu / ($dt * $cores)) * 100.0, 1))
                }
            }
            $script:CpuSamplePrevByProfile[$ProfileId] = @{ pid = $curPid; cpuSec = $curCpuSec; at = $now }
        } catch { }
    } else {
        if ($script:CpuSamplePrevByProfile.ContainsKey($ProfileId)) {
            $script:CpuSamplePrevByProfile.Remove($ProfileId)
        }
        $PlayersOnline = 0
    }

    $list.Add(@{
        t       = $now.ToString("HH:mm")
        ramMB   = $ramMB
        cpuPct  = $cpuPct
        players = $PlayersOnline
    })
    while ($list.Count -gt 120) {
        $list.RemoveAt(0)
    }
}

function Get-ProfileMetricsHistory {
    param([string]$ProfileId)
    if ([string]::IsNullOrWhiteSpace($ProfileId) -or -not $script:MetricsHistoryByProfile.ContainsKey($ProfileId)) {
        return @()
    }
    return @($script:MetricsHistoryByProfile[$ProfileId])
}

$script:PlayerActivitySeededByProfile = @{}

function Seed-PlayerActivityFromLog {
    param(
        [string]$ProfileId,
        [string]$LogsDir
    )
    if ([string]::IsNullOrWhiteSpace($ProfileId) -or [string]::IsNullOrWhiteSpace($LogsDir)) { return }
    if ($script:PlayerActivitySeededByProfile.ContainsKey($ProfileId)) { return }
    $script:PlayerActivitySeededByProfile[$ProfileId] = $true
    if (-not $script:PlayerActivityByProfile.ContainsKey($ProfileId)) {
        $script:PlayerActivityByProfile[$ProfileId] = [System.Collections.Generic.List[object]]::new()
    }
    $list = $script:PlayerActivityByProfile[$ProfileId]
    if ($list.Count -gt 0) { return }
    $logPath = Join-Path $LogsDir "ShooterGame.log"
    if (-not (Test-Path -LiteralPath $logPath)) { return }
    try {
        $fs = [System.IO.FileStream]::new($logPath, [System.IO.FileMode]::Open, [System.IO.FileAccess]::Read, [System.IO.FileShare]::ReadWrite)
        $sr = $null
        try {
            $maxBytes = 262144
            $seeked = $false
            if ($fs.Length -gt $maxBytes) {
                [void]$fs.Seek($fs.Length - $maxBytes, [System.IO.SeekOrigin]::Begin)
                $seeked = $true
            }
            $sr = New-Object System.IO.StreamReader($fs, [System.Text.Encoding]::UTF8, $true)
            if ($seeked) { [void]$sr.ReadLine() }
            $text = $sr.ReadToEnd()
        }
        finally {
            if ($sr) { $sr.Dispose() }
            $fs.Dispose()
        }
        $re = [regex]'(\d{4})\.(\d{2})\.(\d{2})_(\d{2})\.(\d{2})\.(\d{2}):\s*(.+?)\s+(joined|left)\s+this ARK!'
        $events = [System.Collections.Generic.List[object]]::new()
        $lastKeyAt = @{}
        foreach ($line in ($text -split "\r?\n")) {
            if (-not $line -or $line.IndexOf("this ARK!") -lt 0) { continue }
            $m = $re.Match($line)
            if (-not $m.Success) { continue }
            $pName = $m.Groups[7].Value.Trim()
            if (-not $pName -or ($pName -match '\(\d{17}\)')) { continue }
            $evType = $m.Groups[8].Value.ToLowerInvariant()
            $dt = [datetime]::new(
                [int]$m.Groups[1].Value,
                [int]$m.Groups[2].Value,
                [int]$m.Groups[3].Value,
                [int]$m.Groups[4].Value,
                [int]$m.Groups[5].Value,
                [int]$m.Groups[6].Value,
                [System.DateTimeKind]::Utc
            )
            $dedupKey = "$evType|$pName"
            if ($lastKeyAt.ContainsKey($dedupKey) -and ([math]::Abs(($dt - $lastKeyAt[$dedupKey]).TotalSeconds) -lt 10)) {
                continue
            }
            $lastKeyAt[$dedupKey] = $dt
            $events.Add(@{ type = $evType; player = $pName; at = $dt.ToString("yyyy-MM-ddTHH:mm:ssZ") })
        }
        for ($i = $events.Count - 1; $i -ge 0 -and $list.Count -lt 20; $i--) {
            $list.Add($events[$i])
        }
    }
    catch { }
}

function Update-PlayerActivityHistory {
    param(
        [string]$ProfileId,
        [string[]]$PlayerNames,
        [string]$LogsDir = ""
    )
    if ([string]::IsNullOrWhiteSpace($ProfileId)) { return }
    if (-not $script:PlayerActivityByProfile.ContainsKey($ProfileId)) {
        $script:PlayerActivityByProfile[$ProfileId] = [System.Collections.Generic.List[object]]::new()
    }
    if (-not [string]::IsNullOrWhiteSpace($LogsDir)) {
        Seed-PlayerActivityFromLog -ProfileId $ProfileId -LogsDir $LogsDir
    }
    $curClean = @($PlayerNames | Where-Object { -not [string]::IsNullOrWhiteSpace($_) } | ForEach-Object { ([string]$_).Trim() } | Select-Object -Unique)
    $curSet = [System.Collections.Generic.HashSet[string]]::new([System.StringComparer]::OrdinalIgnoreCase)
    foreach ($n in $curClean) { [void]$curSet.Add($n) }

    if (-not $script:PrevPlayersByProfile.ContainsKey($ProfileId)) {
        $script:PrevPlayersByProfile[$ProfileId] = $curSet
        return
    }

    $prevSet = $script:PrevPlayersByProfile[$ProfileId]
    $list = $script:PlayerActivityByProfile[$ProfileId]
    $nowIso = (Get-Date).ToString("o")

    foreach ($n in $curSet) {
        if (-not $prevSet.Contains($n)) {
            $list.Insert(0, @{ type = "join"; player = $n; at = $nowIso })
            if (Get-Command -Name "Write-MgrLog" -ErrorAction SilentlyContinue) {
                Write-MgrLog -Category "server" -Level "info" -ProfileId $ProfileId -Action "Player Joined" -Detail "$n joined the server."
            }
        }
    }
    foreach ($n in $prevSet) {
        if (-not $curSet.Contains($n)) {
            $list.Insert(0, @{ type = "leave"; player = $n; at = $nowIso })
            if (Get-Command -Name "Write-MgrLog" -ErrorAction SilentlyContinue) {
                Write-MgrLog -Category "server" -Level "info" -ProfileId $ProfileId -Action "Player Left" -Detail "$n left the server."
            }
        }
    }
    while ($list.Count -gt 25) {
        $list.RemoveAt($list.Count - 1)
    }
    $script:PrevPlayersByProfile[$ProfileId] = $curSet
}

function Get-PlayerActivityHistory {
    param([string]$ProfileId)
    if ([string]::IsNullOrWhiteSpace($ProfileId) -or -not $script:PlayerActivityByProfile.ContainsKey($ProfileId)) {
        return @()
    }
    return @($script:PlayerActivityByProfile[$ProfileId])
}

function Get-BootAutoStartStatus {
    param([string]$RootDir)
    $st = Read-ManagerState -RootDir $RootDir
    $enabled = [bool]($st.bootAutoStartEnabled)
    $profiles = @($st.bootAutoStartProfiles | Where-Object { -not [string]::IsNullOrWhiteSpace([string]$_) } | ForEach-Object { [string]$_ })
    $taskExists = $false
    $taskState = "Missing"
    try {
        $t = Get-ScheduledTask -TaskName $script:BootAutoStartTaskName -ErrorAction SilentlyContinue
        if ($t) {
            $taskExists = $true
            $taskState = [string]$t.State
        }
    } catch { }
    return @{
        enabled    = $enabled
        profiles   = $profiles
        taskName   = $script:BootAutoStartTaskName
        taskExists = $taskExists
        taskState  = $taskState
    }
}

function Set-BootAutoStartTask {
    param(
        [string]$RootDir,
        [bool]$Enabled,
        [string[]]$AutoStartProfiles = @()
    )
    $cleanProfiles = @($AutoStartProfiles | Where-Object { -not [string]::IsNullOrWhiteSpace([string]$_) } | ForEach-Object { Sanitize-ProfileId -Value ([string]$_) -Fallback "" } | Where-Object { $_ } | Select-Object -Unique)
    $serverScript = Join-Path $RootDir "manager\server.ps1"
    $taskName = $script:BootAutoStartTaskName

    if ($Enabled) {
        try {
            $psArgs = '-NoProfile -WindowStyle Hidden -ExecutionPolicy Bypass -File "' + $serverScript + '" -AutoStartServers'
            $action = New-ScheduledTaskAction -Execute "powershell.exe" -Argument $psArgs -WorkingDirectory $RootDir
            $trigger = New-ScheduledTaskTrigger -AtLogOn -User $env:USERNAME
            $settings = New-ScheduledTaskSettingsSet -AllowStartIfOnBatteries -DontStopIfGoingOnBatteries -StartWhenAvailable -ExecutionTimeLimit (New-TimeSpan -Seconds 0)
            Register-ScheduledTask -TaskName $taskName -Action $action -Trigger $trigger -Settings $settings -Description "Starts ARK Server Manager and auto-starts selected ARK servers on Windows logon." -Force | Out-Null
            Enable-ScheduledTask -TaskName $taskName -ErrorAction SilentlyContinue | Out-Null
        } catch {
            return @{ ok = $false; error = "Failed to register Windows Scheduled Task: $($_.Exception.Message)" }
        }
    } else {
        try {
            $existing = Get-ScheduledTask -TaskName $taskName -ErrorAction SilentlyContinue
            if ($existing) {
                Unregister-ScheduledTask -TaskName $taskName -Confirm:$false -ErrorAction Stop
            }
        } catch {
            return @{ ok = $false; error = "Failed to remove Windows Scheduled Task: $($_.Exception.Message)" }
        }
    }

    $st = Read-ManagerState -RootDir $RootDir
    $st["bootAutoStartEnabled"] = $Enabled
    $st["bootAutoStartProfiles"] = $cleanProfiles
    [void](Write-ManagerState -RootDir $RootDir -State $st)

    $status = Get-BootAutoStartStatus -RootDir $RootDir
    return @{
        ok      = $true
        status  = $status
        message = if ($Enabled) {
            "Windows Boot Auto-Start enabled" + $(if ($cleanProfiles.Count -gt 0) { " (auto-starting: $($cleanProfiles -join ', '))." } else { " (Manager UI only)." })
        } else {
            "Windows Boot Auto-Start disabled."
        }
    }
}

# --- Global Boot-Time Benchmark, Hardware Specs & Anonymous Ranking ---
$script:CachedHostHardwareSpecs = $null

function Get-BootSha256Hex {
    param([string]$Text)
    if (Get-Command -Name "Get-Sha256Hex" -ErrorAction SilentlyContinue) {
        return (Get-Sha256Hex -Text $Text)
    }
    $sha = [System.Security.Cryptography.SHA256]::Create()
    try {
        $bytes = [System.Text.Encoding]::UTF8.GetBytes([string]$Text)
        return (($sha.ComputeHash($bytes) | ForEach-Object { $_.ToString("x2") }) -join "")
    } finally { $sha.Dispose() }
}

function Get-HostHardwareSpecs {
    param([string]$RootDir = "")
    if ($null -ne $script:CachedHostHardwareSpecs) {
        return $script:CachedHostHardwareSpecs
    }
    $cpuModel = ""
    $cpuCores = 0
    $cpuThreads = 0
    $cpuGhz = 0.0
    $ramGb = 0
    $storageType = "Unknown"

    try {
        $cpu = Get-CimInstance -ClassName Win32_Processor -ErrorAction SilentlyContinue | Select-Object -First 1
        if ($cpu) {
            $cpuModel = ([string]$cpu.Name -replace '\s+', ' ').Trim()
            if ($cpuModel.Length -gt 80) { $cpuModel = $cpuModel.Substring(0, 80).Trim() }
            if ($cpu.NumberOfCores) { $cpuCores = [int]$cpu.NumberOfCores }
            if ($cpu.NumberOfLogicalProcessors) { $cpuThreads = [int]$cpu.NumberOfLogicalProcessors }
            if ($cpu.MaxClockSpeed) { $cpuGhz = [math]::Round(([double]$cpu.MaxClockSpeed / 1000.0), 2) }
        }
    } catch { }

    try {
        $cs = Get-CimInstance -ClassName Win32_ComputerSystem -ErrorAction SilentlyContinue | Select-Object -First 1
        if ($cs -and $cs.TotalPhysicalMemory) {
            $ramGb = [int][math]::Round(([double]$cs.TotalPhysicalMemory / 1GB))
        }
    } catch { }

    try {
        $probePath = if (-not [string]::IsNullOrWhiteSpace($RootDir)) { $RootDir } else { $env:SystemDrive }
        $driveLetter = ""
        if ($probePath -match '^([A-Za-z]):') { $driveLetter = $Matches[1].ToUpperInvariant() }
        if ($driveLetter) {
            $part = Get-Partition -DriveLetter $driveLetter -ErrorAction SilentlyContinue | Select-Object -First 1
            if ($part) {
                $disk = Get-Disk -Number $part.DiskNumber -ErrorAction SilentlyContinue | Select-Object -First 1
                if ($disk) {
                    $bus = [string]$disk.BusType
                    if ($bus -ieq "NVMe") {
                        $storageType = "NVMe"
                    } else {
                        $pd = Get-PhysicalDisk -ErrorAction SilentlyContinue | Where-Object { [string]$_.DeviceId -eq [string]$disk.Number } | Select-Object -First 1
                        if ($pd) {
                            $mt = [string]$pd.MediaType
                            if ([string]$pd.BusType -ieq "NVMe") { $storageType = "NVMe" }
                            elseif ($mt -ieq "SSD") { $storageType = "SSD" }
                            elseif ($mt -ieq "HDD") { $storageType = "HDD" }
                        } elseif ($bus -ieq "SATA" -or $bus -ieq "RAID" -or $bus -ieq "SAS") {
                            $storageType = "SSD"
                        }
                    }
                }
            }
        }
    } catch { }

    $machine = if ($env:COMPUTERNAME) { [string]$env:COMPUTERNAME } else { "local" }
    $hostHash = Get-BootSha256Hex -Text "$machine|$cpuModel|$ramGb|arkmgr-boot-v1"

    $script:CachedHostHardwareSpecs = @{
        cpuModel    = $cpuModel
        cpuCores    = $cpuCores
        cpuThreads  = $cpuThreads
        cpuGhz      = $cpuGhz
        ramGb       = $ramGb
        storageType = $storageType
        hostHash    = $hostHash
    }
    return $script:CachedHostHardwareSpecs
}

function Get-BootBenchmarkPortalUrl {
    $defaultUrl = "https://arkmanager-vercel-portal.vercel.app"
    try {
        if (Get-Command -Name "Read-PortalSyncSettings" -ErrorAction SilentlyContinue) {
            $ps = Read-PortalSyncSettings
            if ($ps -and $ps.portalUrl) {
                $u = ([string]$ps.portalUrl).Trim().TrimEnd('/')
                if ($u -match '^https?://') { return $u }
            }
        }
    } catch { }
    return $defaultUrl
}

function Get-ProfileBootBenchmarkContext {
    param([string]$RootDir, [string]$ProfileId)
    $hw = Get-HostHardwareSpecs -RootDir $RootDir
    $fp = Get-ProfileBootFingerprint -RootDir $RootDir -ProfileId $ProfileId
    $p = Get-ProfilePaths -RootDir $RootDir -ProfileId $ProfileId
    $cfg = Read-ProfileConfigBatMap -ConfigBatPath $p.ConfigBat
    $mapModId = if ($cfg["MAP_MOD_ID"]) { ([string]$cfg["MAP_MOD_ID"] -replace '[^\d]', '') } else { "" }
    $modArr = if ($fp.modSignature) { @($fp.modSignature -split ',' | Where-Object { $_ }) } else { @() }

    $useCache = $false
    $useAllCores = $false
    if (Test-Path -LiteralPath $p.LaunchJson) {
        try {
            $lRaw = ([System.IO.File]::ReadAllText($p.LaunchJson, [System.Text.Encoding]::UTF8)) -replace "^\uFEFF", ""
            $lObj = $lRaw | ConvertFrom-Json
            if ($lObj -and $lObj.flags) {
                $ucProp = $lObj.flags.PSObject.Properties["-usecache"]
                if ($ucProp -and $ucProp.Value -and $ucProp.Value.enabled) { $useCache = $true }
                $uaProp = $lObj.flags.PSObject.Properties["-useallavailablecores"]
                if ($uaProp -and $uaProp.Value -and $uaProp.Value.enabled) { $useAllCores = $true }
            }
        } catch { }
    }

    $localStats = Read-LocalBootStats -RootDir $RootDir -ProfileId $ProfileId
    # Key strictly by (hostHash, profileId) so re-uploading from this profile overwrites it,
    # while uploading from a different profile creates its own separate entry.
    $profileHash = Get-BootSha256Hex -Text "$($hw.hostHash)|$ProfileId|arkmgr-profile-v1"
    return @{
        profileId   = $ProfileId
        hw          = $hw
        fp          = $fp
        mapModId    = $mapModId
        modIds      = $modArr
        useCache    = $useCache
        useAllCores = $useAllCores
        localStats  = $localStats
        profileHash = $profileHash
    }
}

function Resolve-LocalBootModTitleMap {
    param([string]$RootDir)
    $map = @{}
    try {
        if ($script:SteamModTitleCache) {
            foreach ($k in $script:SteamModTitleCache.Keys) {
                $v = ([string]$script:SteamModTitleCache[$k]).Trim()
                if ($v -and $v -ne ("Workshop Mod " + $k)) { $map[[string]$k] = $v }
            }
        }
    } catch { }
    try {
        $cachePath = Join-Path $RootDir "mods-store\mod-titles.json"
        if (Test-Path -LiteralPath $cachePath) {
            $raw = ([System.IO.File]::ReadAllText($cachePath, [System.Text.Encoding]::UTF8)) -replace "^\uFEFF", ""
            $obj = $raw | ConvertFrom-Json
            if ($obj) {
                foreach ($pr in $obj.PSObject.Properties) {
                    $v = ([string]$pr.Value).Trim()
                    if ($v -and $v -ne ("Workshop Mod " + $pr.Name)) { $map[[string]$pr.Name] = $v }
                }
            }
        }
    } catch { }
    try {
        if (Get-Command -Name "Get-PopularModCatalog" -ErrorAction SilentlyContinue) {
            foreach ($pm in @(Get-PopularModCatalog)) {
                if ($pm.id -and $pm.name -and -not $map.ContainsKey([string]$pm.id)) {
                    $map[[string]$pm.id] = [string]$pm.name
                }
            }
        }
    } catch { }
    return $map
}

function Submit-GlobalBootBenchmark {
    param(
        [string]$RootDir,
        [string]$ProfileId
    )
    $ctx = Get-ProfileBootBenchmarkContext -RootDir $RootDir -ProfileId $ProfileId
    $secToSend = if ($ctx.localStats -and [int]$ctx.localStats.avgSec -ge 8) {
        [int]$ctx.localStats.avgSec
    } elseif ($ctx.localStats -and [int]$ctx.localStats.lastSec -ge 8) {
        [int]$ctx.localStats.lastSec
    } else {
        0
    }
    if ($secToSend -lt 8 -or [string]::IsNullOrWhiteSpace($ctx.fp.mapName)) {
        return @{ ok = $false; error = "No recorded boot time for this profile yet. Start the server once to measure it." }
    }
    $sampleCount = if ($ctx.localStats -and $ctx.localStats.samples) { [Math]::Max(1, @($ctx.localStats.samples).Count) } else { 1 }

    $portalUrl = Get-BootBenchmarkPortalUrl
    $endpoint = "$portalUrl/api/boot-benchmarks"
    $payload = @{
        hostHash    = $ctx.hw.hostHash
        profileHash = $ctx.profileHash
        bootSec     = $secToSend
        bootSamples = $sampleCount
        mapName     = $ctx.fp.mapName
        mapModId    = $ctx.mapModId
        modIds      = @($ctx.modIds)
        cpuModel    = $ctx.hw.cpuModel
        cpuCores    = [int]$ctx.hw.cpuCores
        cpuThreads  = [int]$ctx.hw.cpuThreads
        cpuGhz      = [double]$ctx.hw.cpuGhz
        ramGb       = [int]$ctx.hw.ramGb
        storageType = $ctx.hw.storageType
        useCache    = [bool]$ctx.useCache
        useAllCores = [bool]$ctx.useAllCores
    }
    $jsonBody = $payload | ConvertTo-Json -Depth 4 -Compress

    try {
        $resp = Invoke-RestMethod -Uri $endpoint -Method Post -ContentType "application/json; charset=utf-8" -Body ([System.Text.Encoding]::UTF8.GetBytes($jsonBody)) -TimeoutSec 8
        return @{ ok = [bool]$resp.ok; id = $resp.id; overwritten = [bool]$resp.overwritten; updatedAt = $resp.updatedAt; error = $resp.error }
    } catch {
        return @{ ok = $false; error = $_.Exception.Message }
    }
}

function Get-GlobalBootBenchmarkReport {
    param(
        [string]$RootDir,
        [string]$ProfileId
    )
    $portalUrl = Get-BootBenchmarkPortalUrl
    $ctx = Get-ProfileBootBenchmarkContext -RootDir $RootDir -ProfileId $ProfileId
    $localBootSec = if ($ctx.localStats -and [int]$ctx.localStats.avgSec -gt 0) { [int]$ctx.localStats.avgSec } else { 0 }
    $localLastSec = if ($ctx.localStats -and [int]$ctx.localStats.lastSec -gt 0) { [int]$ctx.localStats.lastSec } else { 0 }
    $localSamples = if ($ctx.localStats -and $ctx.localStats.samples) { @($ctx.localStats.samples).Count } else { 0 }

    $qs = @(
        "hostHash=$([Uri]::EscapeDataString($ctx.hw.hostHash))",
        "profileHash=$([Uri]::EscapeDataString($ctx.profileHash))",
        "bootSec=$localBootSec",
        "mapName=$([Uri]::EscapeDataString($ctx.fp.mapName))",
        "modIds=$([Uri]::EscapeDataString(($ctx.modIds -join ',')))",
        "cpuModel=$([Uri]::EscapeDataString($ctx.hw.cpuModel))",
        "cpuCores=$([int]$ctx.hw.cpuCores)",
        "cpuThreads=$([int]$ctx.hw.cpuThreads)",
        "cpuGhz=$([double]$ctx.hw.cpuGhz)",
        "ramGb=$([int]$ctx.hw.ramGb)",
        "storageType=$([Uri]::EscapeDataString($ctx.hw.storageType))",
        "useCache=$(if($ctx.useCache){'1'}else{'0'})"
    ) -join "&"

    $titleMap = Resolve-LocalBootModTitleMap -RootDir $RootDir
    $resolvedMods = [System.Collections.Generic.List[object]]::new()
    foreach ($mid in @($ctx.modIds)) {
        $resolvedMods.Add(@{
            id   = [string]$mid
            name = $(if ($titleMap.ContainsKey([string]$mid)) { $titleMap[[string]$mid] } else { "Mod $mid" })
        })
    }

    $remote = $null
    $remoteErr = ""
    try {
        $resp = Invoke-RestMethod -Uri "$portalUrl/api/boot-benchmarks?$qs" -Method Get -TimeoutSec 7
        if ($resp -and $resp.ok) { $remote = $resp }
    } catch {
        $remoteErr = $_.Exception.Message
    }

    $insights = [System.Collections.Generic.List[object]]::new()
    $heavyMods = [System.Collections.Generic.List[object]]::new()
    if ($remote) {
        foreach ($ins in @($remote.insights)) {
            $txt = [string]$ins.text
            $mid = if ($ins.PSObject.Properties["modId"] -and $ins.modId) { [string]$ins.modId } else { "" }
            $mName = if ($mid -and $titleMap.ContainsKey($mid)) { $titleMap[$mid] } else { "" }
            if ($mid -and $mName) {
                $txt = $txt.Replace("Mod $mid", "$mName ($mid)")
            }
            $insights.Add(@{ kind = [string]$ins.kind; modId = $mid; modName = $mName; extraSec = $ins.extraSec; text = $txt })
        }
        foreach ($hm in @($remote.heavyMods)) {
            $mid = [string]$hm.modId
            $mName = if ($titleMap.ContainsKey($mid)) { $titleMap[$mid] } else { "Mod $mid" }
            $heavyMods.Add(@{
                modId      = $mid
                modName    = $mName
                avgBootSec = [int]$hm.avgBootSec
                deltaSec   = [int]$hm.deltaSec
                hostCount  = [int]$hm.hostCount
            })
        }
    }

    return @{
        ok           = $true
        online       = ($null -ne $remote)
        error        = $remoteErr
        profileId    = $ProfileId
        portalUrl    = $portalUrl
        specs        = @{
            cpuModel    = $ctx.hw.cpuModel
            cpuCores    = [int]$ctx.hw.cpuCores
            cpuThreads  = [int]$ctx.hw.cpuThreads
            cpuGhz      = [double]$ctx.hw.cpuGhz
            ramGb       = [int]$ctx.hw.ramGb
            storageType = $ctx.hw.storageType
            useCache    = [bool]$ctx.useCache
            useAllCores = [bool]$ctx.useAllCores
            mapName     = $ctx.fp.mapName
            mapModId    = $ctx.mapModId
            modCount    = [int]$ctx.modIds.Count
            mods        = @($resolvedMods)
        }
        localBoot    = @{
            avgSec  = $localBootSec
            lastSec = $localLastSec
            samples = $localSamples
        }
        benchmark    = if ($remote) {
            @{
                globalRank         = $remote.globalRank
                globalTotal        = [int]$remote.globalTotal
                totalRuns          = [int]$remote.totalRuns
                globalAvgSec       = $remote.globalAvgSec
                percentile         = $remote.percentile
                sameMapRank        = $remote.sameMapRank
                sameMapTotal       = [int]$remote.sameMapTotal
                sameMapAvgSec      = $remote.sameMapAvgSec
                expectedSec        = $remote.expectedSec
                deltaSec           = $remote.deltaSec
                similarPeerCount   = [int]$remote.similarPeerCount
                myBootSec          = $remote.myBootSec
                mySubmitted        = [bool]$remote.mySubmitted
                myUploadedAt       = $remote.myUploadedAt
                tier               = $remote.tier
                insights           = @($insights)
                heavyMods          = @($heavyMods)
                leaderboard        = @($remote.leaderboard)
                sameMapLeaderboard = @($remote.sameMapLeaderboard)
            }
        } else { $null }
    }
}
