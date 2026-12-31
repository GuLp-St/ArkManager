# ArkManager Diagnostics, Mod Vault Storage & Background Watchdog Module
# Dot-sourced by manager/server.ps1 after profiles.ps1 and Write-MgrLog are loaded.

$script:BgMgrUpdateJob = $null
$script:BgArkUpdateJob = $null
$script:CrashHistoryByProfile = @{}
$script:CrashLoopPausedByProfile = @{}
$script:ArkDiagUtf8NoBom = New-Object System.Text.UTF8Encoding($false)

function Write-DiagTextNoBom {
    param([string]$Path, [string]$Content)
    $dir = Split-Path -Parent $Path
    if ($dir -and -not (Test-Path -LiteralPath $dir)) {
        New-Item -ItemType Directory -Force -Path $dir | Out-Null
    }
    $tmp = $Path + ".tmp." + [guid]::NewGuid().ToString("N").Substring(0, 8)
    [System.IO.File]::WriteAllText($tmp, $Content, $script:ArkDiagUtf8NoBom)
    if (Test-Path -LiteralPath $Path) {
        try {
            [System.IO.File]::Replace($tmp, $Path, $null)
            return
        } catch {
            try { Move-Item -LiteralPath $tmp -Destination $Path -Force; return } catch { }
        }
    } else {
        try { Move-Item -LiteralPath $tmp -Destination $Path -Force; return } catch { }
    }
    if (Test-Path -LiteralPath $tmp) {
        Remove-Item -LiteralPath $tmp -Force -ErrorAction SilentlyContinue
    }
    [System.IO.File]::WriteAllText($Path, $Content, $script:ArkDiagUtf8NoBom)
}

function Test-BackupZipIntegrity {
    param([string]$ZipPath)
    if ([string]::IsNullOrWhiteSpace($ZipPath) -or -not (Test-Path -LiteralPath $ZipPath)) {
        return @{ ok = $false; entries = 0; error = "Backup zip file does not exist." }
    }
    $zip = $null
    try {
        Add-Type -AssemblyName System.IO.Compression.FileSystem -ErrorAction SilentlyContinue
        $info = Get-Item -LiteralPath $ZipPath -ErrorAction Stop
        if ($info.Length -le 22) {
            return @{ ok = $false; entries = 0; error = "Backup zip file is empty or truncated ($($info.Length) bytes)." }
        }
        $zip = [System.IO.Compression.ZipFile]::OpenRead($ZipPath)
        $cnt = [int]$zip.Entries.Count
        if ($cnt -le 0) {
            return @{ ok = $false; entries = 0; error = "Backup zip archive contains 0 entries." }
        }
        # Touch first entry name/length to verify central directory parses cleanly
        $null = $zip.Entries[0].FullName
        return @{ ok = $true; entries = $cnt; error = $null }
    } catch {
        return @{ ok = $false; entries = 0; error = $_.Exception.Message }
    } finally {
        if ($null -ne $zip) {
            try { $zip.Dispose() } catch { }
        }
    }
}

