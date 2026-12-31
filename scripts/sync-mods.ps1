param(
    [string]$ProfileId = "",
    [switch]$SkipModUpdates,
    [switch]$UpdateAll,
    [switch]$PauseOnError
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
$vault = Get-ModVaultPaths -RootDir $RootDir
$ConfigBat = if (Test-Path -LiteralPath $p.ConfigBat) { $p.ConfigBat } else { Join-Path $ScriptDir "config.bat" }
$cfg = Read-ProfileConfigBatMap -ConfigBatPath $ConfigBat

function Sanitize-ModIdLocal {
    param([string]$InputVal)
    if ([string]::IsNullOrWhiteSpace($InputVal)) { return "" }
    $s = $InputVal.Trim()
    if ($s -match '[?&]id=(\d+)') { return $Matches[1] }
    if ($s -match '^\d+$') { return $s }
    return ($s -replace '[^\d]', '')
}

$mapModId = Sanitize-ModIdLocal ([string]$cfg["MAP_MOD_ID"])
$modIdsRaw = [string]$cfg["MOD_IDS"]

$allModsList = [System.Collections.Generic.List[string]]::new()
if ($mapModId -and $mapModId -ne "111111111") { $allModsList.Add($mapModId) }
if ($modIdsRaw) {
    foreach ($mid in ($modIdsRaw -split ',')) {
        $cm = Sanitize-ModIdLocal $mid
        if ($cm -and $cm -ne "111111111" -and -not $allModsList.Contains($cm)) { $allModsList.Add($cm) }
    }
}

[void](Sync-ProfileInstance -RootDir $RootDir -ProfileId $p.ProfileId)

if ($allModsList.Count -eq 0) {
    Write-Host "[MOD SYNC] No Workshop mods configured for profile '$($p.ProfileId)'." -ForegroundColor Green
    exit 0
}

foreach ($d in @($vault.VaultRoot, $vault.ExtractedDir, $vault.WorkshopCacheDir, $p.LogsDir)) {
    if (-not (Test-Path -LiteralPath $d)) {
        New-Item -ItemType Directory -Force -Path $d | Out-Null
    }
}

$utf8NoBom = New-Object System.Text.UTF8Encoding($false)
$modLog = Join-Path $p.LogsDir "mod-download.log"
$progressFilePath = Join-Path $p.ProfileDir "mod-sync-progress.json"
$legacySharedModsDir = Join-Path $RootDir "server\ShooterGame\Content\Mods"

function Write-ModSyncProgress {
    param(
        [string]$Stage,
        [string]$ModId = "",
        [int]$ModIndex = 0,
        [int]$TotalMods = 0,
        [int]$Percent = 0,
        [string]$Detail = "",
        [int]$FilesDone = 0,
        [int]$TotalFiles = 0,
        [double]$MbDone = 0.0,
        [double]$SpeedMBs = 0.0,
        [string]$ErrorText = ""
    )
    try {
        $obj = @{
            pid        = $PID
            stage      = $Stage
            modId      = $ModId
            modIndex   = $ModIndex
            totalMods  = $TotalMods
            percent    = [math]::Max(0, [math]::Min(100, $Percent))
            detail     = $Detail
            filesDone  = $FilesDone
            totalFiles = $TotalFiles
            mbDone     = [math]::Round($MbDone, 1)
            speedMBs   = [math]::Round($SpeedMBs, 1)
            updatedAt  = (Get-Date).ToUniversalTime().ToString("o")
            error      = $ErrorText
        }
        $json = $obj | ConvertTo-Json -Compress
        $tmp = $progressFilePath + ".tmp." + [guid]::NewGuid().ToString("N").Substring(0, 6)
        [System.IO.File]::WriteAllText($tmp, $json, $utf8NoBom)
        if (Test-Path -LiteralPath $progressFilePath) {
            try { [System.IO.File]::Replace($tmp, $progressFilePath, $null); return }
            catch { Move-Item -LiteralPath $tmp -Destination $progressFilePath -Force; return }
        }
        Move-Item -LiteralPath $tmp -Destination $progressFilePath -Force
    } catch { }
}

Write-ModSyncProgress -Stage "checking" -TotalMods $allModsList.Count -Percent 5 -Detail ("Checking " + $allModsList.Count + " configured mod(s) in Mod Vault...")

# Step 0: Zero-redownload migration into shared mods-store\extracted
foreach ($midMig in $allModsList) {
    if (Test-ModFullyInstalled -ModsDir $vault.ExtractedDir -ModId $midMig) { continue }
    $candidateDirs = [System.Collections.Generic.List[string]]::new()
    if (Test-Path -LiteralPath $legacySharedModsDir) {
        $candidateDirs.Add($legacySharedModsDir)
    }
    foreach ($oid in @(Get-LocalProfileIds -RootDir $RootDir)) {
        $op = Get-ProfilePaths -RootDir $RootDir -ProfileId $oid
        $candPath = Join-Path $op.ModsDir $midMig
        if (Test-Path -LiteralPath $candPath) {
            try {
                $ci = Get-Item -LiteralPath $candPath -Force -ErrorAction Stop
                if (-not ($ci.Attributes -band [System.IO.FileAttributes]::ReparsePoint)) {
                    $candidateDirs.Add($op.ModsDir)
                }
            } catch { }
        }
    }
    foreach ($srcRoot in $candidateDirs) {
        if (-not (Test-ModFullyInstalled -ModsDir $srcRoot -ModId $midMig)) { continue }
        try {
            $srcModFile = Join-Path $srcRoot ($midMig + ".mod")
            $dstModFile = Join-Path $vault.ExtractedDir ($midMig + ".mod")
            $srcModDir = Join-Path $srcRoot $midMig
            $dstModDir = Join-Path $vault.ExtractedDir $midMig
            if (Test-Path -LiteralPath $srcModFile) {
                Copy-Item -LiteralPath $srcModFile -Destination $dstModFile -Force -ErrorAction Stop
            }
            if (Test-Path -LiteralPath $srcModDir) {
                if (-not (Test-Path -LiteralPath $dstModDir)) { New-Item -ItemType Directory -Force -Path $dstModDir | Out-Null }
                $null = & robocopy.exe $srcModDir $dstModDir /E /NFL /NDL /NJH /NJS /NC /NS /NP /R:2 /W:1 2>&1
                if ($LASTEXITCODE -ge 8) { throw "robocopy exited with code $LASTEXITCODE" }
            }
            Write-Host "[VAULT MIGRATE] Moved/copied existing mod $midMig from '$srcRoot' into mods-store\extracted." -ForegroundColor Cyan
            break
        } catch {
            Write-Host "[WARNING] Could not migrate mod $midMig from '$srcRoot': $($_.Exception.Message)" -ForegroundColor Yellow
        }
    }
}

# Link any already-installed vault mods immediately (0 extra disk space via NTFS junctions)
[void](Sync-ProfileWorkshopModLinks -RootDir $RootDir -ProfileId $p.ProfileId)

# Step 1: Check vault status
$okInitial = @($allModsList | Where-Object { Test-ModFullyInstalled -ModsDir $vault.ExtractedDir -ModId $_ })
$missingMods = @($allModsList | Where-Object { -not (Test-ModFullyInstalled -ModsDir $vault.ExtractedDir -ModId $_) })
Write-Host ("[MOD CHECK] Step 1/4: {0}/{1} configured mod(s) ready in shared Mod Vault (mods-store\extracted)." -f $okInitial.Count, $allModsList.Count) -ForegroundColor Cyan

$modsToSync = [System.Collections.Generic.List[string]]::new()
$modsUpdateFlagged = @{}
if ($UpdateAll) {
    foreach ($mid in $allModsList) {
        if (-not $modsToSync.Contains($mid)) { $modsToSync.Add($mid) }
        $modsUpdateFlagged[$mid] = $true
    }
} else {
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
                        $modsUpdateFlagged[$uid] = $true
                    }
                }
            }
        } catch { }
    }
}

