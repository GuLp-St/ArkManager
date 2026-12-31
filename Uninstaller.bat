@echo off
setlocal EnableDelayedExpansion

set "ROOT=%~dp0"
if "%ROOT:~-1%"=="\" set "ROOT=%ROOT:~0,-1%"
set "SELF_BAT=%~f0"

REM Self-elevate for removing Windows Firewall rules and Scheduled Tasks
net session >nul 2>&1
if %ERRORLEVEL% NEQ 0 (
    echo [INFO] Requesting Administrator privileges to remove Firewall rules and Scheduled Tasks...
    powershell -NoProfile -ExecutionPolicy Bypass -Command "try { Start-Process -FilePath $env:ComSpec -ArgumentList '/c', ('\"' + $env:SELF_BAT + '\"') -Verb RunAs -ErrorAction Stop | Out-Null; exit 0 } catch { exit 1 }"
    if %ERRORLEVEL% NEQ 0 (
        echo [ERROR] Administrator privileges are required to fully uninstall ARK Server Manager.
        echo [INFO] UAC prompt was canceled or failed. Nothing was changed.
        pause
        exit /b 1
    )
    exit /b 0
)

REM Sanity check that this script lives inside an ARK Server Manager folder (also allows re-running after a partial uninstall)
set "IS_ARK_DIR=0"
if exist "%ROOT%\ARK-Manager.bat" set "IS_ARK_DIR=1"
if exist "%ROOT%\manager\server.ps1" set "IS_ARK_DIR=1"
if exist "%ROOT%\server" set "IS_ARK_DIR=1"
if exist "%ROOT%\profiles" set "IS_ARK_DIR=1"
if exist "%ROOT%\steamcmd" set "IS_ARK_DIR=1"
if exist "%ROOT%\mods-store" set "IS_ARK_DIR=1"
if "%IS_ARK_DIR%"=="0" (
    echo [ERROR] Could not find any ARK Server Manager files or folders in:
    echo         %ROOT%
    echo [INFO] Aborting to avoid deleting unrelated files.
    pause
    exit /b 1
)

cls
echo ============================================================================
echo   ARK SERVER MANAGER - FULL UNINSTALLER
echo ============================================================================
echo.
echo   Target folder:
echo     %ROOT%
echo.
echo   This will PERMANENTLY remove EVERYTHING from this ARK Server Manager:
echo     1. Stop running ARK servers, SteamCMD, and the Manager API for this install
echo     2. Delete all Windows Scheduled Tasks:
echo        - ARK Server Manager Auto-Start
echo        - ARK Server Auto-Backup
echo        - ARK Server Auto-Backup - * (all per-profile tasks)
echo     3. Delete all Windows Firewall rules matching "ARK Server*"
echo        (ports 7777-7778 UDP, 27015 UDP, 27020 TCP, 41641 UDP, etc.)
echo     4. Remove Desktop and Start Menu shortcuts ("ARK Server Manager.lnk")
echo     5. Permanently delete ALL server profiles, world saves, local backups,
echo        configs, Shared Mod Vault (mods-store\), ARK dedicated server binaries
echo        (server\), SteamCMD, and the entire manager folder.
echo.
echo   NOTE: External Cloud Storage backups (S3 / R2 / WebDAV) are NOT deleted.
echo         This action CANNOT be undone!
echo.
echo ============================================================================
echo.

set "CONFIRM="
set /p "CONFIRM=Type UNINSTALL to confirm (anything else cancels): "
if /I not "%CONFIRM%"=="uninstall" (
    echo.
    echo [INFO] Uninstall canceled. Nothing was changed.
    timeout /t 2 /nobreak >nul
    exit 0
)

echo.
echo [INFO] Starting full uninstall...

set "UNINST_PS1=%TEMP%\arkmanager-uninstall-%RANDOM%-%RANDOM%.ps1"
set "ARK_ROOT=%ROOT%"
powershell -NoProfile -ExecutionPolicy Bypass -Command "$lines = [System.IO.File]::ReadAllLines($env:SELF_BAT); $idx = [Array]::IndexOf($lines, ':::POWERSHELL_UNINSTALLER:::'); if ($idx -lt 0) { exit 2 }; [System.IO.File]::WriteAllLines($env:UNINST_PS1, $lines[($idx+1)..($lines.Length-1)])"
if %ERRORLEVEL% NEQ 0 (
    echo [ERROR] Failed to prepare uninstall helper script.
    pause
    exit /b 1
)

