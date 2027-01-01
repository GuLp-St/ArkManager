# ArkManager Network Diagnostics, Tailscale & Port-Forward Verification Helpers
# Dot-sourced by manager/server.ps1.

function Get-TailscaleDiagnostics {
    $res = @{
        installed      = (Test-Path $TailscaleExe)
        self           = $null
        peers          = @()
        firewall41641  = $false
        engineTuned    = $false
        serverPriority = $null
    }
    $fw = Get-NetFirewallRule -DisplayName "ARK Server - Tailscale Direct UDP (41641)" -ErrorAction SilentlyContinue
    if ($fw -and $fw.Enabled -eq "True") { $res.firewall41641 = $true }
    if (Test-Path $EnginePath) {
        $engText = [System.IO.File]::ReadAllText($EnginePath, [System.Text.Encoding]::UTF8)
        if ($engText -match 'MaxClientRate=100000') { $res.engineTuned = $true }
    }
    $proc = Get-CurrentServerProc
    if ($proc) { $res.serverPriority = [string]$proc.PriorityClass }

    if ($res.installed) {
        try {
            $raw = & $TailscaleExe status --json 2>$null
            if ($LASTEXITCODE -eq 0 -and $raw) {
                $j = ($raw -join "`n") | ConvertFrom-Json
                if ($j.Self) {
                    $res.self = @{
                        hostName = [string]$j.Self.HostName
                        ip       = if ($j.Self.TailscaleIPs) { [string]$j.Self.TailscaleIPs[0] } else { $null }
                        online   = [bool]$j.Self.Online
                    }
                }
                $plist = [System.Collections.Generic.List[object]]::new()
                if ($j.Peer) {
                    foreach ($prop in $j.Peer.PSObject.Properties) {
                        $v = $prop.Value
                        $cur = [string]$v.CurAddr
                        $plist.Add(@{
                                hostName = [string]$v.HostName
                                ip       = if ($v.TailscaleIPs) { [string]$v.TailscaleIPs[0] } else { "" }
                                online   = [bool]$v.Online
                                active   = [bool]$v.Active
                                direct   = (-not [string]::IsNullOrWhiteSpace($cur))
                                curAddr  = $cur
                                relay    = [string]$v.Relay
                                os       = [string]$v.OS
                            })
                    }
                }
                $res.peers = @($plist)
            }
        }
        catch { }
    }
    return $res
}

function Get-TailscaleIp {
    if (-not (Test-Path $TailscaleExe)) { return $null }
    try {
        $out = & $TailscaleExe ip -4 2>$null
        if ($LASTEXITCODE -eq 0 -and $out) {
            $ip = ($out | Select-Object -First 1).Trim()
            if ($ip -match '^\d+\.\d+\.\d+\.\d+$') { return $ip }
        }
    }
    catch { }
    return $null
}

function Get-LocalIp {
    try {
        return (Get-NetIPConfiguration | Where-Object { $_.IPv4DefaultGateway -ne $null } | Select-Object -First 1).IPv4Address.IPAddress
    }
    catch { return $null }
}

function Get-PublicIpv4 {
    $now = Get-Date
    if ($script:CachedPublicIp -and (($now - $script:CachedPublicIpAt).TotalMinutes -lt 60)) {
        return $script:CachedPublicIp
    }
    try {
        $resp = (Invoke-RestMethod -Uri "https://api.ipify.org" -TimeoutSec 4).ToString().Trim()
        if ($resp -match '^\d{1,3}(\.\d{1,3}){3}$') {
            $script:CachedPublicIp = $resp
            $script:CachedPublicIpAt = $now
            return $resp
        }
    }
    catch { }
    return $null
}

function Get-VpnOverlayIp {
    try {
        $addrs = Get-NetIPAddress -AddressFamily IPv4 -ErrorAction SilentlyContinue | Where-Object { $_.AddressState -eq "Preferred" -and $_.IPAddress -ne "127.0.0.1" }
        foreach ($a in $addrs) {
            $ip = [string]$a.IPAddress
            $alias = [string]$a.InterfaceAlias
            if ($ip -match '^26\.' -or $alias -match 'Radmin') {
                return @{ ip = $ip; label = "Radmin VPN" }
            }
            if ($ip -match '^25\.' -or $alias -match 'Hamachi') {
                return @{ ip = $ip; label = "Hamachi VPN" }
            }
            if ($alias -match 'ZeroTier') {
                return @{ ip = $ip; label = "ZeroTier VPN" }
            }
        }
    }
    catch { }
    return $null
}

