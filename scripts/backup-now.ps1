param(
    [string]$ProfileId = "",
    [switch]$OnlyIfRunning,
    [string]$RetentionPolicy = "smart",
    [int]$KeepTodayCount = 0,
    [int]$KeepPerDay = 1,
    [int]$KeepDays = 7,
    [int]$KeepPerWeek = 1,
    [int]$KeepWeeks = 4,
    [int]$KeepCount = 12,
    [switch]$LocalAllocEnabled,
    [int]$LocalAllocPercent = 10,
    [switch]$NoRconSave
)

$ErrorActionPreference = 'Stop'
Add-Type -AssemblyName System.IO.Compression.FileSystem

$ScriptDir = Split-Path -Parent $MyInvocation.MyCommand.Path
$RootDir   = Split-Path -Parent $ScriptDir
$ProfilesScript = Join-Path $ScriptDir "profiles.ps1"
. $ProfilesScript

if ([string]::IsNullOrWhiteSpace($ProfileId)) {
    $ProfileId = Get-ActiveProfileId -RootDir $RootDir
} else {
    [void](Initialize-ProfilesIfNeeded -RootDir $RootDir)
}

$p = Get-ProfilePaths -RootDir $RootDir -ProfileId $ProfileId
$meta = Read-ProfileMeta -RootDir $RootDir -ProfileId $p.ProfileId
$ConfigBat = $p.ConfigBat
$ConfigDir = $p.ConfigDir
$SavesDir  = $p.SavesDir
$BackupDir = $p.BackupsDir
$LogFile   = Join-Path $BackupDir "backup.log"

if (-not (Test-Path -LiteralPath $BackupDir)) {
    New-Item -ItemType Directory -Force -Path $BackupDir | Out-Null
}

# Load profile backup-settings.json defaults for any retention parameter not explicitly supplied
if (Test-Path -LiteralPath $p.BackupSettings) {
    try {
        $bsRaw = ([System.IO.File]::ReadAllText($p.BackupSettings, [System.Text.Encoding]::UTF8)) -replace "^\uFEFF", ""
        $bsObj = $bsRaw | ConvertFrom-Json
        if (-not $PSBoundParameters.ContainsKey("RetentionPolicy") -and $null -ne $bsObj.PSObject.Properties["retentionPolicy"]) {
            $rp = ([string]$bsObj.retentionPolicy).Trim().ToLowerInvariant()
            if (@("smart", "count", "tiered") -contains $rp) { $RetentionPolicy = $rp }
        }
        if (-not $PSBoundParameters.ContainsKey("KeepTodayCount") -and $null -ne $bsObj.PSObject.Properties["keepTodayCount"]) {
            $ktc = [int]$bsObj.keepTodayCount
            if ($ktc -ge 0 -and $ktc -le 100) { $KeepTodayCount = $ktc }
        }
        if (-not $PSBoundParameters.ContainsKey("KeepPerDay") -and $null -ne $bsObj.PSObject.Properties["keepPerDay"]) {
            $kpd = [int]$bsObj.keepPerDay
            if ($kpd -ge 1 -and $kpd -le 24) { $KeepPerDay = $kpd }
        }
        if (-not $PSBoundParameters.ContainsKey("KeepDays") -and $null -ne $bsObj.PSObject.Properties["keepDays"]) {
            $kd = [int]$bsObj.keepDays
            if ($kd -ge 1 -and $kd -le 90) { $KeepDays = $kd }
        }
        if (-not $PSBoundParameters.ContainsKey("KeepPerWeek") -and $null -ne $bsObj.PSObject.Properties["keepPerWeek"]) {
            $kpw = [int]$bsObj.keepPerWeek
            if ($kpw -ge 1 -and $kpw -le 10) { $KeepPerWeek = $kpw }
        }
        if (-not $PSBoundParameters.ContainsKey("KeepWeeks") -and $null -ne $bsObj.PSObject.Properties["keepWeeks"]) {
            $kw = [int]$bsObj.keepWeeks
            if ($kw -ge 0 -and $kw -le 52) { $KeepWeeks = $kw }
        }
        if (-not $PSBoundParameters.ContainsKey("KeepCount") -and $null -ne $bsObj.PSObject.Properties["keepCount"]) {
            $kc = [int]$bsObj.keepCount
            if ($kc -ge 0 -and $kc -le 500) { $KeepCount = $kc }
        }
        if (-not $PSBoundParameters.ContainsKey("LocalAllocEnabled")) {
            if ($null -ne $bsObj.PSObject.Properties["localAllocEnabled"]) {
                $LocalAllocEnabled = [bool]$bsObj.localAllocEnabled
            }
            else {
                $LocalAllocEnabled = $true
            }
        }
        if (-not $PSBoundParameters.ContainsKey("LocalAllocPercent") -and $null -ne $bsObj.PSObject.Properties["localAllocPercent"]) {
            $lap = [int]$bsObj.localAllocPercent
            if ($lap -ge 1 -and $lap -le 90) { $LocalAllocPercent = $lap }
        }
    } catch { }
}

