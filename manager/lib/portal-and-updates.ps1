# ArkManager Vercel Player Portal Sync & Steam/GitHub Update Check Helpers
# Dot-sourced by manager/server.ps1.

function New-RandomHex {
    param([int]$ByteCount = 32)
    $bytes = New-Object byte[] $ByteCount
    $rng = [System.Security.Cryptography.RandomNumberGenerator]::Create()
    try {
        $rng.GetBytes($bytes)
    }
    finally {
        $rng.Dispose()
    }
    return (($bytes | ForEach-Object { $_.ToString("x2") }) -join "")
}

function Read-PortalSyncSettings {
    $defaultPortalUrl = "https://arkmanager-vercel-portal.vercel.app"
    $defaults = @{ enabled = $false; portalUrl = $defaultPortalUrl; syncSecret = ""; serverId = ""; intervalSeconds = 60; connectionMode = "auto"; customJoinIp = "" }
    $existed = Test-Path $PortalSyncPath
    if ($existed) {
        try {
            $raw = ([System.IO.File]::ReadAllText($PortalSyncPath, [System.Text.Encoding]::UTF8)) -replace "^\uFEFF", ""
            $obj = $raw | ConvertFrom-Json
            if ($null -ne $obj.enabled) { $defaults.enabled = [bool]$obj.enabled }
            if ($null -ne $obj.portalUrl) { $defaults.portalUrl = [string]$obj.portalUrl }
            if ($null -ne $obj.syncSecret) { $defaults.syncSecret = [string]$obj.syncSecret }
            if ($null -ne $obj.serverId) { $defaults.serverId = [string]$obj.serverId }
            if ($null -ne $obj.PSObject.Properties["intervalSeconds"] -and $null -ne $obj.intervalSeconds) {
                $isec = [int]$obj.intervalSeconds
                if ($isec -lt 15) { $isec = 15 }
                if ($isec -gt 300) { $isec = 300 }
                $defaults.intervalSeconds = $isec
            }
            if ($null -ne $obj.connectionMode -and @("auto", "tailscale", "public", "lan", "custom") -contains ([string]$obj.connectionMode).ToLower()) {
                $defaults.connectionMode = ([string]$obj.connectionMode).ToLower()
            }
            if ($null -ne $obj.customJoinIp) { $defaults.customJoinIp = ([string]$obj.customJoinIp).Trim() }
        }
        catch { }
    }
    $changed = $false
    if ([string]::IsNullOrWhiteSpace($defaults.portalUrl)) {
        $defaults.portalUrl = $defaultPortalUrl
        $changed = $true
    }
    if ([string]::IsNullOrWhiteSpace($defaults.syncSecret)) {
        $defaults.syncSecret = New-RandomHex -ByteCount 32
        $changed = $true
    }
    if ([string]::IsNullOrWhiteSpace($defaults.serverId)) {
        $cfg = Read-ConfigBat
        $rawName = [string]$cfg["SESSION_NAME"]
        $slug = ($rawName.ToLowerInvariant() -replace '[^a-z0-9]+', '-').Trim('-')
        if ([string]::IsNullOrWhiteSpace($slug)) { $slug = "ark-server" }
        if ($slug.Length -gt 40) { $slug = $slug.Substring(0, 40).TrimEnd('-') }
        $defaults.serverId = $slug + "-" + (New-RandomHex -ByteCount 2)
        $changed = $true
    }
    if ($changed -or -not $existed) {
        try { Write-PortalSyncSettings -Settings $defaults } catch { }
    }
    return $defaults
}

function Write-PortalSyncSettings {
    param([hashtable]$Settings)
    Write-TextNoBom -Path $PortalSyncPath -Content (($Settings | ConvertTo-Json -Depth 4) + "`r`n")
}

function Get-Sha256Hex {
    param([string]$Text)
    $sha = [System.Security.Cryptography.SHA256]::Create()
    try {
        $bytes = [System.Text.Encoding]::UTF8.GetBytes([string]$Text)
        $hash = $sha.ComputeHash($bytes)
        return (($hash | ForEach-Object { $_.ToString("x2") }) -join "")
    }
    finally {
        $sha.Dispose()
    }
}

