param(
    [string]$OutDir = "",
    [switch]$ForceImages
)

$ErrorActionPreference = 'Stop'
if ([string]::IsNullOrWhiteSpace($OutDir)) {
    $ScriptDir = Split-Path -Parent $MyInvocation.MyCommand.Path
    $RootDir   = Split-Path -Parent $ScriptDir
    $OutDir    = Join-Path $RootDir "vercel-portal\public\maps"
}
if (-not (Test-Path -LiteralPath $OutDir)) {
    New-Item -ItemType Directory -Force -Path $OutDir | Out-Null
}

$UserAgent = "ArkManager/1.0 (https://github.com/GuLp-St/ArkManager)"
$Headers   = @{ "User-Agent" = $UserAgent }
$Utf8NoBom = New-Object System.Text.UTF8Encoding($false)

$MapTargets = @(
    @{ key = "thecenter";     label = "The Center";      wiki = "The Center";      imgs = @("File:The_Center_Topographic_Map.jpg", "File:The_Center_Map.jpg") },
    @{ key = "scorchedearth"; label = "Scorched Earth";  wiki = "Scorched Earth";  imgs = @("File:Scorched_Earth_Topographic_Map.jpg", "File:Scorched_Earth_Map.jpg") },
    @{ key = "aberration";    label = "Aberration";      wiki = "Aberration";      imgs = @("File:Aberration_Topographic_Map.jpg", "File:Aberration_Map.jpg") },
    @{ key = "extinction";    label = "Extinction";      wiki = "Extinction";      imgs = @("File:Extinction_Topographic_Map.jpg", "File:Extinction_Map.jpg") },
    @{ key = "genesis";       label = "Genesis: Part 1"; wiki = "Genesis: Part 1"; imgs = @("File:Genesis_Part_1_Topographic_Map.jpg", "File:Genesis_Part_1_Map.jpg") },
    @{ key = "gen2";          label = "Genesis: Part 2"; wiki = "Genesis: Part 2"; imgs = @("File:Genesis_Part_2_Topographic_Map.jpg", "File:Genesis_Part_2_Map.jpg") }
)

# Map ark.wiki.gg creature display names -> ArkManager CREATURES IDs
$CreatureNameMap = @{
    "maewing" = "dlc_maewing"
    "andrewsarchus" = "dlc_andrewsarchus"
    "sinomacrops" = "dlc_sinomacrops"
    "tropical crystal wyvern" = "dlc_cw_trop"
    "blood crystal wyvern" = "dlc_cw_blood"
    "ember crystal wyvern" = "dlc_cw_ember"
    "dinopithecus" = "dlc_dinopithecus"
    "fjordhawk" = "dlc_fjordhawk"
    "tropeognathus" = "dlc_tropeo"
    "rhyniognatha" = "dlc_rhynio"
    "shadowmane" = "dlc_shadowmane"
    "amargasaurus" = "dlc_amargasaurus"
    "carcharodontosaurus" = "dlc_carcha"
    "voidwyrm" = "dlc_voidwyrm"
    "desmodus" = "dlc_desmodus"
    "noglin" = "dlc_noglin"
    "megachelon" = "dlc_megachelon"
    "astrocetus" = "dlc_astrocetus"
    "astrodelphis" = "dlc_astrodelphis"
    "enforcer" = "dlc_enforcer"
    "scout" = "dlc_scout"
    "rock drake" = "nat_rockdrake"
    "reaper queen" = "nat_reaper"
    "surface reaper king" = "nat_reaper"
    "reaper king" = "nat_reaper"
    "magmasaur" = "nat_magmasaur"
    "managarmr" = "nat_managarmr"
    "snow owl" = "nat_snowowl"
    "velonasaur" = "nat_velonasaur"
    "gacha" = "nat_gacha"
    "gasbags" = "nat_gasbags"
    "bloodstalker" = "nat_bloodstalker"
    "ferox" = "nat_ferox"
    "griffin" = "nat_griffin"
    "deinonychus" = "nat_deino"
    "fire wyvern" = "nat_firewyvern"
    "lightning wyvern" = "nat_firewyvern"
    "poison wyvern" = "nat_firewyvern"
    "ice wyvern" = "nat_firewyvern"
    "deathworm" = "nat_deathworm"
    "alpha deathworm" = "nat_deathworm"
    "phoenix" = "nat_phoenix"
    "basilisk" = "nat_basilisk"
    "seeker" = "nat_seeker"
    "titanoboa" = "nat_boa"
    "alpha t-rex" = "nat_alphas"
    "alpha rex" = "nat_alphas"
    "alpha raptor" = "nat_alphas"
    "alpha carnotaurus" = "nat_alphas"
    "alpha carno" = "nat_alphas"
    "alpha mosasaur" = "nat_alpha_sea"
    "alpha tusoteuthis" = "nat_alpha_sea"
    "alpha leedsichthys" = "nat_alpha_sea"
    "alpha megalodon" = "nat_alpha_sea"
    "rex" = "core_rex"
    "t-rex" = "core_rex"
    "tek rex" = "core_rex"
    "giganotosaurus" = "core_giga"
    "argentavis" = "core_argy"
    "ankylosaurus" = "core_anky"
    "doedicurus" = "core_doed"
    "castoroides" = "core_beaver"
    "therizinosaur" = "core_theri"
    "therizinosaurus" = "core_theri"
    "thylacoleo" = "core_thyla"
    "baryonyx" = "core_bary"
    "yutyrannus" = "core_yuty"
    "basilosaurus" = "core_basilo"
    "angler" = "core_angler"
    "anglerfish" = "core_angler"
    "tusoteuthis" = "core_tuso"
    "pteranodon" = "core_pt"
    "equus" = "core_equus"
    "unicorn" = "core_equus"
    "spino" = "core_spino"
    "spinosaur" = "core_spino"
    "spinosaurus" = "core_spino"
    "megatherium" = "core_megatherium"
    "rock elemental" = "core_golem"
    "rubble golem" = "core_golem"
    "chalk golem" = "core_golem"
    "ice golem" = "core_golem"
    "quetzal" = "core_quetzal"
    "tek quetzal" = "core_quetzal"
    "triceratops" = "core_trike"
    "trike" = "core_trike"
    "stegosaurus" = "core_stego"
    "stego" = "core_stego"
    "tek stegosaurus" = "core_stego"
}