function Write-BackupLog {
    param([string]$Message)
    $line = "[{0}] [{1}] {2}" -f (Get-Date -Format "yyyy-MM-dd HH:mm:ss"), $p.ProfileId, $Message
    Add-Content -Path $LogFile -Value $line -Encoding UTF8
}

$RconSource = @'
using System;
using System.IO;
using System.Net.Sockets;
using System.Text;

public class ArkBackupRcon
{
    private static byte[] BuildPacket(int requestId, int packetType, string body)
    {
        byte[] bodyBytes = Encoding.UTF8.GetBytes(body ?? string.Empty);
        int length = 4 + 4 + bodyBytes.Length + 2;
        byte[] packet = new byte[4 + length];
        Buffer.BlockCopy(BitConverter.GetBytes(length), 0, packet, 0, 4);
        Buffer.BlockCopy(BitConverter.GetBytes(requestId), 0, packet, 4, 4);
        Buffer.BlockCopy(BitConverter.GetBytes(packetType), 0, packet, 8, 4);
        if (bodyBytes.Length > 0) Buffer.BlockCopy(bodyBytes, 0, packet, 12, bodyBytes.Length);
        packet[12 + bodyBytes.Length] = 0;
        packet[13 + bodyBytes.Length] = 0;
        return packet;
    }

    private static bool ReadExact(NetworkStream stream, byte[] buffer, int count)
    {
        int offset = 0;
        while (offset < count)
        {
            int read = stream.Read(buffer, offset, count - offset);
            if (read <= 0) return false;
            offset += read;
        }
        return true;
    }

    private static bool ReadPacket(NetworkStream stream, out int requestId, out int packetType)
    {
        requestId = 0; packetType = 0;
        byte[] lenBuf = new byte[4];
        if (!ReadExact(stream, lenBuf, 4)) return false;
        int length = BitConverter.ToInt32(lenBuf, 0);
        if (length < 10 || length > 1048576) return false;
        byte[] payload = new byte[length];
        if (!ReadExact(stream, payload, length)) return false;
        requestId = BitConverter.ToInt32(payload, 0);
        packetType = BitConverter.ToInt32(payload, 4);
        return true;
    }

    public static void SendCommand(string host, int port, string password, string command)
    {
        TcpClient client = new TcpClient();
        try
        {
            IAsyncResult ar = client.BeginConnect(host, port, null, null);
            if (!ar.AsyncWaitHandle.WaitOne(TimeSpan.FromSeconds(3))) throw new TimeoutException("RCON connect timeout");
            client.EndConnect(ar);
            client.ReceiveTimeout = 3000;
            client.SendTimeout = 3000;
            using (NetworkStream stream = client.GetStream())
            {
                byte[] auth = BuildPacket(1, 3, password);
                stream.Write(auth, 0, auth.Length);
                int id = 0, type = 0;
                if (!ReadPacket(stream, out id, out type)) return;
                if (type == 0) { if (!ReadPacket(stream, out id, out type)) return; }
                if (id == -1) return;
                byte[] cmd = BuildPacket(2, 2, command);
                stream.Write(cmd, 0, cmd.Length);
                ReadPacket(stream, out id, out type);
            }
        }
        finally { client.Close(); }
    }

    public static void SendSaveWorld(string host, int port, string password)
    {
        SendCommand(host, port, password, "SaveWorld");
    }

    public static void SendBroadcast(string host, int port, string password, string message)
    {
        if (string.IsNullOrWhiteSpace(message)) return;
        SendCommand(host, port, password, "Broadcast " + message);
    }
}
'@