function Get-HeatmapRulesFromGameIni {
    $lines = Read-LinesSafe -Path $GamePath
    $customSpawns = [System.Collections.Generic.List[object]]::new()
    $customDrops = [System.Collections.Generic.List[object]]::new()
    foreach ($line in $lines) {
        $trim = $line.Trim()
        if ($trim -match '^ConfigAddNPCSpawnEntriesContainer=' -and $trim -match 'NPCSpawnEntriesContainerClassString="([^"]+)"') {
            $container = $Matches[1]
            $limits = @{}
            foreach ($lm in [regex]::Matches($trim, 'NPCClassString="([^"]+)",MaxPercentageOfDesiredNumToAllow=([0-9.]+)')) {
                $limits[$lm.Groups[1].Value] = [double]$lm.Groups[2].Value
            }
            foreach ($em in [regex]::Matches($trim, 'AnEntryName="([^"]+)",EntryWeight=([0-9.]+),NPCsToSpawnStrings=\("([^"]+)"\)')) {
                $bp = $em.Groups[3].Value
                $pct = if ($limits.ContainsKey($bp)) { $limits[$bp] } else { 0.0 }
                $customSpawns.Add(@{
                        container   = $container
                        entryName   = $em.Groups[1].Value
                        creatureBp  = $bp
                        entryWeight = [double]$em.Groups[2].Value
                        maxPct      = $pct
                    })
            }
        }
        if ($trim -match '^ConfigOverrideSupplyCrateItems=' -and $trim -match 'SupplyCrateClassString="([^"]+)"') {
            $dropComp = $Matches[1]
            foreach ($im in [regex]::Matches($trim, 'ItemClassStrings=\("([^"]+)"\),ItemsWeights=\([0-9.]+\),MinQuantity=([0-9.]+),MaxQuantity=([0-9.]+)')) {
                $customDrops.Add(@{
                        dropComponent = $dropComp
                        itemClass     = $im.Groups[1].Value
                        minQty        = [double]$im.Groups[2].Value
                        maxQty        = [double]$im.Groups[3].Value
                    })
            }
        }
    }
    return @{ customSpawns = @($customSpawns); customDrops = @($customDrops) }
}