function Get-AllowedInboundFirewallPorts {
    param([switch]$ForceRefresh)
    $now = Get-Date
    if (-not $ForceRefresh -and $null -ne $script:CachedFwPorts -and (($now - $script:CachedFwPortsAt).TotalSeconds -lt 60)) {
        return ,$script:CachedFwPorts
    }
    $entries = [System.Collections.Generic.List[object]]::new()
    try {
        $rules = @(Get-NetFirewallRule -DisplayName "*ARK*" -ErrorAction SilentlyContinue | Where-Object { $_.Direction -eq "Inbound" -and $_.Action -eq "Allow" -and $_.Enabled -eq "True" })
        foreach ($r in $rules) {
            $pf = $r | Get-NetFirewallPortFilter -ErrorAction SilentlyContinue
            if (-not $pf) { continue }
            $entries.Add(@{ protocol = [string]$pf.Protocol; localPort = [string]$pf.LocalPort })
        }
        $script:CachedFwPorts = @($entries)
        $script:CachedFwPortsAt = $now
    }
    catch { return $null }
    return ,$script:CachedFwPorts
}

function Test-FirewallPortCovered {
    param([int]$Port, [string]$Protocol = "UDP")
    $entries = Get-AllowedInboundFirewallPorts
    if ($null -eq $entries) { return $null }
    foreach ($e in $entries) {
        if ($e.protocol -ine $Protocol) { continue }
        $lp = [string]$e.localPort
        if ($lp -eq "Any") { return $true }
        foreach ($tok in @($lp -split ',')) {
            $t = $tok.Trim()
            if ($t -match '^(\d+)-(\d+)$') {
                if ($Port -ge [int]$Matches[1] -and $Port -le [int]$Matches[2]) { return $true }
            }
            elseif ($t -match '^\d+$' -and [int]$t -eq $Port) {
                return $true
            }
        }
    }
    return $false
}

function Test-PortListening {
    param([int]$Port, [string]$Protocol = "UDP")
    try {
        if ($Protocol -ieq "TCP") {
            return ($null -ne (Get-NetTCPConnection -LocalPort $Port -State Listen -ErrorAction SilentlyContinue | Select-Object -First 1))
        }
        return ($null -ne (Get-NetUDPEndpoint -LocalPort $Port -ErrorAction SilentlyContinue | Select-Object -First 1))
    }
    catch { return $null }
}

function Get-AllVpnAdapters {
    $list = [System.Collections.Generic.List[object]]::new()
    $tsIp = Get-TailscaleIp
    if ($tsIp) {
        $list.Add(@{ kind = "tailscale"; label = "Tailscale"; ip = $tsIp })
    }
    try {
        $addrs = Get-NetIPAddress -AddressFamily IPv4 -ErrorAction SilentlyContinue | Where-Object { $_.AddressState -eq "Preferred" -and $_.IPAddress -ne "127.0.0.1" }
        foreach ($a in $addrs) {
            $ip = [string]$a.IPAddress
            $alias = [string]$a.InterfaceAlias
            if ($ip -eq $tsIp) { continue }
            if ($alias -match 'ZeroTier') {
                $list.Add(@{ kind = "zerotier"; label = "ZeroTier"; ip = $ip })
            }
            elseif ($ip -match '^26\.' -or $alias -match 'Radmin') {
                $list.Add(@{ kind = "radmin"; label = "Radmin VPN"; ip = $ip })
            }
            elseif ($ip -match '^25\.' -or $alias -match 'Hamachi') {
                $list.Add(@{ kind = "hamachi"; label = "Hamachi"; ip = $ip })
            }
        }
    }
    catch { }
    return @($list)
}