$AllCreatureIds = @(
    "dlc_maewing","dlc_andrewsarchus","dlc_sinomacrops","dlc_cw_trop","dlc_cw_blood","dlc_cw_ember",
    "dlc_dinopithecus","dlc_fjordhawk","dlc_tropeo","dlc_rhynio","dlc_shadowmane","dlc_amargasaurus",
    "dlc_carcha","dlc_voidwyrm","dlc_desmodus","dlc_noglin","dlc_megachelon","dlc_astrocetus",
    "dlc_astrodelphis","dlc_enforcer","dlc_scout",
    "nat_rockdrake","nat_reaper","nat_magmasaur","nat_managarmr","nat_snowowl","nat_velonasaur",
    "nat_gacha","nat_gasbags","nat_bloodstalker","nat_ferox","nat_griffin","nat_deino",
    "nat_firewyvern","nat_deathworm","nat_phoenix","nat_basilisk","nat_seeker","nat_boa",
    "nat_alphas","nat_alpha_sea",
    "core_rex","core_giga","core_argy","core_anky","core_doed","core_beaver","core_theri",
    "core_thyla","core_bary","core_yuty","core_basilo","core_angler","core_tuso","core_pt",
    "core_equus","core_spino","core_megatherium","core_golem","core_quetzal","core_trike","core_stego"
)

function Resolve-CreatureId {
    param([string]$WikiName)
    if ([string]::IsNullOrWhiteSpace($WikiName)) { return $null }
    $n = $WikiName.Trim().ToLowerInvariant()
    if ($n -match '^corrupted\s+') { return $null }
    if ($CreatureNameMap.ContainsKey($n)) { return $CreatureNameMap[$n] }
    # Strip common biome/variant prefixes: R-, X-, Aberrant, Tek, VR, Brute, Summoned
    $stripped = ($n -replace '^(r-|x-|aberrant\s+|tek\s+|vr\s+|alpha\s+|malfunctioning\s+)', '').Trim()
    if ($n -match '^alpha\s+') {
        if ($stripped -match 'mosasaur|tuso|leeds|megalodon|karkinos|basilo') { return "nat_alpha_sea" }
        if ($stripped -match 'rex|raptor|carno') { return "nat_alphas" }
        if ($stripped -match 'deathworm') { return "nat_deathworm" }
        return $null
    }
    if ($CreatureNameMap.ContainsKey($stripped)) { return $CreatureNameMap[$stripped] }
    return $null
}

