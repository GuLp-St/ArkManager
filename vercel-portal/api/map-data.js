// Dynamic custom map fetcher for ark.wiki.gg Spawn Maps, Resource DataMaps & Map Images.
// Cached heavily at the Vercel Edge CDN (24h fresh, 7d stale-while-revalidate).

const UA = 'ArkManager/1.0 (https://github.com/GuLp-St/ArkManager)';

const CREATURE_NAME_MAP = {
  'maewing': 'dlc_maewing',
  'andrewsarchus': 'dlc_andrewsarchus',
  'sinomacrops': 'dlc_sinomacrops',
  'tropical crystal wyvern': 'dlc_cw_trop',
  'blood crystal wyvern': 'dlc_cw_blood',
  'ember crystal wyvern': 'dlc_cw_ember',
  'dinopithecus': 'dlc_dinopithecus',
  'fjordhawk': 'dlc_fjordhawk',
  'tropeognathus': 'dlc_tropeo',
  'rhyniognatha': 'dlc_rhynio',
  'shadowmane': 'dlc_shadowmane',
  'amargasaurus': 'dlc_amargasaurus',
  'carcharodontosaurus': 'dlc_carcha',
  'voidwyrm': 'dlc_voidwyrm',
  'desmodus': 'dlc_desmodus',
  'noglin': 'dlc_noglin',
  'megachelon': 'dlc_megachelon',
  'astrocetus': 'dlc_astrocetus',
  'astrodelphis': 'dlc_astrodelphis',
  'enforcer': 'dlc_enforcer',
  'scout': 'dlc_scout',
  'rock drake': 'nat_rockdrake',
  'reaper queen': 'nat_reaper',
  'surface reaper king': 'nat_reaper',
  'reaper king': 'nat_reaper',
  'magmasaur': 'nat_magmasaur',
  'managarmr': 'nat_managarmr',
  'snow owl': 'nat_snowowl',
  'velonasaur': 'nat_velonasaur',
  'gacha': 'nat_gacha',
  'gasbags': 'nat_gasbags',
  'bloodstalker': 'nat_bloodstalker',
  'ferox': 'nat_ferox',
  'griffin': 'nat_griffin',
  'deinonychus': 'nat_deino',
  'fire wyvern': 'nat_firewyvern',
  'lightning wyvern': 'nat_firewyvern',
  'poison wyvern': 'nat_firewyvern',
  'ice wyvern': 'nat_firewyvern',
  'deathworm': 'nat_deathworm',
  'alpha deathworm': 'nat_deathworm',
  'phoenix': 'nat_phoenix',
  'basilisk': 'nat_basilisk',
  'seeker': 'nat_seeker',
  'titanoboa': 'nat_boa',
  'alpha t-rex': 'nat_alphas',
  'alpha rex': 'nat_alphas',
  'alpha raptor': 'nat_alphas',
  'alpha carnotaurus': 'nat_alphas',
  'alpha carno': 'nat_alphas',
  'alpha mosasaur': 'nat_alpha_sea',
  'alpha tusoteuthis': 'nat_alpha_sea',
  'alpha leedsichthys': 'nat_alpha_sea',
  'alpha megalodon': 'nat_alpha_sea',
  'rex': 'core_rex',
  't-rex': 'core_rex',
  'tek rex': 'core_rex',
  'giganotosaurus': 'core_giga',
  'argentavis': 'core_argy',
  'ankylosaurus': 'core_anky',
  'doedicurus': 'core_doed',
  'castoroides': 'core_beaver',
  'therizinosaur': 'core_theri',
  'therizinosaurus': 'core_theri',
  'thylacoleo': 'core_thyla',
  'baryonyx': 'core_bary',
  'yutyrannus': 'core_yuty',
  'basilosaurus': 'core_basilo',
  'angler': 'core_angler',
  'anglerfish': 'core_angler',
  'tusoteuthis': 'core_tuso',
  'pteranodon': 'core_pt',
  'equus': 'core_equus',
  'unicorn': 'core_equus',
  'spino': 'core_spino',
  'spinosaur': 'core_spino',
  'spinosaurus': 'core_spino',
  'megatherium': 'core_megatherium',
  'rock elemental': 'core_golem',
  'rubble golem': 'core_golem',
  'chalk golem': 'core_golem',
  'ice golem': 'core_golem',
  'quetzal': 'core_quetzal',
  'tek quetzal': 'core_quetzal',
  'triceratops': 'core_trike',
  'trike': 'core_trike',
  'stegosaurus': 'core_stego',
  'stego': 'core_stego',
  'tek stegosaurus': 'core_stego'
};

