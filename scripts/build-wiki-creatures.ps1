# Build vercel-portal/public/ark-creatures-extra.js from official ark.wiki.gg tables.
# Strictly ASCII, UTF-8 without BOM.

param(
    [string]$OutPath = (Join-Path (Split-Path $PSScriptRoot -Parent) "vercel-portal\public\ark-creatures-extra.js")
)

$ErrorActionPreference = "Stop"
$Headers = @{ "User-Agent" = "ArkManager/1.0" }

function Get-WikiPageHtml {
    param([string]$Page)
    $url = "https://ark.wiki.gg/api.php?action=parse&page=$([System.Uri]::EscapeDataString($Page))&prop=text&format=json"
    $resp = Invoke-RestMethod -Uri $url -Headers $Headers -TimeoutSec 20
    return [string]$resp.parse.text.'*'
}

function Strip-Html {
    param([string]$S)
    if ([string]::IsNullOrEmpty($S)) { return "" }
    $t = [regex]::Replace($S, '<[^>]+>', ' ')
    $t = [System.Net.WebUtility]::HtmlDecode($t)
    $t = $t -replace '\u00a0', ' '
    $t = $t -replace '\s+', ' '
    return $t.Trim()
}

function To-AsciiText {
    param([string]$S)
    if ([string]::IsNullOrEmpty($S)) { return "" }
    $t = $S -replace '[\u2013\u2014]', '-'
    $t = $t -replace '[\u2018\u2019]', "'"
    $t = $t -replace '[\u201C\u201D]', '"'
    $t = $t -replace '\u00D7', 'x'
    $t = $t -replace '[^\x20-\x7E]', ''
    return ($t -replace '\s+', ' ').Trim()
}

function Convert-TimeToMinutes {
    param([string]$Raw)
    if ([string]::IsNullOrWhiteSpace($Raw)) { return 0 }
    $s = (Strip-Html $Raw).ToLowerInvariant()
    $total = 0.0
    if ($s -match '(\d+)\s*d') { $total += ([double]$Matches[1]) * 1440.0 }
    if ($s -match '(\d+):(\d+):(\d+)') {
        $total += ([double]$Matches[1]) * 60.0 + ([double]$Matches[2]) + ([double]$Matches[3]) / 60.0
    }
    elseif ($s -match '(\d+):(\d+)') {
        $total += ([double]$Matches[1]) * 60.0 + ([double]$Matches[2])
    }
    return [int][math]::Round($total)
}

function Normalize-Slug {
    param([string]$Name)
    $s = $Name.ToLowerInvariant()
    $s = $s -replace '[^a-z0-9]+', '_'
    return $s.Trim('_')
}

function Normalize-WikiName {
    param([string]$Name)
    $s = $Name.ToLowerInvariant()
    $s = $s -replace '\([^)]*\)', ''
    $s = $s -replace '[^a-z0-9]+', ''
    return $s
}

function Normalize-MatName {
    param([string]$Title)
    $t = To-AsciiText (Strip-Html $Title)
    if ($t -match 'Wood or Fungal Wood') { return @('Wood', $null) }
    if ($t -match 'Chitin or Keratin') { return @('Chitin', 'res_chitin') }
    if ($t -match 'Polymer, Organic Polymer') { return @('Polymer', 'res_orgpoly') }
    if ($t -match 'Metal Ingot') { return @('Metal Ingot', 'res_metal') }
    if ($t -eq 'Metal') { return @('Metal Ingot', 'res_metal') }
    if ($t -match 'Cementing Paste') { return @('Cementing Paste', 'res_paste') }
    if ($t -match 'Silica Pearl') { return @('Silica Pearls', 'res_silica') }
    if ($t -match 'Black Pearl') { return @('Black Pearls', 'res_blackpearl') }
    if ($t -match 'Crystal') { return @('Crystal', 'res_crystal') }
    if ($t -match 'Obsidian') { return @('Obsidian', 'res_obsidian') }
    if ($t -match 'Oil') { return @('Oil', 'res_oil') }
    if ($t -match 'Fungal Wood') { return @('Fungal Wood', 'res_fungal') }
    if ($t -match 'Blue Gem') { return @('Blue Gem', 'res_gems') }
    if ($t -match 'Green Gem') { return @('Green Gem', 'res_gems') }
    if ($t -match 'Red Gem') { return @('Red Gem', 'res_gems') }
    if ($t -match 'Silk') { return @('Silk', 'res_silk') }
    if ($t -match 'Sulfur') { return @('Sulfur', 'res_sulfur') }
    if ($t -match 'Clay') { return @('Clay', 'res_clay') }
    if ($t -match 'Chitin') { return @('Chitin', 'res_chitin') }
    if ($t -match 'Element Dust') { return @('Element Dust', 'res_el_dust') }
    if ($t -match 'Element') { return @('Element', 'res_element') }
    if ($t -match 'Polymer') { return @('Polymer', 'res_orgpoly') }
    if ($t -match 'Electronics') { return @('Electronics', 'res_electronics') }
    if ($t -match 'Pelt|Hair|Wool') { return @('Pelt / Hair / Wool', 'res_pelt') }
    if ($t -match 'Hide') { return @('Hide', $null) }
    if ($t -match 'Fiber') { return @('Fiber', $null) }
    if ($t -match 'Thatch') { return @('Thatch', $null) }
    if ($t -match 'Wood') { return @('Wood', $null) }
    if ($t -match 'Stone') { return @('Stone', $null) }
    if ($t -match 'Flint') { return @('Flint', $null) }
    if ($t -match 'Sand') { return @('Sand', 'res_sand') }
    if ($t -match 'Sap') { return @('Sap', 'res_sap') }
    if ($t -match 'Keratin') { return @('Chitin', 'res_chitin') }
    if ($t -match 'Organic Polymer') { return @('Polymer', 'res_orgpoly') }
    return @($t, $null)
}

Write-Host "Fetching 6 official ark.wiki.gg pages..."
$htmlCreatures = Get-WikiPageHtml "Creatures"
$htmlStats     = Get-WikiPageHtml "Base_creature_statistics"
$htmlBreeding  = Get-WikiPageHtml "Breeding"
$htmlSaddles   = Get-WikiPageHtml "Saddles"
$htmlCarry     = Get-WikiPageHtml "List_of_carryable_creatures"
$htmlTaming    = Get-WikiPageHtml "Taming"