powershell -NoProfile -ExecutionPolicy Bypass -File "%UNINST_PS1%" -RootDir "%ARK_ROOT%" -SelfPath "%SELF_BAT%"
set "UNINST_EXIT=%ERRORLEVEL%"
if exist "%UNINST_PS1%" del /f /q "%UNINST_PS1%" >nul 2>&1

if "%UNINST_EXIT%"=="0" (
    echo.
    echo [OK] ARK Server Manager has been completely uninstalled.
    echo [INFO] Closing window and finishing cleanup...
    timeout /t 2 /nobreak >nul
    cd /d "%TEMP%"
    powershell -NoProfile -ExecutionPolicy Bypass -Command "Start-Process -FilePath 'powershell.exe' -WindowStyle Hidden -ArgumentList @('-NoProfile','-ExecutionPolicy','Bypass','-Command','for ($i=0; $i -lt 5; $i++) { Start-Sleep -Seconds 1; if (Test-Path -LiteralPath $env:SELF_BAT) { Remove-Item -LiteralPath $env:SELF_BAT -Force -ErrorAction SilentlyContinue }; if (Test-Path -LiteralPath $env:ARK_ROOT) { Remove-Item -LiteralPath $env:ARK_ROOT -Recurse -Force -ErrorAction SilentlyContinue }; if (-not (Test-Path -LiteralPath $env:SELF_BAT) -and -not (Test-Path -LiteralPath $env:ARK_ROOT)) { break } }')"
    exit 0
)

if "%UNINST_EXIT%"=="10" (
    echo.
    echo [OK] ARK Server Manager files and OS hooks have been completely removed.
    echo [INFO] Because the install was in a protected/shared folder, unrelated files
    echo        and the folder itself were preserved.
    echo [INFO] Closing window and finishing cleanup...
    timeout /t 2 /nobreak >nul
    cd /d "%TEMP%"
    powershell -NoProfile -ExecutionPolicy Bypass -Command "Start-Process -FilePath 'powershell.exe' -WindowStyle Hidden -ArgumentList @('-NoProfile','-ExecutionPolicy','Bypass','-Command','for ($i=0; $i -lt 5; $i++) { Start-Sleep -Seconds 1; if (Test-Path -LiteralPath $env:SELF_BAT) { Remove-Item -LiteralPath $env:SELF_BAT -Force -ErrorAction SilentlyContinue } else { break } }')"
    exit 0
)

echo.
echo [WARN] Uninstall finished with warnings or errors (code %UNINST_EXIT%).
echo        Some files may still be in use. Close any open terminals or editors
echo        pointing to "%ROOT%" and re-run Uninstaller.bat if needed.
pause
exit /b %UNINST_EXIT%

:::POWERSHELL_UNINSTALLER:::
param(
    [Parameter(Mandatory = $true)][string]$RootDir,
    [string]$SelfPath = "",
    [switch]$FilesOnly
)

