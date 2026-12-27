param(
    [switch]$OnlyIfRunning,
    [int]$KeepCount = 12,
    [switch]$NoRconSave
)

$ErrorActionPreference = 'Stop'
Add-Type -AssemblyName System.IO.Compression.FileSystem

$ScriptDir = Split-Path -Parent $MyInvocation.MyCommand.Path
$RootDir   = Split-Path -Parent $ScriptDir
$ConfigBat = Join-Path $ScriptDir "config.bat"
$ServerDir = Join-Path $RootDir "server"
$SavedDir  = Join-Path $ServerDir "ShooterGame\Saved"
$ConfigDir = Join-Path $SavedDir "Config\WindowsServer"
$SavesDir  = Join-Path $SavedDir "SavedArks"
$BackupDir = Join-Path $RootDir "backups"
$LogFile   = Join-Path $BackupDir "backup.log"

if (-not (Test-Path $BackupDir)) {
    New-Item -ItemType Directory -Force -Path $BackupDir | Out-Null
}

function Write-BackupLog {
    param([string]$Message)
    $line = "[{0}] {1}" -f (Get-Date -Format "yyyy-MM-dd HH:mm:ss"), $Message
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
        if (bodyBytes.Length > 0)
        {
            Buffer.BlockCopy(bodyBytes, 0, packet, 12, bodyBytes.Length);
        }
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
        requestId = 0;
        packetType = 0;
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

    public static void SendSaveWorld(string host, int port, string password)
    {
        TcpClient client = new TcpClient();
        try
        {
            IAsyncResult ar = client.BeginConnect(host, port, null, null);
            if (!ar.AsyncWaitHandle.WaitOne(TimeSpan.FromSeconds(3)))
            {
                throw new TimeoutException("RCON connect timeout");
            }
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
                byte[] cmd = BuildPacket(2, 2, "SaveWorld");
                stream.Write(cmd, 0, cmd.Length);
                ReadPacket(stream, out id, out type);
            }
        }
        finally
        {
            client.Close();
        }
    }
}
'@

$serverProc = Get-Process -Name "ShooterGameServer" -ErrorAction SilentlyContinue
if ($OnlyIfRunning -and -not $serverProc) {
    Write-BackupLog "Skipped (server not running)"
    exit 0
}

# Try a quick RCON SaveWorld before snapshotting if the server is running
$rconNote = ""
if ($serverProc -and -not $NoRconSave -and (Test-Path $ConfigBat)) {
    try {
        $cfgLines = Get-Content -Path $ConfigBat -ErrorAction SilentlyContinue
        $enableRcon = ""
        $rconPort = ""
        $adminPass = ""
        foreach ($l in $cfgLines) {
            if ($l -match '^\s*set\s+"ENABLE_RCON=(.*)"\s*$') { $enableRcon = $Matches[1].Trim() }
            if ($l -match '^\s*set\s+"RCON_PORT=(.*)"\s*$') { $rconPort = $Matches[1].Trim() }
            if ($l -match '^\s*set\s+"ADMIN_PASSWORD=(.*)"\s*$') { $adminPass = $Matches[1] }
        }
        if ($enableRcon -ieq "true" -and $rconPort -match '^\d+$') {
            if (-not ("ArkBackupRcon" -as [type])) {
                Add-Type -TypeDefinition $RconSource -Language CSharp
            }
            [ArkBackupRcon]::SendSaveWorld("127.0.0.1", [int]$rconPort, $adminPass)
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
    if (Test-Path $ConfigDir) {
        Copy-Item -Path $ConfigDir -Destination (Join-Path $stageDir "WindowsServerConfig") -Recurse -Force
    }
    if (Test-Path $SavesDir) {
        Copy-Item -Path $SavesDir -Destination (Join-Path $stageDir "SavedArks") -Recurse -Force
    }
    if (Test-Path $ConfigBat) {
        Copy-Item -Path $ConfigBat -Destination (Join-Path $stageDir "config.bat") -Force
    }
    if (Test-Path $zipPath) { Remove-Item -Path $zipPath -Force }
    [System.IO.Compression.ZipFile]::CreateFromDirectory($stageDir, $zipPath, [System.IO.Compression.CompressionLevel]::Optimal, $false)

    $info = Get-Item $zipPath
    $sizeMB = [math]::Round($info.Length / 1MB, 2)

    $pruned = 0
    if ($KeepCount -gt 0) {
        $old = @(Get-ChildItem -Path $BackupDir -Filter "ark-backup-*.zip" -File | Sort-Object LastWriteTime -Descending | Select-Object -Skip $KeepCount)
        foreach ($f in $old) {
            Remove-Item -Path $f.FullName -Force -ErrorAction SilentlyContinue
            $pruned++
        }
    }

    $pruneNote = if ($pruned -gt 0) { " | pruned $pruned old" } else { "" }
    Write-BackupLog "Created $zipName ($sizeMB MB)$rconNote$pruneNote"
} catch {
    Write-BackupLog "ERROR: $($_.Exception.Message)"
    exit 1
} finally {
    if (Test-Path $stageDir) {
        Remove-Item -Path $stageDir -Recurse -Force -ErrorAction SilentlyContinue
    }
}