# 1. Parse Base_creature_statistics (table#0)
$statsByName = @{}
$statTbl = ([regex]::Matches($htmlStats, '(?s)<table[^>]*>(.*?)</table>'))[0].Groups[1].Value
foreach ($row in [regex]::Matches($statTbl, '(?s)<tr[^>]*>(.*?)</tr>')) {
    $tds = [regex]::Matches($row.Groups[1].Value, '(?s)<td[^>]*>(.*?)</td>')
    if ($tds.Count -lt 22) { continue }
    $rawName = Strip-Html $tds[0].Groups[1].Value
    if ($rawName -match '\(') { continue } # skip Aberrant/X/R/Tek variants in base lookup
    $norm = Normalize-WikiName $rawName
    if (-not $norm -or $statsByName.ContainsKey($norm)) { continue }
    $hp = 0.0; $hpW = 0.0; $torp = 0.0
    [void][double]::TryParse((Strip-Html $tds[1].Groups[1].Value -replace ',',''), [ref]$hp)
    [void][double]::TryParse((Strip-Html $tds[2].Groups[1].Value -replace ',',''), [ref]$hpW)
    $tIdx = $tds.Count - 2
    [void][double]::TryParse((Strip-Html $tds[$tIdx].Groups[1].Value -replace ',',''), [ref]$torp)
    if ($hp -gt 0) {
        $statsByName[$norm] = @{
            baseHp     = [math]::Round($hp, 1)
            hpPerLvl   = [math]::Round($hpW, 1)
            baseTorpor = [math]::Round($(if ($torp -gt 0) { $torp } else { 150 }), 1)
        }
    }
}
Write-Host "Parsed Base Stats: $($statsByName.Count)"

# 2. Parse Breeding (egg table#4 + gestation table#5)
$breedByName = @{}
$brTables = [regex]::Matches($htmlBreeding, '(?s)<table[^>]*>(.*?)</table>')
if ($brTables.Count -gt 4) {
    foreach ($row in [regex]::Matches($brTables[4].Groups[1].Value, '(?s)<tr[^>]*>(.*?)</tr>')) {
        $tds = [regex]::Matches($row.Groups[1].Value, '(?s)<td[^>]*>(.*?)</td>')
        if ($tds.Count -lt 10) { continue }
        $rawName = Strip-Html $tds[0].Groups[1].Value
        $norm = Normalize-WikiName $rawName
        if (-not $norm -or $breedByName.ContainsKey($norm)) { continue }
        $minC = 0.0; $maxC = 0.0
        $okMin = [double]::TryParse((Strip-Html $tds[1].Groups[1].Value), [ref]$minC)
        $okMax = [double]::TryParse((Strip-Html $tds[2].Groups[1].Value), [ref]$maxC)
        $hatchMin = Convert-TimeToMinutes $tds[5].Groups[1].Value
        $matMin = Convert-TimeToMinutes $tds[9].Groups[1].Value
        $inc = if ($okMin -and $okMax) { @{ type = "egg"; minC = $minC; maxC = $maxC } } else { $null }
        $breedByName[$norm] = @{ hatchMin = $hatchMin; matureMin = $matMin; incubation = $inc }
    }
}
if ($brTables.Count -gt 5) {
    foreach ($row in [regex]::Matches($brTables[5].Groups[1].Value, '(?s)<tr[^>]*>(.*?)</tr>')) {
        $tds = [regex]::Matches($row.Groups[1].Value, '(?s)<td[^>]*>(.*?)</td>')
        if ($tds.Count -lt 6) { continue }
        $rawName = Strip-Html $tds[0].Groups[1].Value
        $norm = Normalize-WikiName $rawName
        if (-not $norm -or $breedByName.ContainsKey($norm)) { continue }
        $hatchMin = Convert-TimeToMinutes $tds[1].Groups[1].Value
        $matMin = Convert-TimeToMinutes $tds[5].Groups[1].Value
        $breedByName[$norm] = @{ hatchMin = $hatchMin; matureMin = $matMin; incubation = @{ type = "gestation" } }
    }
}
Write-Host "Parsed Breeding entries: $($breedByName.Count)"

# 3. Parse Saddles (table#0)
$saddlesByName = @{}
$sadTbl = ([regex]::Matches($htmlSaddles, '(?s)<table[^>]*>(.*?)</table>'))[0].Groups[1].Value
foreach ($row in [regex]::Matches($sadTbl, '(?s)<tr[^>]*>(.*?)</tr>')) {
    $tds = [regex]::Matches($row.Groups[1].Value, '(?s)<td[^>]*>(.*?)</td>')
    if ($tds.Count -lt 5) { continue }
    $sName = To-AsciiText (Strip-Html $tds[0].Groups[1].Value)
    if ($sName -match '(Platform Saddle|Tek Saddle|Skin|Helmet|Costume|Minigun|Bionic)') {
        if ($sName -notmatch '^Titanosaur Platform Saddle$') { continue }
    }
    if ($sName -notmatch '^(.+?)\s+(?:Platform\s+)?Saddle$') { continue }
    $cName = $Matches[1].Trim()
    $aliasMap = @{ 'bronto'='brontosaurus'; 'carno'='carnotaurus'; 'mosa'='mosasaurus'; 'paracer'='paraceratherium'; 'trike'='triceratops'; 'spino'='spinosaur'; 'giga'='giganotosaurus'; 'anky'='ankylosaurus'; 'doed'='doedicurus'; 'ptera'='pteranodon'; 'thyla'='thylacoleo'; 'bary'='baryonyx'; 'argy'='argentavis'; 'theri'='therizinosaur'; 'stego'='stegosaurus'; 'yuty'='yutyrannus' }
    $norm = Normalize-WikiName $cName
    if ($aliasMap.ContainsKey($norm)) { $norm = $aliasMap[$norm] }
    if ($saddlesByName.ContainsKey($norm)) { continue }
    $lvl = 0
    [void][int]::TryParse((Strip-Html $tds[1].Groups[1].Value), [ref]$lvl)
    if ($lvl -le 0) { continue }
    $station = To-AsciiText (Strip-Html $tds[4].Groups[1].Value)
    if ($station -match 'Smithy') { $station = 'Smithy' }
    elseif ($station -match 'Fabricator') { $station = 'Fabricator' }
    elseif ($station -match 'Tek Replicator') { $station = 'Tek Replicator' }
    elseif ($station -match 'Inventory') { $station = 'Inventory' }
    elseif (-not $station) { $station = 'Smithy' }
    $ingHtml = $tds[3].Groups[1].Value
    $mats = [System.Collections.Generic.List[object]]::new()
    foreach ($im in [regex]::Matches($ingHtml, 'title="([^"]+)"[^>]*>.*?</a>\s*(?:&#215;|\u00D7|x)\s*(\d+)')) {
        $qty = [int]$im.Groups[2].Value
        $nm = Normalize-MatName $im.Groups[1].Value
        $mats.Add(@($qty, $nm[0], $nm[1]))
    }
    if ($mats.Count -gt 0) {
        $saddlesByName[$norm] = @{ lvl = $lvl; station = $station; mats = @($mats) }
    }
}
Write-Host "Parsed Saddles: $($saddlesByName.Count)"