$ErrorActionPreference = 'Continue'
$normRoot = [System.IO.Path]::GetFullPath($RootDir).TrimEnd('\')
$normRootPrefix = $normRoot + '\'
$normSelf = if ($SelfPath) { [System.IO.Path]::GetFullPath($SelfPath) } else { "" }

function Test-IsReparsePointLocal {
    param([string]$Path)
    $item = Get-Item -LiteralPath $Path -Force -ErrorAction SilentlyContinue
    if ($null -eq $item) { return $false }
    return [bool]($item.Attributes -band [System.IO.FileAttributes]::ReparsePoint)
}

function Remove-AllJunctionsSafe {
    param([string]$BaseDir)
    if (-not (Test-Path -LiteralPath $BaseDir)) { return 0 }
    $stack = [System.Collections.Generic.Stack[string]]::new()
    $junctions = [System.Collections.Generic.List[string]]::new()
    $stack.Push([System.IO.Path]::GetFullPath($BaseDir))

    while ($stack.Count -gt 0) {
        $dir = $stack.Pop()
        $subDirs = @()
        try {
            $subDirs = [System.IO.Directory]::GetDirectories($dir)
        } catch { continue }
        foreach ($sd in $subDirs) {
            if (Test-IsReparsePointLocal -Path $sd) {
                $junctions.Add($sd)
            } else {
                $stack.Push($sd)
            }
        }
    }

    $unlinked = 0
    foreach ($j in ($junctions | Sort-Object { $_.Length } -Descending)) {
        if (Test-Path -LiteralPath $j) {
            try {
                [System.IO.Directory]::Delete($j, $false)
                $unlinked++
            } catch {
                Write-Host "  [WARN] Could not unlink junction: $j ($($_.Exception.Message))" -ForegroundColor Yellow
            }
        }
    }

    # Safety check: ensure no reparse points remain before recursive deletion
    $checkStack = [System.Collections.Generic.Stack[string]]::new()
    $checkStack.Push([System.IO.Path]::GetFullPath($BaseDir))
    while ($checkStack.Count -gt 0) {
        $d = $checkStack.Pop()
        $subDirs = @()
        try { $subDirs = [System.IO.Directory]::GetDirectories($d) } catch { continue }
        foreach ($sd in $subDirs) {
            if (Test-IsReparsePointLocal -Path $sd) {
                throw "Aborting file deletion: reparse point still present at $sd"
            }
            $checkStack.Push($sd)
        }
    }
    return $unlinked
}

function Clear-ReadOnlyRecursive {
    param([string]$TargetPath)
    if (-not (Test-Path -LiteralPath $TargetPath)) { return }
    try {
        $rootItem = Get-Item -LiteralPath $TargetPath -Force -ErrorAction SilentlyContinue
        if ($rootItem -and -not $rootItem.PSIsContainer) {
            if ($rootItem.Attributes -band [System.IO.FileAttributes]::ReadOnly) {
                $rootItem.Attributes = $rootItem.Attributes -bxor [System.IO.FileAttributes]::ReadOnly
            }
            return
        }
        $stack = [System.Collections.Generic.Stack[string]]::new()
        $stack.Push([System.IO.Path]::GetFullPath($TargetPath))
        while ($stack.Count -gt 0) {
            $dir = $stack.Pop()
            try {
                foreach ($f in [System.IO.Directory]::GetFiles($dir)) {
                    try {
                        $attrs = [System.IO.File]::GetAttributes($f)
                        if ($attrs -band [System.IO.FileAttributes]::ReadOnly) {
                            [System.IO.File]::SetAttributes($f, ($attrs -bxor [System.IO.FileAttributes]::ReadOnly))
                        }
                    } catch { }
                }
                foreach ($sd in [System.IO.Directory]::GetDirectories($dir)) {
                    if (-not (Test-IsReparsePointLocal -Path $sd)) {
                        $stack.Push($sd)
                    }
                }
            } catch { }
        }
    } catch { }
}

function Remove-DirectoryLongPathSafe {
    param([Parameter(Mandatory = $true)][string]$TargetPath)
    if (-not (Test-Path -LiteralPath $TargetPath)) { return }
    $normTarget = [System.IO.Path]::GetFullPath($TargetPath).TrimEnd('\')
    if (Test-IsReparsePointLocal -Path $normTarget) {
        [System.IO.Directory]::Delete($normTarget, $false)
        return
    }
    Clear-ReadOnlyRecursive -TargetPath $normTarget
    try {
        Remove-Item -LiteralPath $normTarget -Recurse -Force -ErrorAction Stop
        if (-not (Test-Path -LiteralPath $normTarget)) { return }
    } catch { }

    # Fallback for Windows MAX_PATH (>260 chars) on deeply nested ARK mod assets
    $emptyDir = Join-Path ([System.IO.Path]::GetTempPath()) ("ark-empty-" + [Guid]::NewGuid().ToString("N"))
    try {
        New-Item -ItemType Directory -Force -Path $emptyDir | Out-Null
        $null = & robocopy.exe $emptyDir $normTarget /MIR /XJ /R:2 /W:1 /NFL /NDL /NJH /NJS /NC /NS /NP 2>&1
        $rc = $LASTEXITCODE
        if ($rc -ge 8) {
            throw "robocopy /MIR failed with exit code $rc"
        }
    } finally {
        if (Test-Path -LiteralPath $emptyDir) {
            Remove-Item -LiteralPath $emptyDir -Recurse -Force -ErrorAction SilentlyContinue
        }
    }

    if (Test-Path -LiteralPath $normTarget) {
        $null = & cmd.exe /c "rd /s /q `"\\?\$normTarget`"" 2>&1
    }
    if (Test-Path -LiteralPath $normTarget) {
        Remove-Item -LiteralPath $normTarget -Recurse -Force -ErrorAction Stop
    }
    if (Test-Path -LiteralPath $normTarget) {
        throw "Directory still exists after long-path removal: $normTarget"
    }
}

function Test-IsProtectedFolder {
    param([string]$DirPath)
    $norm = [System.IO.Path]::GetFullPath($DirPath).TrimEnd('\')
    if ($norm -match '^[A-Za-z]:$') { return $true }
    $protectedList = [System.Collections.Generic.List[string]]::new()
    foreach ($candidate in @(
        $env:SystemRoot,
        $env:ProgramFiles,
        ${env:ProgramFiles(x86)},
        $env:USERPROFILE,
        (Split-Path -Parent $env:USERPROFILE),
        [Environment]::GetFolderPath('Desktop'),
        [Environment]::GetFolderPath('MyDocuments'),
        (Join-Path $env:USERPROFILE 'Downloads')
    )) {
        if (-not [string]::IsNullOrWhiteSpace($candidate)) {
            $protectedList.Add([System.IO.Path]::GetFullPath($candidate).TrimEnd('\'))
        }
    }
    foreach ($p in $protectedList) {
        if ($norm -ieq $p) { return $true }
    }
    return $false
}

$hadErrors = $false

if (-not $FilesOnly) {
    # 1. Stop processes belonging to this ArkManager installation
    Write-Host "[1/5] Stopping running processes for this installation..." -ForegroundColor Cyan
    $stoppedCount = 0
    try {
        $allProcs = @(Get-CimInstance Win32_Process -ErrorAction SilentlyContinue)
        foreach ($proc in $allProcs) {
            if ([int]$proc.ProcessId -eq $PID) { continue }
            $name = ([string]$proc.Name).ToLowerInvariant()
            $exe = ([string]$proc.ExecutablePath)
            $cmd = ([string]$proc.CommandLine)
            $shouldStop = $false

            if ($name -in @('shootergameserver.exe', 'steamcmd.exe')) {
                if ($exe -and $exe.StartsWith($normRootPrefix, [System.StringComparison]::OrdinalIgnoreCase)) {
                    $shouldStop = $true
                }
                elseif ($cmd -and $cmd.IndexOf($normRoot, [System.StringComparison]::OrdinalIgnoreCase) -ge 0) {
                    $shouldStop = $true
                }
            }
            elseif ($name -in @('powershell.exe', 'pwsh.exe')) {
                if ($cmd -and $cmd.IndexOf($normRoot, [System.StringComparison]::OrdinalIgnoreCase) -ge 0) {
                    if ($cmd -match '(?i)(server\.ps1|launch-server\.ps1|backup-now\.ps1|update-manager\.ps1|extract-ark-mod\.ps1|sync-mods\.ps1|stop-all-servers\.ps1)') {
                        $shouldStop = $true
                    }
                }
            }

            if ($shouldStop) {
                try {
                    Stop-Process -Id ([int]$proc.ProcessId) -Force -ErrorAction Stop
                    Write-Host "  - Stopped $($proc.Name) (PID $($proc.ProcessId))"
                    $stoppedCount++
                } catch {
                    Write-Host "  [WARN] Could not stop $($proc.Name) (PID $($proc.ProcessId)): $($_.Exception.Message)" -ForegroundColor Yellow
                }
            }
        }

        # Check listener on port 8787 only if it belongs to this install
        try {
            $conns = @(Get-NetTCPConnection -LocalPort 8787 -State Listen -ErrorAction SilentlyContinue)
            foreach ($c in $conns) {
                $owPid = [int]$c.OwningProcess
                if ($owPid -eq $PID -or $owPid -le 0) { continue }
                $owProc = Get-CimInstance Win32_Process -Filter "ProcessId=$owPid" -ErrorAction SilentlyContinue
                if ($owProc -and $owProc.CommandLine -and $owProc.CommandLine.IndexOf($normRoot, [System.StringComparison]::OrdinalIgnoreCase) -ge 0) {
                    Stop-Process -Id $owPid -Force -ErrorAction SilentlyContinue
                    Write-Host "  - Stopped port 8787 listener (PID $owPid)"
                    $stoppedCount++
                }
            }
        } catch { }
    } catch {
        Write-Host "  [WARN] Process scan error: $($_.Exception.Message)" -ForegroundColor Yellow
    }
    if ($stoppedCount -eq 0) {
        Write-Host "  - No running processes found for this installation."
    } else {
        Start-Sleep -Milliseconds 1500
    }

    # 2. Remove Scheduled Tasks
    Write-Host "[2/5] Removing Windows Scheduled Tasks..." -ForegroundColor Cyan
    $removedTasks = 0
    $taskNamesToRemove = [System.Collections.Generic.HashSet[string]]::new([System.StringComparer]::OrdinalIgnoreCase)
    try {
        $tasks = @(Get-ScheduledTask -ErrorAction SilentlyContinue | Where-Object {
            $_.TaskName -eq 'ARK Server Manager Auto-Start' -or
            $_.TaskName -eq 'ARK Server Auto-Backup' -or
            $_.TaskName -like 'ARK Server Auto-Backup - *'
        })
        foreach ($t in $tasks) {
            [void]$taskNamesToRemove.Add([string]$t.TaskName)
        }
    } catch {
        Write-Host "  [WARN] Get-ScheduledTask error: $($_.Exception.Message)" -ForegroundColor Yellow
    }
    foreach ($tn in @('ARK Server Manager Auto-Start', 'ARK Server Auto-Backup')) {
        [void]$taskNamesToRemove.Add($tn)
    }

    foreach ($tn in $taskNamesToRemove) {
        $exists = $false
        try { $exists = ($null -ne (Get-ScheduledTask -TaskName $tn -ErrorAction SilentlyContinue)) } catch { $exists = $false }
        if (-not $exists) { continue }
        try {
            Unregister-ScheduledTask -TaskName $tn -Confirm:$false -ErrorAction Stop
            Write-Host "  - Removed task: $tn"
            $removedTasks++
        } catch {
            $null = & schtasks.exe /Delete /TN "$tn" /F 2>&1
            if ($LASTEXITCODE -eq 0) {
                Write-Host "  - Removed task (schtasks): $tn"
                $removedTasks++
            } else {
                Write-Host "  [WARN] Failed to remove task: $tn" -ForegroundColor Yellow
                $hadErrors = $true
            }
        }
    }
    if ($removedTasks -eq 0) {
        Write-Host "  - No matching Scheduled Tasks found."
    }

    # 3. Remove Windows Firewall Rules
    Write-Host "[3/5] Removing Windows Firewall rules..." -ForegroundColor Cyan
    $removedRules = 0
    $explicitRules = @(
        'ARK Server - Game UDP (7777-7778)',
        'ARK Server - Steam Query UDP (27015)',
        'ARK Server - RCON TCP (27020)',
        'ARK Server - Tailscale Direct UDP (41641)'
    )
    $ruleNames = [System.Collections.Generic.HashSet[string]]::new([System.StringComparer]::OrdinalIgnoreCase)
    try {
        foreach ($r in @(Get-NetFirewallRule -DisplayName 'ARK Server*' -ErrorAction SilentlyContinue)) {
            if ($r.DisplayName) { [void]$ruleNames.Add([string]$r.DisplayName) }
        }
    } catch {
        Write-Host "  [WARN] Get-NetFirewallRule error: $($_.Exception.Message)" -ForegroundColor Yellow
    }
    foreach ($rn in $explicitRules) { [void]$ruleNames.Add($rn) }

    foreach ($rn in $ruleNames) {
        $matching = $null
        try { $matching = Get-NetFirewallRule -DisplayName $rn -ErrorAction SilentlyContinue } catch { $matching = $null }
        if (-not $matching) { continue }
        try {
            $matching | Remove-NetFirewallRule -ErrorAction Stop
            Write-Host "  - Removed firewall rule: $rn"
            $removedRules++
        } catch {
            Write-Host "  [WARN] Failed to remove firewall rule: $rn ($($_.Exception.Message))" -ForegroundColor Yellow
            $hadErrors = $true
        }
    }
    if ($removedRules -eq 0) {
        Write-Host "  - No matching Firewall rules found."
    }

    # 4. Remove Shortcuts
    Write-Host "[4/5] Removing shortcuts..." -ForegroundColor Cyan
    $removedShortcuts = 0
    foreach ($lnk in @(
        (Join-Path $env:USERPROFILE 'Desktop\ARK Server Manager.lnk'),
        (Join-Path $env:APPDATA 'Microsoft\Windows\Start Menu\Programs\ARK Server Manager.lnk')
    )) {
        if (Test-Path -LiteralPath $lnk) {
            try {
                Remove-Item -LiteralPath $lnk -Force -ErrorAction Stop
                Write-Host "  - Removed shortcut: $lnk"
                $removedShortcuts++
            } catch {
                Write-Host "  [WARN] Failed to remove shortcut: $lnk" -ForegroundColor Yellow
            }
        }
    }
    if ($removedShortcuts -eq 0) {
        Write-Host "  - No shortcuts found."
    }
}

# 5. Unlink NTFS junctions safely, then delete files
Write-Host "[5/5] Unlinking NTFS junctions and deleting files..." -ForegroundColor Cyan
$isProtected = Test-IsProtectedFolder -DirPath $normRoot

if ($isProtected) {
    Write-Host "  [INFO] Install path is a protected/shared directory; removing only ARK Manager items." -ForegroundColor Yellow
    $knownItems = @(
        'profiles', 'clusters', 'mods-store', 'server', 'steamcmd', 'backups',
        'manager', 'scripts', 'templates', 'vercel-portal',
        'ARK-Manager.bat', 'install.ps1', 'README.md', '.gitignore',
        'steamcmd.zip', 'config.bat'
    )
    foreach ($itemName in $knownItems) {
        $target = Join-Path $normRoot $itemName
        if (-not (Test-Path -LiteralPath $target)) { continue }
        try {
            $item = Get-Item -LiteralPath $target -Force -ErrorAction SilentlyContinue
            if ($item -and $item.PSIsContainer) {
                if (Test-IsReparsePointLocal -Path $target) {
                    [System.IO.Directory]::Delete($target, $false)
                } else {
                    [void](Remove-AllJunctionsSafe -BaseDir $target)
                    Remove-DirectoryLongPathSafe -TargetPath $target
                }
            } else {
                Clear-ReadOnlyRecursive -TargetPath $target
                Remove-Item -LiteralPath $target -Force -ErrorAction Stop
            }
            Write-Host "  - Removed: $itemName"
        } catch {
            Write-Host "  [WARN] Failed to remove $itemName : $($_.Exception.Message)" -ForegroundColor Yellow
            $hadErrors = $true
        }
    }
    if ($hadErrors) { exit 1 }
    exit 10
}

try {
    $unlinkedCount = Remove-AllJunctionsSafe -BaseDir $normRoot
    if ($unlinkedCount -gt 0) {
        Write-Host "  - Safely unlinked $unlinkedCount NTFS junction(s)."
    }
} catch {
    Write-Host "  [ERROR] $($_.Exception.Message)" -ForegroundColor Red
    exit 1
}

foreach ($child in @(Get-ChildItem -LiteralPath $normRoot -Force -ErrorAction SilentlyContinue)) {
    if ($normSelf -and ([System.IO.Path]::GetFullPath($child.FullName) -ieq $normSelf)) {
        continue
    }
    try {
        if ($child.PSIsContainer -and (Test-IsReparsePointLocal -Path $child.FullName)) {
            [System.IO.Directory]::Delete($child.FullName, $false)
        } elseif ($child.PSIsContainer) {
            Remove-DirectoryLongPathSafe -TargetPath $child.FullName
        } else {
            Clear-ReadOnlyRecursive -TargetPath $child.FullName
            Remove-Item -LiteralPath $child.FullName -Force -ErrorAction Stop
        }
        Write-Host "  - Removed: $($child.Name)"
    } catch {
        Write-Host "  [WARN] Failed to remove $($child.Name): $($_.Exception.Message)" -ForegroundColor Yellow
        $hadErrors = $true
    }
}

if ($hadErrors) { exit 1 }
exit 0