if ($modsToSync.Count -gt 0) {
    $rootSteamCmdDir = Join-Path $RootDir "steamcmd"
    $rootSteamCmdExe = Join-Path $rootSteamCmdDir "steamcmd.exe"
    $tpSteamCmdDir = Join-Path $RootDir "server\Engine\Binaries\ThirdParty\SteamCMD\Win64"
    $tpSteamCmdExe = Join-Path $tpSteamCmdDir "steamcmd.exe"
    $workshopRootDir = $vault.WorkshopCacheDir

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

    if (-not (Test-Path -LiteralPath $activeSteamCmdExe)) {
        Write-Host "[ERROR] steamcmd.exe not found - cannot install missing mods." -ForegroundColor Red
        if ($PauseOnError) { Start-Sleep -Seconds 5 }
        exit 1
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

    function Remove-RawWorkshopCacheForMod {
        param([string]$ModId)
        foreach ($cDir in @(
            (Join-Path $workshopRootDir ("steamapps\workshop\content\346110\" + $ModId)),
            (Join-Path $activeSteamCmdDir ("steamapps\workshop\content\346110\" + $ModId))
        )) {
            if (Test-Path -LiteralPath $cDir) {
                try {
                    Remove-Item -LiteralPath $cDir -Recurse -Force -ErrorAction SilentlyContinue
                } catch { }
            }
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
        $scArgs.Add("+@ShutdownOnFailedCommand")
        $scArgs.Add("0")
        $scArgs.Add("+@NoPromptForPassword")
        $scArgs.Add("1")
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
                    Write-Host ("[PROGRESS] [{0}] Mod {1} ({2}/{3} done) - {4} MB in cache..." -f $Label, $curId, $doneIds.Count, $ModIds.Count, $mb) -ForegroundColor DarkCyan
                    $dlPct = if ($ModIds.Count -gt 0) { 10 + [int][math]::Round(45.0 * ([double]$doneIds.Count / [double]$ModIds.Count)) } else { 20 }
                    Write-ModSyncProgress -Stage "downloading" -ModId $curId -ModIndex ($doneIds.Count + 1) -TotalMods $ModIds.Count -Percent $dlPct -Detail ("Downloading [$Label] mod $curId ($($doneIds.Count)/$($ModIds.Count) done) - $mb MB") -MbDone $mb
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

    function Invoke-DownloadWithResumableRetries {
        param(
            [string[]]$TargetIds,
            [string]$GroupLabel
        )
        if ($TargetIds.Count -eq 0) { return }
        Write-Host ("[INFO] Downloading {0} {1} mod(s): {2}..." -f $TargetIds.Count, $GroupLabel, ($TargetIds -join ", ")) -ForegroundColor Cyan
        $allSucceeded = @{}
        $batchRes = Invoke-SteamCmdWorkshopDownload -ModIds @($TargetIds) -Label $GroupLabel
        foreach ($k in $batchRes.succeededIds.Keys) { $allSucceeded[$k] = $true }

        $failedMods = @($TargetIds | Where-Object {
            (-not $allSucceeded.ContainsKey($_)) -or (-not (Test-WorkshopModDownloaded -ModId $_))
        })
        if ($failedMods.Count -gt 0) {
            Write-Host "[WARNING] $($failedMods.Count) $GroupLabel mod(s) timed out or did not finish: $($failedMods -join ', ')" -ForegroundColor Yellow
            foreach ($mid in $failedMods) {
                $modOk = $false
                for ($attempt = 1; $attempt -le 4; $attempt++) {
                    # Attempts 1-2 resume partial chunks WITHOUT validate; attempts 3-4 validate
                    $useValidate = ($attempt -ge 3)
                    $modeTxt = if ($useValidate) { "validate" } else { "resume" }
                    Write-Host ("[RETRY] Mod {0} attempt {1}/4 ({2})..." -f $mid, $attempt, $modeTxt) -ForegroundColor Yellow
                    Start-Sleep -Seconds 3
                    $rRes = Invoke-SteamCmdWorkshopDownload -ModIds @($mid) -Validate:$useValidate -Label "retry $mid #$attempt ($modeTxt)"
                    if ($rRes.succeededIds.ContainsKey($mid) -and (Test-WorkshopModDownloaded -ModId $mid)) {
                        $allSucceeded[$mid] = $true
                        $modOk = $true
                        Write-Host "[OK] Mod $mid downloaded on attempt #$attempt ($modeTxt)!" -ForegroundColor Green
                        break
                    }
                    if ($attempt -lt 4) {
                        Write-Host "[WARNING] Attempt #$attempt for mod $mid did not complete (exit $($rRes.exitCode)). Retrying..." -ForegroundColor Yellow
                    }
                }
                if (-not $modOk) {
                    Write-Host "[WARNING] Mod $mid failed after 4 individual attempts." -ForegroundColor Yellow
                }
            }
        } else {
            Write-Host "[OK] Finished downloading all $($TargetIds.Count) $GroupLabel mod(s)." -ForegroundColor Green
        }
    }

    Write-Host ("[MOD INSTALL] Step 2/4: Installing/updating {0} mod(s) into shared Mod Vault..." -f $modsToSync.Count) -ForegroundColor Cyan

    $modsToDownload = @($modsToSync | Where-Object {
        $modsUpdateFlagged.ContainsKey($_) -or (-not (Test-WorkshopModDownloaded -ModId $_))
    })
    $modsCachedOnly = @($modsToSync | Where-Object { $modsToDownload -notcontains $_ })

    if ($modsCachedOnly.Count -gt 0) {
        Write-Host "[INFO] $($modsCachedOnly.Count) mod(s) already cached - extracting directly: $($modsCachedOnly -join ', ')" -ForegroundColor Cyan
    }

    if ($modsToDownload.Count -gt 0) {
        # Split smaller/regular mods from the large Map Mod so a map timeout never stalls smaller mods
        $regularMods = @($modsToDownload | Where-Object { $_ -ne $mapModId })
        $mapModBatch = @($modsToDownload | Where-Object { $_ -eq $mapModId })
        if ($regularMods.Count -gt 0) {
            Invoke-DownloadWithResumableRetries -TargetIds $regularMods -GroupLabel "regular"
        }
        if ($mapModBatch.Count -gt 0) {
            Invoke-DownloadWithResumableRetries -TargetIds $mapModBatch -GroupLabel "map"
        }
    } else {
        Write-Host "[OK] All $($modsToSync.Count) mod(s) already cached - no download needed." -ForegroundColor Green
    }

    # Extract into shared mods-store\extracted using long-path extractor & clean raw cache once verified
    if (Get-Command Invoke-ExtractArkMod -ErrorAction SilentlyContinue) {
        $idx = 0
        foreach ($mid in $modsToSync) {
            $idx++
            $wsModDir = Find-WorkshopModSourceDir -ModId $mid
            if (-not $wsModDir) {
                Write-Host "[WARNING] Workshop folder not found for mod $mid - skipping extraction." -ForegroundColor Yellow
                continue
            }
            Write-Host ("[INFO] Extracting mod {0} ({1}/{2}) into Mod Vault with long-path support..." -f $mid, $idx, $modsToSync.Count) -ForegroundColor Cyan
            $sw = [System.Diagnostics.Stopwatch]::StartNew()
            $perModSpan = if ($modsToSync.Count -gt 0) { 35.0 / [double]$modsToSync.Count } else { 35.0 }
            $perModBase = 55.0 + (($idx - 1) * $perModSpan)
            $extRes = Invoke-ExtractArkMod -WorkshopModDir $wsModDir -ModsOutputDir $vault.ExtractedDir -ModId $mid -ProgressFilePath $progressFilePath -CallerPid $PID -ModIndex $idx -TotalMods $modsToSync.Count -BasePct $perModBase -SpanPct $perModSpan
            $sw.Stop()
            if ($extRes -and $extRes.Ok -and (Test-ModFullyInstalled -ModsDir $vault.ExtractedDir -ModId $mid)) {
                $totalFiles = $extRes.ExtractedFiles + $extRes.CopiedFiles + $extRes.SkippedFiles
                $extMb = [math]::Round($extRes.TotalBytes / 1MB, 1)
                $sec = [math]::Round($sw.Elapsed.TotalSeconds, 1)
                Write-Host ("[OK] Extracted mod {0} ({1} files, {2} MB in {3}s) -> vault" -f $mid, $totalFiles, $extMb, $sec) -ForegroundColor Green
                # Clean raw compressed .z cache to cut disk usage in half
                Remove-RawWorkshopCacheForMod -ModId $mid
            } else {
                $errMsg = if ($extRes) { $extRes.Error } else { "Unknown error" }
                Write-Host ("[WARNING] Failed to extract mod {0}: {1}" -f $mid, $errMsg) -ForegroundColor Yellow
            }
        }
    }

    # Step 3: Mandatory Post-Install Re-Check (+ 2x validate recovery pass)
    Write-Host "[MOD RE-CHECK] Step 3/4: Re-verifying all $($allModsList.Count) configured mod(s)..." -ForegroundColor Cyan
    Write-ModSyncProgress -Stage "verifying" -TotalMods $allModsList.Count -Percent 92 -Detail ("Re-verifying " + $allModsList.Count + " configured mod(s)...")
    $failedAfterPass1 = @($allModsList | Where-Object { -not (Test-ModFullyInstalled -ModsDir $vault.ExtractedDir -ModId $_) })
    if ($failedAfterPass1.Count -gt 0) {
        Write-Host "[MOD RE-CHECK] $($failedAfterPass1.Count) mod(s) incomplete ($($failedAfterPass1 -join ', ')) - running clean validate & re-extract recovery..." -ForegroundColor Yellow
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
                    Write-Host "[RECOVERY] Re-extracting mod $fmid into Mod Vault..." -ForegroundColor Cyan
                    $null = Invoke-ExtractArkMod -WorkshopModDir $wsRec -ModsOutputDir $vault.ExtractedDir -ModId $fmid -ProgressFilePath $progressFilePath -CallerPid $PID -ModIndex 1 -TotalMods 1 -BasePct 80.0 -SpanPct 12.0
                    if (Test-ModFullyInstalled -ModsDir $vault.ExtractedDir -ModId $fmid) {
                        Remove-RawWorkshopCacheForMod -ModId $fmid
                    }
                }
            }
        }
    }

    if ($allLogText.Length -gt 0) {
        [System.IO.File]::WriteAllText($modLog, $allLogText.ToString(), $utf8NoBom)
    }
}

# Link verified vault mods into this profile's Content\Mods (0 extra disk space)
[void](Sync-ProfileWorkshopModLinks -RootDir $RootDir -ProfileId $p.ProfileId)

# Step 4: Strict Verification Gate
$stillNotReady = @($allModsList | Where-Object { -not (Test-ModFullyInstalled -ModsDir $p.ModsDir -ModId $_) })
if ($stillNotReady.Count -gt 0) {
    Write-Host ""
    Write-Host "============================================================" -ForegroundColor Red
    Write-Host "  [BLOCKED] MOD VERIFICATION FAILED" -ForegroundColor Red
    Write-Host "============================================================" -ForegroundColor Red
    Write-Host "  The following $($stillNotReady.Count) mod(s) failed final verification:" -ForegroundColor Red
    foreach ($badId in $stillNotReady) {
        $mFile = Join-Path $p.ModsDir ($badId + ".mod")
        $mDir = Join-Path $p.ModsDir $badId
        $hasFile = (Test-Path -LiteralPath $mFile) -and ((Get-Item -LiteralPath $mFile -Force -ErrorAction SilentlyContinue).Length -gt 0)
        $hasDir = (Test-Path -LiteralPath $mDir) -and (@(Get-ChildItem -LiteralPath $mDir -Force -ErrorAction SilentlyContinue).Count -gt 0)
        $why = if (-not $hasFile -and -not $hasDir) { "missing .mod file & extracted folder" } elseif (-not $hasFile) { "missing or empty .mod file" } else { "missing or empty extracted folder" }
        Write-Host "    - Mod $badId ($why)" -ForegroundColor Yellow
    }
    Write-Host "  Check log: $modLog" -ForegroundColor Gray
    Write-Host "============================================================" -ForegroundColor Red
    try {
        Write-ManagerActivityLog -RootDir $RootDir -Category "server" -Level "error" -ProfileId $p.ProfileId -Action "Mod Sync Failed" -Detail ("Incomplete mod(s): " + ($stillNotReady -join ", ") + ". See mod-download.log.")
    } catch { }
    Write-ModSyncProgress -Stage "error" -TotalMods $allModsList.Count -Percent 100 -Detail ("Failed verifying: " + ($stillNotReady -join ", ")) -ErrorText ("Incomplete mod(s): " + ($stillNotReady -join ", "))
    if ($PauseOnError) { Start-Sleep -Seconds 5 }
    exit 1
}

Write-ModSyncProgress -Stage "done" -TotalMods $allModsList.Count -Percent 100 -Detail ("All " + $allModsList.Count + "/" + $allModsList.Count + " mod(s) verified & linked.")
Write-Host ("[OK] Step 4/4: All {0}/{0} mod(s) verified in vault & linked to profile '$($p.ProfileId)'!" -f $allModsList.Count) -ForegroundColor Green
exit 0