# 4. Parse List_of_carryable_creatures (table#0)
$carryByName = @{}
$carrierMap = @{
    'Human' = 'human'; 'Kaprosuchus' = 'kapro'; 'Megalosaurus' = 'megalo';
    'Mammoth' = 'mammoth'; 'Karkinos' = 'karkinos'; 'Tapejara' = 'tapejara';
    'Pteranodon' = 'pt'; 'Griffin' = 'griffin'; 'Tropeognathus' = 'tropeo';
    'Argentavis' = 'argy'; 'Crystal Wyvern' = 'cwyvern'; 'Wyvern' = 'wyvern';
    'Quetzal' = 'quetzal'; 'Tusoteuthis' = 'tuso'
}
$carryTbl = ([regex]::Matches($htmlCarry, '(?s)<table[^>]*>(.*?)</table>'))[0].Groups[1].Value
foreach ($row in [regex]::Matches($carryTbl, '(?s)<tr[^>]*>(.*?)</tr>')) {
    $tds = [regex]::Matches($row.Groups[1].Value, '(?s)<t[dh][^>]*>(.*?)</t[dh]>')
    if ($tds.Count -lt 19) { continue }
    $rawName = Strip-Html $tds[0].Groups[1].Value
    $norm = Normalize-WikiName $rawName
    if (-not $norm -or $carryByName.ContainsKey($norm)) { continue }
    $dw = 0.0
    [void][double]::TryParse((Strip-Html $tds[3].Groups[1].Value -replace ',',''), [ref]$dw)
    $list = [System.Collections.Generic.List[string]]::new()
    for ($i = 4; $i -lt $tds.Count; $i++) {
        $inner = $tds[$i].Groups[1].Value
        if ($inner -match 'X mark\.svg') { continue }
        $tm = [regex]::Match($inner, 'title="([^"]+)"')
        if ($tm.Success -and $carrierMap.ContainsKey($tm.Groups[1].Value)) {
            $k = $carrierMap[$tm.Groups[1].Value]
            if (-not $list.Contains($k)) { $list.Add($k) }
        }
    }
    $carryByName[$norm] = @{ dw = $(if ($dw -gt 0) { [int][math]::Round($dw) } else { $null }); by = @($list) }
}
Write-Host "Parsed Carryable entries: $($carryByName.Count)"

# 5. Parse Taming preferred kibble (tables#7 & #8)
$kibbleByName = @{}
$tameTables = [regex]::Matches($htmlTaming, '(?s)<table[^>]*>(.*?)</table>')
foreach ($ti in @(7, 8)) {
    if ($tameTables.Count -le $ti) { continue }
    foreach ($row in [regex]::Matches($tameTables[$ti].Groups[1].Value, '(?s)<tr[^>]*>(.*?)</tr>')) {
        $tds = [regex]::Matches($row.Groups[1].Value, '(?s)<td[^>]*>(.*?)</td>')
        if ($tds.Count -lt 7) { continue }
        $rawName = Strip-Html $tds[0].Groups[1].Value
        $norm = Normalize-WikiName $rawName
        $pref = Strip-Html $tds[6].Groups[1].Value
        $kKey = switch -Regex ($pref) {
            'Extraordinary Kibble' { 'kibble_extra' }
            'Exceptional Kibble'   { 'kibble_except' }
            'Superior Kibble'      { 'kibble_sup' }
            'Regular Kibble'       { 'kibble_reg' }
            'Simple Kibble'        { 'kibble_simple' }
            'Basic Kibble'         { 'kibble_basic' }
            default                { $null }
        }
        if ($norm -and $kKey -and -not $kibbleByName.ContainsKey($norm)) {
            $kibbleByName[$norm] = $kKey
        }
    }
}
Write-Host "Parsed Taming Kibble mappings: $($kibbleByName.Count)"

# Existing creatures in ark-data.js (skip these)
$existingNorms = [System.Collections.Generic.HashSet[string]]::new()
@(
    'Maewing','Andrewsarchus','Sinomacrops','Tropical Crystal Wyvern','Blood Crystal Wyvern','Ember Crystal Wyvern','Crystal Wyvern',
    'Dinopithecus','Fjordhawk','Tropeognathus','Rhyniognatha','Shadowmane','Amargasaurus','Carcharodontosaurus','Voidwyrm',
    'Desmodus','Noglin','Megachelon','Astrocetus','Astrodelphis','Enforcer','Scout',
    'Rock Drake','Reaper','Reaper Queen','Reaper King','Magmasaur','Managarmr','Snow Owl','Velonasaur','Gacha','Gasbags',
    'Bloodstalker','Ferox','Griffin','Deinonychus','Fire Wyvern','Wyvern','Deathworm','Phoenix','Basilisk','Seeker','Titanoboa',
    'Rex','Giganotosaurus','Argentavis','Ankylosaurus','Doedicurus','Castoroides','Therizinosaur','Thylacoleo','Baryonyx',
    'Yutyrannus','Basilosaurus','Anglerfish','Tusoteuthis','Pteranodon','Equus','Spino','Spinosaur','Megatherium',
    'Rock Elemental','Quetzal','Triceratops','Stegosaurus',
    # Skip non-Dododex ambient fish/parasites
    'Coelacanth','Piranha','Sabertooth Salmon','Trilobite','Leech','Lamprey'
) | ForEach-Object { [void]$existingNorms.Add((Normalize-WikiName $_)) }