function Test-A2SInfoQuery {
    param(
        [string]$Ip,
        [int]$Port,
        [int]$TimeoutMs = 2000
    )
    if ([string]::IsNullOrWhiteSpace($Ip) -or $Port -le 0) {
        return @{ ok = $false; addr = "" }
    }
    $udp = $null
    try {
        $udp = New-Object System.Net.Sockets.UdpClient
        $udp.Client.ReceiveTimeout = $TimeoutMs
        $udp.Client.SendTimeout = $TimeoutMs
        $basePayload = [byte[]](0xFF, 0xFF, 0xFF, 0xFF, 0x54) + [System.Text.Encoding]::ASCII.GetBytes("Source Engine Query") + [byte[]](0x00)
        [void]$udp.Send($basePayload, $basePayload.Length, $Ip, $Port)
        $ep = New-Object System.Net.IPEndPoint([System.Net.IPAddress]::Any, 0)
        $resp = $udp.Receive([ref]$ep)
        if ($resp -and $resp.Length -ge 5 -and $resp[0] -eq 0xFF -and $resp[1] -eq 0xFF -and $resp[2] -eq 0xFF -and $resp[3] -eq 0xFF) {
            if ($resp[4] -eq 0x41 -and $resp.Length -ge 9) {
                $chalPayload = $basePayload + [byte[]]@($resp[5], $resp[6], $resp[7], $resp[8])
                [void]$udp.Send($chalPayload, $chalPayload.Length, $Ip, $Port)
                try {
                    $resp2 = $udp.Receive([ref]$ep)
                    if ($resp2 -and $resp2.Length -ge 5 -and $resp2[4] -eq 0x49) {
                        return @{ ok = $true; addr = "${Ip}:${Port}" }
                    }
                }
                catch { }
                return @{ ok = $true; addr = "${Ip}:${Port}" }
            }
            if ($resp[4] -eq 0x49 -or $resp[4] -eq 0x41) {
                return @{ ok = $true; addr = "${Ip}:${Port}" }
            }
        }
    }
    catch { }
    finally {
        if ($null -ne $udp) { try { $udp.Close(); $udp.Dispose() } catch { } }
    }
    return @{ ok = $false; addr = "" }
}

function Test-SteamMasterReachable {
    param(
        [string]$PublicIp,
        [int]$QueryPort,
        [int]$GamePort,
        [switch]$ForceFresh
    )
    if ([string]::IsNullOrWhiteSpace($PublicIp)) {
        return @{ reachable = $false; matchedAddr = ""; serverCount = 0; via = ""; rateLimited = $false; error = "No public IP" }
    }
    $key = "$PublicIp|$QueryPort|$GamePort"
    $now = Get-Date
    if ($script:SteamMasterCache.ContainsKey($key)) {
        $entry = $script:SteamMasterCache[$key]
        $age = ($now - $entry.at).TotalSeconds
        if ((-not $ForceFresh -and $age -lt 75) -or ([bool]$entry.result.reachable -and $age -lt 65)) {
            return $entry.result
        }
    }

    # Always check Steam's external Master Server API first (true outside-in check;
    # host-to-self UDP A2S can falsely pass via NAT loopback on Azure NSG / router firewalls)
    if ($script:SteamMasterLastCallByIp.ContainsKey($PublicIp)) {
        $sinceLast = ($now - $script:SteamMasterLastCallByIp[$PublicIp]).TotalSeconds
        if ($sinceLast -lt 65) {
            if ($script:SteamMasterCache.ContainsKey($key)) {
                return $script:SteamMasterCache[$key].result
            }
            return @{ reachable = $false; matchedAddr = ""; serverCount = 0; via = "steam"; rateLimited = $true; error = "Steam Master API allows 1 check per minute - wait a moment and click Re-Verify" }
        }
    }

    $result = @{ reachable = $false; matchedAddr = ""; serverCount = 0; via = "steam"; rateLimited = $false; error = $null }
    try {
        $script:SteamMasterLastCallByIp[$PublicIp] = $now
        $url = "https://api.steampowered.com/ISteamApps/GetServersAtAddress/v1/?addr=" + [System.Uri]::EscapeDataString($PublicIp)
        $resp = Invoke-RestMethod -Uri $url -TimeoutSec 5
        if ($resp -and $resp.response -and ($null -ne $resp.response.PSObject.Properties["success"]) -and ($resp.response.success -eq $false)) {
            $result.rateLimited = $true
            $result.error = if ($resp.response.message) { [string]$resp.response.message } else { "Steam Master API rate-limited (1/min)" }
            return $result
        }
        $servers = @()
        if ($resp -and $resp.response -and $resp.response.servers) {
            $servers = @($resp.response.servers)
        }
        $result.serverCount = $servers.Count
        foreach ($srv in $servers) {
            $sAddr = if ($srv.addr) { [string]$srv.addr } else { "" }
            $sGamePort = if ($null -ne $srv.gameport) { [int]$srv.gameport } else { -1 }
            $sAppId = if ($null -ne $srv.appid) { [int]$srv.appid } else { -1 }
            if ($sAddr.EndsWith(":$QueryPort") -or $sGamePort -eq $GamePort -or ($sAppId -eq 346110 -and $sAddr.EndsWith(":$QueryPort"))) {
                $result.reachable = $true
                $result.matchedAddr = $sAddr
                break
            }
        }
    }
    catch {
        $result.error = $_.Exception.Message
    }
    $script:SteamMasterCache[$key] = @{ at = $now; result = $result }
    return $result
}