function resolveCreatureId(wikiName) {
  const n = String(wikiName || '').trim().toLowerCase();
  if (!n || /^corrupted\s+/.test(n)) return null;
  if (CREATURE_NAME_MAP[n]) return CREATURE_NAME_MAP[n];
  const stripped = n.replace(/^(r-|x-|aberrant\s+|tek\s+|vr\s+|alpha\s+|malfunctioning\s+)/, '').trim();
  if (/^alpha\s+/.test(n)) {
    if (/mosasaur|tuso|leeds|megalodon|karkinos|basilo/.test(stripped)) return 'nat_alpha_sea';
    if (/rex|raptor|carno/.test(stripped)) return 'nat_alphas';
    if (/deathworm/.test(stripped)) return 'nat_deathworm';
    return null;
  }
  return CREATURE_NAME_MAP[stripped] || null;
}

function classifyContainerBiome(name) {
  const l = String(name || '').toLowerCase();
  if (/deepwater|abyss|trench/.test(l)) return 'deep_ocean';
  if (/ocean|sea|water|reef|lagoon|pelagic|arcticwater|bogwater/.test(l)) return 'ocean';
  if (/cave|dungeon|caverns|underground|biozone|elemzone|radzone|hall|grotto|mines|sunken/.test(l)) return 'cave';
  if (/volcan|magma|lava|caldera|ash|sulfur/.test(l)) return 'volcano';
  if (/desert|dunes|badland|oasis|canyon|wasteland|arid|sands/.test(l)) return 'desert';
  if (/snow|arctic|tundra|ice|glacier|frozen/.test(l)) return 'snow';
  if (/redwood/.test(l)) return 'redwood';
  if (/swamp|bog|marsh|mangrove|bayou/.test(l)) return 'swamp';
  if (/mountain|highland|peak|cliff|ridge|summit/.test(l)) return 'mountain';
  if (/forest|jungle|woods|eden|rockwell/.test(l)) return 'forest';
  if (/beach|shore|coast|island|river/.test(l)) return 'beach';
  if (/grass|plain|meadow|steppe|savanna|valley|sanctuary|city|garden/.test(l)) return 'grassland';
  if (/ab_|aber|fertile|biolum|molten|element/.test(l)) return 'aberration';
  return 'land';
}

function resolveResourceKey(markerKey) {
  const raw = String(markerKey || '').toLowerCase();
  const u = /cave|underground|subterranean|underwater/.test(raw) ? 1 : 0;
  const base = raw.replace(/\s+.*$/, '').trim();
  let resId = null;
  if (/rich-metal|metal/.test(base)) resId = 'res_metal';
  else if (/crystal/.test(base)) resId = 'res_crystal';
  else if (/obsidian/.test(base)) resId = 'res_obsidian';
  else if (/oil/.test(base)) resId = 'res_oil';
  else if (/silica|pearl-white/.test(base)) resId = 'res_silica';
  else if (/black-pearl|blackpearl/.test(base)) resId = 'res_blackpearl';
  else if (/sulfur/.test(base)) resId = 'res_sulfur';
  else if (/salt/.test(base)) resId = 'res_salt';
  else if (/cactus/.test(base)) resId = 'res_cactus';
  else if (/ambergris/.test(base)) resId = 'res_ambergris';
  else if (/mutagel/.test(base)) resId = 'res_mutagel';
  else if (/gem-blue|gem-green|gem-red|blue-gem|green-gem|red-gem/.test(base)) resId = 'res_gems';
  else if (/element-shard|element-vein|element-ore|element/.test(base)) resId = 'res_element';
  else if (/gas-vein|condensed-gas|congealed-gas/.test(base)) resId = 'res_gas';
  else if (/silk/.test(base)) resId = 'res_silk';
  else if (/sap|tree-sap/.test(base)) resId = 'res_sap';
  else if (/rare-flower/.test(base)) resId = 'res_rareflower';
  else if (/rare-mushroom/.test(base)) resId = 'res_rareshroom';
  else if (/organic-polymer|polymer/.test(base)) resId = 'res_orgpoly';
  else if (/chitin|keratin/.test(base)) resId = 'res_chitin';
  return resId ? { resId, u } : null;
}