function Get-DirectorySizeLongPath {
    param([string]$Path)
    if ([string]::IsNullOrWhiteSpace($Path) -or -not (Test-Path -LiteralPath $Path)) {
        return [int64]0
    }
    $norm = [System.IO.Path]::GetFullPath($Path).TrimEnd('\')
    $lp = if ($norm.StartsWith('\\?\')) { $norm } else { '\\?\' + $norm }
    try {
        [int64]$total = 0
        $enumOpts = [System.IO.SearchOption]::AllDirectories
        foreach ($f in [System.IO.Directory]::EnumerateFiles($lp, "*", $enumOpts)) {
            try {
                $fi = New-Object System.IO.FileInfo($f)
                $total += [int64]$fi.Length
            } catch { }
        }
        return $total
    } catch {
        try {
            $out = & robocopy.exe $norm "NUL" /L /S /NJH /NDL /NC /NS /NP /BYTES /R:0 /W:0 2>$null
            $bytesLine = $out | Where-Object { $_ -match '^\s*Bytes\s*:\s*(\d+)' } | Select-Object -Last 1
            if ($bytesLine -and $bytesLine -match '^\s*Bytes\s*:\s*(\d+)') {
                return [int64]$Matches[1]
            }
        } catch { }
        return [int64]0
    }
}

function Remove-DirectoryLongPathSafe {
    param([string]$TargetPath)
    if ([string]::IsNullOrWhiteSpace($TargetPath) -or -not (Test-Path -LiteralPath $TargetPath)) {
        return $true
    }
    $norm = [System.IO.Path]::GetFullPath($TargetPath).TrimEnd('\')
    try {
        Remove-Item -LiteralPath $norm -Recurse -Force -ErrorAction Stop
        if (-not (Test-Path -LiteralPath $norm)) { return $true }
    } catch { }
    $emptyTmp = Join-Path ([System.IO.Path]::GetTempPath()) ("arkmgr_empty_" + [guid]::NewGuid().ToString("N").Substring(0, 8))
    try {
        New-Item -ItemType Directory -Force -Path $emptyTmp | Out-Null
        $null = & robocopy.exe $emptyTmp $norm /MIR /XJ /R:1 /W:1 /NFL /NDL /NJH /NJS /NP 2>&1
    } catch { } finally {
        Remove-Item -LiteralPath $emptyTmp -Force -Recurse -ErrorAction SilentlyContinue
    }
    try {
        $null = & cmd.exe /c ('rd /s /q "\\?\' + $norm + '"') 2>&1
    } catch { }
    return (-not (Test-Path -LiteralPath $norm))
}

function Invoke-BackupTempSweep {
    param(
        [string]$RootDir,
        [int]$OlderThanMinutes = 60
    )
    $cutoff = (Get-Date).AddMinutes(-[math]::Max(5, $OlderThanMinutes))
    $profilesRoot = Join-Path $RootDir "profiles"
    $removed = [System.Collections.Generic.List[string]]::new()
    [int64]$freedBytes = 0
    if (-not (Test-Path -LiteralPath $profilesRoot)) {
        return @{ removedCount = 0; freedBytes = 0; freedMB = 0.0; removed = @() }
    }
    $pattern = '^(_stage_|_restore_|_pull_ext_|_rem_restore_)'
    $scanDirs = [System.Collections.Generic.List[string]]::new()
    $scanDirs.Add($profilesRoot)
    foreach ($pd in @(Get-ChildItem -LiteralPath $profilesRoot -Directory -Force -ErrorAction SilentlyContinue)) {
        $bDir = Join-Path $pd.FullName "backups"
        if (Test-Path -LiteralPath $bDir) { $scanDirs.Add($bDir) }
    }
    foreach ($dir in $scanDirs) {
        foreach ($sub in @(Get-ChildItem -LiteralPath $dir -Directory -Force -ErrorAction SilentlyContinue)) {
            if ($sub.Name -notmatch $pattern) { continue }
            if ($sub.LastWriteTime -gt $cutoff) { continue }
            try {
                [int64]$sz = Get-DirectorySizeLongPath -Path $sub.FullName
                if (Remove-DirectoryLongPathSafe -TargetPath $sub.FullName) {
                    $freedBytes += $sz
                    $removed.Add($sub.FullName)
                }
            } catch { }
        }
    }
    return @{
        removedCount = $removed.Count
        freedBytes   = $freedBytes
        freedMB      = [math]::Round($freedBytes / 1MB, 2)
        removed      = @($removed)
    }
}

function Read-TailLinesShared {
    param([string]$FilePath, [int]$MaxLines = 150)
    if ([string]::IsNullOrWhiteSpace($FilePath) -or -not (Test-Path -LiteralPath $FilePath)) { return @() }
    $fs = $null
    $sr = $null
    try {
        $fs = [System.IO.File]::Open($FilePath, [System.IO.FileMode]::Open, [System.IO.FileAccess]::Read, [System.IO.FileShare]::ReadWrite)
        $maxBytes = 262144L
        if ($fs.Length -gt $maxBytes) {
            [void]$fs.Seek(-$maxBytes, [System.IO.SeekOrigin]::End)
        }
        $sr = New-Object System.IO.StreamReader($fs, [System.Text.Encoding]::UTF8)
        $content = $sr.ReadToEnd()
        $lines = @($content -split "`r?`n")
        if ($lines.Count -gt $MaxLines) {
            return @($lines[($lines.Count - $MaxLines)..($lines.Count - 1)])
        }
        return $lines
    } catch {
        return @()
    } finally {
        if ($null -ne $sr) { try { $sr.Dispose() } catch { } }
        if ($null -ne $fs) { try { $fs.Dispose() } catch { } }
    }
}

function Save-LastCrashSnapshot {
    param(
        [string]$RootDir,
        [string]$ProfileId,
        [string]$LogsDir
    )
    if ([string]::IsNullOrWhiteSpace($ProfileId)) { return $null }
    if ([string]::IsNullOrWhiteSpace($LogsDir)) {
        $p = Get-ProfilePaths -RootDir $RootDir -ProfileId $ProfileId
        $LogsDir = $p.LogsDir
    }
    if (-not (Test-Path -LiteralPath $LogsDir)) {
        New-Item -ItemType Directory -Force -Path $LogsDir | Out-Null
    }
    $now = Get-Date
    $stamp = $now.ToString("yyyyMMdd-HHmmss")
    $snapFile = "last-crash-$stamp.txt"
    $snapPath = Join-Path $LogsDir $snapFile

    $recentCutoff = $now.AddMinutes(-10)
    $crashStack = Get-ChildItem -LiteralPath $LogsDir -Filter "*.crashstack" -File -ErrorAction SilentlyContinue |
        Where-Object { $_.LastWriteTime -ge $recentCutoff } |
        Sort-Object LastWriteTime -Descending |
        Select-Object -First 1
    $dmpFile = Get-ChildItem -LiteralPath $LogsDir -Filter "Dump*.dmp" -File -ErrorAction SilentlyContinue |
        Where-Object { $_.LastWriteTime -ge $recentCutoff } |
        Sort-Object LastWriteTime -Descending |
        Select-Object -First 1
    $mainLog = Get-ChildItem -LiteralPath $LogsDir -Filter "ShooterGame*.log" -File -ErrorAction SilentlyContinue |
        Where-Object { $_.Name -notlike "ShooterGame-backup*" -or $_.LastWriteTime -ge $recentCutoff } |
        Sort-Object LastWriteTime -Descending |
        Select-Object -First 1

    $stackLines = if ($crashStack) { @(Read-TailLinesShared -FilePath $crashStack.FullName -MaxLines 60) } else { @() }
    $logLines = if ($mainLog) { @(Read-TailLinesShared -FilePath $mainLog.FullName -MaxLines 150) } else { @() }

    $sigRegex = '(Assertion failed|LowLevelFatalError|Fatal error|Ran out of memory|Out of memory|Unhandled Exception|EXCEPTION_ACCESS_VIOLATION|Error:)'
    $reason = ""
    for ($i = $stackLines.Count - 1; $i -ge 0; $i--) {
        $ln = ([string]$stackLines[$i]).Trim()
        if ($ln -and $ln -match $sigRegex) { $reason = $ln; break }
    }
    if (-not $reason) {
        for ($i = $logLines.Count - 1; $i -ge 0; $i--) {
            $ln = ([string]$logLines[$i]).Trim()
            if ($ln -and $ln -match $sigRegex) { $reason = $ln; break }
        }
    }
    if (-not $reason) {
        for ($i = $logLines.Count - 1; $i -ge 0; $i--) {
            $ln = ([string]$logLines[$i]).Trim()
            if ($ln.Length -ge 6) { $reason = $ln; break }
        }
    }
    if (-not $reason) {
        $reason = "Process exited unexpectedly (no crash stack written)."
    }
    if ($reason.Length -gt 240) {
        $reason = $reason.Substring(0, 237) + "..."
    }

    $sb = [System.Text.StringBuilder]::new()
    [void]$sb.AppendLine("=== ARK Server Crash Snapshot ===")
    [void]$sb.AppendLine("Profile   : $ProfileId")
    [void]$sb.AppendLine("Captured  : $($now.ToString('yyyy-MM-dd HH:mm:ss'))")
    [void]$sb.AppendLine("Reason    : $reason")
    if ($crashStack) { [void]$sb.AppendLine("CrashStack: $($crashStack.Name) ($($crashStack.LastWriteTime.ToString('yyyy-MM-dd HH:mm:ss')))") }
    if ($dmpFile)    { [void]$sb.AppendLine("DumpFile  : $($dmpFile.Name) ($([math]::Round($dmpFile.Length / 1MB, 2)) MB)") }
    if ($mainLog)    { [void]$sb.AppendLine("MainLog   : $($mainLog.Name) ($($mainLog.LastWriteTime.ToString('yyyy-MM-dd HH:mm:ss')))") }
    if ($stackLines.Count -gt 0) {
        [void]$sb.AppendLine("")
        [void]$sb.AppendLine("--- CrashStack Tail ---")
        foreach ($l in $stackLines) { [void]$sb.AppendLine($l) }
    }
    [void]$sb.AppendLine("")
    [void]$sb.AppendLine("--- ShooterGame.log Tail ---")
    if ($logLines.Count -gt 0) {
        foreach ($l in $logLines) { [void]$sb.AppendLine($l) }
    } else {
        [void]$sb.AppendLine("(No ShooterGame.log found in $LogsDir)")
    }

    try {
        Write-DiagTextNoBom -Path $snapPath -Content $sb.ToString()
        $oldSnaps = @(Get-ChildItem -LiteralPath $LogsDir -Filter "last-crash-*.txt" -File -ErrorAction SilentlyContinue | Sort-Object LastWriteTime -Descending)
        if ($oldSnaps.Count -gt 5) {
            foreach ($old in $oldSnaps[5..($oldSnaps.Count - 1)]) {
                Remove-Item -LiteralPath $old.FullName -Force -ErrorAction SilentlyContinue
            }
        }
    } catch { }

    $crashObj = @{
        at              = $now.ToUniversalTime().ToString("o")
        reason          = $reason
        logFile         = $snapFile
        crashStackFound = ($null -ne $crashStack)
        dismissed       = $false
    }
    try {
        [void](Write-ProfileMeta -RootDir $RootDir -ProfileId $ProfileId -Meta @{ lastCrash = $crashObj })
    } catch { }
    return $crashObj
}

function Read-LastCrashLogText {
    param(
        [string]$RootDir,
        [string]$ProfileId,
        [int]$MaxLines = 250
    )
    $meta = Read-ProfileMeta -RootDir $RootDir -ProfileId $ProfileId
    $lc = $meta.lastCrash
    if ($null -eq $lc -or [string]::IsNullOrWhiteSpace([string]$lc.logFile)) {
        return @{ ok = $false; error = "No crash log recorded for this profile." }
    }
    $fname = [string]$lc.logFile
    if ($fname -notmatch '^last-crash-[0-9-]+\.txt$') {
        return @{ ok = $false; error = "Invalid crash log filename." }
    }
    $p = Get-ProfilePaths -RootDir $RootDir -ProfileId $ProfileId
    $full = Join-Path $p.LogsDir $fname
    if (-not (Test-Path -LiteralPath $full)) {
        return @{ ok = $false; error = "Crash log file '$fname' is no longer on disk." }
    }
    $lines = @(Read-TailLinesShared -FilePath $full -MaxLines $MaxLines)
    return @{
        ok        = $true
        file      = $fname
        lastCrash = $lc
        text      = ($lines -join "`n")
    }
}

function Read-ModSyncProgress {
    param(
        [string]$RootDir,
        [string]$ProfileId
    )
    if ([string]::IsNullOrWhiteSpace($ProfileId)) { return $null }
    $p = Get-ProfilePaths -RootDir $RootDir -ProfileId $ProfileId
    $progPath = Join-Path $p.ProfileDir "mod-sync-progress.json"
    if (-not (Test-Path -LiteralPath $progPath)) { return $null }
    try {
        $raw = ([System.IO.File]::ReadAllText($progPath, [System.Text.Encoding]::UTF8)) -replace "^\uFEFF", ""
        if ([string]::IsNullOrWhiteSpace($raw)) { return $null }
        $obj = $raw | ConvertFrom-Json
        if ($null -eq $obj) { return $null }

        $recPid = 0
        if ($null -ne $obj.PSObject.Properties["pid"]) {
            try { $recPid = [int]$obj.pid } catch { $recPid = 0 }
        }
        $pidAlive = $false
        if ($recPid -gt 0) {
            try {
                $pr = Get-Process -Id $recPid -ErrorAction SilentlyContinue
                if ($null -ne $pr -and -not $pr.HasExited) { $pidAlive = $true }
            } catch { $pidAlive = $false }
        }

        $updatedAtStr = if ($null -ne $obj.PSObject.Properties["updatedAt"]) { [string]$obj.updatedAt } else { "" }
        $ageSec = 99999
        if ($updatedAtStr) {
            try {
                $dt = [DateTimeOffset]::Parse($updatedAtStr, [System.Globalization.CultureInfo]::InvariantCulture)
                $ageSec = ((Get-Date).ToUniversalTime() - $dt.UtcDateTime).TotalSeconds
            } catch { }
        }

        $stage = if ($null -ne $obj.PSObject.Properties["stage"]) { [string]$obj.stage } else { "" }
        $isTerminal = ($stage -eq "done" -or $stage -eq "error")
        $active = ($pidAlive -and -not $isTerminal)
        if (-not $active -and $ageSec -gt 900) {
            return $null
        }
        if ($isTerminal -and $ageSec -gt 60) {
            return $null
        }

        return @{
            active     = $active
            pid        = $recPid
            stage      = $stage
            modId      = if ($null -ne $obj.PSObject.Properties["modId"]) { [string]$obj.modId } else { "" }
            modIndex   = if ($null -ne $obj.PSObject.Properties["modIndex"]) { [int]$obj.modIndex } else { 0 }
            totalMods  = if ($null -ne $obj.PSObject.Properties["totalMods"]) { [int]$obj.totalMods } else { 0 }
            percent    = if ($null -ne $obj.PSObject.Properties["percent"]) { [int]$obj.percent } else { 0 }
            detail     = if ($null -ne $obj.PSObject.Properties["detail"]) { [string]$obj.detail } else { "" }
            filesDone  = if ($null -ne $obj.PSObject.Properties["filesDone"]) { [int]$obj.filesDone } else { 0 }
            totalFiles = if ($null -ne $obj.PSObject.Properties["totalFiles"]) { [int]$obj.totalFiles } else { 0 }
            mbDone     = if ($null -ne $obj.PSObject.Properties["mbDone"]) { [double]$obj.mbDone } else { 0.0 }
            speedMBs   = if ($null -ne $obj.PSObject.Properties["speedMBs"]) { [double]$obj.speedMBs } else { 0.0 }
            updatedAt  = $updatedAtStr
            error      = if ($null -ne $obj.PSObject.Properties["error"]) { [string]$obj.error } else { "" }
        }
    } catch {
        return $null
    }
}

function Get-ModTitleLookupMap {
    param([string]$RootDir)
    $map = @{}
    $profilesRoot = Join-Path $RootDir "profiles"
    if (Test-Path -LiteralPath $profilesRoot) {
        foreach ($pd in @(Get-ChildItem -LiteralPath $profilesRoot -Directory -Force -ErrorAction SilentlyContinue)) {
            $ucPath = Join-Path $pd.FullName "update-cache.json"
            if (Test-Path -LiteralPath $ucPath) {
                try {
                    $raw = ([System.IO.File]::ReadAllText($ucPath, [System.Text.Encoding]::UTF8)) -replace "^\uFEFF", ""
                    $obj = $raw | ConvertFrom-Json
                    if ($obj -and $obj.mods) {
                        foreach ($m in @($obj.mods)) {
                            $mid = [string]$m.id
                            $mt = [string]$m.title
                            if ($mid -and $mt -and -not $map.ContainsKey($mid)) {
                                $map[$mid] = $mt
                            }
                        }
                    }
                } catch { }
            }
        }
    }
    return $map
}

function Get-ModUsageByProfileMap {
    param([string]$RootDir)
    $usage = @{}
    foreach ($pidLocal in @(Get-LocalProfileIds -RootDir $RootDir)) {
        $p = Get-ProfilePaths -RootDir $RootDir -ProfileId $pidLocal
        $meta = Read-ProfileMeta -RootDir $RootDir -ProfileId $pidLocal
        $cfg = Read-ProfileConfigBatMap -ConfigBatPath $p.ConfigBat
        $dName = if ($meta.displayName) { [string]$meta.displayName } else { $pidLocal }

        $activeIds = [System.Collections.Generic.HashSet[string]]::new([System.StringComparer]::OrdinalIgnoreCase)
        foreach ($rawVal in @($cfg["MAP_MOD_ID"], $cfg["MOD_IDS"])) {
            if ([string]::IsNullOrWhiteSpace($rawVal)) { continue }
            foreach ($tok in @($rawVal -split ',')) {
                $t = ($tok.Trim() -replace '[^\d]', '')
                if ($t -and $t -ne "111111111") { [void]$activeIds.Add($t) }
            }
        }
        foreach ($aid in $activeIds) {
            if (-not $usage.ContainsKey($aid)) { $usage[$aid] = [System.Collections.Generic.List[object]]::new() }
            $usage[$aid].Add(@{ profileId = $pidLocal; displayName = $dName; active = $true })
        }
        foreach ($dm in @($meta.disabledMods)) {
            $dt = (([string]$dm).Trim() -replace '[^\d]', '')
            if (-not $dt -or $dt -eq "111111111" -or $activeIds.Contains($dt)) { continue }
            if (-not $usage.ContainsKey($dt)) { $usage[$dt] = [System.Collections.Generic.List[object]]::new() }
            $usage[$dt].Add(@{ profileId = $pidLocal; displayName = $dName; active = $false })
        }
    }
    return $usage
}

function Read-DotModTitle {
    param([string]$ModFilePath)
    if ([string]::IsNullOrWhiteSpace($ModFilePath) -or -not (Test-Path -LiteralPath $ModFilePath)) {
        return ""
    }
    $fs = $null
    $br = $null
    try {
        $fs = [System.IO.File]::Open($ModFilePath, [System.IO.FileMode]::Open, [System.IO.FileAccess]::Read, [System.IO.FileShare]::ReadWrite)
        if ($fs.Length -lt 13) { return "" }
        $br = New-Object System.IO.BinaryReader($fs)
        $null = $br.ReadUInt64() # modId
        $strLen = $br.ReadInt32()
        $title = ""
        if ($strLen -gt 1 -and $strLen -le 256 -and ($fs.Position + $strLen) -le $fs.Length) {
            $rawBytes = $br.ReadBytes($strLen)
            $title = [System.Text.Encoding]::UTF8.GetString($rawBytes)
        } elseif ($strLen -lt -1 -and $strLen -ge -256) {
            $byteLen = (-$strLen) * 2
            if (($fs.Position + $byteLen) -le $fs.Length) {
                $rawBytes = $br.ReadBytes($byteLen)
                $title = [System.Text.Encoding]::Unicode.GetString($rawBytes)
            }
        }
        if (-not $title) { return "" }
        $title = ($title -replace '[\x00-\x1F]', '').Trim()
        if ($title -match '^\d+$') { return "" }
        return $title
    } catch {
        return ""
    } finally {
        if ($null -ne $br) { try { $br.Dispose() } catch { } }
        if ($null -ne $fs) { try { $fs.Dispose() } catch { } }
    }
}

function Get-ModVaultStorageReport {
    param([string]$RootDir)
    $vault = Get-ModVaultPaths -RootDir $RootDir
    $usage = Get-ModUsageByProfileMap -RootDir $RootDir
    $titles = Get-ModTitleLookupMap -RootDir $RootDir
    $items = [System.Collections.Generic.List[object]]::new()
    [int64]$totalBytes = 0
    [int64]$unusedBytes = 0
    $unusedCount = 0

    if (Test-Path -LiteralPath $vault.ExtractedDir) {
        $seen = [System.Collections.Generic.HashSet[string]]::new([System.StringComparer]::OrdinalIgnoreCase)
        $dirs = @(Get-ChildItem -LiteralPath $vault.ExtractedDir -Directory -Force -ErrorAction SilentlyContinue | Where-Object { $_.Name -match '^\d+$' -and $_.Name -ne "111111111" })
        $orphanMods = @(Get-ChildItem -LiteralPath $vault.ExtractedDir -Filter "*.mod" -File -ErrorAction SilentlyContinue | Where-Object {
            $bn = [System.IO.Path]::GetFileNameWithoutExtension($_.Name)
            ($bn -match '^\d+$' -and $bn -ne "111111111")
        })

        $allVaultIds = [System.Collections.Generic.List[string]]::new()
        foreach ($d in $dirs) {
            if (-not $allVaultIds.Contains($d.Name)) { $allVaultIds.Add($d.Name) }
        }
        foreach ($mf in $orphanMods) {
            $bn = [System.IO.Path]::GetFileNameWithoutExtension($mf.Name)
            if (-not $allVaultIds.Contains($bn)) { $allVaultIds.Add($bn) }
        }

        # Stage 1: Drop generic placeholders from update-cache lookup
        $resolvedTitles = @{}
        foreach ($k in @($titles.Keys)) {
            $tv = ([string]$titles[$k]).Trim()
            if ($tv -and $tv -ne ("Workshop Mod " + $k)) {
                $resolvedTitles[$k] = $tv
            }
        }
        # Stage 2: Seed from built-in popular mod catalog
        if (Get-Command -Name "Get-PopularModCatalog" -ErrorAction SilentlyContinue) {
            try {
                foreach ($cat in @(Get-PopularModCatalog)) {
                    $cid = [string]$cat.id
                    $cnm = ([string]$cat.name).Trim()
                    if ($cid -and $cnm -and -not $resolvedTitles.ContainsKey($cid)) {
                        $resolvedTitles[$cid] = $cnm
                    }
                }
            } catch { }
        }
        # Stage 3: Batch-resolve remaining titles from Steam Workshop API (cached in memory)
        $needSteam = @($allVaultIds | Where-Object { -not $resolvedTitles.ContainsKey($_) })
        if ($needSteam.Count -gt 0 -and (Get-Command -Name "Resolve-ModTitles" -ErrorAction SilentlyContinue)) {
            try {
                $steamMap = Resolve-ModTitles -ModIds $needSteam
                if ($steamMap) {
                    foreach ($sk in @($steamMap.Keys)) {
                        $sv = ([string]$steamMap[$sk]).Trim()
                        if ($sv -and $sv -ne ("Workshop Mod " + $sk)) {
                            $resolvedTitles[$sk] = $sv
                        }
                    }
                }
            } catch { }
        }
        # Stage 4: Offline fallback - read embedded title straight from <modId>.mod header
        $discoveredDotTitle = $false
        foreach ($vid in $allVaultIds) {
            if (-not $resolvedTitles.ContainsKey($vid)) {
                $dotTitle = Read-DotModTitle -ModFilePath (Join-Path $vault.ExtractedDir ($vid + ".mod"))
                if ($dotTitle) {
                    $resolvedTitles[$vid] = $dotTitle
                    if ($null -ne $script:SteamModTitleCache -and -not $script:SteamModTitleCache.ContainsKey($vid)) {
                        $script:SteamModTitleCache[$vid] = $dotTitle
                        $discoveredDotTitle = $true
                    }
                }
            }
        }
        if ($discoveredDotTitle -and (Get-Command -Name "Save-PersistentModTitleCache" -ErrorAction SilentlyContinue)) {
            Save-PersistentModTitleCache
        }

        foreach ($d in $dirs) {
            $mid = $d.Name
            [void]$seen.Add($mid)
            [int64]$sz = Get-DirectorySizeLongPath -Path $d.FullName
            $modFile = Join-Path $vault.ExtractedDir ($mid + ".mod")
            if (Test-Path -LiteralPath $modFile) {
                try { $sz += [int64](Get-Item -LiteralPath $modFile -Force).Length } catch { }
            }
            $usedList = if ($usage.ContainsKey($mid)) { @($usage[$mid]) } else { @() }
            $inUse = ($usedList.Count -gt 0)
            $totalBytes += $sz
            if (-not $inUse) {
                $unusedBytes += $sz
                $unusedCount++
            }
            $title = if ($resolvedTitles.ContainsKey($mid)) { $resolvedTitles[$mid] } else { "Workshop Mod $mid" }
            $items.Add(@{
                id        = $mid
                title     = $title
                sizeBytes = $sz
                sizeMB    = [math]::Round($sz / 1MB, 1)
                inUse     = $inUse
                usedBy    = @($usedList)
            })
        }
        # Also include orphan .mod files without extracted folders
        foreach ($mf in $orphanMods) {
            $mid = [System.IO.Path]::GetFileNameWithoutExtension($mf.Name)
            if ($seen.Contains($mid)) { continue }
            [int64]$sz = [int64]$mf.Length
            $usedList = if ($usage.ContainsKey($mid)) { @($usage[$mid]) } else { @() }
            $inUse = ($usedList.Count -gt 0)
            $totalBytes += $sz
            if (-not $inUse) {
                $unusedBytes += $sz
                $unusedCount++
            }
            $title = if ($resolvedTitles.ContainsKey($mid)) { $resolvedTitles[$mid] } else { "Workshop Mod $mid" }
            $items.Add(@{
                id        = $mid
                title     = $title
                sizeBytes = $sz
                sizeMB    = [math]::Round($sz / 1MB, 1)
                inUse     = $inUse
                usedBy    = @($usedList)
                orphanMod = $true
            })
        }
    }

    [int64]$wsCacheBytes = 0
    if (Test-Path -LiteralPath $vault.WorkshopCacheDir) {
        $wsCacheBytes = Get-DirectorySizeLongPath -Path $vault.WorkshopCacheDir
    }

    $sorted = @($items | Sort-Object @{ Expression = { if ($_.inUse) { 1 } else { 0 } } }, @{ Expression = { -$_.sizeBytes } })
    return @{
        ok                 = $true
        vaultDir           = $vault.ExtractedDir
        totalBytes         = $totalBytes
        totalMB            = [math]::Round($totalBytes / 1MB, 1)
        unusedCount        = $unusedCount
        unusedBytes        = $unusedBytes
        unusedMB           = [math]::Round($unusedBytes / 1MB, 1)
        workshopCacheBytes = $wsCacheBytes
        workshopCacheMB    = [math]::Round($wsCacheBytes / 1MB, 1)
        mods               = $sorted
    }
}

function Remove-UnusedVaultMods {
    param(
        [string]$RootDir,
        [string[]]$ModIds = @()
    )
    if (Get-Command -Name "Test-ProfileModSyncRunning" -ErrorAction SilentlyContinue) {
        foreach ($pidLocal in @(Get-LocalProfileIds -RootDir $RootDir)) {
            if (Test-ProfileModSyncRunning -ProfileId $pidLocal) {
                return @{
                    ok           = $false
                    error        = "Cannot clean Mod Vault while mod sync is active for profile '$pidLocal'."
                    removedIds   = @()
                    skippedInUse = @()
                    freedBytes   = 0
                    freedMB      = 0.0
                    errors       = @()
                }
            }
        }
    }

    $vault = Get-ModVaultPaths -RootDir $RootDir
    $usage = Get-ModUsageByProfileMap -RootDir $RootDir
    $targets = [System.Collections.Generic.List[string]]::new()

    if ($ModIds -and $ModIds.Count -gt 0) {
        foreach ($m in $ModIds) {
            $clean = (([string]$m).Trim() -replace '[^\d]', '')
            if ($clean -and $clean -ne "111111111" -and -not $targets.Contains($clean)) {
                $targets.Add($clean)
            }
        }
    } elseif (Test-Path -LiteralPath $vault.ExtractedDir) {
        foreach ($d in @(Get-ChildItem -LiteralPath $vault.ExtractedDir -Directory -Force -ErrorAction SilentlyContinue)) {
            if ($d.Name -match '^\d+$' -and $d.Name -ne "111111111" -and -not $targets.Contains($d.Name)) {
                $targets.Add($d.Name)
            }
        }
        foreach ($mf in @(Get-ChildItem -LiteralPath $vault.ExtractedDir -Filter "*.mod" -File -ErrorAction SilentlyContinue)) {
            $mid = [System.IO.Path]::GetFileNameWithoutExtension($mf.Name)
            if ($mid -match '^\d+$' -and $mid -ne "111111111" -and -not $targets.Contains($mid)) {
                $targets.Add($mid)
            }
        }
    }

    $removedIds = [System.Collections.Generic.List[string]]::new()
    $skippedInUse = [System.Collections.Generic.List[string]]::new()
    $errors = [System.Collections.Generic.List[string]]::new()
    [int64]$freedBytes = 0

    foreach ($mid in $targets) {
        if ($usage.ContainsKey($mid) -and @($usage[$mid]).Count -gt 0) {
            $skippedInUse.Add($mid)
            continue
        }
        $modDir = Join-Path $vault.ExtractedDir $mid
        $modFile = Join-Path $vault.ExtractedDir ($mid + ".mod")
        $wsDir = Join-Path $vault.WorkshopCacheDir ("steamapps\workshop\content\346110\" + $mid)
        [int64]$sz = 0
        $hadAny = $false
        if (Test-Path -LiteralPath $modDir) {
            $hadAny = $true
            $sz += Get-DirectorySizeLongPath -Path $modDir
            if (-not (Remove-DirectoryLongPathSafe -TargetPath $modDir)) {
                $errors.Add("Failed to fully remove folder for mod $mid")
                continue
            }
        }
        if (Test-Path -LiteralPath $modFile) {
            $hadAny = $true
            try {
                $sz += [int64](Get-Item -LiteralPath $modFile -Force).Length
                Remove-Item -LiteralPath $modFile -Force -ErrorAction Stop
            } catch {
                $errors.Add("Failed to remove $mid.mod: $($_.Exception.Message)")
            }
        }
        if (Test-Path -LiteralPath $wsDir) {
            $hadAny = $true
            $sz += Get-DirectorySizeLongPath -Path $wsDir
            [void](Remove-DirectoryLongPathSafe -TargetPath $wsDir)
        }
        if ($hadAny) {
            $freedBytes += $sz
            $removedIds.Add($mid)
        }
    }

    return @{
        ok           = ($errors.Count -eq 0)
        removedIds   = @($removedIds)
        skippedInUse = @($skippedInUse)
        freedBytes   = $freedBytes
        freedMB      = [math]::Round($freedBytes / 1MB, 1)
        errors       = @($errors)
    }
}

function Dispose-BgJobSafe {
    param($Job)
    if ($null -eq $Job) { return }
    try { if ($Job.ps) { $Job.ps.Stop() } } catch { }
    try { if ($Job.ps) { $Job.ps.Dispose() } } catch { }
}

function Poll-BackgroundWatchdogUpdateChecks {
    $now = Get-Date
    foreach ($slot in @("BgMgrUpdateJob", "BgArkUpdateJob")) {
        $job = Get-Variable -Scope Script -Name $slot -ValueOnly -ErrorAction SilentlyContinue
        if ($null -eq $job) { continue }
        $done = $false
        $timedOut = $false
        try {
            if ($job.handle -and $job.handle.IsCompleted) { $done = $true }
            elseif ($job.startedAt -and (($now - $job.startedAt).TotalSeconds -ge 90)) { $timedOut = $true }
        } catch { $timedOut = $true }
        if ($done) {
            try { [void]$job.ps.EndInvoke($job.handle) } catch { }
            Dispose-BgJobSafe -Job $job
            Set-Variable -Scope Script -Name $slot -Value $null
        } elseif ($timedOut) {
            Dispose-BgJobSafe -Job $job
            Set-Variable -Scope Script -Name $slot -Value $null
        }
    }
}

function Start-BackgroundManagerUpdateCheck {
    param(
        [hashtable]$RepoInfo,
        [string]$CachePath
    )
    if ($null -ne $script:BgMgrUpdateJob) { return $false }
    if ($null -eq $RepoInfo -or [string]::IsNullOrWhiteSpace($CachePath)) { return $false }
    try {
        $ps = [powershell]::Create()
        [void]$ps.AddScript({
            param($info, $cachePath, $rootDir)
            try {
                [Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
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
                    } else {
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
                                } elseif ($cmpStatus -eq "behind" -or $cmpStatus -eq "identical") {
                                    $result.commitsBehind = 0
                                    $result.updateAvailable = $false
                                    $result.localAhead = ($cmpStatus -eq "behind")
                                }
                            }
                        } catch { }
                        if (-not $compared) {
                            $result.updateAvailable = ($info.localSha -ne $remoteSha)
                        }
                    }
                }
                $utf8 = New-Object System.Text.UTF8Encoding($false)
                $tmp = $cachePath + ".tmp." + [guid]::NewGuid().ToString("N").Substring(0, 8)
                [System.IO.File]::WriteAllText($tmp, ($result | ConvertTo-Json -Depth 6), $utf8)
                if (Test-Path -LiteralPath $cachePath) {
                    try { [System.IO.File]::Replace($tmp, $cachePath, $null) } catch { Move-Item -LiteralPath $tmp -Destination $cachePath -Force }
                } else {
                    Move-Item -LiteralPath $tmp -Destination $cachePath -Force
                }
            } catch { }
        }).AddArgument($RepoInfo).AddArgument($CachePath).AddArgument($RootDir)
        $handle = $ps.BeginInvoke()
        $script:BgMgrUpdateJob = @{ ps = $ps; handle = $handle; startedAt = (Get-Date) }
        return $true
    } catch {
        return $false
    }
}

function Start-BackgroundArkUpdateCheck {
    param(
        [string]$Branch,
        [string]$ManifestPath,
        [string[]]$ModIds,
        [hashtable]$LocalModMap,
        [hashtable]$KnownModsMap,
        [string]$CachePath
    )
    if ($null -ne $script:BgArkUpdateJob) { return $false }
    if ([string]::IsNullOrWhiteSpace($CachePath)) { return $false }
    if ([string]::IsNullOrWhiteSpace($Branch)) { $Branch = "public" }
    try {
        $ps = [powershell]::Create()
        [void]$ps.AddScript({
            param($branch, $manifestPath, $modIds, $localModMap, $knownModsMap, $cachePath)
            try {
                [Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
                $installedBuild = $null
                if ($manifestPath -and (Test-Path -LiteralPath $manifestPath)) {
                    $m = Select-String -Path $manifestPath -Pattern '"buildid"\s+"(\d+)"' | Select-Object -First 1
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
                $modResults = [System.Collections.Generic.List[object]]::new()
                $modError = $null
                if ($modIds -and $modIds.Count -gt 0) {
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
                        $mInfo = if ($localModMap -and $localModMap.ContainsKey($id)) { $localModMap[$id] } else { @{ installed = $false; lastWriteUtc = $null } }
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
                        $title = if ($knownModsMap -and $knownModsMap.ContainsKey($id)) { $knownModsMap[$id] } else { "Workshop Mod $id" }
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
                $utf8 = New-Object System.Text.UTF8Encoding($false)
                $tmp = $cachePath + ".tmp." + [guid]::NewGuid().ToString("N").Substring(0, 8)
                [System.IO.File]::WriteAllText($tmp, ($result | ConvertTo-Json -Depth 6), $utf8)
                if (Test-Path -LiteralPath $cachePath) {
                    try { [System.IO.File]::Replace($tmp, $cachePath, $null) } catch { Move-Item -LiteralPath $tmp -Destination $cachePath -Force }
                } else {
                    Move-Item -LiteralPath $tmp -Destination $cachePath -Force
                }
            } catch { }
        }).AddArgument($Branch).AddArgument($ManifestPath).AddArgument(@($ModIds)).AddArgument($LocalModMap).AddArgument($KnownModsMap).AddArgument($CachePath)
        $handle = $ps.BeginInvoke()
        $script:BgArkUpdateJob = @{ ps = $ps; handle = $handle; startedAt = (Get-Date) }
        return $true
    } catch {
        return $false
    }
}

function Register-ProfileCrashEvent {
    param(
        [string]$ProfileId,
        [string]$Reason = "",
        [int]$MaxCrashes = 3,
        [int]$WindowMinutes = 10
    )
    if ([string]::IsNullOrWhiteSpace($ProfileId)) {
        return @{ count = 0; loopPaused = $false; state = $null }
    }
    $now = Get-Date
    $cutoff = $now.AddMinutes(-[math]::Max(1, $WindowMinutes))
    $list = [System.Collections.Generic.List[datetime]]::new()
    if ($script:CrashHistoryByProfile.ContainsKey($ProfileId)) {
        foreach ($dt in @($script:CrashHistoryByProfile[$ProfileId])) {
            if ($dt -ge $cutoff) { $list.Add($dt) }
        }
    }
    $list.Add($now)
    $script:CrashHistoryByProfile[$ProfileId] = $list
    $cnt = $list.Count
    if ($cnt -ge $MaxCrashes) {
        $state = @{
            paused        = $true
            count         = $cnt
            windowMinutes = $WindowMinutes
            pausedAt      = $now.ToUniversalTime().ToString("o")
            reason        = if ($Reason) { $Reason } else { "Server crashed $cnt times within $WindowMinutes minutes." }
        }
        $script:CrashLoopPausedByProfile[$ProfileId] = $state
        return @{ count = $cnt; loopPaused = $true; state = $state }
    }
    return @{ count = $cnt; loopPaused = $false; state = $null }
}

function Get-ProfileCrashLoopState {
    param([string]$ProfileId)
    if ([string]::IsNullOrWhiteSpace($ProfileId)) { return $null }
    if ($script:CrashLoopPausedByProfile.ContainsKey($ProfileId)) {
        return $script:CrashLoopPausedByProfile[$ProfileId]
    }
    return $null
}

function Clear-ProfileCrashLoopState {
    param([string]$ProfileId)
    if ([string]::IsNullOrWhiteSpace($ProfileId)) { return }
    if ($script:CrashHistoryByProfile.ContainsKey($ProfileId)) {
        [void]$script:CrashHistoryByProfile.Remove($ProfileId)
    }
    if ($script:CrashLoopPausedByProfile.ContainsKey($ProfileId)) {
        [void]$script:CrashLoopPausedByProfile.Remove($ProfileId)
    }
}