function Classify-ContainerBiome {
    param([string]$Name)
    $l = ([string]$Name).ToLowerInvariant()
    if ($l -match 'deepwater|abyss|trench|underwater.*deep') { return "deep_ocean" }
    if ($l -match 'ocean|sea|water|reef|lagoon|pelagic|arcticwater|bogwater') { return "ocean" }
    if ($l -match 'cave|dungeon|caverns|underground|biozone|elemzone|radzone|hall|grotto|mines|sunken') { return "cave" }
    if ($l -match 'volcan|magma|lava|caldera|ash|sulfur') { return "volcano" }
    if ($l -match 'desert|dunes|badland|oasis|canyon|wasteland|arid|sands') { return "desert" }
    if ($l -match 'snow|arctic|tundra|ice|glacier|frozen') { return "snow" }
    if ($l -match 'redwood') { return "redwood" }
    if ($l -match 'swamp|bog|marsh|mangrove|bayou') { return "swamp" }
    if ($l -match 'mountain|highland|peak|cliff|ridge|summit') { return "mountain" }
    if ($l -match 'forest|jungle|woods|eden|rockwell') { return "forest" }
    if ($l -match 'beach|shore|coast|island|river') { return "beach" }
    if ($l -match 'grass|plain|meadow|steppe|savanna|valley|sanctuary|city|garden') { return "grassland" }
    if ($l -match 'ab_|aber|fertile|biolum|molten|element') { return "aberration" }
    return "land"
}

function Resolve-ResourceKey {
    param([string]$MarkerKey)
    $raw = ([string]$MarkerKey).ToLowerInvariant()
    $isCave = ($raw -match 'cave|underground|subterranean|underwater')
    $base = ($raw -replace '\s+.*$', '').Trim()
    # Strip trailing -cave / -rich etc.
    $resId = $null
    if ($base -match 'rich-metal|metal') { $resId = "res_metal" }
    elseif ($base -match 'crystal') { $resId = "res_crystal" }
    elseif ($base -match 'obsidian') { $resId = "res_obsidian" }
    elseif ($base -match 'oil') { $resId = "res_oil" }
    elseif ($base -match 'silica|pearl-white') { $resId = "res_silica" }
    elseif ($base -match 'black-pearl|blackpearl') { $resId = "res_blackpearl" }
    elseif ($base -match 'sulfur') { $resId = "res_sulfur" }
    elseif ($base -match 'salt') { $resId = "res_salt" }
    elseif ($base -match 'cactus') { $resId = "res_cactus" }
    elseif ($base -match 'ambergris') { $resId = "res_ambergris" }
    elseif ($base -match 'mutagel') { $resId = "res_mutagel" }
    elseif ($base -match 'gem-blue|gem-green|gem-red|blue-gem|green-gem|red-gem') { $resId = "res_gems" }
    elseif ($base -match 'element-shard|element-vein|element-ore|element') { $resId = "res_element" }
    elseif ($base -match 'gas-vein|condensed-gas|congealed-gas') { $resId = "res_gas" }
    elseif ($base -match 'silk') { $resId = "res_silk" }
    elseif ($base -match 'sap|tree-sap') { $resId = "res_sap" }
    elseif ($base -match 'rare-flower') { $resId = "res_rareflower" }
    elseif ($base -match 'rare-mushroom') { $resId = "res_rareshroom" }
    elseif ($base -match 'organic-polymer|polymer') { $resId = "res_orgpoly" }
    elseif ($base -match 'chitin|keratin') { $resId = "res_chitin" }
    if (-not $resId) { return $null }
    return @{ resId = $resId; u = if ($isCave) { 1 } else { 0 } }
}

function Get-WikiPageText {
    param([string]$Title)
    $url = "https://ark.wiki.gg/api.php?action=query&titles=$([Uri]::EscapeDataString($Title))&prop=revisions&rvprop=content&rvslots=main&format=json"
    try {
        $resp = Invoke-RestMethod -Uri $url -Headers $Headers -TimeoutSec 20
        $page = ($resp.query.pages.PSObject.Properties | Select-Object -First 1).Value
        if ($null -eq $page -or $page.PSObject.Properties["missing"]) { return $null }
        if ($page.revisions -and $page.revisions.Count -gt 0) {
            return [string]$page.revisions[0].slots.main.'*'
        }
    } catch {
        Write-Host "  [WARN] Failed fetching $Title : $_" -ForegroundColor Yellow
    }
    return $null
}