# Exact non-KO overrides for ASE creatures
$specialOverrides = @{
    'moschops' = @{ tt='passive'; sf=@('mejo','raw_meat','prime','sap','honey','rare_flower'); ts='Passive tame that asks for a random food (berries, meat, honey, sap, prime, flowers, or polymer). Use a cryopod/re-roll if it asks for something hard.' }
    'ovis' = @{ tt='passive'; sf=@('veggie_cake'); ts='Passive-feed a Sweet Vegetable Cake to tame instantly. Shear with Scissors for Wool or harvest for Raw Mutton.' }
    'ichthyosaurus' = @{ tt='passive'; sf=@('kibble_simple','mutton','prime','raw_meat'); ts='Put Simple Kibble or Mutton/Meat in your last hotbar slot and swim gently beside it to feed.' }
    'otter' = @{ tt='special'; sf=@('raw_fish'); ts='Kill nearby Coelacanth/Salmon, drag the dead fish corpse to the Otter, and press E to feed it until tamed.' }
    'achatina' = @{ tt='ko'; sf=@('veggie_cake'); ts='Knock out gently with Tranq Darts/Arrows, then feed ONLY Sweet Vegetable Cakes. Produces free Achatina Paste!' }
    'araneo' = @{ tt='passive'; sf=@('rotten','chitin'); ts='Wear Bug Repellant + Ghillie armor inside caves and passively feed Spoiled Meat.' }
    'arthropluera' = @{ tt='passive'; sf=@('broth','rotten'); ts='Use Bug Repellant + Ghillie, stay crouched behind it, and feed Broth of Enlightenment (fastest) or Spoiled Meat.' }
    'chalicotherium' = @{ tt='passive'; sf=@('beer'); ts='Crouch behind it with Ghillie and passively feed Beer Jars (or Stimberries slowly).' }
    'diplodocus' = @{ tt='passive'; sf=@('kibble_reg','crops','mejo'); ts='Can be passive-fed Regular Kibble/Crops/Mejoberries OR knocked out normally.' }
    'dungbeetle' = @{ tt='passive'; sf=@('rotten'); ts='Passively feed Feces (Large/Medium best) or Spoiled Meat. Converts poop into Fertilizer & Oil!' }
    'electrophorus' = @{ tt='passive'; sf=@('biotoxin_food','mutton','prime','raw_meat'); ts='Swim near it (careful of shock) and passive-feed Bio Toxin or Mutton.' }
    'giantbee' = @{ tt='passive'; sf=@('rare_flower'); ts='Break the Beehive (wear Ghillie + Bug Repellant) so the Queen Bee emerges, then passive-feed Rare Flowers.' }
    'gigantopithecus' = @{ tt='passive'; sf=@('kibble_reg','mejo','berry'); ts='Put Regular Kibble or Mejoberries in your last slot, crouch in Ghillie behind it, and do not touch it.' }
    'hesperornis' = @{ tt='special'; sf=@('raw_fish'); ts='Drag dead fish corpses to it on water/land and press E to feed. Lays Golden Hesperornis Eggs!' }
    'hyaenodon' = @{ tt='passive'; sf=@('raw_meat'); ts='Crouch in Ghillie armor behind a lone Hyaenodon and repeatedly press E to pet it every ~30s.' }
    'karkinos' = @{ tt='ko'; sf=@('rotten','raw_meat'); ts='Hit its shell (NOT legs) with Cannon or Catapult boulders to knock it out! Holds 2 creatures at once.' }
    'liopleurodon' = @{ tt='passive'; sf=@('honey'); ts='Passive-feed Giant Bee Honey. Temporary 30-minute magical tame that boosts loot crate quality!' }
    'lystrosaurus' = @{ tt='passive'; sf=@('rare_flower','mejo','berry'); ts='Passive-feed Rare Flowers or Mejoberries. Petting it boosts XP for nearby dinos!' }
    'manta' = @{ tt='passive'; sf=@('angler_gel'); ts='Trap in shallow water, wear Bug Repellant/Scuba, and passively feed AnglerGel.' }
    'mantis' = @{ tt='passive'; sf=@('deathworm_horn'); ts='Use Bug Repellant + Ghillie armor in the desert and passively feed Deathworm Horns!' }
    'mesopithecus' = @{ tt='passive'; sf=@('kibble_basic','mejo','berry'); ts='Crouch quietly behind it and passively feed Basic Kibble or Mejoberries.' }
    'onyc' = @{ tt='passive'; sf=@('mutton','prime','raw_meat'); ts='Use Bug Repellant in caves so bats stay neutral, then crouch beside one to feed Mutton/Meat.' }
    'oviraptor' = @{ tt='ko'; sf=@('egg_any'); ts='Knock out and feed fertilized/unfertilized eggs (Giga/Quetzal/Rex eggs fastest). Boosts nearby egg laying!' }
    'pegomastax' = @{ tt='passive'; sf=@('mejo','berry'); ts='Put Mejoberries in your last hotbar slot and let it steal from you until tamed!' }
    'rollrat' = @{ tt='passive'; sf=@('honey'); ts='Wait for it to burrow underground, then toss Giant Bee Honey near its hole and feed quickly.' }
    'teksp' = @{ tt='special'; sf=@('mutagel'); ts='' }
    'tekstryder' = @{ tt='special'; sf=@('mutagel'); ts='Complete Genesis Part 2 missions to unlock hacking, then follow the rhythm prompt with Mutagel to hack it.' }
    'titanosaur' = @{ tt='ko'; sf=@('raw_meat'); ts='Knock out with Cannon/Mek/Rocket hits to the head. Massive temporary raid tame (does not eat normally).' }
    'troodon' = @{ tt='special'; sf=@('corpse'); ts='Let the wild Troodon kill your own tamed creatures (especially high-drag-weight babies/adults) at night!' }
    'vulture' = @{ tt='passive'; sf=@('rotten'); ts='Walk near a calm Vulture with Spoiled Meat in your last hotbar slot (crouch/Ghillie helps).' }
    'archaeopteryx' = @{ tt='ko'; sf=@('chitin'); ts='Knock out gently and feed Chitin. Acts as a living parachute & auto-collects Tree Sap!' }
    'procoptodon' = @{ tt='ko'; sf=@('rare_mushroom','crops'); ts='Knock out and feed Rare Mushrooms (or Plant Species X Seeds). Pouch doubles baby imprint boost!' }
    'deserttitan' = @{ tt='special'; sf=@('element'); ts='Use lightning attacks to break the 3 corrupted nodes on its wings/tail during the Extinction boss fight.' }
    'foresttitan' = @{ tt='special'; sf=@('element'); ts='Destroy the 3 corrupted nodes on its shoulders and chin during the Extinction boss fight.' }
    'icetitan' = @{ tt='special'; sf=@('element'); ts='Destroy the 3 corrupted nodes on its ankle, shoulder, and chest during the Extinction boss fight.' }
    'diplocaulus' = @{ tt='ko'; sf=@('kibble_simple','mutton','prime','raw_meat'); ts='Knock out gently in swamps. Provides free infinite underwater oxygen when riding!' }
}

# Notable rare/tier classifications
$rareSet = @('allosaurus','brontosaurus','chalicotherium','daeodon','dunkleosteus','giantbee','karkinos','liopleurodon','mantis','megalania','megalosaurus','mosasaurus','plesiosaur','purlovia','rollrat','tekstryder','titanosaur','deserttitan','foresttitan','icetitan')
$ultraSet = @('liopleurodon','titanosaur','deserttitan','foresttitan','icetitan','tekstryder')
$uncommonSet = @('beelzebufo','carnotaurus','direbear','direwolf','dungbeetle','gigantopithecus','hyaenodon','kaprosuchus','kentrosaurus','mammoth','megaloceros','megalodon','oviraptor','ovis','pachyrhinosaurus','paraceratherium','pelagornis','procoptodon','pulmonoscorpius','ravager','sabertooth','sarco','tapejara','terrorbird','thornydragon','troodon','woollyrhino')