function buildTitleCandidates(rawName) {
  const clean = String(rawName || '')
    .trim()
    .replace(/\.[a-z0-9]+$/i, '')
    .replace(/(_P|_WP|_Map|_Mod|_ASA|_ASE)+$/i, '')
    .replace(/[_\-]+/g, ' ')
    .trim();
  if (!clean) return [];
  const spaced = clean
    .replace(/([a-z])([A-Z])/g, '$1 $2')
    .replace(/\s+/g, ' ')
    .trim();
  const base = [];
  for (const t of [spaced, clean]) {
    if (t && !base.includes(t)) base.push(t);
  }
  const out = [];
  for (const t of base) {
    if (!out.includes(t)) out.push(t);
    const modT = `Mod:${t}`;
    if (!out.includes(modT)) out.push(modT);
  }
  return out;
}

async function fetchWikiTextBatch(titles) {
  if (!titles.length) return {};
  const url = `https://ark.wiki.gg/api.php?action=query&titles=${encodeURIComponent(titles.join('|'))}&prop=revisions&rvprop=content&rvslots=main&format=json`;
  const r = await fetch(url, { headers: { 'User-Agent': UA } });
  if (!r.ok) return {};
  const j = await r.json();
  const pages = (j && j.query && j.query.pages) || {};
  const out = {};
  Object.values(pages).forEach(p => {
    if (!p || p.missing !== undefined || !p.revisions || !p.revisions[0]) return;
    const content = p.revisions[0].slots && p.revisions[0].slots.main && p.revisions[0].slots.main['*'];
    if (content) out[String(p.title || '').toLowerCase()] = content;
  });
  return out;
}

async function fetchWikiImageBatch(fileTitles) {
  if (!fileTitles.length) return null;
  const unique = Array.from(new Set(fileTitles.filter(Boolean))).slice(0, 20);
  const url = `https://ark.wiki.gg/api.php?action=query&titles=${encodeURIComponent(unique.join('|'))}&prop=imageinfo&iiprop=url|size&iiurlwidth=1024&format=json`;
  const r = await fetch(url, { headers: { 'User-Agent': UA } });
  if (!r.ok) return null;
  const j = await r.json();
  const pages = (j && j.query && j.query.pages) || {};
  const found = {};
  Object.values(pages).forEach(p => {
    if (!p || !p.imageinfo || !p.imageinfo[0]) return;
    const ii = p.imageinfo[0];
    const key = String(p.title || '').toLowerCase().replace(/_/g, ' ');
    found[key] = ii.thumburl || ii.url || '';
  });
  for (const cand of unique) {
    const ck = cand.toLowerCase().replace(/_/g, ' ');
    if (found[ck]) return found[ck];
  }
  return null;
}

function buildBaseSpots(resourceNodes) {
  const weights = {
    res_metal: 3.0, res_crystal: 2.5, res_obsidian: 2.5, res_oil: 2.0,
    res_silica: 1.5, res_element: 3.0, res_gems: 2.0, res_blackpearl: 3.0
  };
  const cands = [];
  for (let lat = 10; lat <= 90; lat += 16) {
    for (let lon = 10; lon <= 90; lon += 16) {
      const nearby = {};
      const nearbyCave = {};
      let score = 0;
      for (const [rid, pts] of Object.entries(resourceNodes || {})) {
        for (const [plon, plat, pcnt, pu] of pts) {
          const dx = plon - lon, dy = plat - lat;
          if (dx * dx + dy * dy <= 144) {
            if (pu === 1) {
              nearbyCave[rid] = (nearbyCave[rid] || 0) + pcnt;
            } else {
              nearby[rid] = (nearby[rid] || 0) + pcnt;
              score += pcnt * (weights[rid] || 0.5);
            }
          }
        }
      }
      if (score >= 15) cands.push({ lat, lon, score: Math.round(score), nearby, nearbyCave });
    }
  }
  cands.sort((a, b) => b.score - a.score);
  const nameCounts = {};
  return cands.slice(0, 8).map((c, idx) => {
    const ns = c.lat < 36 ? 'North' : (c.lat > 64 ? 'South' : '');
    const ew = c.lon < 36 ? 'West' : (c.lon > 64 ? 'East' : '');
    const reg = (ns && ew) ? `${ns}-${ew}` : (ns || ew || 'Central');
    const baseLbl = `${reg} Resource Hub`;
    nameCounts[baseLbl] = (nameCounts[baseLbl] || 0) + 1;
    const name = nameCounts[baseLbl] > 1 ? `${baseLbl} #${nameCounts[baseLbl]}` : baseLbl;
    const tier = c.score >= 450 ? 'Endgame' : (c.score >= 200 ? 'Mid-Game' : 'Starter');
    const topRes = Object.keys(c.nearby).sort((a, b) => c.nearby[b] - c.nearby[a]).slice(0, 3).map(k => k.replace(/^res_/, ''));
    return {
      id: `base_${idx + 1}`,
      name,
      lat: c.lat,
      lon: c.lon,
      tier,
      note: `Auto-scored top surface hub (score ${c.score}). Strong nearby ${topRes.join(', ')} within 12 map units.`,
      nearby: c.nearby,
      nearbyCave: c.nearbyCave
    };
  });
}