function Get-WikiImageUrl {
    param([string[]]$Candidates)
    $joined = ($Candidates | Where-Object { $_ } | Select-Object -Unique) -join "|"
    if (-not $joined) { return $null }
    $url = "https://ark.wiki.gg/api.php?action=query&titles=$([Uri]::EscapeDataString($joined))&prop=imageinfo&iiprop=url|size&iiurlwidth=1024&format=json"
    try {
        $resp = Invoke-RestMethod -Uri $url -Headers $Headers -TimeoutSec 15
        $byTitle = @{}
        foreach ($prop in $resp.query.pages.PSObject.Properties) {
            $p = $prop.Value
            if ($p.imageinfo -and $p.imageinfo.Count -gt 0) {
                $ii = $p.imageinfo[0]
                $chosen = if ($ii.thumburl) { [string]$ii.thumburl } else { [string]$ii.url }
                $normKey = ([string]$p.title).ToLowerInvariant() -replace '_', ' '
                $byTitle[$normKey] = $chosen
            }
        }
        foreach ($cand in $Candidates) {
            $ck = $cand.ToLowerInvariant() -replace '_', ' '
            if ($byTitle.ContainsKey($ck)) { return $byTitle[$ck] }
        }
    } catch {
        Write-Host "  [WARN] Failed image lookup: $_" -ForegroundColor Yellow
    }
    return $null
}

function Build-BaseSpots {
    param([System.Collections.IDictionary]$ResNodes)
    $weights = @{
        "res_metal" = 3.0; "res_crystal" = 2.5; "res_obsidian" = 2.5; "res_oil" = 2.0
        "res_silica" = 1.5; "res_element" = 3.0; "res_gems" = 2.0; "res_blackpearl" = 3.0
    }
    $cands = [System.Collections.Generic.List[object]]::new()
    for ($lat = 10; $lat -le 90; $lat += 16) {
        for ($lon = 10; $lon -le 90; $lon += 16) {
            $nearby = @{}
            $nearbyCave = @{}
            $score = 0.0
            foreach ($rid in $ResNodes.Keys) {
                $pts = $ResNodes[$rid]
                foreach ($pt in $pts) {
                    $plon = [double]$pt[0]; $plat = [double]$pt[1]; $pcnt = [int]$pt[2]; $pu = [int]$pt[3]
                    $dx = $plon - $lon; $dy = $plat - $lat
                    if (($dx * $dx + $dy * $dy) -le 144.0) {
                        if ($pu -eq 1) {
                            $nearbyCave[$rid] = ($nearbyCave[$rid] -as [int]) + $pcnt
                        } else {
                            $nearby[$rid] = ($nearby[$rid] -as [int]) + $pcnt
                            $w = if ($weights.ContainsKey($rid)) { $weights[$rid] } else { 0.5 }
                            $score += $pcnt * $w
                        }
                    }
                }
            }
            if ($score -ge 15) {
                $cands.Add(@{ lat = $lat; lon = $lon; score = [Math]::Round($score, 0); nearby = $nearby; nearbyCave = $nearbyCave })
            }
        }
    }
    $sorted = @($cands | Sort-Object { $_.score } -Descending | Select-Object -First 8)
    $spots = [System.Collections.Generic.List[object]]::new()
    $nameCounts = @{}
    $idx = 0
    foreach ($c in $sorted) {
        $idx++
        $ns = if ($c.lat -lt 36) { "North" } elseif ($c.lat -gt 64) { "South" } else { "" }
        $ew = if ($c.lon -lt 36) { "West" } elseif ($c.lon -gt 64) { "East" } else { "" }
        $reg = if ($ns -and $ew) { "$ns-$ew" } elseif ($ns) { $ns } elseif ($ew) { $ew } else { "Central" }
        $baseLbl = "$reg Resource Hub"
        $nameCounts[$baseLbl] = ($nameCounts[$baseLbl] -as [int]) + 1
        $disp = if ($nameCounts[$baseLbl] -gt 1) { "$baseLbl #$($nameCounts[$baseLbl])" } else { $baseLbl }
        $tier = if ($c.score -ge 450) { "Endgame" } elseif ($c.score -ge 200) { "Mid-Game" } else { "Starter" }
        $topRes = @($c.nearby.Keys | Sort-Object { $c.nearby[$_] } -Descending | Select-Object -First 3 | ForEach-Object { $_ -replace '^res_', '' })
        $spots.Add([ordered]@{
            id         = "base_$idx"
            name       = $disp
            lat        = $c.lat
            lon        = $c.lon
            tier       = $tier
            note       = "Auto-scored top surface hub (score $($c.score)). Strong nearby $($topRes -join ', ') within 12 map units."
            nearby     = $c.nearby
            nearbyCave = $c.nearbyCave
        })
    }
    return @($spots)
}

