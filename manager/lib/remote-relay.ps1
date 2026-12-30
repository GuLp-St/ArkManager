# ArkManager Remote Phone Web Manager Relay Module
# Dot-sourced by manager/server.ps1 after Write-MgrLog, profiles.ps1, and monitoring.ps1 are loaded.

$script:RemoteControlPath       = Join-Path $ScriptDir "remote-control.json"
$script:RemoteLastBeaconAt      = (Get-Date).AddMinutes(-5)
$script:RemoteLastSnapshotAt    = (Get-Date).AddMinutes(-5)
$script:RemoteAdminActive       = $false
$script:RemoteLastStatus        = "off"
$script:RemoteLastError         = $null
$script:RemotePendingResults    = [System.Collections.Generic.List[object]]::new()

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
    $defaults = @{
        enabled   = $false
        portalUrl = "https://arkmanager-vercel-portal.vercel.app"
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
        if ($obj.portalUrl) { $defaults.portalUrl = ([string]$obj.portalUrl).Trim().TrimEnd('/') }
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
    $savedCtx = $script:CurrentProfileId
    $profilesList = [System.Collections.Generic.List[object]]::new()
    $os = $null
    $diskFreeGB = 0
    try {
        $os = Get-CimInstance Win32_OperatingSystem -ErrorAction SilentlyContinue
        $drive = (Split-Path -Qualifier $RootDir).TrimEnd(':')
        $psDrv = Get-PSDrive -Name $drive -ErrorAction SilentlyContinue
        if ($psDrv) { $diskFreeGB = [math]::Round($psDrv.Free / 1GB, 1) }
    } catch { }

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

            $backups = @()
            if (Test-Path -LiteralPath $p.BackupsDir) {
                foreach ($bf in @(Get-ChildItem -LiteralPath $p.BackupsDir -Filter "*.zip" -File | Sort-Object LastWriteTime -Descending | Select-Object -First 20)) {
                    $man = Get-BackupZipManifest -ZipPath $bf.FullName
                    $backups += @{
                        name            = $bf.Name
                        sizeMB          = [math]::Round($bf.Length / 1MB, 2)
                        created         = $bf.LastWriteTime.ToString("yyyy-MM-dd HH:mm:ss")
                        includes        = if ($man.ok) { $man.includes } else { $null }
                        modProfileCount = if ($man.ok) { [int]$man.modProfileCount } else { 0 }
                    }
                }
            }

            $bs = Read-BackupSettings
            $auto = Read-AutoSettings
            $updSum = $null
            try { $updSum = Read-UpdateCacheSummary } catch { }
            $modIds = @(Get-AllConfiguredModIds -Cfg $cfg)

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

    $logs = @()
    try {
        if (Get-Command -Name "Read-ManagerActivityLog" -ErrorAction SilentlyContinue) {
            $logData = Read-ManagerActivityLog -RootDir $RootDir -Limit 30
            if ($logData -and $logData.entries) { $logs = @($logData.entries) }
        }
    } catch { }

    $mgrUpd = $null
    try { $mgrUpd = Read-ManagerUpdateCache } catch { }

    return @{
        generatedAt     = (Get-Date).ToString("o")
        activeProfileId = [string]$script:CurrentProfileId
        host            = @{
            ramFreeGB  = if ($os) { [math]::Round($os.FreePhysicalMemory / 1MB, 2) } else { 0 }
            ramTotalGB = if ($os) { [math]::Round($os.TotalVisibleMemorySize / 1MB, 2) } else { 0 }
            diskFreeGB = $diskFreeGB
        }
        managerUpdate   = $mgrUpd
        modProfiles     = $modProfiles
        profiles        = @($profilesList)
        recentLogs      = $logs
    }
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
                if (Get-CurrentServerProc -ProfileId $targetId) {
                    return @{ status = "error"; result = @{ ok = $false; error = "Server '$targetId' is already running." } }
                }
                $pc = Test-ProfilePortConflicts -RootDir $RootDir -ProfileId $targetId
                if ($pc.hasConflict) {
                    return @{ status = "error"; result = @{ ok = $false; error = "Port conflict: $($pc.message)" } }
                }
                [void](Sync-ProfileInstance -RootDir $RootDir -ProfileId $targetId)
                $script:IntentionalStopByProfile[$targetId] = $false
                [void](Write-ProfileMeta -RootDir $RootDir -ProfileId $targetId -Meta @{ expectedRunning = $true })
                Start-Process -FilePath "powershell.exe" -ArgumentList @("-NoProfile", "-ExecutionPolicy", "Bypass", "-File", ('"' + $LaunchScript + '"'), "-ProfileId", $targetId) -WorkingDirectory $RootDir
                return @{ status = "done"; result = @{ ok = $true; message = "Started launch for '$targetId'." } }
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
                if ($sid -notmatch '^\d{10,20}$') { return @{ status = "error"; result = @{ ok = $false; error = "Invalid Steam64 ID." } } }
                [void][ArkRconClient]::Send("127.0.0.1", [int]$cfg["RCON_PORT"], $cfg["ADMIN_PASSWORD"], "BanPlayer $sid")
                return @{ status = "done"; result = @{ ok = $true; message = "Banned $sid." } }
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
                return @{ status = "done"; result = @{ ok = $true; message = "Backup created for '$targetId'!" } }
            }
            "backup_restore" {
                $bName = ([string](_GetP "name" "")).Trim()
                if ($bName -notmatch '^[A-Za-z0-9._-]+\.zip$' -or $bName.Contains("..")) {
                    return @{ status = "error"; result = @{ ok = $false; error = "Invalid backup filename." } }
                }
                if (Get-CurrentServerProc -ProfileId $targetId) {
                    return @{ status = "error"; result = @{ ok = $false; error = "Stop '$targetId' first before restoring a backup." } }
                }
                $zipPath = Join-Path $BackupDir $bName
                if (-not (Test-Path -LiteralPath $zipPath)) { return @{ status = "error"; result = @{ ok = $false; error = "Backup zip not found locally." } } }
                $safety = New-SafetyBackupZip -Prefix "ark-pre-restore"
                $extDir = Join-Path $BackupDir ("_rem_restore_" + (Get-Date -Format "yyyyMMdd-HHmmss"))
                try {
                    New-Item -ItemType Directory -Force -Path $extDir | Out-Null
                    [System.IO.Compression.ZipFile]::ExtractToDirectory($zipPath, $extDir)
                    $man = Get-BackupZipManifest -ZipPath $zipPath
                    $rRes = Restore-BackupStageToProfile -RootDir $RootDir -ProfileId $targetId -ExtractedDir $extDir -IncludeManagerConfig ([bool]$man.includes.managerConfig) -IncludeGameConfig ([bool]$man.includes.gameConfig) -IncludeGameSave ([bool]$man.includes.gameSave) -PreserveProfileId $true
                    return @{ status = "done"; result = @{ ok = $true; message = "Restored $bName! Safety copy: $safety" } }
                } finally {
                    if (Test-Path -LiteralPath $extDir) { Remove-Item -LiteralPath $extDir -Recurse -Force -ErrorAction SilentlyContinue }
                }
            }
            "backup_delete" {
                $bName = ([string](_GetP "name" "")).Trim()
                if ($bName -notmatch '^[A-Za-z0-9._-]+\.zip$' -or $bName.Contains("..")) {
                    return @{ status = "error"; result = @{ ok = $false; error = "Invalid backup filename." } }
                }
                $zipPath = Join-Path $BackupDir $bName
                if (Test-Path -LiteralPath $zipPath) { Remove-Item -LiteralPath $zipPath -Force }
                return @{ status = "done"; result = @{ ok = $true; message = "Deleted $bName." } }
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

    $bodyObj = @{
        hostLabel = $rc.hostLabel
        pollOnly  = (-not $sendFull)
        completed = @($script:RemotePendingResults)
    }
    if ($sendFull) {
        $bodyObj["snapshot"] = (Build-RemoteHostSnapshot)
        $script:RemoteLastSnapshotAt = $now
    }

    $uri = ($rc.portalUrl.TrimEnd('/')) + "/api/remote-beacon"
    $headers = @{ Authorization = "Bearer $($rc.remoteKey)" }
    try {
        $jsonBody = ConvertTo-Json -InputObject $bodyObj -Depth 8 -Compress
        $resp = Invoke-RestMethod -Uri $uri -Method POST -Headers $headers -Body $jsonBody -ContentType "application/json; charset=utf-8" -TimeoutSec 10
        $script:RemotePendingResults.Clear()
        $script:RemoteLastStatus = "ok"
        $script:RemoteLastError = $null
        $script:RemoteAdminActive = [bool]($resp.adminActive)
        if ($resp.needsSnapshot -eq $true -and -not $ForceSnapshot) {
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