function Build-PortalSnapshot {
    param([string]$ServerId)
    $cfg = Read-ConfigBat
    $proc = Get-CurrentServerProc
    $qPortInt = if ($cfg["QUERY_PORT"] -match '^\d+$') { [int]$cfg["QUERY_PORT"] } else { 27015 }
    $gameState = Get-ServerReadinessState -ProfileId $script:CurrentProfileId -Proc $proc -QueryPort $qPortInt
    $gameOnline = ($gameState -eq "online")
    $uptimeStr = $null
    $playerNames = @()
    if ($proc) {
        try {
            $ts = (Get-Date) - $proc.StartTime
            $uptimeStr = "{0}h {1}m" -f ([int][math]::Floor($ts.TotalHours)), $ts.Minutes
        }
        catch { }
        $pr = Get-OnlinePlayersViaRcon -Cfg $cfg
        if ($pr.rconOnline) {
            $playerNames = @($pr.players | ForEach-Object { [string]$_.name })
        }
    }
    $psCfg = Read-PortalSyncSettings
    if ($psCfg.connectionMode -eq "auto") {
        $nd = Get-NetworkDiagnostics -ProfileId $script:CurrentProfileId
        $conn = @{
            type  = $nd.resolved.effectiveMode
            label = $nd.resolved.label
            ip    = $nd.resolved.joinIp
            note  = $nd.resolved.note
        }
    }
    else {
        $conn = Get-BestHostConnection -Mode $psCfg.connectionMode -CustomIp $psCfg.customJoinIp
    }
    $qPort = if ($cfg["QUERY_PORT"]) { $cfg["QUERY_PORT"] } else { "27015" }
    $gPort = if ($cfg["GAME_PORT"]) { $cfg["GAME_PORT"] } else { "7777" }
    $joinHost = if ($conn.ip) { "$($conn.ip):$qPort" } else { "" }
    $steamUrl = if ($conn.ip) { "steam://run/346110//+connect%20$($conn.ip):$qPort" } else { "" }
    $hasPw = (-not [string]::IsNullOrWhiteSpace($cfg["SERVER_PASSWORD"]))
    $pwHash = if ($hasPw) { Get-Sha256Hex -Text $cfg["SERVER_PASSWORD"] } else { "" }

    $crossplayEnabled = $false
    $epicOnlyEnabled = $false
    if (Test-Path -LiteralPath $LaunchJsonPath) {
        try {
            $loRaw = ([System.IO.File]::ReadAllText($LaunchJsonPath, [System.Text.Encoding]::UTF8)) -replace "^\uFEFF", ""
            if (-not [string]::IsNullOrWhiteSpace($loRaw)) {
                $loObj = $loRaw | ConvertFrom-Json
                if ($loObj -and $loObj.flags) {
                    foreach ($prop in $loObj.flags.PSObject.Properties) {
                        $fn = ([string]$prop.Name).Trim().ToLowerInvariant()
                        if ($fn -eq "-crossplay" -and $prop.Value -and [bool]$prop.Value.enabled) { $crossplayEnabled = $true }
                        if ($fn -eq "-epiconly" -and $prop.Value -and [bool]$prop.Value.enabled) { $epicOnlyEnabled = $true }
                    }
                }
                if ($loObj -and $loObj.customFlags) {
                    foreach ($cf in @($loObj.customFlags)) {
                        $cfNorm = ([string]$cf).Trim().ToLowerInvariant()
                        if ($cfNorm -eq "-crossplay") { $crossplayEnabled = $true }
                        if ($cfNorm -eq "-epiconly") { $epicOnlyEnabled = $true }
                    }
                }
            }
        } catch { }
    }

    $modIds = Get-AllConfiguredModIds -Cfg $cfg
    $titleMap = Resolve-ModTitles -ModIds $modIds
    $mods = [System.Collections.Generic.List[object]]::new()
    foreach ($id in $modIds) {
        $name = if ($titleMap.ContainsKey($id)) { $titleMap[$id] } else { "Workshop Mod $id" }
        $mods.Add(@{ id = $id; name = $name; url = "https://steamcommunity.com/sharedfiles/filedetails/?id=$id" })
    }

    $rates = @{}
    foreach ($k in @("XPMultiplier", "HarvestAmountMultiplier", "TamingSpeedMultiplier", "OverrideOfficialDifficulty", "DayCycleSpeedScale", "NightTimeSpeedScale", "DisablePvEGamma", "ServerPVE")) {
        $v = Get-IniKeyInSection -Path $GusPath -Section "ServerSettings" -Key $k
        if ($null -ne $v) { $rates[$k] = $v }
    }
    foreach ($k in @("EggHatchSpeedMultiplier", "BabyMatureSpeedMultiplier", "MatingIntervalMultiplier")) {
        $v = Get-IniKeyInSection -Path $GamePath -Section "/script/shootergame.shootergamemode" -Key $k
        if ($null -ne $v) { $rates[$k] = $v }
    }

    $hm = Get-HeatmapRulesFromGameIni
    $profMeta = Read-ProfileMeta -RootDir $RootDir -ProfileId $script:CurrentProfileId
    $clusterEnabled = [bool]$profMeta.clusterEnabled
    $clusterId = if ($clusterEnabled -and $profMeta.clusterId) { [string]$profMeta.clusterId } else { "" }
    $bootStage = $null
    if ($gameState -eq "starting" -and $proc -and (Get-Command -Name "Get-ServerBootStage" -ErrorAction SilentlyContinue)) {
        $bootStage = Get-ServerBootStage -ProfileId $script:CurrentProfileId -Proc $proc -LogsDir $LogsDir
    }
    $localBs = if (Get-Command -Name "Read-LocalBootStats" -ErrorAction SilentlyContinue) { Read-LocalBootStats -RootDir $RootDir -ProfileId $script:CurrentProfileId } else { $null }
    $avgBootSec = if ($localBs -and [int]$localBs.avgSec -gt 0) { [int]$localBs.avgSec } else { $null }
    return @{
        serverId        = $ServerId
        sessionName     = $cfg["SESSION_NAME"]
        mapName         = $cfg["MAP_NAME"]
        mapModId        = (Sanitize-ModId $cfg["MAP_MOD_ID"])
        gameOnline      = $gameOnline
        gameState       = $gameState
        bootStage       = $bootStage
        avgBootSec      = $avgBootSec
        uptime          = $uptimeStr
        playersOnline   = $playerNames.Count
        maxPlayers      = [int]($(if ($cfg["MAX_PLAYERS"] -match '^\d+$') { $cfg["MAX_PLAYERS"] } else { 20 }))
        players         = @($playerNames)
        recentActivity  = @(if (Get-Command -Name "Get-PlayerActivityHistory" -ErrorAction SilentlyContinue) { Get-PlayerActivityHistory -ProfileId $script:CurrentProfileId } else { @() })
        joinHost        = $joinHost
        gamePort        = $gPort
        queryPort       = $qPort
        steamConnectUrl = $steamUrl
        connectionType  = $conn.type
        connectionLabel = $conn.label
        connectionNote  = $conn.note
        crossplay       = [bool]$crossplayEnabled
        epicOnly        = [bool]$epicOnlyEnabled
        clusterEnabled  = $clusterEnabled
        clusterId       = $clusterId
        hasPassword     = $hasPw
        passwordHash    = $pwHash
        modCollectionId = (Sanitize-ModId $cfg["MOD_COLLECTION_ID"])
        mods            = @($mods)
        rates           = $rates
        customSpawns    = @($hm.customSpawns)
        customDrops     = @($hm.customDrops)
    }
}