foreach ($t in $MapTargets) {
    Write-Host "`n=== Building $($t.label) ($($t.key)) ===" -ForegroundColor Cyan

    # 1. Fetch Resource JSON first so we can harvest exact background image names too
    $resText = Get-WikiPageText -Title "Data:Maps/Resources/$($t.wiki)"
    $resJson = $null
    $imgCandidates = [System.Collections.Generic.List[string]]::new()
    foreach ($ic in $t.imgs) { $imgCandidates.Add($ic) }
    if ($resText) {
        try {
            $resJson = $resText | ConvertFrom-Json
            if ($resJson.backgrounds) {
                foreach ($bg in $resJson.backgrounds) {
                    if ($bg.image) {
                        $fn = "File:" + ([string]$bg.image -replace ' ', '_')
                        if (-not $imgCandidates.Contains($fn)) { $imgCandidates.Add($fn) }
                    }
                }
            }
        } catch {
            Write-Host "  [WARN] Failed parsing resource JSON for $($t.key): $_" -ForegroundColor Yellow
            $resJson = $null
        }
    }

    # 2. Download top-down map image
    $imgOut = Join-Path $OutDir "$($t.key).jpg"
    if ($ForceImages -or -not (Test-Path -LiteralPath $imgOut) -or (Get-Item -LiteralPath $imgOut).Length -lt 10000) {
        $imgUrl = Get-WikiImageUrl -Candidates @($imgCandidates)
        if ($imgUrl) {
            try {
                Invoke-WebRequest -Uri $imgUrl -Headers $Headers -OutFile $imgOut -TimeoutSec 30 -UseBasicParsing
                $szKB = [Math]::Round((Get-Item -LiteralPath $imgOut).Length / 1KB, 1)
                Write-Host "  [IMG] Downloaded $($t.key).jpg ($szKB KB)" -ForegroundColor Green
            } catch {
                Write-Host "  [WARN] Failed downloading image $imgUrl : $_" -ForegroundColor Yellow
            }
        } else {
            Write-Host "  [WARN] No wiki image found for $($t.label)" -ForegroundColor Yellow
        }
    } else {
        Write-Host "  [IMG] Already exists: $($t.key).jpg" -ForegroundColor DarkGray
    }

    # 3. Fetch & parse Spawn Map JSON
    $spawnText = Get-WikiPageText -Title "Data:Spawn Map/$($t.wiki)"
    $creatureBoxes = [ordered]@{}
    $creatureSeen  = @{}
    foreach ($cid in $AllCreatureIds) {
        $creatureBoxes[$cid] = [System.Collections.Generic.List[object]]::new()
        $creatureSeen[$cid]  = New-Object 'System.Collections.Generic.HashSet[string]'
    }
    $zoneBuckets = @{}
    $zoneSeen    = @{}

    if ($spawnText) {
        try {
            $spawnArr = $spawnText | ConvertFrom-Json
            foreach ($cont in @($spawnArr)) {
                $cname = [string]$cont.n
                $isUg = if ($cname -match 'Cave|Underground|Dungeon|Abyss|Caverns|Trench|BioZone|ElemZone|RadZone|Hall|Sanctuary_Under|DrakeTrench|Molten') { 1 } else { 0 }
                $biome = Classify-ContainerBiome -Name $cname

                # Collect unique boxes for this container
                $cBoxes = [System.Collections.Generic.List[object]]::new()
                foreach ($sp in @($cont.s)) {
                    foreach ($bx in @($sp.l)) {
                        if (-not $bx -or $bx.Count -lt 4) { continue }
                        $x1 = [Math]::Round([double]$bx[0], 1)
                        $y1 = [Math]::Round([double]$bx[1], 1)
                        $x2 = [Math]::Round([double]$bx[2], 1)
                        $y2 = [Math]::Round([double]$bx[3], 1)
                        $cBoxes.Add(@($x1, $y1, $x2, $y2, $isUg))
                    }
                }
                if ($cBoxes.Count -eq 0) { continue }

                # Record into biome zone buckets for procedural fallback rendering
                if (-not $zoneBuckets.ContainsKey($biome)) {
                    $zoneBuckets[$biome] = [System.Collections.Generic.List[object]]::new()
                    $zoneSeen[$biome]    = New-Object 'System.Collections.Generic.HashSet[string]'
                }
                if ($zoneBuckets[$biome].Count -lt 35) {
                    foreach ($b in $cBoxes) {
                        if ($zoneBuckets[$biome].Count -ge 35) { break }
                        $zk = "$($b[0]),$($b[1]),$($b[2]),$($b[3]),$($b[4])"
                        if ($zoneSeen[$biome].Add($zk)) {
                            $zoneBuckets[$biome].Add($b)
                        }
                    }
                }

                # Collect creature IDs spawned in this container
                $cidsHere = New-Object 'System.Collections.Generic.HashSet[string]'
                foreach ($entry in @($cont.e)) {
                    foreach ($spwn in @($entry.s)) {
                        $cid = Resolve-CreatureId -WikiName ([string]$spwn.n)
                        if ($cid) { [void]$cidsHere.Add($cid) }
                    }
                }
                foreach ($cid in $cidsHere) {
                    $list = $creatureBoxes[$cid]
                    $seen = $creatureSeen[$cid]
                    foreach ($b in $cBoxes) {
                        if ($list.Count -ge 55) { break }
                        $bk = "$($b[0]),$($b[1]),$($b[2]),$($b[3]),$($b[4])"
                        if ($seen.Add($bk)) {
                            $list.Add($b)
                        }
                    }
                }
            }
        } catch {
            Write-Host "  [WARN] Failed parsing spawn map for $($t.key): $_" -ForegroundColor Yellow
        }
    } else {
        Write-Host "  [WARN] No Data:Spawn Map/$($t.wiki) found" -ForegroundColor Yellow
    }

    # 4. Cluster Resource markers (2.5-unit grid)
    $rawResBuckets = @{}
    $resRawCounts  = [ordered]@{}
    $resLayerCnts  = [ordered]@{}
    if ($resJson -and $resJson.markers) {
        foreach ($prop in $resJson.markers.PSObject.Properties) {
            $rk = Resolve-ResourceKey -MarkerKey $prop.Name
            if (-not $rk) { continue }
            $rid = $rk.resId; $u = $rk.u
            if (-not $rawResBuckets.ContainsKey($rid)) {
                $rawResBuckets[$rid] = @{ surf = @{}; cave = @{} }
                $resRawCounts[$rid] = 0
                $resLayerCnts[$rid] = @(0, 0)
            }
            $bucket = if ($u -eq 1) { $rawResBuckets[$rid].cave } else { $rawResBuckets[$rid].surf }
            foreach ($mk in @($prop.Value)) {
                if ($null -eq $mk.lat -or $null -eq $mk.lon) { continue }
                $plat = [double]$mk.lat; $plon = [double]$mk.lon
                $gx = [Math]::Round($plon / 2.5, 0) * 2.5
                $gy = [Math]::Round($plat / 2.5, 0) * 2.5
                $gk = "$gx,$gy"
                if (-not $bucket.ContainsKey($gk)) {
                    $bucket[$gk] = @{ sx = 0.0; sy = 0.0; n = 0 }
                }
                $bucket[$gk].sx += $plon
                $bucket[$gk].sy += $plat
                $bucket[$gk].n++
                $resRawCounts[$rid]++
                $resLayerCnts[$rid][$u]++
            }
        }
    }

    $resNodesOut = [ordered]@{}
    foreach ($rid in $rawResBuckets.Keys) {
        $merged = [System.Collections.Generic.List[object]]::new()
        $surfTop = @($rawResBuckets[$rid].surf.Values | Sort-Object { $_.n } -Descending | Select-Object -First 90)
        foreach ($pt in $surfTop) {
            $merged.Add(@([Math]::Round($pt.sx / $pt.n, 1), [Math]::Round($pt.sy / $pt.n, 1), [int]$pt.n, 0))
        }
        $caveTop = @($rawResBuckets[$rid].cave.Values | Sort-Object { $_.n } -Descending | Select-Object -First 35)
        foreach ($pt in $caveTop) {
            $merged.Add(@([Math]::Round($pt.sx / $pt.n, 1), [Math]::Round($pt.sy / $pt.n, 1), [int]$pt.n, 1))
        }
        $resNodesOut[$rid] = $merged
    }

    # 5. Fetch Exploration JSON for caves & obelisks
    $cavesOut = [System.Collections.Generic.List[object]]::new()
    $obelisksOut = [System.Collections.Generic.List[object]]::new()
    $expText = Get-WikiPageText -Title "Data:Maps/Exploration/$($t.wiki)"
    if ($expText) {
        try {
            $expJson = $expText | ConvertFrom-Json
            $caveSeen = New-Object 'System.Collections.Generic.HashSet[string]'
            if ($expJson.markers) {
                foreach ($prop in $expJson.markers.PSObject.Properties) {
                    $mkName = $prop.Name.ToLowerInvariant()
                    if ($mkName -match 'cave-entrance|artifact-cave|cave') {
                        foreach ($mk in @($prop.Value)) {
                            if ($cavesOut.Count -ge 40) { break }
                            if ($null -eq $mk.lat -or $null -eq $mk.lon) { continue }
                            $clon = [Math]::Round([double]$mk.lon, 1)
                            $clat = [Math]::Round([double]$mk.lat, 1)
                            $ck = "$clon,$clat"
                            if ($caveSeen.Add($ck)) { $cavesOut.Add(@($clon, $clat)) }
                        }
                    }
                    elseif ($mkName -match 'obelisk') {
                        foreach ($mk in @($prop.Value)) {
                            if ($null -eq $mk.lat -or $null -eq $mk.lon) { continue }
                            $col = if ($mkName -match 'red') { "#ef4444" } elseif ($mkName -match 'green') { "#22c55e" } elseif ($mkName -match 'blue') { "#38bdf8" } else { "#a855f7" }
                            $oname = if ($mk.name) { [string]$mk.name } else { "Obelisk" }
                            $obelisksOut.Add([ordered]@{ name = $oname; lon = [Math]::Round([double]$mk.lon, 1); lat = [Math]::Round([double]$mk.lat, 1); color = $col })
                        }
                    }
                }
            }
        } catch { }
    }

    # 6. Auto-score top base spots
    $baseSpots = Build-BaseSpots -ResNodes $resNodesOut

    # Build final compact creatureBoxes & containerZones
    $cbOut = [ordered]@{}
    $nonEmptyCreatures = 0
    foreach ($cid in $AllCreatureIds) {
        $arr = @($creatureBoxes[$cid])
        if ($arr.Count -gt 0) { $nonEmptyCreatures++ }
        $cbOut[$cid] = $arr
    }
    $czOut = [System.Collections.Generic.List[object]]::new()
    foreach ($bname in ($zoneBuckets.Keys | Sort-Object)) {
        $zArr = @($zoneBuckets[$bname])
        if ($zArr.Count -gt 0) {
            $czOut.Add([ordered]@{ biome = $bname; boxes = $zArr })
        }
    }

    $doc = [ordered]@{
        source              = "ark.wiki.gg Spawn & DataMaps Resources"
        creatureBoxes       = $cbOut
        resourceNodes       = $resNodesOut
        resourceRawCounts   = $resRawCounts
        resourceLayerCounts = $resLayerCnts
        undergroundNote     = "Exact wiki surface vs cave resource tags."
        baseSpots           = $baseSpots
        obelisks            = @($obelisksOut)
        caves               = @($cavesOut)
        containerZones      = @($czOut)
    }

    $jsonOut = Join-Path $OutDir "$($t.key).json"
    $compact = $doc | ConvertTo-Json -Depth 8 -Compress
    [System.IO.File]::WriteAllText($jsonOut, $compact, $Utf8NoBom)
    $jKB = [Math]::Round((Get-Item -LiteralPath $jsonOut).Length / 1KB, 1)
    Write-Host ("  [JSON] Saved {0}.json ({1} KB) | creatures={2} | resources={3} | bases={4} | caves={5}" -f $t.key, $jKB, $nonEmptyCreatures, $resNodesOut.Count, $baseSpots.Count, $cavesOut.Count) -ForegroundColor Green
}
Write-Host "`nDone building official DLC maps." -ForegroundColor Cyan
