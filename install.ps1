# ARK Server Manager - One-Line PowerShell Installer
# Usage:
#   irm https://raw.githubusercontent.com/GuLp-St/ArkManager/main/install.ps1 | iex
#
# Optional environment overrides:
#   $env:ARK_MANAGER_REPO        (default: GuLp-St/ArkManager)
#   $env:ARK_MANAGER_BRANCH      (default: main)
#   $env:ARK_MANAGER_DIR         (skip folder prompt)
#   $env:ARK_MANAGER_NO_SHORTCUT ("1" or "true" to skip Desktop shortcut prompt)
#   $env:ARK_MANAGER_NO_LAUNCH   ("1" or "true" to skip launch prompt)
#   $env:ARK_MANAGER_KEEP_OPEN   ("1" or "true" to keep PowerShell open when done)

function Install-ArkManager {
    $ErrorActionPreference = 'Stop'
    [Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12
    Add-Type -AssemblyName System.IO.Compression.FileSystem

    $repo = if (-not [string]::IsNullOrWhiteSpace($env:ARK_MANAGER_REPO)) { $env:ARK_MANAGER_REPO.Trim() } else { "GuLp-St/ArkManager" }
    $branch = if (-not [string]::IsNullOrWhiteSpace($env:ARK_MANAGER_BRANCH)) { $env:ARK_MANAGER_BRANCH.Trim() } else { "main" }
    $skipShortcut = ($env:ARK_MANAGER_NO_SHORTCUT -match '^(1|true|yes)$')
    $skipLaunch = ($env:ARK_MANAGER_NO_LAUNCH -match '^(1|true|yes)$')
    $keepOpen = ($env:ARK_MANAGER_KEEP_OPEN -match '^(1|true|yes)$')
    $utf8NoBom = New-Object System.Text.UTF8Encoding($false)

    $skipFileNames = @(
        "config.bat",
        "launch-options.json",
        "cloud-storage.json",
        "manager-state.json",
        "portal-sync.json",
        "remote-control.json",
        "mod-profiles.json",
        "backup-settings.json",
        "automation-settings.json",
        "last-update-check.json",
        "manager-update-cache.json",
        "last-self-update.json",
        "version.json",
        "_dryrun_check.bat"
    )

    function Test-ShouldSkipOverlayFile {
        param([string]$FileName)
        $lower = $FileName.ToLowerInvariant()
        if ($skipFileNames -contains $lower) { return $true }
        if ($lower.EndsWith(".bak") -or $lower.EndsWith(".log")) { return $true }
        return $false
    }

    function Copy-OverlayDirectory {
        param([string]$SourceDir, [string]$DestDir)
        if (-not (Test-Path -LiteralPath $DestDir)) {
            New-Item -ItemType Directory -Force -Path $DestDir | Out-Null
        }
        foreach ($item in @(Get-ChildItem -LiteralPath $SourceDir -Force)) {
            $target = Join-Path $DestDir $item.Name
            if ($item.PSIsContainer) {
                if ($item.Name -in @("node_modules", ".vercel", ".git", "profiles", "clusters", "mods-store", "server", "backups", "steamcmd")) {
                    continue
                }
                Copy-OverlayDirectory -SourceDir $item.FullName -DestDir $target
            }
            else {
                if (Test-ShouldSkipOverlayFile -FileName $item.Name) {
                    continue
                }
                Copy-Item -LiteralPath $item.FullName -Destination $target -Force
            }
        }
    }

    Write-Host ""
    Write-Host "==================================================================" -ForegroundColor Cyan
    Write-Host "  ARK Server Manager - One-Line Installer" -ForegroundColor Cyan
    Write-Host "  Source: https://github.com/$repo ($branch)" -ForegroundColor DarkGray
    Write-Host "==================================================================" -ForegroundColor Cyan
    Write-Host ""

    function Resolve-ArkInstallDir {
        param(
            [string]$RawPath,
            [bool]$AlwaysAppendSubfolder = $true
        )
        $norm = [System.IO.Path]::GetFullPath($RawPath.Trim().Trim('"').Trim("'")).TrimEnd('\')
        if ($norm -match '^[A-Za-z]:$') {
            return "$norm\ArkManager"
        }
        $hasExisting = (Test-Path -LiteralPath ([System.IO.Path]::Combine($norm, "ARK-Manager.bat"))) -or
                       (Test-Path -LiteralPath ([System.IO.Path]::Combine($norm, "server\ShooterGame\Binaries\Win64\ShooterGameServer.exe"))) -or
                       (Test-Path -LiteralPath ([System.IO.Path]::Combine($norm, "profiles"))) -or
                       (Test-Path -LiteralPath ([System.IO.Path]::Combine($norm, "mods-store")))
        if ($hasExisting) {
            return $norm
        }
        if ($AlwaysAppendSubfolder) {
            $leaf = [System.IO.Path]::GetFileName($norm)
            if ($leaf -ine "ArkManager") {
                return ([System.IO.Path]::Combine($norm, "ArkManager"))
            }
            return $norm
        }
        $protected = @(
            $env:USERPROFILE,
            [Environment]::GetFolderPath('Desktop'),
            [Environment]::GetFolderPath('MyDocuments'),
            ([System.IO.Path]::Combine($env:USERPROFILE, 'Downloads'))
        ) | Where-Object { -not [string]::IsNullOrWhiteSpace($_) } | ForEach-Object { [System.IO.Path]::GetFullPath($_).TrimEnd('\') }
        foreach ($p in $protected) {
            if ($norm -ieq $p) {
                return ([System.IO.Path]::Combine($norm, "ArkManager"))
            }
        }
        return $norm
    }

    $defaultDir = "C:\ArkManager"
    $installDir = ""

    if (-not [string]::IsNullOrWhiteSpace($env:ARK_MANAGER_DIR)) {
        $installDir = Resolve-ArkInstallDir -RawPath $env:ARK_MANAGER_DIR -AlwaysAppendSubfolder $false
        Write-Host "[INFO] Using target directory from ARK_MANAGER_DIR: $installDir" -ForegroundColor Gray
    }
    else {
        while ([string]::IsNullOrWhiteSpace($installDir)) {
            Write-Host "Where should ARK Server Manager be installed?" -ForegroundColor White
            Write-Host "  An 'ArkManager' folder will be created inside the path you enter." -ForegroundColor Gray
            Write-Host "  Leave empty and press Enter to use: $defaultDir" -ForegroundColor Gray
            $entered = Read-Host "Install location (leave empty for $defaultDir)"
            if ([string]::IsNullOrWhiteSpace($entered)) {
                $installDir = $defaultDir
            }
            else {
                $installDir = $entered.Trim().Trim('"').Trim("'")
            }

            try {
                $installDir = Resolve-ArkInstallDir -RawPath $installDir -AlwaysAppendSubfolder $true
            }
            catch {
                Write-Host "[WARN] Invalid path: $installDir. Please try again." -ForegroundColor Yellow
                $installDir = ""
                continue
            }

            Write-Host "[INFO] Target install folder: $installDir" -ForegroundColor Gray

            # Check free disk space on the target drive
            try {
                $driveRoot = [System.IO.Path]::GetPathRoot($installDir)
                $di = [System.IO.DriveInfo]::new($driveRoot)
                $freeGB = [math]::Round($di.AvailableFreeSpace / 1GB, 1)
                Write-Host "[INFO] Drive $driveRoot has $freeGB GB free." -ForegroundColor Gray
                if ($freeGB -lt 45) {
                    Write-Host "[WARN] ARK Dedicated Server needs ~35-45 GB free space (less than 45 GB available on $driveRoot)." -ForegroundColor Yellow
                    $ans = Read-Host "Continue installing to '$installDir' anyway? [y/N]"
                    if ($ans -notmatch '^(y|yes)$') {
                        $installDir = ""
                        continue
                    }
                }
            }
            catch {
                Write-Host "[WARN] Could not check free disk space for '$installDir'." -ForegroundColor Yellow
            }
        }
    }

    $installDir = [System.IO.Path]::GetFullPath($installDir).TrimEnd('\')

    $existingSrvExe = [System.IO.Path]::Combine($installDir, "server\ShooterGame\Binaries\Win64\ShooterGameServer.exe")
    if (Test-Path -LiteralPath $existingSrvExe) {
        Write-Host "[INFO] Detected existing ARK Dedicated Server at $installDir\server - preserving all server files." -ForegroundColor Green
    }

    # Warn/confirm if an existing installation is detected
    $launcherPath = Join-Path $installDir "ARK-Manager.bat"
    if (Test-Path -LiteralPath $launcherPath) {
        Write-Host ""
        Write-Host "[INFO] Existing ARK Server Manager installation detected at:" -ForegroundColor Yellow
        Write-Host "       $installDir" -ForegroundColor Yellow
        Write-Host "       Updating/repairing will preserve profiles/, server/, steamcmd/, backups/, clusters/, and configs." -ForegroundColor Gray
        $updAns = Read-Host "Update/repair existing installation in place? [Y/n]"
        if ($updAns -match '^(n|no)$') {
            Write-Host "[INFO] Installation canceled." -ForegroundColor Gray
            return
        }
    }

    if (-not (Test-Path -LiteralPath $installDir)) {
        New-Item -ItemType Directory -Force -Path $installDir | Out-Null
    }

    # Best-effort fetch latest commit SHA from GitHub API
    $remoteSha = $null
    $apiUrl = "https://api.github.com/repos/$repo/commits/$branch"
    try {
        $headers = @{ "User-Agent" = "ArkManager-Installer"; "Accept" = "application/vnd.github+json" }
        $commitInfo = Invoke-RestMethod -Uri $apiUrl -Headers $headers -TimeoutSec 12
        if ($commitInfo -and $commitInfo.sha) {
            $remoteSha = [string]$commitInfo.sha
        }
    }
    catch {
        Write-Host "[INFO] Could not query commit SHA (non-fatal). Continuing download..." -ForegroundColor DarkGray
    }

    $zipUrl = "https://github.com/$repo/archive/refs/heads/$branch.zip"
    $tempDir = Join-Path ([System.IO.Path]::GetTempPath()) ("arkmanager-install-" + [Guid]::NewGuid().ToString("N"))
    $zipFile = Join-Path $tempDir "arkmanager.zip"
    $extractDir = Join-Path $tempDir "extract"

    try {
        New-Item -ItemType Directory -Force -Path $extractDir | Out-Null
        Write-Host "[INFO] Downloading $zipUrl ..." -ForegroundColor Cyan
        Invoke-WebRequest -Uri $zipUrl -Headers @{ "User-Agent" = "ArkManager-Installer" } -OutFile $zipFile -TimeoutSec 120 -UseBasicParsing

        Write-Host "[INFO] Extracting files..." -ForegroundColor Cyan
        [System.IO.Compression.ZipFile]::ExtractToDirectory($zipFile, $extractDir)

        $topDirs = @(Get-ChildItem -LiteralPath $extractDir -Directory)
        if ($topDirs.Count -lt 1) {
            throw "Downloaded archive did not contain a root folder."
        }
        $srcRoot = $topDirs[0].FullName

        Write-Host "[INFO] Installing to $installDir ..." -ForegroundColor Cyan
        foreach ($fileName in @("ARK-Manager.bat", "Uninstaller.bat", "install.ps1", "README.md", ".gitignore")) {
            $srcFile = Join-Path $srcRoot $fileName
            if (Test-Path -LiteralPath $srcFile) {
                Copy-Item -LiteralPath $srcFile -Destination (Join-Path $installDir $fileName) -Force
            }
        }
        foreach ($dirName in @("manager", "scripts", "templates", "vercel-portal")) {
            $srcSub = Join-Path $srcRoot $dirName
            if (Test-Path -LiteralPath $srcSub) {
                Copy-OverlayDirectory -SourceDir $srcSub -DestDir (Join-Path $installDir $dirName)
            }
        }

        if ($remoteSha) {
            $versionPath = Join-Path $installDir "manager\version.json"
            $versionObj = @{
                sha       = $remoteSha
                repo      = $repo
                branch    = $branch
                method    = "zip"
                updatedAt = (Get-Date).ToString("o")
            }
            $versionDir = Split-Path -Parent $versionPath
            if ($versionDir -and -not (Test-Path -LiteralPath $versionDir)) {
                New-Item -ItemType Directory -Force -Path $versionDir | Out-Null
            }
            [System.IO.File]::WriteAllText($versionPath, (($versionObj | ConvertTo-Json -Depth 4) + "`r`n"), $utf8NoBom)
        }
    }
    finally {
        if (Test-Path -LiteralPath $tempDir) {
            Remove-Item -LiteralPath $tempDir -Recurse -Force -ErrorAction SilentlyContinue
        }
    }

    $shortSha = if ($remoteSha -and $remoteSha.Length -ge 7) { $remoteSha.Substring(0, 7) } else { "" }
    $verLabel = if ($shortSha) { " ($shortSha)" } else { "" }

    # Optional Desktop shortcut
    $shortcutCreated = $false
    if (-not $skipShortcut) {
        $scAns = Read-Host "Create Desktop shortcut (ARK Server Manager)? [Y/n]"
        if ($scAns -notmatch '^(n|no)$') {
            try {
                $desktopDir = [Environment]::GetFolderPath('Desktop')
                $lnkPath = Join-Path $desktopDir "ARK Server Manager.lnk"
                $wsh = New-Object -ComObject WScript.Shell
                $sc = $wsh.CreateShortcut($lnkPath)
                $sc.TargetPath = Join-Path $installDir "ARK-Manager.bat"
                $sc.WorkingDirectory = $installDir
                $sc.Description = "Launch ARK Server Manager"
                $icoPath = Join-Path $installDir "manager\favicon.ico"
                if (Test-Path -LiteralPath $icoPath) {
                    $sc.IconLocation = "$icoPath,0"
                }
                $sc.Save()
                $shortcutCreated = $true
            }
            catch {
                Write-Host "[WARN] Could not create Desktop shortcut: $($_.Exception.Message)" -ForegroundColor Yellow
            }
        }
    }

    Write-Host ""
    Write-Host "==================================================================" -ForegroundColor Green
    Write-Host "  [OK] ARK Server Manager installed successfully$verLabel!" -ForegroundColor Green
    Write-Host "==================================================================" -ForegroundColor Green
    Write-Host "  Folder      : $installDir"
    Write-Host "  Launcher    : $(Join-Path $installDir 'ARK-Manager.bat')"
    Write-Host "  Uninstaller : $(Join-Path $installDir 'Uninstaller.bat')"
    if ($shortcutCreated) {
        Write-Host "  Shortcut    : Desktop\ARK Server Manager.lnk"
    }
    Write-Host ""

    if (-not $skipLaunch) {
        $launchAns = Read-Host "Launch ARK Server Manager now? [Y/n]"
        if ($launchAns -notmatch '^(n|no)$') {
            $bat = Join-Path $installDir "ARK-Manager.bat"
            if (Test-Path -LiteralPath $bat) {
                Start-Process -FilePath $bat -WorkingDirectory $installDir
            }
        }
    }

    if (-not $keepOpen) {
        Write-Host "[INFO] Done! Closing window in 2 seconds..." -ForegroundColor Gray
        Start-Sleep -Seconds 2
        exit 0
    }
}

Install-ArkManager