# Concise gameplay notes for common/requested ASE creatures
$notesMap = @{
    'achatina' = 'Passive Achatina Paste & Organic Polymer producer. Set on wandering inside a fenced pen!'
    'allosaurus' = 'Pack-boosted bleed predator; Alpha Allo deals massive gnash damage.'
    'araneo' = 'Web-shooting cave spider that slows targets.'
    'archaeopteryx' = 'Living parachute glider; automatically harvests Sap on wandering near Redwood trees.'
    'arthropluera' = 'Acid-spit centipede that destroys metal & tek structures!'
    'beelzebufo' = 'Fast swamp frog that turns eaten insects straight into Cementing Paste!'
    'brontosaurus' = 'Ultimate berry harvester and mobile platform saddle base.'
    'bulbdog' = 'Cute Charge Light shoulder pet for Aberration caves & Reapers.'
    'carbonemys' = 'High-HP turtle tank for soaking turrets and taming Tusoteuthis.'
    'carnotaurus' = 'Agile early-mid carnivore with bleed headbutt attack.'
    'chalicotherium' = 'Boulder-throwing siege herbivore (loves Beer!).'
    'compy' = 'Tiny pack shoulder pet with swarm damage bonus.'
    'daeodon' = 'Essential boss healer pig - fill with Raw Meat/Kibble for AoE HP regen.'
    'deserttitan' = 'Extinction flying boss tame with massive lightning strikes & platform saddle.'
    'dilophosaur' = 'Classic starter spit-venom turret & Extra Small egg layer.'
    'dimetrodon' = 'Living Air Conditioner! Pump Melee Damage % to incubate any egg.'
    'dimorphodon' = 'Deadly shoulder-launched flying swarm attacker.'
    'diplocaulus' = 'Living SCUBA tank - lets you breathe underwater indefinitely while riding.'
    'diplodocus' = 'Massive passenger bus (11 riders) with harmless knockback nudge.'
    'direbear' = 'Fast berry/fiber/honey collector (immune to bee stings!) with heavy swipe.'
    'direwolf' = 'No saddle needed; strong cave pack hunter that sniffs Explorer Notes & wounded dinos.'
    'dodo' = 'Classic beach companion & #1 easiest Extra Small Egg farm.'
    'dungbeetle' = 'Turns Dino Feces into Fertilizer & free Oil automatically on wandering!'
    'dunkleosteus' = 'Armored submarine harvester - #1 underwater Metal, Oil & Stone farmer.'
    'electrophorus' = 'Shocking eel that stuns ocean predators and alphas.'
    'featherlight' = 'Flying Charge Light shoulder pet for Aberration.'
    'foresttitan' = 'Extinction giant tree boss tame with massive vine grabs.'
    'gallimimus' = 'Fastest sprinting 3-seater land mount in ARK.'
    'giantbee' = 'Place Queen Bee to create a working Beehive that generates Giant Bee Honey.'
    'gigantopithecus' = 'Auto-harvests Fiber on wandering and throws players across gaps!'
    'glowtail' = 'Lizard Charge Light shoulder pet for Aberration.'
    'hesperornis' = 'Lays Golden Eggs (huge XP boost!) and cooks killed fish into Organic Polymer.'
    'hyaenodon' = 'Pack wolf with meatpack saddle (doubles meat spoil timer + heals on kills).'
    'icetitan' = 'Extinction frost boss tame with devastating ice-breath & leap smash.'
    'ichthyornis' = 'Shoulder gull that fetches Prime Fish Meat & kills small prey automatically.'
    'ichthyosaurus' = 'Friendly dolphin - fast starter ocean scout & passive tame.'
    'iguanodon' = 'Infinite sprinting stamina on four legs; turns berries into Seeds instantly!'
    'jerboa' = 'Adorable shoulder pet that warns you of upcoming weather storms.'
    'kairuku' = 'Penguin farm - breed for Organic Polymer & warm insulation bonus.'
    'kaprosuchus' = 'Ambush swamp croc that leaps and snatches riders straight off mounts!'
    'karkinos' = 'Dual-claw cave crab - carries & throws 2 medium dinos at once!'
    'kentrosaurus' = 'Reflects melee damage back at attackers with bleeding spikes.'
    'liopleurodon' = 'Rare temporary 30-min magic dolphin that upgrades underwater/supply crate loot!'
    'lystrosaurus' = 'Pet it for a massive XP boost aura around your base & baby dinos.'
    'mammoth' = '#1 Wood harvester with 75% weight reduction, war-drum buff & trunk grab.'
    'manta' = 'Blazing-fast shallow-water glider ray (watch out for beaching!).'
    'mantis' = 'Equips melee tools/weapons! #1 Polymer/Crystal/Element harvester with ascendant picks.'
    'megalania' = 'Wall-climbing cave lizard that drops Megalania Toxin.'
    'megaloceros' = 'Fast antlered scout - great early Thatch harvester.'
    'megalodon' = 'Reliable pack-boosted ocean shark with bleed bite.'
    'megalosaurus' = 'Nocturnal apex boss killer - devastating grab & bite at night or inside Aberration!'
    'mesopithecus' = 'Shoulder monkey that throws slowing poop and unlocks doors.'
    'microraptor' = 'Fast shoulder hunter that stuns and dismounts riders.'
    'morellatops' = 'Living desert water tank & early berry/thatch/cactus harvester.'
    'mosasaurus' = 'Apex deep-sea Leviathan with huge platform saddle base option.'
    'moschops' = 'S-tier early omnivore! No saddle needed, harvests Fiber/Organic Polymer/Prime, lays Large Eggs!'
    'onyc' = 'Cave bat swarm fighter (can inflict Mega Rabies).'
    'otter' = 'S-tier shoulder pet: massive Cold/Heat insulation AND holds multiple Artifacts at once!'
    'oviraptor' = 'Boosts egg-laying speed of nearby dinos & picks up unfertilized eggs.'
    'ovis' = 'Sheep - shear for Wool/Pelt or harvest for #1 taming food: Raw Mutton!'
    'pachy' = 'Early KO headbutt dino & fast sprint.'
    'pachyrhinosaurus' = 'Emits calming/rage gas clouds; great early berry tank.'
    'paraceratherium' = 'Compact early-mid platform saddle war/base rig.'
    'parasaur' = 'Radar-ping alert mode spots wild predators & enemy players; early berry/speed scout.'
    'pegomastax' = 'Mischievous shoulder pet that steals berries/items.'
    'pelagornis' = 'Water-landing bird that harvests massive Organic Polymer from Kairuku penguins!'
    'phiomia' = 'Force-feed Stimberries to generate unlimited Feces for Dung Beetles & crops!'
    'plesiosaur' = 'Deep-sea speed tanker with platform saddle support.'
    'procoptodon' = 'Giant kangaroo - massive jumps & baby pouch doubles imprint bonus!'
    'pulmonoscorpius' = 'Early torpor-dealing scorpion cave mount.'
    'purlovia' = 'Burrows underground as a hidden stash or surprise ambush stunner.'
    'raptor' = 'Fast early pack hunter with pounce attack.'
    'ravager' = 'Zipline-walking pack climber with 50% weight reduction on Metal/Crystal/Obsidian!'
    'rollrat' = 'Speed-rolling Aberration wood harvester (saddle runs on durability).'
    'sabertooth' = 'Agile early hide/chitin/pelt cave cat.'
    'sarco' = 'Fast swamp/ocean swimmer with death-roll bite & high turning speed.'
    'shinehorn' = 'Adorable goat Charge Light shoulder pet for Aberration.'
    'tapejara' = 'Vertical-hovering 3-seater flyer that clings to trees & walls!'
    'tekstryder' = 'Gen 2 resource-mining titan - beams entire forests & rocks straight into dedicated storage!'
    'terrorbird' = 'Fast gliding runner with snappy early DPS.'
    'thornydragon' = 'Mobile Smithy & Wood weight reducer with torpor-dart tail.'
    'titanosaur' = 'Colossal temporary siege titan with massive platform base saddle.'
    'troodon' = 'Nocturnal pack scout that highlights nearby creatures & enemies.'
    'vulture' = 'Shoulder scavenger that keeps Spoiled Meat fresh longer & attacks corpses.'
    'woollyrhino' = 'Devastating momentum charge attack - top boss burst DPS mount!'
}

