param(
    [string]$Repo = "GuLp-St/ArkManager",
    [string]$Branch = "main",
    [int]$WaitPid = 0,
    [switch]$Relaunch,
    [switch]$DryRun
)

$ErrorActionPreference = 'Stop'
[Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
Add-Type -AssemblyName System.IO.Compression.FileSystem

$RootDir = Split-Path -Parent $PSScriptRoot
$ManagerDir = Join-Path $RootDir "manager"
$ServerScript = Join-Path $ManagerDir "server.ps1"
$VersionPath = Join-Path $ManagerDir "version.json"
$ResultPath = Join-Path $ManagerDir "last-self-update.json"
$UpdateCacheFile = Join-Path $ManagerDir "manager-update-cache.json"
$LogPath = Join-Path $ManagerDir "last-self-update.log"
$Utf8NoBom = New-Object System.Text.UTF8Encoding($false)

function Write-UpdaterLog {
    param([string]$Message)
    try {
        $line = "[{0}] {1}" -f (Get-Date -Format "yyyy-MM-dd HH:mm:ss"), $Message
        Add-Content -LiteralPath $LogPath -Value $line -Encoding UTF8
    }
    catch { }
}

function Invoke-GitCommand {
    param([string[]]$GitArgs)
    $prevPref = $ErrorActionPreference
    $ErrorActionPreference = 'Continue'
    try {
        $out = (& git -C $RootDir @GitArgs 2>&1 | Out-String).Trim()
        $code = $LASTEXITCODE
        return @{ exitCode = $code; output = $out }
    }
    finally {
        $ErrorActionPreference = $prevPref
    }
}

function Write-Utf8NoBom {
    param([string]$Path, [string]$Content)
    $parent = Split-Path -Parent $Path
    if ($parent -and -not (Test-Path -LiteralPath $parent)) {
        New-Item -ItemType Directory -Force -Path $parent | Out-Null
    }
    [System.IO.File]::WriteAllText($Path, $Content, $Utf8NoBom)
}

function Write-ResultJson {
    param([hashtable]$Data)
    Write-Utf8NoBom -Path $ResultPath -Content (($Data | ConvertTo-Json -Depth 5) + "`r`n")
}

function Write-VersionJson {
    param([string]$Sha, [string]$RepoName, [string]$BranchName, [string]$Method)
    $v = @{
        sha       = $Sha
        repo      = $RepoName
        branch    = $BranchName
        method    = $Method
        updatedAt = (Get-Date).ToString("o")
    }
    Write-Utf8NoBom -Path $VersionPath -Content (($v | ConvertTo-Json -Depth 4) + "`r`n")
}

$SkipFileNames = @(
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
    if ($SkipFileNames -contains $lower) { return $true }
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
            if ($item.Name -in @("node_modules", ".vercel", ".git", "profiles", "clusters", "server", "backups", "steamcmd")) {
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

$gitCmd = Get-Command git -ErrorAction SilentlyContinue
$hasGitRepo = (Test-Path -LiteralPath (Join-Path $RootDir ".git")) -and ($null -ne $gitCmd)

if (-not $DryRun -and $WaitPid -gt 0) {
    $elapsedMs = 0
    while ($elapsedMs -lt 8000) {
        $waitProc = Get-Process -Id $WaitPid -ErrorAction SilentlyContinue
        if (-not $waitProc) { break }
        Start-Sleep -Milliseconds 250
        $elapsedMs += 250
    }
    Start-Sleep -Milliseconds 300
}

$result = @{
    ok        = $false
    method    = if ($hasGitRepo) { "git" } else { "zip" }
    repo      = $Repo
    branch    = $Branch
    prevSha   = $null
    newSha    = $null
    message   = ""
    error     = $null
    updatedAt = (Get-Date).ToString("o")
}

try {
    if ($hasGitRepo) {
        $prevSha = (& git -C $RootDir rev-parse HEAD 2>$null | Out-String).Trim()
        $result.prevSha = $prevSha

        if ($DryRun) {
            $dryOut = @{
                ok         = $true
                dryRun     = $true
                method     = "git"
                repo       = $Repo
                branch     = $Branch
                currentSha = $prevSha
            }
            Write-Output ($dryOut | ConvertTo-Json -Compress)
            exit 0
        }

        Write-Host "[ArkManager Updater] Fetching origin/$Branch via git..." -ForegroundColor Cyan
        Write-UpdaterLog "Fetching origin/$Branch via git..."
        $fetchRes = Invoke-GitCommand -GitArgs @("fetch", "origin", $Branch)
        Write-UpdaterLog ("git fetch exit=" + $fetchRes.exitCode + " out=" + $fetchRes.output)
        if ($fetchRes.exitCode -ne 0) {
            $result.error = "git fetch failed: $($fetchRes.output)"
            $result.message = "Update failed during git fetch."
        }
        else {
            Write-Host "[ArkManager Updater] Applying fast-forward pull..." -ForegroundColor Cyan
            Write-UpdaterLog "Applying git pull --ff-only origin $Branch..."
            $pullRes = Invoke-GitCommand -GitArgs @("pull", "--ff-only", "origin", $Branch)
            Write-UpdaterLog ("git pull exit=" + $pullRes.exitCode + " out=" + $pullRes.output)
            if ($pullRes.exitCode -eq 0) {
                $newSha = (Invoke-GitCommand -GitArgs @("rev-parse", "HEAD")).output
                $result.ok = $true
                $result.newSha = $newSha
                $result.message = if ($newSha -eq $prevSha) {
                    "Already up to date ($(if ($newSha.Length -ge 7) { $newSha.Substring(0, 7) } else { $newSha }))."
                }
                else {
                    "Updated ArkManager to $(if ($newSha.Length -ge 7) { $newSha.Substring(0, 7) } else { $newSha }) via git!"
                }
                Write-VersionJson -Sha $newSha -RepoName $Repo -BranchName $Branch -Method "git"
            }
            else {
                $result.error = "git pull --ff-only failed (you may have local uncommitted edits or a diverged branch): $($pullRes.output)"
                $result.message = "Update failed: resolve local git changes and try again."
            }
        }
    }
    else {
        $headers = @{ "User-Agent" = "ArkManager-Updater"; "Accept" = "application/vnd.github+json" }
        $apiUrl = "https://api.github.com/repos/$Repo/commits/$Branch"
        $remoteSha = $null
        try {
            $commitInfo = Invoke-RestMethod -Uri $apiUrl -Headers $headers -TimeoutSec 12
            if ($commitInfo -and $commitInfo.sha) { $remoteSha = [string]$commitInfo.sha }
        }
        catch {
            if ($DryRun) {
                $dryErr = @{ ok = $false; dryRun = $true; method = "zip"; repo = $Repo; branch = $Branch; error = $_.Exception.Message }
                Write-Output ($dryErr | ConvertTo-Json -Compress)
                exit 1
            }
            throw
        }

        if ($DryRun) {
            $dryOut = @{
                ok        = $true
                dryRun    = $true
                method    = "zip"
                repo      = $Repo
                branch    = $Branch
                remoteSha = $remoteSha
            }
            Write-Output ($dryOut | ConvertTo-Json -Compress)
            exit 0
        }

        if (Test-Path -LiteralPath $VersionPath) {
            try {
                $vRaw = ([System.IO.File]::ReadAllText($VersionPath, [System.Text.Encoding]::UTF8)) -replace "^\uFEFF", ""
                $vObj = $vRaw | ConvertFrom-Json
                if ($vObj -and $vObj.sha) { $result.prevSha = [string]$vObj.sha }
            }
            catch { }
        }

        $zipUrl = "https://github.com/$Repo/archive/refs/heads/$Branch.zip"
        $tempDir = Join-Path ([System.IO.Path]::GetTempPath()) ("arkmanager-upd-" + [Guid]::NewGuid().ToString("N"))
        $zipFile = Join-Path $tempDir "update.zip"
        $extractDir = Join-Path $tempDir "extract"
        try {
            New-Item -ItemType Directory -Force -Path $extractDir | Out-Null
            Write-Host "[ArkManager Updater] Downloading $zipUrl..." -ForegroundColor Cyan
            Invoke-WebRequest -Uri $zipUrl -Headers @{ "User-Agent" = "ArkManager-Updater" } -OutFile $zipFile -TimeoutSec 60 -UseBasicParsing
            [System.IO.Compression.ZipFile]::ExtractToDirectory($zipFile, $extractDir)

            $topDirs = @(Get-ChildItem -LiteralPath $extractDir -Directory)
            if ($topDirs.Count -lt 1) {
                throw "Downloaded update archive did not contain an extracted root folder."
            }
            $srcRoot = $topDirs[0].FullName

            foreach ($fileName in @("ARK-Manager.bat", "Uninstaller.bat", "install.ps1", "README.md", ".gitignore")) {
                $srcFile = Join-Path $srcRoot $fileName
                if (Test-Path -LiteralPath $srcFile) {
                    Copy-Item -LiteralPath $srcFile -Destination (Join-Path $RootDir $fileName) -Force
                }
            }
            foreach ($dirName in @("manager", "scripts", "templates", "vercel-portal")) {
                $srcSub = Join-Path $srcRoot $dirName
                if (Test-Path -LiteralPath $srcSub) {
                    Copy-OverlayDirectory -SourceDir $srcSub -DestDir (Join-Path $RootDir $dirName)
                }
            }

            $result.ok = $true
            $result.newSha = $remoteSha
            $short = if ($remoteSha -and $remoteSha.Length -ge 7) { $remoteSha.Substring(0, 7) } else { $remoteSha }
            $result.message = "Updated ArkManager to $short via ZIP overlay!"
            if ($remoteSha) {
                Write-VersionJson -Sha $remoteSha -RepoName $Repo -BranchName $Branch -Method "zip"
            }
        }
        finally {
            if (Test-Path -LiteralPath $tempDir) {
                Remove-Item -LiteralPath $tempDir -Recurse -Force -ErrorAction SilentlyContinue
            }
        }
    }
}
catch {
    $result.ok = $false
    $result.error = $_.Exception.Message
    $result.message = "ArkManager self-update failed."
}

if (-not $DryRun) {
    $result.updatedAt = (Get-Date).ToString("o")
    Write-ResultJson -Data $result
    if ($result.ok) {
        if (Test-Path -LiteralPath $UpdateCacheFile) {
            Remove-Item -LiteralPath $UpdateCacheFile -Force -ErrorAction SilentlyContinue
        }
        Write-UpdaterLog ("OK: " + $result.message)
        Write-Host ("[ArkManager Updater] " + $result.message) -ForegroundColor Green
    }
    else {
        Write-UpdaterLog ("ERROR: " + $result.error)
        Write-Host ("[ArkManager Updater] ERROR: " + $result.error) -ForegroundColor Red
    }

    if ($Relaunch -and (Test-Path -LiteralPath $ServerScript)) {
        Write-UpdaterLog "Relaunching manager/server.ps1..."
        Write-Host "[ArkManager Updater] Relaunching Manager UI (ARK servers remain untouched)..." -ForegroundColor Cyan
        Start-Process -FilePath "powershell.exe" -ArgumentList @("-NoProfile", "-ExecutionPolicy", "Bypass", "-File", ('"' + $ServerScript + '"')) -WorkingDirectory $RootDir
    }
}