function Get-PortalErrorMessage {
    param($Exception)
    $msg = if ($Exception) { [string]$Exception.Message } else { "Unknown error" }
    try {
        if ($Exception -and $Exception.Response) {
            $stream = $Exception.Response.GetResponseStream()
            if ($stream) {
                $sr = New-Object System.IO.StreamReader($stream, [System.Text.Encoding]::UTF8)
                $bodyText = $sr.ReadToEnd()
                $sr.Dispose()
                if (-not [string]::IsNullOrWhiteSpace($bodyText)) {
                    try {
                        $parsed = $bodyText | ConvertFrom-Json
                        if ($parsed -and $parsed.error) { return [string]$parsed.error }
                    } catch { }
                    return $bodyText.Trim()
                }
            }
        }
    } catch { }
    return $msg
}

function Invoke-PortalSync {
    param([switch]$ForceFull)
    $id = $script:CurrentProfileId
    $ps = Read-PortalSyncSettings
    if ([string]::IsNullOrWhiteSpace($ps.portalUrl) -or [string]::IsNullOrWhiteSpace($ps.syncSecret)) {
        $script:LastPortalSyncStatusByProfile[$id] = "unconfigured"
        $script:LastPortalSyncErrorByProfile[$id] = "Portal URL or Sync Secret is blank."
        return @{ ok = $false; error = $script:LastPortalSyncErrorByProfile[$id] }
    }
    $now = Get-Date
    $heartbeatSec = if ($ps.intervalSeconds -ge 15) { [int]$ps.intervalSeconds } else { 60 }
    $endpoint = ($ps.portalUrl.TrimEnd('/')) + "/api/sync"
    $headers = @{ Authorization = ("Bearer " + $ps.syncSecret) }
    try {
        $snap = Build-PortalSnapshot -ServerId $ps.serverId
        $hashObj = @{}
        foreach ($k in $snap.Keys) {
            if ($k -eq "uptime") { continue }
            if ($k -eq "bootStage") {
                if ($snap[$k]) {
                    $hashObj[$k] = @{
                        stageKey         = [string]$snap[$k].stageKey
                        step             = [int]$snap[$k].step
                        startedAtUtc     = [string]$snap[$k].startedAtUtc
                        estimatedBootSec = $snap[$k].estimatedBootSec
                    }
                }
                continue
            }
            $hashObj[$k] = $snap[$k]
        }
        $stateJson = $hashObj | ConvertTo-Json -Depth 8 -Compress
        $stateHash = Get-Sha256Hex -Text $stateJson

        $lastFull = if ($script:LastPortalFullSyncAtByProfile.ContainsKey($id)) { $script:LastPortalFullSyncAtByProfile[$id] } else { $now.AddMinutes(-10) }
        $lastAttempt = if ($script:LastPortalSyncAttemptByProfile.ContainsKey($id)) { $script:LastPortalSyncAttemptByProfile[$id] } else { $now.AddMinutes(-5) }
        $prevHash = if ($script:LastPortalSnapshotHashByProfile.ContainsKey($id)) { $script:LastPortalSnapshotHashByProfile[$id] } else { $null }

        $needFull = $ForceFull -or ($null -eq $prevHash) -or ($stateHash -ne $prevHash) -or (($now - $lastFull).TotalSeconds -ge 300)

        if (-not $needFull) {
            if (($now - $lastAttempt).TotalSeconds -lt $heartbeatSec) {
                return @{ ok = $true; skipped = $true; serverId = $ps.serverId }
            }
            $hbBody = (@{ serverId = $ps.serverId; heartbeat = $true } | ConvertTo-Json -Compress)
            try {
                $hbResp = Invoke-RestMethod -Uri $endpoint -Method POST -Headers $headers -ContentType "application/json; charset=utf-8" -Body ([System.Text.Encoding]::UTF8.GetBytes($hbBody)) -TimeoutSec 8
                $script:LastPortalSyncAttemptByProfile[$id] = $now
                $script:LastPortalSyncAtByProfile[$id] = (Get-Date -Format "yyyy-MM-dd HH:mm:ss")
                $script:LastPortalSyncStatusByProfile[$id] = "ok"
                $script:LastPortalSyncErrorByProfile[$id] = $null
                return @{ ok = $true; heartbeat = $true; pushedAt = $script:LastPortalSyncAtByProfile[$id]; serverId = $ps.serverId; response = $hbResp }
            }
            catch {
                $statusCode = 0
                try { if ($_.Exception.Response) { $statusCode = [int]$_.Exception.Response.StatusCode } } catch { }
                if ($statusCode -ne 404) { throw }
                # Server row missing in DB; fall through to full snapshot upload
            }
        }

        $json = $snap | ConvertTo-Json -Depth 8 -Compress
        $resp = Invoke-RestMethod -Uri $endpoint -Method POST -Headers $headers -ContentType "application/json; charset=utf-8" -Body ([System.Text.Encoding]::UTF8.GetBytes($json)) -TimeoutSec 8
        $script:LastPortalSnapshotHashByProfile[$id] = $stateHash
        $script:LastPortalFullSyncAtByProfile[$id] = $now
        $script:LastPortalSyncAttemptByProfile[$id] = $now
        $script:LastPortalSyncAtByProfile[$id] = (Get-Date -Format "yyyy-MM-dd HH:mm:ss")
        $script:LastPortalSyncStatusByProfile[$id] = "ok"
        $script:LastPortalSyncErrorByProfile[$id] = $null
        return @{ ok = $true; full = $true; pushedAt = $script:LastPortalSyncAtByProfile[$id]; serverId = $ps.serverId; response = $resp }
    }
    catch {
        $script:LastPortalSyncAttemptByProfile[$id] = $now
        $script:LastPortalSyncStatusByProfile[$id] = "error"
        $script:LastPortalSyncErrorByProfile[$id] = Get-PortalErrorMessage -Exception $_.Exception
        return @{ ok = $false; error = $script:LastPortalSyncErrorByProfile[$id] }
    }
}