$serverProc = Get-ProfileServerProcess -RootDir $RootDir -ProfileId $p.ProfileId
if ($OnlyIfRunning -and -not $serverProc) {
    Write-BackupLog "Skipped (server not running)"
    Write-ManagerActivityLog -RootDir $RootDir -Category "backups" -Level "info" -ProfileId $p.ProfileId -Action "Scheduled Backup Skipped" -Detail "Server not running (OnlyIfRunning enabled)."
    exit 0
}

$autoBroadcastEnabled = $true
$autoDelayEnabled = $true
$autoDelaySeconds = 5
$autoBackupBroadcastMsg = "Creating world backup in {delay}s (brief lag possible)!"
if (Test-Path -LiteralPath $p.AutoSettings) {
    try {
        $asRaw = ([System.IO.File]::ReadAllText($p.AutoSettings, [System.Text.Encoding]::UTF8)) -replace "^\uFEFF", ""
        $asObj = $asRaw | ConvertFrom-Json
        if ($null -ne $asObj.PSObject.Properties["actionBroadcastEnabled"]) { $autoBroadcastEnabled = [bool]$asObj.actionBroadcastEnabled }
        if ($null -ne $asObj.PSObject.Properties["actionDelayEnabled"]) { $autoDelayEnabled = [bool]$asObj.actionDelayEnabled }
        if ($null -ne $asObj.PSObject.Properties["actionDelaySeconds"]) {
            $ds = [int]$asObj.actionDelaySeconds
            if ($ds -lt 1) { $ds = 1 }
            if ($ds -gt 120) { $ds = 120 }
            $autoDelaySeconds = $ds
        }
        if ($null -ne $asObj.PSObject.Properties["actionBroadcastMessages"] -and $null -ne $asObj.actionBroadcastMessages -and $null -ne $asObj.actionBroadcastMessages.PSObject.Properties["backup"]) {
            $bm = ([string]$asObj.actionBroadcastMessages.backup).Trim()
            if (-not [string]::IsNullOrWhiteSpace($bm)) { $autoBackupBroadcastMsg = $bm }
        }
        elseif ($null -ne $asObj.PSObject.Properties["actionBroadcastTemplate"] -and -not [string]::IsNullOrWhiteSpace([string]$asObj.actionBroadcastTemplate)) {
            $autoBackupBroadcastMsg = ([string]$asObj.actionBroadcastTemplate).Trim()
        }
    } catch { }
}

$rconNote = ""
$rconReadyForPost = $false
$rconPortVal = 0
$rconPassVal = ""
if ($serverProc -and -not $NoRconSave -and (Test-Path -LiteralPath $ConfigBat)) {
    try {
        $cfgMap = Read-ProfileConfigBatMap -ConfigBatPath $ConfigBat
        if ($cfgMap["ENABLE_RCON"] -ieq "true" -and $cfgMap["RCON_PORT"] -match '^\d+$') {
            $rconPortVal = [int]$cfgMap["RCON_PORT"]
            $rconPassVal = [string]$cfgMap["ADMIN_PASSWORD"]
            if (-not ("ArkBackupRcon" -as [type])) {
                Add-Type -TypeDefinition $RconSource -Language CSharp
            }
            $rconReadyForPost = $true
            $delaySec = if ($autoDelayEnabled) { $autoDelaySeconds } else { 0 }
            $actLabel = "Creating scheduled world backup (brief lag possible)"
            if ($autoBroadcastEnabled) {
                $warnMsg = if ($delaySec -gt 0) {
                    $autoBackupBroadcastMsg.Replace("{action}", $actLabel).Replace("{delay}", [string]$delaySec)
                } elseif ($autoBackupBroadcastMsg -match '\{delay\}') {
                    ($autoBackupBroadcastMsg -replace '(?i)\s+in\s+\{delay\}\s*(s|sec|secs|seconds)?\b', ' now').Replace("{delay}", "0").Replace("{action}", $actLabel)
                } else {
                    $autoBackupBroadcastMsg.Replace("{action}", $actLabel)
                }
                try { [ArkBackupRcon]::SendBroadcast("127.0.0.1", $rconPortVal, $rconPassVal, $warnMsg) } catch { }
            }
            if ($delaySec -gt 0) {
                if ($autoBroadcastEnabled -and $delaySec -ge 15) {
                    Start-Sleep -Seconds ($delaySec - 5)
                    try { [ArkBackupRcon]::SendBroadcast("127.0.0.1", $rconPortVal, $rconPassVal, "$actLabel in 5s!") } catch { }
                    Start-Sleep -Seconds 5
                } else {
                    Start-Sleep -Seconds $delaySec
                }
            }
            [ArkBackupRcon]::SendSaveWorld("127.0.0.1", $rconPortVal, $rconPassVal)
            Start-Sleep -Seconds 2
            $rconNote = " (RCON SaveWorld sent)"
        }
    } catch {
        $rconNote = " (RCON SaveWorld skipped: $($_.Exception.Message))"
    }
}