# Habitat biome hints
function Get-ZonesForCreature {
    param([string]$Norm, [string]$Diet)
    $ocean = @('ichthyosaurus','megalodon','mosasaurus','plesiosaur','dunkleosteus','manta','electrophorus','liopleurodon')
    $swamp = @('beelzebufo','sarco','kaprosuchus','diplocaulus','titanosaur','baryonyx','achatina','dimetrodon','hesperornis','paraceratherium')
    $ab = @('bulbdog','featherlight','glowtail','shinehorn','ravager','rollrat','karkinos','megalosaurus','megalania','arthropluera','araneo','onyc','dungbeetle')
    $snow = @('mammoth','direwolf','kairuku','woollyrhino','ovis','daeodon','megaloceros','purlovia','icetitan','procoptodon')
    $desert = @('mantis','morellatops','thornydragon','vulture','lymantria','jerboa','deserttitan','chalicotherium')
    $redwoods = @('direbear','gigantopithecus','megaloceros','archaeopteryx','microraptor','terrorbird','troodon','foresttitan','hyaenodon','diplodocus','allosaurus')
    $mountain = @('allosaurus','carnotaurus','raptor','sabertooth','pachyrhinosaurus','kentrosaurus','tapejara','pulmonoscorpius','foresttitan')
    $river = @('otter','beelzebufo','hesperornis','pelagornis','diplocaulus')
    if ($ocean -contains $Norm) { return @('ocean','deep_ocean') }
    if ($ab -contains $Norm) { return @('ab_grotto','swamp') }
    if ($snow -contains $Norm) { return @('snow','mountain') }
    if ($desert -contains $Norm) { return @('desert','steppe') }
    if ($river -contains $Norm) { return @('redwood_w','swamp') }
    if ($swamp -contains $Norm) { return @('swamp','redwood_w') }
    if ($redwoods -contains $Norm) { return @('redwoods','grassland') }
    if ($mountain -contains $Norm) { return @('mountain','grassland') }
    return @('grassland','steppe')
}

# Flyer/aquatic skip for Rhyniognatha carryability
$flyerOrAqua = @('archaeopteryx','dimorphodon','giantbee','hesperornis','ichthyornis','lymantria','meganeura','microraptor','onyc','pelagornis','tapejara','vulture','featherlight','deserttitan','ichthyosaurus','megalodon','mosasaurus','plesiosaur','dunkleosteus','manta','electrophorus','liopleurodon','titanosaur','foresttitan','icetitan')

# 6. Parse Creatures table#0 and build output objects
$creaturesOut = [System.Collections.Generic.List[object]]::new()
$saddlesOut   = [ordered]@{}
$incubOut     = [ordered]@{}
$dwOut        = [ordered]@{}
$carriedByOut = [ordered]@{}

$allCreatureNorms = [System.Collections.Generic.HashSet[string]]::new()
$asaOnlyNorms     = [System.Collections.Generic.HashSet[string]]::new()
$creatureImgByNorm = @{}