function Get-ArkServerBuildStatus {
    param([string]$Branch = "public")
    if ([string]::IsNullOrWhiteSpace($Branch)) { $Branch = "public" }
    $exePath = Join-Path $RootDir "server\ShooterGame\Binaries\Win64\ShooterGameServer.exe"
    $serverInstalled = (Test-Path -LiteralPath $exePath)
    $manifestMissing = (-not (Test-Path -LiteralPath $ManifestPath))
    $installedBuild = $null
    if (-not $manifestMissing) {
        try {
            $m = Select-String -Path $ManifestPath -Pattern '"buildid"\s+"(\d+)"' | Select-Object -First 1
            if ($m) { $installedBuild = $m.Matches.Groups[1].Value }
        } catch { }
    }
    $latestBuild = $null
    $err = $null
    if ($serverInstalled) {
        try {
            $info = Invoke-RestMethod -Uri "https://api.steamcmd.net/v1/info/376030" -TimeoutSec 6
            $branchObj = $info.data.'376030'.depots.branches.$Branch
            if ($branchObj -and $branchObj.buildid) {
                $latestBuild = [string]$branchObj.buildid
            } else {
                $err = "Branch '$Branch' not found in Steam metadata."
            }
        } catch {
            $err = $_.Exception.Message
        }
    }
    return @{
        ok              = $true
        serverInstalled = $serverInstalled
        branch          = $Branch
        installedBuild  = $installedBuild
        latestBuild     = $latestBuild
        updateAvailable = [bool]($installedBuild -and $latestBuild -and ($installedBuild -ne $latestBuild))
        manifestMissing = $manifestMissing
        error           = $err
    }
}