function Get-NetworkDiagnostics {
    param(
        [string]$ProfileId = "",
        [switch]$ForceFresh
    )
    $targetId = if ([string]::IsNullOrWhiteSpace($ProfileId)) { $script:CurrentProfileId } else { $ProfileId }
    $p = Get-ProfilePaths -RootDir $RootDir -ProfileId $targetId
    $meta = Read-ProfileMeta -RootDir $RootDir -ProfileId $p.ProfileId
    $cfg = Read-ProfileConfigBatMap -ConfigBatPath $p.ConfigBat

    $gPort = if ($cfg["GAME_PORT"] -match '^\d+$') { [int]$cfg["GAME_PORT"] } else { 7777 }
    $gPort2 = $gPort + 1
    $qPort = if ($cfg["QUERY_PORT"] -match '^\d+$') { [int]$cfg["QUERY_PORT"] } else { 27015 }
    $rconEnabled = ($cfg["ENABLE_RCON"] -ieq "true")
    $rPort = if ($cfg["RCON_PORT"] -match '^\d+$') { [int]$cfg["RCON_PORT"] } else { 27020 }

    $configuredMode = if ($meta.networkMode) { ([string]$meta.networkMode).ToLowerInvariant() } else { "auto" }
    $vpnProviderPref = if ($meta.vpnProvider) { ([string]$meta.vpnProvider).ToLowerInvariant() } else { "auto" }
    $customHost = if ($meta.customHost) { ([string]$meta.customHost).Trim() } else { "" }

    $localIp = Get-LocalIp
    $publicIp = Get-PublicIpv4
    $gatewayIp = $null
    $ifaceName = $null
    try {
        $nic = Get-NetIPConfiguration | Where-Object { $_.IPv4DefaultGateway -ne $null } | Select-Object -First 1
        if ($nic) {
            $gatewayIp = [string]$nic.IPv4DefaultGateway.NextHop
            $ifaceName = [string]$nic.InterfaceAlias
        }
    }
    catch { }

    $vpns = @(Get-AllVpnAdapters)
    $tsDiag = $null
    $tsInstalled = (Test-Path $TailscaleExe)
    $hasTsAdapter = ($null -ne ($vpns | Where-Object { $_.kind -eq "tailscale" }))
    $cgnatLikely = $false
    if ($gatewayIp -and ($gatewayIp -match '^100\.(6[4-9]|[7-9]\d|1[01]\d|12[0-7])\.')) {
        $cgnatLikely = $true
    }

    # Engine.ini tuning check
    $engineTuned = $false
    if (Test-Path -LiteralPath $p.EnginePath) {
        try {
            $engText = [System.IO.File]::ReadAllText($p.EnginePath, [System.Text.Encoding]::UTF8)
            if ($engText -match 'MaxClientRate\s*=\s*100000') { $engineTuned = $true }
        }
        catch { }
    }
    $proc = Get-ProfileServerProcess -RootDir $RootDir -ProfileId $p.ProfileId
    $srvRunning = ($null -ne $proc)
    $srvPriority = if ($proc) { try { [string]$proc.PriorityClass } catch { $null } } else { $null }

    # Firewall checks (non-fatal if restricted)
    $fwGame1 = Test-FirewallPortCovered -Port $gPort -Protocol "UDP"
    $fwGame2 = Test-FirewallPortCovered -Port $gPort2 -Protocol "UDP"
    $fwQuery = Test-FirewallPortCovered -Port $qPort -Protocol "UDP"
    $fwRcon = if ($rconEnabled) { Test-FirewallPortCovered -Port $rPort -Protocol "TCP" } else { $true }
    $fwAllOk = ($fwGame1 -eq $true -and $fwGame2 -eq $true -and $fwQuery -eq $true -and $fwRcon -eq $true)
    $fwUnknown = ($null -eq $fwGame1 -or $null -eq $fwQuery)

    # Listening socket checks (only meaningful when running)
    $listenGame = if ($srvRunning) { Test-PortListening -Port $gPort -Protocol "UDP" } else { $null }
    $listenQuery = if ($srvRunning) { Test-PortListening -Port $qPort -Protocol "UDP" } else { $null }

    $srvState = "offline"
    if ($srvRunning) {
        if (Get-Command -Name "Get-ServerReadinessState" -ErrorAction SilentlyContinue) {
            $srvState = Get-ServerReadinessState -ProfileId $p.ProfileId -Proc $proc -QueryPort $qPort
        }
        else {
            $srvState = if ($listenGame -and $listenQuery) { "online" } else { "starting" }
        }
    }
    $srvBooting = ($srvRunning -and (($srvState -ne "online") -or (-not $listenGame) -or (-not $listenQuery)))

    $onlineSecs = 999
    if ($srvRunning -and -not $srvBooting) {
        try {
            $procPid = [int]$proc.Id
            if ($script:ServerFirstOnlineAtByProfile -and $script:ServerFirstOnlineAtByProfile.ContainsKey($p.ProfileId) -and [int]$script:ServerFirstOnlineAtByProfile[$p.ProfileId].pid -eq $procPid) {
                $onlineSecs = ((Get-Date) - $script:ServerFirstOnlineAtByProfile[$p.ProfileId].at).TotalSeconds
            }
            else {
                $onlineSecs = ((Get-Date) - $proc.StartTime).TotalSeconds
            }
        }
        catch { }
    }

    # Resolve effective mode
    $effectiveMode = $configuredMode
    $autoReason = ""
    if ($configuredMode -eq "auto") {
        if (-not [string]::IsNullOrWhiteSpace($customHost) -or ($publicIp -and -not $cgnatLikely)) {
            $effectiveMode = "public"
            $autoReason = if ($customHost) { "Custom domain/host configured" } else { "Public IPv4 detected (primary mode)" }
        }
        elseif ($vpns.Count -gt 0) {
            $effectiveMode = "vpn"
            $autoReason = "$($vpns[0].label) VPN adapter active"
        }
        else {
            $effectiveMode = "lan"
            $autoReason = "Local LAN adapter fallback"
        }
    }

    # Resolve join IP, VPN kind, label, note, and mode-specific verification checks
    $vpnKind = ""
    $vpnLabel = ""
    $joinIp = ""
    $modeLabel = ""
    $note = ""
    $checks = [System.Collections.Generic.List[object]]::new()

    if ($effectiveMode -eq "public") {
        $modeLabel = "Public IP (Port Forwarded)"
        $joinIp = if ($customHost) { $customHost } elseif ($publicIp) { $publicIp } else { "" }
        $note = "Players connect directly over the internet (no VPN required). Forward the ports below on your router."

        $extCheckIp = $publicIp
        if ($customHost) {
            $dnsOk = $false; $dnsDetail = "Could not resolve DNS"
            try {
                $ips = [System.Net.Dns]::GetHostAddresses($customHost) | Where-Object { $_.AddressFamily -eq [System.Net.Sockets.AddressFamily]::InterNetwork } | Select-Object -First 1
                if ($ips) {
                    $dnsOk = $true
                    $extCheckIp = $ips.IPAddressToString
                    $dnsDetail = "Resolves to $($ips.IPAddressToString)"
                }
            }
            catch { $dnsDetail = $_.Exception.Message }
            $checks.Add(@{ label = "Custom Domain / Host ($customHost)"; status = $(if ($dnsOk) { "ok" } else { "err" }); detail = $dnsDetail })
        }
        $checks.Add(@{
                label  = "Public IPv4 Detected"
                status = $(if ($publicIp) { "ok" } else { "err" })
                detail = $(if ($publicIp) { $publicIp } else { "Could not reach api.ipify.org" })
            })
        $checks.Add(@{
                label  = "CGNAT Heuristic Check"
                status = $(if ($cgnatLikely) { "warn" } else { "ok" })
                detail = $(if ($cgnatLikely) { "Gateway in 100.64/10 range - ISP may use CGNAT (use VPN mode if port forwarding fails)" } else { "No obvious CGNAT on gateway ($gatewayIp)" })
            })
        $checks.Add(@{
                label  = "Windows Firewall Rules ($gPort-$gPort2 UDP, $qPort UDP$(if ($rconEnabled) { ", $rPort TCP" }))"
                status = $(if ($fwAllOk) { "ok" } elseif ($fwUnknown) { "warn" } else { "warn" })
                detail = $(if ($fwAllOk) { "ALLOWED" } elseif ($fwUnknown) { "Check manually (needs elevation)" } else { "MISSING - run ARK-Manager.bat firewall" })
            })
        $checks.Add(@{
                label  = "Server Listening Sockets"
                status = $(if (-not $srvRunning) { "warn" } elseif ($listenGame -and $listenQuery) { "ok" } else { "warn" })
                detail = $(if (-not $srvRunning) { "Server offline" } elseif ($listenGame -and $listenQuery) { "UDP $gPort & $qPort active" } else { "Ports not yet bound (booting?)" })
            })
        if (-not $srvRunning) {
            $checks.Add(@{
                    label  = "External Port Forward Test (Steam Master)"
                    status = "warn"
                    detail = "Start server to verify external UDP $gPort-$gPort2 & $qPort"
                })
        }
        elseif ($srvBooting) {
            $checks.Add(@{
                    label  = "External Port Forward Test (Steam Master)"
                    status = "warn"
                    detail = "Waiting for server to finish starting (external check runs automatically once online)"
                })
        }
        elseif (-not $extCheckIp) {
            $checks.Add(@{
                    label  = "External Port Forward Test (Steam Master)"
                    status = "err"
                    detail = "No public IPv4 to check"
                })
        }
        else {
            $sm = Test-SteamMasterReachable -PublicIp $extCheckIp -QueryPort $qPort -GamePort $gPort -ForceFresh:$ForceFresh
            if ($sm.reachable) {
                $okDetail = "OPEN & VERIFIED (Visible externally on Steam at $($sm.matchedAddr) - also ensure Game UDP $gPort-$gPort2 is open)"
                $checks.Add(@{
                        label  = "External Port Forward Test (Steam Master)"
                        status = "ok"
                        detail = $okDetail
                    })
            }
            elseif ($sm.rateLimited) {
                $checks.Add(@{
                        label  = "External Port Forward Test (Steam Master)"
                        status = "warn"
                        detail = "Steam API rate-limited (1/min) - wait 60s and click Re-Verify"
                    })
            }
            elseif ($sm.error) {
                $checks.Add(@{
                        label  = "External Port Forward Test (Steam Master)"
                        status = "warn"
                        detail = "Steam API unreachable ($($sm.error))"
                    })
            }
            else {
                if ($onlineSecs -lt 45) {
                    $checks.Add(@{
                            label  = "External Port Forward Test (Steam Master)"
                            status = "warn"
                            detail = "Server just came online - waiting for Steam Master registration (auto-checking)"
                        })
                }
                else {
                    $checks.Add(@{
                            label  = "External Port Forward Test (Steam Master)"
                            status = "err"
                            detail = "NOT REACHABLE externally (check router port forward UDP $gPort-$gPort2, $qPort or ISP CGNAT)"
                        })
                }
            }
        }
        $checks.Add(@{
                label  = "Engine.ini Bandwidth Tuning (100k)"
                status = $(if ($engineTuned) { "ok" } else { "warn" })
                detail = $(if ($engineTuned) { "ACTIVE" } else { "Not set (apply Low-Ping preset)" })
            })
    }
    elseif ($effectiveMode -eq "vpn") {
        $chosenVpn = $null
        if ($vpnProviderPref -eq "custom" -and $customHost) {
            $vpnKind = "custom"; $vpnLabel = "Custom VPN"; $joinIp = $customHost
        }
        elseif ($vpnProviderPref -ne "auto" -and $vpnProviderPref -ne "custom") {
            $chosenVpn = $vpns | Where-Object { $_.kind -eq $vpnProviderPref } | Select-Object -First 1
            $vpnKind = $vpnProviderPref
            $vpnLabel = switch ($vpnProviderPref) { "tailscale" { "Tailscale" } "zerotier" { "ZeroTier" } "radmin" { "Radmin VPN" } "hamachi" { "Hamachi" } default { "VPN" } }
            $joinIp = if ($chosenVpn) { $chosenVpn.ip } else { "" }
        }
        elseif ($vpns.Count -gt 0) {
            $chosenVpn = $vpns[0]
            $vpnKind = $chosenVpn.kind; $vpnLabel = $chosenVpn.label; $joinIp = $chosenVpn.ip
        }
        else {
            $vpnKind = "none"; $vpnLabel = "VPN"; $joinIp = ""
        }
        $modeLabel = "VPN ($vpnLabel)"
        $note = if ($vpnKind -eq "tailscale") { "Requires players to connect via Tailscale and accept your share invite." } else { "Requires players to be connected to the same $vpnLabel virtual network." }

        if ($vpnKind -eq "tailscale") {
            $tsDiag = Get-TailscaleDiagnostics
            $checks.Add(@{ label = "Tailscale Installed & Online"; status = $(if ($joinIp) { "ok" } else { "err" }); detail = $(if ($joinIp) { $joinIp } else { "Not connected" }) })
            $checks.Add(@{ label = "Tailscale Direct UDP 41641 Firewall"; status = $(if ($tsDiag.firewall41641) { "ok" } else { "warn" }); detail = $(if ($tsDiag.firewall41641) { "ALLOWED" } else { "MISSING" }) })
            $checks.Add(@{ label = "Engine.ini Bandwidth Tuning (100k)"; status = $(if ($engineTuned) { "ok" } else { "warn" }); detail = $(if ($engineTuned) { "ACTIVE" } else { "Not set" }) })
            $checks.Add(@{ label = "Server CPU Priority"; status = $(if ($srvPriority -eq "High") { "ok" } else { "warn" }); detail = $(if ($srvPriority) { $srvPriority } else { "OFFLINE" }) })
        }
        else {
            $checks.Add(@{ label = "$vpnLabel Adapter IPv4"; status = $(if ($joinIp) { "ok" } else { "err" }); detail = $(if ($joinIp) { $joinIp } else { "Adapter not detected - start $vpnLabel" }) })
            $checks.Add(@{ label = "Windows Firewall Rules ($gPort-$gPort2, $qPort UDP)"; status = $(if ($fwAllOk) { "ok" } else { "warn" }); detail = $(if ($fwAllOk) { "ALLOWED" } else { "Check firewall rules" }) })
            $checks.Add(@{ label = "Server Listening Sockets"; status = $(if (-not $srvRunning) { "warn" } elseif ($listenGame -and $listenQuery) { "ok" } else { "warn" }); detail = $(if (-not $srvRunning) { "Server offline" } elseif ($listenGame -and $listenQuery) { "UDP $gPort & $qPort active" } else { "Waiting for server" }) })
            $checks.Add(@{ label = "Engine.ini Bandwidth Tuning (100k)"; status = $(if ($engineTuned) { "ok" } else { "warn" }); detail = $(if ($engineTuned) { "ACTIVE" } else { "Not set" }) })
        }
    }
    else {
        # LAN
        $effectiveMode = "lan"
        $modeLabel = "Local Network (LAN)"
        $joinIp = if ($localIp) { $localIp } else { "" }
        $note = "Same home Wi-Fi / LAN network only. No router port forwarding required."
        $checks.Add(@{ label = "Local IPv4 Address"; status = $(if ($localIp) { "ok" } else { "err" }); detail = $(if ($localIp) { "$localIp ($ifaceName)" } else { "Not detected" }) })
        $checks.Add(@{ label = "Windows Firewall Rules ($gPort-$gPort2, $qPort UDP)"; status = $(if ($fwAllOk) { "ok" } else { "warn" }); detail = $(if ($fwAllOk) { "ALLOWED" } else { "Run ARK-Manager.bat firewall" }) })
        $checks.Add(@{ label = "Server Listening Sockets"; status = $(if (-not $srvRunning) { "warn" } elseif ($listenGame -and $listenQuery) { "ok" } else { "warn" }); detail = $(if (-not $srvRunning) { "Server offline" } elseif ($listenGame -and $listenQuery) { "UDP $gPort & $qPort active" } else { "Waiting for server" }) })
        $checks.Add(@{ label = "Engine.ini Bandwidth Tuning (100k)"; status = $(if ($engineTuned) { "ok" } else { "warn" }); detail = $(if ($engineTuned) { "ACTIVE" } else { "Not set" }) })
    }

    $hasErr = ($null -ne ($checks | Where-Object { $_.status -eq "err" }))
    $hasWarn = ($null -ne ($checks | Where-Object { $_.status -eq "warn" }))
    $verStatus = if ($hasErr) { "error" } elseif ($hasWarn) { "warn" } else { "verified" }
    $verSummary = if ($verStatus -eq "verified") { "All checks passed for $modeLabel" } elseif ($verStatus -eq "warn") { "Connected with item(s) to check" } else { "Action needed - $modeLabel not ready" }

    $joinAddr = if ($joinIp) { "${joinIp}:${qPort}" } else { "" }
    $consoleCmd = if ($joinIp) { "open ${joinIp}:${gPort}" } else { "" }
    $pfTable = @(
        @{ external = $gPort; internal = $gPort; protocol = "UDP"; purpose = "Game traffic" },
        @{ external = $gPort2; internal = $gPort2; protocol = "UDP"; purpose = "Raw UDP / peer port (GamePort + 1)" },
        @{ external = $qPort; internal = $qPort; protocol = "UDP"; purpose = "Steam query / server browser" }
    )
    if ($rconEnabled) {
        $pfTable += @{ external = $rPort; internal = $rPort; protocol = "TCP"; purpose = "RCON remote admin (optional - keep local only if not needed externally)" }
    }

    return @{
        ok               = $true
        config           = @{
            networkMode = $configuredMode
            vpnProvider = $vpnProviderPref
            customHost  = $customHost
        }
        resolved         = @{
            effectiveMode = $effectiveMode
            autoReason    = $autoReason
            label         = $modeLabel
            vpnKind       = $vpnKind
            vpnLabel      = $vpnLabel
            joinIp        = $joinIp
            joinAddress   = $joinAddr
            consoleCmd    = $consoleCmd
            gamePort      = $gPort
            queryPort     = $qPort
            rconPort      = $rPort
            rconEnabled   = $rconEnabled
            note          = $note
        }
        detected         = @{
            localIp        = $localIp
            gatewayIp      = $gatewayIp
            publicIp       = $publicIp
            cgnatLikely    = $cgnatLikely
            vpns           = $vpns
            engineTuned    = $engineTuned
            serverPriority = $srvPriority
        }
        verification     = @{
            status  = $verStatus
            summary = $verSummary
            checks  = @($checks)
        }
        portForwardTable = $pfTable
        tailscale        = $(if ($vpnKind -eq "tailscale" -and $tsDiag) { $tsDiag } else { $null })
    }
}

