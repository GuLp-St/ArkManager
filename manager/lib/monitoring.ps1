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

    $logPath = if ($LogsDir) { Join-Path $LogsDir "ShooterGame.log" } else { "" }
    if (-not $logPath -or -not (Test-Path -LiteralPath $logPath)) {
        return @{
            stageKey   = "preparing"
            stageLabel = "Updating mods & preparing launch..."
            step       = 1
            totalSteps = $totalSteps
            elapsedSec = $elapsedSec
        }
    }

    try {
        $fi = Get-Item -LiteralPath $logPath -ErrorAction Stop
        if ($fi.LastWriteTime -lt $procStart.AddSeconds(-5)) {
            return @{
                stageKey   = "preparing"
                stageLabel = "Updating mods & preparing launch..."
                step       = 1
                totalSteps = $totalSteps
                elapsedSec = $elapsedSec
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

    return @{
        stageKey   = $stageKey
        stageLabel = $stageLabel
        step       = $step
        totalSteps = $totalSteps
        elapsedSec = $elapsedSec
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

function Update-PlayerActivityHistory {
    param(
        [string]$ProfileId,
        [string[]]$PlayerNames
    )
    if ([string]::IsNullOrWhiteSpace($ProfileId)) { return }
    $curClean = @($PlayerNames | Where-Object { -not [string]::IsNullOrWhiteSpace($_) } | ForEach-Object { ([string]$_).Trim() } | Select-Object -Unique)
    $curSet = [System.Collections.Generic.HashSet[string]]::new([System.StringComparer]::OrdinalIgnoreCase)
    foreach ($n in $curClean) { [void]$curSet.Add($n) }

    if (-not $script:PlayerActivityByProfile.ContainsKey($ProfileId)) {
        $script:PlayerActivityByProfile[$ProfileId] = [System.Collections.Generic.List[object]]::new()
    }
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
    $st = Read-ManagerState -RootDir $RootDir
    $st["bootAutoStartEnabled"] = $Enabled
    $st["bootAutoStartProfiles"] = $cleanProfiles
    [void](Write-ManagerState -RootDir $RootDir -State $st)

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
