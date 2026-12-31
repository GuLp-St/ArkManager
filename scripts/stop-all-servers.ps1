param(
    [int]$WaitSeconds = 20
)

$ErrorActionPreference = 'Stop'

$ScriptDir = Split-Path -Parent $MyInvocation.MyCommand.Path
$RootDir   = Split-Path -Parent $ScriptDir
$ProfilesScript = Join-Path $ScriptDir "profiles.ps1"
. $ProfilesScript

$RconStopAllSource = @'
using System;
using System.Net.Sockets;
using System.Text;

public class ArkStopAllRcon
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

    public static void Send(string host, int port, string password, string command)
    {
        using (TcpClient client = new TcpClient())
        {
            IAsyncResult ar = client.BeginConnect(host, port, null, null);
            if (!ar.AsyncWaitHandle.WaitOne(3000)) throw new TimeoutException("RCON connect timeout");
            client.EndConnect(ar);
            client.ReceiveTimeout = 5000;
            client.SendTimeout = 5000;
            using (NetworkStream stream = client.GetStream())
            {
                byte[] auth = BuildPacket(1, 3, password);
                stream.Write(auth, 0, auth.Length);
                byte[] lenBuf = new byte[4];
                if (!ReadExact(stream, lenBuf, 4)) return;
                int len = BitConverter.ToInt32(lenBuf, 0);
                if (len < 10 || len > 1048576) return;
                byte[] payload = new byte[len];
                if (!ReadExact(stream, payload, len)) return;

                byte[] cmd = BuildPacket(2, 2, command);
                stream.Write(cmd, 0, cmd.Length);
                if (!ReadExact(stream, lenBuf, 4)) return;
                len = BitConverter.ToInt32(lenBuf, 0);
                if (len >= 10 && len <= 1048576)
                {
                    byte[] resp = new byte[len];
                    ReadExact(stream, resp, len);
                }
            }
        }
    }
}
'@

if (-not ("ArkStopAllRcon" -as [type])) {
    Add-Type -TypeDefinition $RconStopAllSource | Out-Null
}

$profileIds = @(Get-LocalProfileIds -RootDir $RootDir)
if ($profileIds.Count -eq 0) {
    Write-Host "[STOP-ALL] No server profiles found." -ForegroundColor Gray
    exit 0
}

$signaled = [System.Collections.Generic.List[string]]::new()
$skippedNoRcon = [System.Collections.Generic.List[string]]::new()

foreach ($profId in $profileIds) {
    $proc = Get-ProfileServerProcess -RootDir $RootDir -ProfileId $profId
    if (-not $proc) { continue }
    $p = Get-ProfilePaths -RootDir $RootDir -ProfileId $profId
    $cfg = Read-ProfileConfigBatMap -ConfigBatPath $p.ConfigBat
    [void](Write-ProfileMeta -RootDir $RootDir -ProfileId $profId -Meta @{ expectedRunning = $false })

    if ($cfg["ENABLE_RCON"] -ieq "true" -and $cfg["RCON_PORT"] -match '^\d+$') {
        $rp = [int]$cfg["RCON_PORT"]
        $pw = [string]$cfg["ADMIN_PASSWORD"]
        Write-Host "[STOP-ALL] Saving & stopping '$profId' (PID $($proc.Id)) via RCON..." -ForegroundColor Cyan
        try {
            [ArkStopAllRcon]::Send("127.0.0.1", $rp, $pw, "Broadcast Server shutting down - saving world!")
            [ArkStopAllRcon]::Send("127.0.0.1", $rp, $pw, "SaveWorld")
            Start-Sleep -Seconds 2
            [ArkStopAllRcon]::Send("127.0.0.1", $rp, $pw, "DoExit")
            $signaled.Add($profId)
        } catch {
            Write-Host "[WARN] Failed RCON stop for '$profId': $($_.Exception.Message)" -ForegroundColor Yellow
            $skippedNoRcon.Add($profId)
        }
    } else {
        Write-Host "[WARN] Profile '$profId' (PID $($proc.Id)) has RCON disabled - stop manually or via Force Stop." -ForegroundColor Yellow
        $skippedNoRcon.Add($profId)
    }
}

if ($signaled.Count -eq 0 -and $skippedNoRcon.Count -eq 0) {
    Write-Host "[STOP-ALL] No running ARK server profiles found." -ForegroundColor Green
    exit 0
}

if ($signaled.Count -gt 0 -and $WaitSeconds -gt 0) {
    Write-Host "[STOP-ALL] Waiting up to ${WaitSeconds}s for graceful exit..." -ForegroundColor Gray
    $deadline = (Get-Date).AddSeconds($WaitSeconds)
    while ((Get-Date) -lt $deadline) {
        $stillAlive = @($signaled | Where-Object { $null -ne (Get-ProfileServerProcess -RootDir $RootDir -ProfileId $_) })
        if ($stillAlive.Count -eq 0) { break }
        Start-Sleep -Seconds 1
    }
    $remaining = @($signaled | Where-Object { $null -ne (Get-ProfileServerProcess -RootDir $RootDir -ProfileId $_) })
    if ($remaining.Count -eq 0) {
        Write-Host ("[OK] Gracefully saved & stopped {0} server(s): {1}" -f $signaled.Count, ($signaled -join ", ")) -ForegroundColor Green
    } else {
        Write-Host ("[WARN] Still shutting down after ${WaitSeconds}s: {0}" -f ($remaining -join ", ")) -ForegroundColor Yellow
    }
}

if ($skippedNoRcon.Count -gt 0) {
    Write-Host ("[WARN] Skipped (RCON disabled/unreachable): {0}" -f ($skippedNoRcon -join ", ")) -ForegroundColor Yellow
}
exit 0