async function fetchWorkshopTitle(modId) {
  if (!/^\d+$/.test(String(modId || ''))) return null;
  try {
    const body = new URLSearchParams({ itemcount: '1', 'publishedfileids[0]': String(modId) });
    const r = await fetch('https://api.steampowered.com/ISteamRemoteStorage/GetPublishedFileDetails/v1/', {
      method: 'POST',
      headers: { 'Content-Type': 'application/x-www-form-urlencoded' },
      body: body.toString()
    });
    if (!r.ok) return null;
    const j = await r.json();
    const d = j && j.response && j.response.publishedfiledetails && j.response.publishedfiledetails[0];
    return d && d.title ? String(d.title).trim() : null;
  } catch (e) {
    return null;
  }
}

export default async function handler(req, res) {
  if (req.method !== 'GET') {
    return res.status(405).json({ ok: false, error: 'Method not allowed' });
  }
  const rawName = String(req.query && req.query.name || '').trim().slice(0, 80);
  const modId = String(req.query && req.query.modId || '').replace(/[^\d]/g, '').slice(0, 20);
  if (!rawName && !modId) {
    return res.status(400).json({ ok: false, error: 'Missing map name' });
  }

  const workshopUrl = modId ? `https://steamcommunity.com/sharedfiles/filedetails/?id=${modId}` : '';
  const candidates = buildTitleCandidates(rawName);
  const displayFallback = candidates[0] ? candidates[0].replace(/^Mod:/, '') : (rawName || 'Custom Map');

  try {
    const spawnTitles = candidates.map(t => `Data:Spawn Map/${t}`);
    const resTitles = candidates.map(t => `Data:Maps/Resources/${t}`);
    const expTitles = candidates.map(t => `Data:Maps/Exploration/${t}`);
    const imgTitles = [];
    for (const t of candidates) {
      const safe = t.replace(/:/g, '_').replace(/ /g, '_');
      imgTitles.push(`File:${safe}_Topographic_Map.jpg`, `File:${safe}_Map.jpg`, `File:${safe}_Map.png`);
    }

    const [spawnPages, resPages, expPages, wsTitle] = await Promise.all([
      fetchWikiTextBatch(spawnTitles).catch(() => ({})),
      fetchWikiTextBatch(resTitles).catch(() => ({})),
      fetchWikiTextBatch(expTitles).catch(() => ({})),
      fetchWorkshopTitle(modId)
    ]);

    const pickFirst = (dict, list) => {
      for (const title of list) {
        const hit = dict[title.toLowerCase()];
        if (hit) return { title, text: hit };
      }
      return null;
    };

    const spawnHit = pickFirst(spawnPages, spawnTitles);
    const resHit = pickFirst(resPages, resTitles);
    const expHit = pickFirst(expPages, expTitles);

    let resJson = null;
    let expJson = null;
    if (resHit) { try { resJson = JSON.parse(resHit.text); } catch (e) {} }
    if (expHit) { try { expJson = JSON.parse(expHit.text); } catch (e) {} }

    const extraImgs = [];
    [resJson, expJson].forEach(obj => {
      if (obj && Array.isArray(obj.backgrounds)) {
        obj.backgrounds.forEach(bg => {
          if (bg && bg.image) extraImgs.push('File:' + String(bg.image).replace(/ /g, '_'));
        });
      }
    });

    const imgUrl = await fetchWikiImageBatch([...extraImgs, ...imgTitles]).catch(() => null);

    // Parse spawn map containers
    const creatureBoxes = {};
    const creatureSeen = {};
    const zoneBuckets = {};
    const zoneSeen = {};
    let hasSpawns = false;

    if (spawnHit) {
      try {
        const arr = JSON.parse(spawnHit.text);
        if (Array.isArray(arr)) {
          for (const cont of arr) {
            const cname = String(cont && cont.n || '');
            const isUg = /Cave|Underground|Dungeon|Abyss|Caverns|Trench|BioZone|ElemZone|RadZone|Hall|Sanctuary_Under|DrakeTrench|Molten/i.test(cname) ? 1 : 0;
            const biome = classifyContainerBiome(cname);
            const cBoxes = [];
            for (const sp of (Array.isArray(cont && cont.s) ? cont.s : [])) {
              for (const bx of (Array.isArray(sp && sp.l) ? sp.l : [])) {
                if (!Array.isArray(bx) || bx.length < 4) continue;
                cBoxes.push([
                  Math.round(Number(bx[0]) * 10) / 10,
                  Math.round(Number(bx[1]) * 10) / 10,
                  Math.round(Number(bx[2]) * 10) / 10,
                  Math.round(Number(bx[3]) * 10) / 10,
                  isUg
                ]);
              }
            }
            if (!cBoxes.length) continue;
            hasSpawns = true;

            if (!zoneBuckets[biome]) { zoneBuckets[biome] = []; zoneSeen[biome] = new Set(); }
            if (zoneBuckets[biome].length < 45) {
              for (const b of cBoxes) {
                if (zoneBuckets[biome].length >= 45) break;
                const zk = b.join(',');
                if (!zoneSeen[biome].has(zk)) { zoneSeen[biome].add(zk); zoneBuckets[biome].push(b); }
              }
            }

            const cidsHere = new Set();
            for (const entry of (Array.isArray(cont && cont.e) ? cont.e : [])) {
              for (const spwn of (Array.isArray(entry && entry.s) ? entry.s : [])) {
                const cid = resolveCreatureId(spwn && spwn.n);
                if (cid) cidsHere.add(cid);
              }
            }
            for (const cid of cidsHere) {
              if (!creatureBoxes[cid]) { creatureBoxes[cid] = []; creatureSeen[cid] = new Set(); }
              const list = creatureBoxes[cid];
              const seen = creatureSeen[cid];
              for (const b of cBoxes) {
                if (list.length >= 55) break;
                const bk = b.join(',');
                if (!seen.has(bk)) { seen.add(bk); list.push(b); }
              }
            }
          }
        }
      } catch (e) {}
    }

    // Parse & cluster resource markers
    const rawRes = {};
    const resourceRawCounts = {};
    const resourceLayerCounts = {};
    if (resJson && resJson.markers) {
      for (const [mkKey, list] of Object.entries(resJson.markers)) {
        const rk = resolveResourceKey(mkKey);
        if (!rk || !Array.isArray(list)) continue;
        const { resId, u } = rk;
        if (!rawRes[resId]) {
          rawRes[resId] = { surf: {}, cave: {} };
          resourceRawCounts[resId] = 0;
          resourceLayerCounts[resId] = [0, 0];
        }
        const bucket = u === 1 ? rawRes[resId].cave : rawRes[resId].surf;
        for (const mk of list) {
          if (!mk || mk.lat === undefined || mk.lon === undefined) continue;
          const plat = Number(mk.lat), plon = Number(mk.lon);
          if (!Number.isFinite(plat) || !Number.isFinite(plon)) continue;
          const gx = Math.round(plon / 2.5) * 2.5;
          const gy = Math.round(plat / 2.5) * 2.5;
          const gk = `${gx},${gy}`;
          if (!bucket[gk]) bucket[gk] = { sx: 0, sy: 0, n: 0 };
          bucket[gk].sx += plon;
          bucket[gk].sy += plat;
          bucket[gk].n++;
          resourceRawCounts[resId]++;
          resourceLayerCounts[resId][u]++;
        }
      }
    }
    const resourceNodes = {};
    for (const [rid, pair] of Object.entries(rawRes)) {
      const surf = Object.values(pair.surf).sort((a, b) => b.n - a.n).slice(0, 90)
        .map(x => [Math.round((x.sx / x.n) * 10) / 10, Math.round((x.sy / x.n) * 10) / 10, x.n, 0]);
      const cave = Object.values(pair.cave).sort((a, b) => b.n - a.n).slice(0, 35)
        .map(x => [Math.round((x.sx / x.n) * 10) / 10, Math.round((x.sy / x.n) * 10) / 10, x.n, 1]);
      resourceNodes[rid] = [...surf, ...cave];
    }

    // Caves & obelisks from Exploration JSON
    const caves = [];
    const obelisks = [];
    if (expJson && expJson.markers) {
      const caveSeen = new Set();
      for (const [mkKey, list] of Object.entries(expJson.markers)) {
        const lk = mkKey.toLowerCase();
        if (!Array.isArray(list)) continue;
        if (/cave-entrance|artifact-cave|cave/.test(lk)) {
          for (const mk of list) {
            if (caves.length >= 40) break;
            if (!mk || mk.lat === undefined || mk.lon === undefined) continue;
            const clon = Math.round(Number(mk.lon) * 10) / 10;
            const clat = Math.round(Number(mk.lat) * 10) / 10;
            const ck = `${clon},${clat}`;
            if (!caveSeen.has(ck)) { caveSeen.add(ck); caves.push([clon, clat]); }
          }
        } else if (/obelisk/.test(lk)) {
          for (const mk of list) {
            if (!mk || mk.lat === undefined || mk.lon === undefined) continue;
            const color = /red/.test(lk) ? '#ef4444' : (/green/.test(lk) ? '#22c55e' : (/blue/.test(lk) ? '#38bdf8' : '#a855f7'));
            obelisks.push({
              name: mk.name ? String(mk.name) : 'Obelisk',
              lon: Math.round(Number(mk.lon) * 10) / 10,
              lat: Math.round(Number(mk.lat) * 10) / 10,
              color
            });
          }
        }
      }
    }

    const containerZones = Object.keys(zoneBuckets).sort().map(biome => ({ biome, boxes: zoneBuckets[biome] }));
    const baseSpots = buildBaseSpots(resourceNodes);
    const matchedTitle = (spawnHit && spawnHit.title.replace(/^Data:Spawn Map\//, ''))
      || (resHit && resHit.title.replace(/^Data:Maps\/Resources\//, ''))
      || (expHit && expHit.title.replace(/^Data:Maps\/Exploration\//, ''))
      || '';
    const foundWiki = !!(spawnHit || resHit || expHit || imgUrl);
    const displayName = wsTitle || matchedTitle.replace(/^Mod:/, '') || displayFallback;
    const wikiUrl = matchedTitle ? `https://ark.wiki.gg/wiki/${encodeURIComponent(matchedTitle.replace(/ /g, '_'))}` : '';

    res.setHeader('Cache-Control', 'public, s-maxage=86400, stale-while-revalidate=604800');
    return res.status(200).json({
      ok: true,
      foundWiki,
      hasImage: !!imgUrl,
      hasSpawns,
      mapName: rawName,
      displayName,
      imgUrl: imgUrl || '',
      wikiUrl,
      workshopUrl,
      mapData: {
        source: foundWiki ? 'ark.wiki.gg Dynamic Fetch' : 'No wiki data found',
        creatureBoxes,
        resourceNodes,
        resourceRawCounts,
        resourceLayerCounts,
        undergroundNote: resHit ? 'Exact wiki surface vs cave resource tags.' : '',
        baseSpots,
        obelisks,
        caves,
        containerZones
      }
    });
  } catch (err) {
    return res.status(200).json({
      ok: true,
      foundWiki: false,
      hasImage: false,
      hasSpawns: false,
      mapName: rawName,
      displayName: displayFallback,
      imgUrl: '',
      wikiUrl: '',
      workshopUrl,
      mapData: {
        source: 'Fallback',
        creatureBoxes: {},
        resourceNodes: {},
        resourceRawCounts: {},
        resourceLayerCounts: {},
        undergroundNote: '',
        baseSpots: [],
        obelisks: [],
        caves: [],
        containerZones: []
      }
    });
  }
}