function Get-BestHostConnection {
    param([string]$Mode = "auto", [string]$CustomIp = "")
    $m = ([string]$Mode).Trim().ToLower()
    $cIp = ([string]$CustomIp).Trim()
    if ($m -eq "custom" -and -not [string]::IsNullOrWhiteSpace($cIp)) {
        return @{ type = "custom"; label = "Custom Host / Domain"; ip = $cIp; note = "Connects directly via the host's configured address." }
    }
    if ($m -eq "tailscale") {
        $ts = Get-TailscaleIp
        return @{ type = "tailscale"; label = "Tailscale VPN"; ip = $(if ($ts) { $ts } else { "" }); note = "Requires Tailscale connected and the host's Share invite accepted." }
    }
    if ($m -eq "public") {
        $pub = Get-PublicIpv4
        return @{ type = "public"; label = "Direct / Port Forwarded"; ip = $(if ($pub) { $pub } else { "" }); note = "Direct internet connection (no VPN required)." }
    }
    if ($m -eq "lan") {
        $lan = Get-LocalIp
        return @{ type = "lan"; label = "Local Network (LAN)"; ip = $(if ($lan) { $lan } else { "" }); note = "Same home Wi-Fi / LAN network only." }
    }
    # Auto-detect priority: Tailscale -> VPN Overlay (Radmin/Hamachi/ZeroTier) -> Public IP -> LAN
    $tsAuto = Get-TailscaleIp
    if ($tsAuto) {
        return @{ type = "tailscale"; label = "Tailscale VPN"; ip = $tsAuto; note = "Requires Tailscale connected and the host's Share invite accepted." }
    }
    $vpn = Get-VpnOverlayIp
    if ($vpn) {
        return @{ type = "vpn"; label = $vpn.label; ip = $vpn.ip; note = ("Requires the host's " + $vpn.label + " network connected.") }
    }
    $pubAuto = Get-PublicIpv4
    if ($pubAuto) {
        return @{ type = "public"; label = "Direct / Port Forwarded"; ip = $pubAuto; note = "Direct internet connection (no VPN required)." }
    }
    $lanAuto = Get-LocalIp
    if ($lanAuto) {
        return @{ type = "lan"; label = "Local Network (LAN)"; ip = $lanAuto; note = "Same home Wi-Fi / LAN network only." }
    }
    return @{ type = "unknown"; label = "Not Detected"; ip = ""; note = "Ask the host to configure a connection method in the Manager UI." }
}