$stamp    = Get-Date -Format "yyyyMMdd-HHmmss"
$zipName  = "ark-backup-$stamp.zip"
$zipPath  = Join-Path $BackupDir $zipName
$stageDir = Join-Path $BackupDir "_stage_$stamp"

try {
    New-Item -ItemType Directory -Force -Path $stageDir | Out-Null
    if (Test-Path -LiteralPath $ConfigDir) { Copy-Item -Path $ConfigDir -Destination (Join-Path $stageDir "WindowsServerConfig") -Recurse -Force }
    if (Test-Path -LiteralPath $SavesDir) { Copy-Item -Path $SavesDir -Destination (Join-Path $stageDir "SavedArks") -Recurse -Force }
    foreach ($pair in @(
        @{ Src = $p.ConfigBat; Dst = "config.bat" },
        @{ Src = $p.LaunchJson; Dst = "launch-options.json" },
        @{ Src = $p.ProfileJson; Dst = "profile.json" },
        @{ Src = $p.BackupSettings; Dst = "backup-settings.json" },
        @{ Src = $p.AutoSettings; Dst = "automation-settings.json" },
        @{ Src = $p.PortalSync; Dst = "portal-sync.json" }
    )) {
        if (Test-Path -LiteralPath $pair.Src) { Copy-Item -LiteralPath $pair.Src -Destination (Join-Path $stageDir $pair.Dst) -Force }
    }
    $listsDir = Join-Path $stageDir "PlayerLists"
    New-Item -ItemType Directory -Force -Path $listsDir | Out-Null
    foreach ($lf in @(
        @{ Src = $p.BanListSaved; Dst = "Saved_BanList.txt" },
        @{ Src = $p.BanListBin; Dst = "Bin_BanList.txt" },
        @{ Src = $p.WhitelistPath; Dst = "PlayersExclusiveJoinList.txt" },
        @{ Src = $p.AdminListPath; Dst = "AllowedCheaterAccountIDs.txt" }
    )) {
        if (Test-Path -LiteralPath $lf.Src) { Copy-Item -LiteralPath $lf.Src -Destination (Join-Path $listsDir $lf.Dst) -Force }
    }
    if (Test-Path -LiteralPath $zipPath) { Remove-Item -LiteralPath $zipPath -Force }
    [System.IO.Compression.ZipFile]::CreateFromDirectory($stageDir, $zipPath, [System.IO.Compression.CompressionLevel]::Optimal, $false)

    $info = Get-Item -LiteralPath $zipPath
    $sizeMB = [math]::Round($info.Length / 1MB, 2)

    $pruned = 0
    [int64]$maxBudgetBytes = 0
    if ($LocalAllocEnabled -and $LocalAllocPercent -gt 0) {
        try {
            $localBudget = Get-LocalStorageBudgetInfo -RootDir $RootDir -ProfileId $p.ProfileId -AllocPercent $LocalAllocPercent
            if ($localBudget -and $localBudget.budgetBytes -gt 0) {
                $maxBudgetBytes = [int64]$localBudget.budgetBytes
            }
        } catch { }
    }
    $localBackups = @(Get-ChildItem -LiteralPath $BackupDir -Filter "ark-backup-*.zip" -File)
    $toPrune = @(Select-BackupsToPrune -Items $localBackups -Policy $RetentionPolicy -KeepTodayCount $KeepTodayCount -KeepPerDay $KeepPerDay -DailyDays $KeepDays -KeepPerWeek $KeepPerWeek -KeepWeeks $KeepWeeks -KeepCount $KeepCount -MaxBudgetBytes $maxBudgetBytes)
    foreach ($f in $toPrune) {
        Remove-Item -LiteralPath $f.FullName -Force -ErrorAction SilentlyContinue
        $pruned++
    }

    if ($LocalAllocEnabled -and $maxBudgetBytes -gt 0) {
        try {
            $remZips = @(Get-ChildItem -LiteralPath $BackupDir -Filter "*.zip" -File -ErrorAction SilentlyContinue)
            [int64]$remBytes = 0
            foreach ($rz in $remZips) { $remBytes += [int64]$rz.Length }
            [int64]$avgB = if ($remZips.Count -gt 0) { [int64][math]::Round([double]$remBytes / [double]$remZips.Count) } else { [int64]$info.Length }
            $lwList = @(Get-StorageBudgetWarnings -Label "Local" -UsedBytes $remBytes -BudgetBytes $maxBudgetBytes -AvgBackupBytes $avgB -AllocPercent $LocalAllocPercent -Enabled $true)
            foreach ($w in $lwList) {
                Write-BackupLog ("WARNING: " + $w.message)
                Write-ManagerActivityLog -RootDir $RootDir -Category "backups" -Level "warn" -ProfileId $p.ProfileId -Action "Backup Storage Warning" -Detail $w.message
            }
        } catch { }
    }

    $pruneNote = if ($pruned -gt 0) { " | pruned $pruned old" } else { "" }
    Write-BackupLog "Created $zipName ($sizeMB MB)$rconNote$pruneNote"
    if ($rconReadyForPost -and $autoBroadcastEnabled) {
        try { [ArkBackupRcon]::SendBroadcast("127.0.0.1", $rconPortVal, $rconPassVal, "Scheduled world backup complete!") } catch { }
    }

    # Optional BYO Cloud Storage sync (per-profile backupMode: local | cloud | both; excludes 15-min ARK autosaves)
    $backupMode = if ($meta.backupMode -and @("local", "cloud", "both") -contains ([string]$meta.backupMode).ToLowerInvariant()) {
        ([string]$meta.backupMode).ToLowerInvariant()
    }
    elseif ($meta.cloudAutoSync) {
        "both"
    }
    else {
        "local"
    }

    $cloudNote = ""
    $hadCloudErr = $false
    if ($backupMode -ne "local") {
        $cloudScript = Join-Path $ScriptDir "cloud-storage.ps1"
        if (Test-Path -LiteralPath $cloudScript) {
            try {
                . $cloudScript
                $cloudCfg = Read-CloudStorageConfig -RootDir $RootDir
                if ($cloudCfg.enabled) {
                    $upRes = Upload-CloudProfileBackupZip -RootDir $RootDir -Config $cloudCfg -ProfileId $p.ProfileId -LocalZipPath $zipPath
                    if ($backupMode -eq "cloud" -and $upRes -and $upRes.ok) {
                        Remove-Item -LiteralPath $zipPath -Force -ErrorAction SilentlyContinue
                        Write-BackupLog ("Cloud-only mode: uploaded & removed local zip (" + $upRes.message + ")")
                        $cloudNote = " | cloud-only upload OK"
                    }
                    elseif ($upRes -and $upRes.ok) {
                        Write-BackupLog ("Cloud sync OK: " + $upRes.message)
                        $cloudNote = " | cloud sync OK"
                    }
                    else {
                        $hadCloudErr = $true
                        Write-BackupLog ("Cloud sync WARN: " + $upRes.error)
                        $cloudNote = " | cloud sync failed: " + $upRes.error
                    }
                }
                else {
                    Write-BackupLog "Cloud sync skipped (global cloud storage disabled; local backup preserved)"
                    $cloudNote = " | cloud disabled (local kept)"
                }
            }
            catch {
                $hadCloudErr = $true
                Write-BackupLog ("Cloud sync ERROR (local backup preserved): " + $_.Exception.Message)
                $cloudNote = " | cloud error: " + $_.Exception.Message
            }
        }
    }
    Write-ManagerActivityLog -RootDir $RootDir -Category "backups" -Level $(if ($hadCloudErr) { "warn" } else { "ok" }) -ProfileId $p.ProfileId -Action "Scheduled Backup" -Detail "Created $zipName ($sizeMB MB)$rconNote$pruneNote$cloudNote"
} catch {
    Write-BackupLog "ERROR: $($_.Exception.Message)"
    Write-ManagerActivityLog -RootDir $RootDir -Category "backups" -Level "error" -ProfileId $p.ProfileId -Action "Scheduled Backup Failed" -Detail $_.Exception.Message
    exit 1
} finally {
    if (Test-Path -LiteralPath $stageDir) {
        Remove-Item -LiteralPath $stageDir -Recurse -Force -ErrorAction SilentlyContinue
    }
}