$cTbl = ([regex]::Matches($htmlCreatures, '(?s)<table[^>]*>(.*?)</table>'))[0].Groups[1].Value
foreach ($row in [regex]::Matches($cTbl, '(?s)<tr[^>]*>(.*?)</tr>')) {
    $tds = [regex]::Matches($row.Groups[1].Value, '(?s)<td[^>]*>(.*?)</td>')
    if ($tds.Count -lt 10) { continue }
    $name = To-AsciiText (Strip-Html $tds[0].Groups[1].Value)
    if (-not $name) { continue }
    $norm = Normalize-WikiName $name
    [void]$allCreatureNorms.Add($norm)

    # Icon URL from Wiki Creatures table (capture for all creatures, including existing 62)
    $imgUrl = ""
    $imgM = [regex]::Match($tds[0].Groups[1].Value, 'src="(/images/thumb/[^"]+/)\d+px-([^"?]+)')
    if ($imgM.Success) {
        $imgUrl = "https://ark.wiki.gg" + $imgM.Groups[1].Value + "128px-" + $imgM.Groups[2].Value
        if (-not $creatureImgByNorm.ContainsKey($norm)) {
            $creatureImgByNorm[$norm] = "https://ark.wiki.gg" + $imgM.Groups[1].Value + "64px-" + $imgM.Groups[2].Value
        }
    }

    # Track ASA-only creatures so they are excluded from ASE harvester lists
    $aseCell = $tds[1].Groups[1].Value
    $steamImg = [regex]::Match($aseCell, '<img[^>]*Steam\.svg[^>]*>')
    $isAse = $false
    if ($steamImg.Success) {
        $steamYearM = [regex]::Match($steamImg.Value, '(\d{4})')
        if (-not $steamYearM.Success -or [int]$steamYearM.Groups[1].Value -le 2024) {
            $isAse = $true
        }
    }
    if (-not $isAse) {
        [void]$asaOnlyNorms.Add($norm)
        continue
    }

    if ($existingNorms.Contains($norm)) { continue }

    $tameStr = Strip-Html $tds[5].Groups[1].Value
    if ($tameStr -notmatch '^Yes') { continue }

    $bp = To-AsciiText (Strip-Html $tds[9].Groups[1].Value)
    $slug = Normalize-Slug $name
    $id = "ase_$slug"

    $photoUrl = "https://ark.wiki.gg/images/thumb/Dossier_$(($name -replace ' ','_')).png/320px-Dossier_$(($name -replace ' ','_')).png"

    $dietRaw = (Strip-Html $tds[3].Groups[1].Value).ToLowerInvariant()
    $diet = switch -Regex ($dietRaw) {
        'pisciv' { 'piscivore' }
        'omniv'  { 'omnivore' }
        'herbiv' { 'herbivore' }
        default  { 'carnivore' }
    }

    $saddleLvlRaw = Strip-Html $tds[8].Groups[1].Value
    $saddleLvl = 0
    if ($saddleLvlRaw -match '(\d+)') { $saddleLvl = [int]$Matches[1] }

    $stat = $statsByName[$norm]
    $baseHp = if ($stat) { [double]$stat.baseHp } else { 300 }
    $hpPerLvl = if ($stat) { [double]$stat.hpPerLvl } else { 60 }
    $baseTorpor = if ($stat) { [double]$stat.baseTorpor } else { 200 }
    $torporDrain = [math]::Round([math]::Max(0.1, [math]::Min(4.0, ($baseTorpor / 2500.0))), 2)

    $kKey = if ($kibbleByName.ContainsKey($norm)) { $kibbleByName[$norm] } else {
        if ($baseHp -ge 900) { 'kibble_except' }
        elseif ($baseHp -ge 500) { 'kibble_sup' }
        elseif ($baseHp -ge 250) { 'kibble_reg' }
        elseif ($baseHp -ge 120) { 'kibble_simple' }
        else { 'kibble_basic' }
    }

    $ov = $specialOverrides[$norm]
    $tameType = if ($ov) { $ov.tt } else { 'ko' }
    $specialFoods = if ($ov -and $ov.sf) { @($ov.sf) } else { $null }
    $tameSteps = if ($ov -and $ov.ts) { To-AsciiText $ov.ts } else { $null }

    $baseAff = [int][math]::Max(400, [math]::Min(6000, [math]::Round($baseTorpor * 2.2)))
    $affPerLvl = [math]::Round($baseAff * 0.05, 1)
    $headshot = if ($norm -in @('dodo','raptor','tapejara','dimorphodon','pelagornis','ichthyornis','archaeopteryx')) { 3.0 } else { 1.0 }

    $br = $breedByName[$norm]
    $hatchMin = if ($br) { [int]$br.hatchMin } else { 120 }
    $matureMin = if ($br) { [int]$br.matureMin } else { 2400 }
    if ($br -and $br.incubation) { $incubOut[$id] = $br.incubation }

    $sad = $saddlesByName[$norm]
    if ($sad) {
        $saddlesOut[$id] = $sad
        $saddleLvl = [int]$sad.lvl
    }

    $cw = $carryByName[$norm]
    $dw = if ($cw -and $cw.dw) { [int]$cw.dw } else { $null }
    $byList = [System.Collections.Generic.List[string]]::new()
    if ($cw -and $cw.by) {
        foreach ($ck in $cw.by) { if (-not $byList.Contains($ck)) { $byList.Add($ck) } }
    }
    if ($byList.Contains('argy') -and $null -ne $dw -and $dw -le 150 -and -not $byList.Contains('desmodus')) {
        $byList.Add('desmodus')
    }
    if ($null -ne $dw -and $dw -gt 0 -and $dw -le 600 -and ($flyerOrAqua -notcontains $norm) -and -not $byList.Contains('rhynio')) {
        $byList.Add('rhynio')
    }
    if ($null -ne $dw) { $dwOut[$id] = $dw }
    if ($byList.Count -gt 0) { $carriedByOut[$id] = @($byList) }

    $rare = ($rareSet -contains $norm)
    $rarity = if ($ultraSet -contains $norm) { 'Ultra-Rare' } elseif ($rare) { 'Rare' } elseif ($uncommonSet -contains $norm) { 'Uncommon' } else { 'Common' }
    $zones = Get-ZonesForCreature -Norm $norm -Diet $diet
    $note = if ($notesMap.ContainsKey($norm)) { To-AsciiText $notesMap[$norm] } else {
        $role = if ($saddleLvl -gt 0) { "Rideable ($diet, Saddle Lv $saddleLvl)." } else { "Companion/utility ($diet)." }
        To-AsciiText "$name - $role"
    }

    $obj = [ordered]@{
        id          = $id
        bp          = $bp
        name        = $name
        source      = 'native'
        rare        = $rare
        rarity      = $rarity
        tameType    = $tameType
        baseTorpor  = $baseTorpor
        torporDrain = $torporDrain
        baseHp      = $baseHp
        hpPerLvl    = $hpPerLvl
        headshot    = $headshot
        baseAff     = $baseAff
        affPerLvl   = $affPerLvl
        foodDrain   = 0.18
        diet        = $diet
        kibble      = $(if (-not $specialFoods) { $kKey } else { $kKey })
        hatchMin    = $hatchMin
        matureMin   = $matureMin
        saddleLvl   = $saddleLvl
        zones       = @($zones)
        drops       = @()
        img         = $imgUrl
        photo       = $photoUrl
        note        = $note
    }
    if ($specialFoods) { $obj['specialFoods'] = $specialFoods }
    if ($tameSteps)    { $obj['tameSteps'] = $tameSteps }
    $creaturesOut.Add($obj)
}

$carrierCapsOut = [ordered]@{
    ase_karkinos       = @{ key = 'karkinos'; cap = '<= 250 DW (Dual Claws)'; extras = @('Players', 'Can hold 2 creatures at once (1 per claw) & throw them') }
    ase_mammoth        = @{ key = 'mammoth';  cap = '<= 150 DW (Trunk)'; extras = @('Players', 'Small-medium dinos with trunk grab') }
    ase_megalosaurus   = @{ key = 'megalo';   cap = '<= 150 DW (Jaws)'; extras = @('Players', 'Small-medium dinos (including landed Pteranodon & Argentavis)') }
    ase_kaprosuchus    = @{ key = 'kapro';    cap = '<= 90 DW (Jaws)'; extras = @('Players (snatches riders off mounts!)', 'Small dinos up to 90 DW') }
    ase_tapejara       = @{ key = 'tapejara'; cap = '<= 60 DW'; extras = @('Players', 'Tiny dinos') }
    ase_procoptodon    = @{ key = $null;      cap = 'Pouch (1 Passenger / Baby)'; extras = @('1 Player or 1 Baby creature inside pouch (doubles imprint boost!)') }
    ase_gigantopithecus = @{ key = $null;     cap = 'Shoulder Throw (Tiny)'; extras = @('Throws players & tiny creatures forward') }
}

# 7. Fetch CargoQuery GatheringEfficiencies & WeightReductions for complete compatible harvester lists
function Map-CargoResourceId {
    param([string]$WikiRes)
    $w = (To-AsciiText $WikiRes).ToLowerInvariant()
    switch -Regex ($w) {
        '^metal$'                    { return 'res_metal' }
        'cementing paste|achatina paste' { return 'res_paste' }
        '^crystal$'                  { return 'res_crystal' }
        '^obsidian$'                 { return 'res_obsidian' }
        '^oil$'                      { return 'res_oil' }
        'silica pearl'               { return 'res_silica' }
        'black pearl'                { return 'res_blackpearl' }
        'organic polymer'            { return 'res_orgpoly' }
        'chitin|keratin'             { return 'res_chitin' }
        '^fungal wood$'              { return 'res_fungal' }
        '^wood$'                     { return 'res_wood' }
        '^thatch$'                   { return 'res_thatch' }
        '^stone$'                    { return 'res_stone' }
        '^flint$'                    { return 'res_flint' }
        '^fiber$'                    { return 'res_fiber' }
        'berr|amarberry|azulberry|mejoberry|narcoberry|stimberry|tintoberry' { return 'res_berries' }
        '^hide$'                     { return 'res_hide' }
        '^pelt$|^hair$|^wool$'       { return 'res_pelt' }
        'raw prime fish'             { return 'res_fish' }
        'raw fish meat'              { return 'res_fish' }
        'raw prime meat'             { return 'res_prime' }
        'raw mutton'                 { return 'res_mutton' }
        '^raw meat$'                 { return 'res_meat' }
        '^charcoal$'                 { return 'res_charcoal' }
        'bio toxin'                  { return 'res_biotoxin' }
        '^(green|blue|red) gem$'     { return 'res_gems' }
        'element dust'               { return 'res_el_dust' }
        '^element( shard| ore)?$'    { return 'res_element' }
        '^sulfur$'                   { return 'res_sulfur' }
        '^clay$'                     { return 'res_clay' }
        'raw salt|^salt$'            { return 'res_salt' }
        '^sand$'                     { return 'res_sand' }
        '^cactus sap$'               { return 'res_cactus' }
        '^sap$'                      { return 'res_sap' }
        '^silk$'                     { return 'res_silk' }
        'giant bee honey|^honey$'    { return 'res_honey' }
        '^rare flower$'              { return 'res_rareflower' }
        '^rare mushroom$'            { return 'res_rareshroom' }
        '^anglergel$'                { return 'res_anglergel' }
        '^leech blood$'              { return 'res_leechblood' }
        '^ambergris$'                { return 'res_ambergris' }
        default                      { return $null }
    }
}