function Invoke-UpdateCheck {
    $cfg = Read-ConfigBat
    $branch = if ([string]::IsNullOrWhiteSpace($cfg["STEAM_BRANCH"])) { "public" } else { $cfg["STEAM_BRANCH"].Trim() }
    $installedBuild = $null
    if (Test-Path $ManifestPath) {
        $m = Select-String -Path $ManifestPath -Pattern '"buildid"\s+"(\d+)"' | Select-Object -First 1
        if ($m) { $installedBuild = $m.Matches.Groups[1].Value }
    }
    $latestBuild = $null
    $serverError = $null
    try {
        $info = Invoke-RestMethod -Uri "https://api.steamcmd.net/v1/info/376030" -TimeoutSec 10
        $branchObj = $info.data.'376030'.depots.branches.$branch
        if ($branchObj -and $branchObj.buildid) {
            $latestBuild = [string]$branchObj.buildid
        }
        else {
            $serverError = "Branch '$branch' not found in Steam metadata."
        }
    }
    catch {
        $serverError = $_.Exception.Message
    }
    $serverUpdateAvailable = ($installedBuild -and $latestBuild -and ($installedBuild -ne $latestBuild))

    $modIds = Get-AllConfiguredModIds -Cfg $cfg
    $modResults = [System.Collections.Generic.List[object]]::new()
    $modError = $null
    if ($modIds.Count -gt 0) {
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
        }
        catch {
            $modError = $_.Exception.Message
        }

        foreach ($id in $modIds) {
            $mInfo = Get-LocalModMarkerInfo -ModsDir $ModsDir -ModId $id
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
            $title = if ($KnownMods.ContainsKey($id)) { $KnownMods[$id] } else { "Workshop Mod $id" }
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
    Write-TextNoBom -Path $UpdateCachePath -Content ($result | ConvertTo-Json -Depth 6)
    $uLvl = if ($serverUpdateAvailable -or $modUpdatesCount -gt 0) { "warn" } else { "info" }
    $uSrvTxt = if ($serverError) { "Server check error" } elseif ($serverUpdateAvailable) { "Server update available ($installedBuild -> $latestBuild)" } else { "Server up to date ($installedBuild)" }
    Write-MgrLog -Category "updates" -Level $uLvl -Action "Update Check" -Detail "$uSrvTxt; $modUpdatesCount mod update(s); $missingModsCount missing local."
    return $result
}

function Sync-UpdateCacheToConfiguredMods {
    if (-not (Test-Path -LiteralPath $UpdateCachePath)) { return $null }
    try {
        $raw = ([System.IO.File]::ReadAllText($UpdateCachePath, [System.Text.Encoding]::UTF8)) -replace "^\uFEFF", ""
        $obj = $raw | ConvertFrom-Json
        $cfgIds = @(Get-AllConfiguredModIds -Cfg (Read-ConfigBat))
        $cachedMods = if ($null -ne $obj.mods) { @($obj.mods) } else { @() }
        $filteredMods = @($cachedMods | Where-Object { $null -ne $_ -and ($cfgIds -contains ([string]$_.id)) })
        $changed = ($filteredMods.Count -ne $cachedMods.Count)
        foreach ($m in $filteredMods) {
            $mInfo = Get-LocalModMarkerInfo -ModsDir $ModsDir -ModId ([string]$m.id)
            $hasMissingProp = ($null -ne $m.PSObject.Properties["missingLocal"])
            $curMissing = if ($hasMissingProp) { [bool]$m.missingLocal } else { $false }
            if (-not $mInfo.installed) {
                if (-not $hasMissingProp -or -not $curMissing -or [bool]$m.updateAvailable -or ([string]$m.localUpdated -ne "Not downloaded yet")) {
                    $m | Add-Member -NotePropertyName missingLocal -NotePropertyValue $true -Force
                    $m | Add-Member -NotePropertyName updateAvailable -NotePropertyValue $false -Force
                    $m | Add-Member -NotePropertyName localUpdated -NotePropertyValue "Not downloaded yet" -Force
                    $changed = $true
                }
            }
            else {
                if (-not $hasMissingProp -or $curMissing -or ([string]$m.localUpdated -in @("Missing", "Not downloaded yet"))) {
                    $lStr = if ($null -ne $mInfo.lastWriteUtc) { ([datetime]$mInfo.lastWriteUtc).ToLocalTime().ToString("yyyy-MM-dd HH:mm") } else { "Installed" }
                    $m | Add-Member -NotePropertyName localUpdated -NotePropertyValue $lStr -Force
                    $m | Add-Member -NotePropertyName missingLocal -NotePropertyValue $false -Force
                    $m | Add-Member -NotePropertyName updateAvailable -NotePropertyValue $false -Force
                    $changed = $true
                }
            }
        }
        $newCount = @($filteredMods | Where-Object { [bool]$_.updateAvailable -and -not [bool]$_.missingLocal }).Count
        $newMissing = @($filteredMods | Where-Object { [bool]$_.missingLocal }).Count
        $oldCount = if ($null -ne $obj.modUpdatesCount) { [int]$obj.modUpdatesCount } else { 0 }
        $oldMissing = if ($null -ne $obj.PSObject.Properties["missingModsCount"]) { [int]$obj.missingModsCount } else { -1 }
        if ($changed -or ($newCount -ne $oldCount) -or ($newMissing -ne $oldMissing)) {
            $obj.mods = @($filteredMods)
            $obj.modUpdatesCount = $newCount
            $obj | Add-Member -NotePropertyName missingModsCount -NotePropertyValue $newMissing -Force
            Write-TextNoBom -Path $UpdateCachePath -Content ($obj | ConvertTo-Json -Depth 6)
        }
        return $obj
    }
    catch { return $null }
}

function Read-UpdateCacheSummary {
    $obj = Sync-UpdateCacheToConfiguredMods
    if ($null -eq $obj) { return $null }
    return @{
        checkedAt             = [string]$obj.checkedAt
        serverUpdateAvailable = [bool]$obj.server.updateAvailable
        modUpdatesCount       = [int]$obj.modUpdatesCount
        missingModsCount      = if ($null -ne $obj.PSObject.Properties["missingModsCount"]) { [int]$obj.missingModsCount } else { 0 }
    }
}

function Get-ManagerRepoInfo {
    $repo = "GuLp-St/ArkManager"
    $branch = "main"
    $method = "zip"
    $localSha = $null
    $localShort = $null
    $dirty = $false
    $dirtyCount = 0

    $gitCmd = Get-Command git -ErrorAction SilentlyContinue
    if ((Test-Path -LiteralPath (Join-Path $RootDir ".git")) -and ($null -ne $gitCmd)) {
        $method = "git"
        try {
            $remoteUrl = (& git -C $RootDir remote get-url origin 2>$null | Out-String).Trim()
            if ($remoteUrl -match 'github\.com[:/]([^/]+/[^/.]+?)(?:\.git)?$') {
                $repo = $Matches[1]
            }
        }
        catch { }
        try {
            $br = (& git -C $RootDir rev-parse --abbrev-ref HEAD 2>$null | Out-String).Trim()
            if ($br -and $br -ne "HEAD") { $branch = $br }
        }
        catch { }
        try {
            $sha = (& git -C $RootDir rev-parse HEAD 2>$null | Out-String).Trim()
            if ($sha -match '^[0-9a-f]{7,40}$') {
                $localSha = $sha
                $localShort = $sha.Substring(0, [Math]::Min(7, $sha.Length))
            }
        }
        catch { }
        try {
            $stLines = @(& git -C $RootDir status --porcelain 2>$null | Where-Object { -not [string]::IsNullOrWhiteSpace($_) })
            $dirtyCount = $stLines.Count
            $dirty = ($dirtyCount -gt 0)
        }
        catch { }
    }
    elseif (Test-Path -LiteralPath $ManagerVersionPath) {
        try {
            $vRaw = ([System.IO.File]::ReadAllText($ManagerVersionPath, [System.Text.Encoding]::UTF8)) -replace "^\uFEFF", ""
            $vObj = $vRaw | ConvertFrom-Json
            if ($vObj.repo) { $repo = [string]$vObj.repo }
            if ($vObj.branch) { $branch = [string]$vObj.branch }
            if ($vObj.sha) {
                $localSha = [string]$vObj.sha
                $localShort = $localSha.Substring(0, [Math]::Min(7, $localSha.Length))
            }
        }
        catch { }
    }

    return @{
        repo       = $repo
        branch     = $branch
        method     = $method
        localSha   = $localSha
        localShort = $localShort
        dirty      = $dirty
        dirtyCount = $dirtyCount
    }
}

function Invoke-ManagerUpdateCheck {
    $info = Get-ManagerRepoInfo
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

    try {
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
            }
            else {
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
                        }
                        elseif ($cmpStatus -eq "behind" -or $cmpStatus -eq "identical") {
                            $result.commitsBehind = 0
                            $result.updateAvailable = $false
                            $result.localAhead = ($cmpStatus -eq "behind")
                        }
                    }
                }
                catch { }

                if (-not $compared) {
                    if ($info.method -eq "git") {
                        & git -C $RootDir merge-base --is-ancestor $remoteSha HEAD 2>$null
                        if ($LASTEXITCODE -eq 0) {
                            $result.updateAvailable = $false
                            $result.localAhead = $true
                        }
                        else {
                            $result.updateAvailable = $true
                        }
                    }
                    else {
                        $result.updateAvailable = ($info.localSha -ne $remoteSha)
                    }
                }
            }
        }
        else {
            $result.updateAvailable = $false
            $result.unknownLocal = $true
        }
    }
    catch {
        $result.ok = $false
        $result.error = $_.Exception.Message
    }

    try {
        Write-TextNoBom -Path $ManagerUpdateCachePath -Content (($result | ConvertTo-Json -Depth 5) + "`r`n")
    }
    catch { }
    return $result
}

function Read-ManagerUpdateCache {
    if (-not (Test-Path -LiteralPath $ManagerUpdateCachePath)) { return $null }
    try {
        $raw = ([System.IO.File]::ReadAllText($ManagerUpdateCachePath, [System.Text.Encoding]::UTF8)) -replace "^\uFEFF", ""
        return ($raw | ConvertFrom-Json)
    }
    catch { return $null }
}

function Read-LastSelfUpdate {
    if (-not (Test-Path -LiteralPath $LastSelfUpdatePath)) { return $null }
    try {
        $raw = ([System.IO.File]::ReadAllText($LastSelfUpdatePath, [System.Text.Encoding]::UTF8)) -replace "^\uFEFF", ""
        return ($raw | ConvertFrom-Json)
    }
    catch { return $null }
}