Write-Host "Fetching CargoQuery GatheringEfficiencies & WeightReductions..."
$geRows = [System.Collections.Generic.List[object]]::new()
for ($page = 0; $page -lt 10; $page++) {
    $off = $page * 500
    $uGe = "https://ark.wiki.gg/api.php?action=cargoquery&tables=GatheringEfficiencies&fields=_pageName=name,resource,efficiency,auto&limit=500&offset=$off&format=json"
    $rGe = Invoke-RestMethod -Uri $uGe -Headers $Headers -TimeoutSec 15
    $batch = @($rGe.cargoquery)
    foreach ($it in $batch) { if ($it -and $it.title) { $geRows.Add($it.title) } }
    if ($batch.Count -lt 500) { break }
}
$uWr = "https://ark.wiki.gg/api.php?action=cargoquery&tables=WeightReductions&fields=_pageName=name,resource,percentReduction&limit=500&offset=0&format=json"
$rWr = Invoke-RestMethod -Uri $uWr -Headers $Headers -TimeoutSec 15
$wrRows = @($rWr.cargoquery | ForEach-Object { if ($_ -and $_.title) { $_.title } })
Write-Host "Parsed Cargo GatheringEfficiencies=$($geRows.Count) | WeightReductions=$($wrRows.Count)"

$harvMapByRes = @{}
function Ensure-HarvEntry {
    param([string]$ResId, [string]$RawName)
    $cleanName = To-AsciiText $RawName
    if (-not $cleanName) { return $null }
    if ($cleanName -match '^(Tek_Stryder|Resource_Harvester)$') { $cleanName = $cleanName -replace '_', ' ' }
    $norm = Normalize-WikiName $cleanName
    if ($asaOnlyNorms.Contains($norm)) { return $null }
    if (-not $harvMapByRes.ContainsKey($ResId)) { $harvMapByRes[$ResId] = @{} }
    $bucket = $harvMapByRes[$ResId]
    if (-not $bucket.ContainsKey($norm)) {
        $isTool = (-not $allCreatureNorms.Contains($norm))
        $wikiFile = ($cleanName -replace ' ', '_') -replace '[:/]', '_'
        $img = if ($creatureImgByNorm.ContainsKey($norm)) {
            $creatureImgByNorm[$norm]
        } else {
            "https://ark.wiki.gg/images/thumb/$wikiFile.png/64px-$wikiFile.png"
        }
        $bucket[$norm] = [ordered]@{
            name   = $cleanName
            stars  = 0
            auto   = $false
            wtRed  = 0
            isTool = $isTool
            hauler = $false
            img    = $img
        }
    }
    return $bucket[$norm]
}

foreach ($row in $geRows) {
    $resId = Map-CargoResourceId ([string]$row.resource)
    if (-not $resId) { continue }
    $ent = Ensure-HarvEntry -ResId $resId -RawName ([string]$row.name)
    if (-not $ent) { continue }
    $eff = 0
    [void][int]::TryParse([string]$row.efficiency, [ref]$eff)
    if ($eff -gt [int]$ent.stars) { $ent.stars = $eff }
    if ([string]$row.auto -eq '1' -or ([string]$row.auto).ToLowerInvariant() -eq 'yes') { $ent.auto = $true }
}

foreach ($row in $wrRows) {
    $resId = Map-CargoResourceId ([string]$row.resource)
    if (-not $resId) { continue }
    $pct = 0
    [void][int]::TryParse(([string]$row.percentReduction -replace '[^0-9]', ''), [ref]$pct)
    if ($pct -le 0) { continue }
    $ent = Ensure-HarvEntry -ResId $resId -RawName ([string]$row.name)
    if (-not $ent) { continue }
    if ($pct -gt [int]$ent.wtRed) { $ent.wtRed = $pct }
    if ([int]$ent.stars -eq 0) { $ent.hauler = $true }
}

$harvOut = [ordered]@{}
foreach ($resId in ($harvMapByRes.Keys | Sort-Object)) {
    $items = @($harvMapByRes[$resId].Values | Where-Object { [int]$_.stars -gt 0 -or [int]$_.wtRed -gt 0 })
    if ($items.Count -eq 0) { continue }
    $sorted = @($items | Sort-Object `
        @{ Expression = { if ($_.hauler) { 1 } else { 0 } }; Ascending = $true }, `
        @{ Expression = { [int]$_.stars }; Descending = $true }, `
        @{ Expression = { [int]$_.wtRed }; Descending = $true }, `
        @{ Expression = { if ($_.auto) { 1 } else { 0 } }; Descending = $true }, `
        @{ Expression = { [string]$_.name }; Ascending = $true })
    $harvOut[$resId] = $sorted
}

$payload = [ordered]@{
    creatures           = @($creaturesOut)
    saddles             = $saddlesOut
    incubation          = $incubOut
    dragWeights         = $dwOut
    carriedBy           = $carriedByOut
    carrierCapabilities = $carrierCapsOut
    harvestersByResource = $harvOut
}

$json = $payload | ConvertTo-Json -Depth 8 -Compress
$js = "// Auto-generated by scripts/build-wiki-creatures.ps1 from official ark.wiki.gg tables.`nwindow.ARK_EXTRA_CREATURES = $json;`n"

$utf8NoBom = New-Object System.Text.UTF8Encoding($false)
[System.IO.File]::WriteAllText($OutPath, $js, $utf8NoBom)

Write-Host "Wrote $OutPath"
Write-Host "  Creatures added:     $($creaturesOut.Count)"
Write-Host "  Saddles added:       $($saddlesOut.Count)"
Write-Host "  Incubation:          $($incubOut.Count)"
Write-Host "  Drag weights:        $($dwOut.Count)"
Write-Host "  Carryable by:        $($carriedByOut.Count)"
Write-Host "  Harvester resources: $($harvOut.Count)"
Write-Host "  File size:           $([math]::Round((Get-Item $OutPath).Length / 1KB, 1)) KB"
