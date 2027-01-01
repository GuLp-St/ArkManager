import {
  getSupabaseAdmin, getClientIp, checkRateLimit, recordRateLimitHit
} from './_lib.js';

const VALID_STORAGE = new Set(['NVMe', 'SSD', 'HDD', 'Unknown']);

function clampInt(val, min, max, fallback = 0) {
  const n = Math.round(Number(val));
  if (!Number.isFinite(n)) return fallback;
  return Math.max(min, Math.min(max, n));
}

function clampFloat(val, min, max, decimals = 2) {
  const n = Number(val);
  if (!Number.isFinite(n)) return 0;
  const clamped = Math.max(min, Math.min(max, n));
  const f = Math.pow(10, decimals);
  return Math.round(clamped * f) / f;
}

function cleanStr(val, maxLen = 80) {
  return String(val || '')
    .replace(/[\x00-\x1f\x7f]/g, ' ')
    .replace(/\s+/g, ' ')
    .trim()
    .slice(0, maxLen);
}

function cleanModIds(raw) {
  const arr = Array.isArray(raw) ? raw : String(raw || '').split(',');
  const out = [];
  const seen = new Set();
  for (const item of arr) {
    const id = String(item || '').replace(/[^\d]/g, '');
    if (!id || id === '111111111' || seen.has(id)) continue;
    seen.add(id);
    out.push(id);
    if (out.length >= 120) break;
  }
  return out;
}

function shortenCpu(model, cores) {
  const m = cleanStr(model, 60)
    .replace(/\(R\)|\(TM\)|CPU|Processor|with Radeon.*|@.*$/gi, '')
    .replace(/\s+/g, ' ')
    .trim();
  if (m) return m.length > 26 ? m.slice(0, 26).trim() : m;
  return cores > 0 ? `${cores}C CPU` : 'Unknown CPU';
}

function fmtSec(sec) {
  const s = Math.max(0, Math.round(Number(sec) || 0));
  const m = Math.floor(s / 60);
  const r = s % 60;
  return m > 0 ? `${m}m ${String(r).padStart(2, '0')}s` : `${r}s`;
}

function tierFor(sec, percentile) {
  if (sec <= 45 || (percentile !== null && percentile <= 15)) return { id: 'lightning', label: 'Lightning' };
  if (sec <= 90 || (percentile !== null && percentile <= 40)) return { id: 'fast', label: 'Fast' };
  if (sec <= 180 || (percentile !== null && percentile <= 75)) return { id: 'solid', label: 'Solid' };
  return { id: 'heavy', label: 'Heavy Load' };
}

function storageRank(st) {
  if (st === 'NVMe') return 3;
  if (st === 'SSD') return 2;
  if (st === 'HDD') return 1;
  return 0;
}

function computeSimilarity(a, b) {
  let score = 0;
  if (a.storageType && a.storageType !== 'Unknown' && a.storageType === b.storageType) score += 4;
  if (a.cpuCores > 0 && b.cpuCores > 0) {
    const dc = Math.abs(a.cpuCores - b.cpuCores);
    if (dc <= 4) score += 3;
    else if (dc <= 8) score += 1.5;
  }
  if (a.ramGb > 0 && b.ramGb > 0) {
    const dr = Math.abs(a.ramGb - b.ramGb);
    if (dr <= 16) score += 3;
    else if (dr <= 32) score += 1.5;
  }
  if (a.mapName && b.mapName && a.mapName.toLowerCase() === b.mapName.toLowerCase()) score += 3;
  return score;
}

function toBoardRow(p, rank, isYou) {
  return {
    rank,
    tag: p.tag,
    isYou: !!isYou,
    mapName: p.mapName,
    modCount: p.modCount,
    avgBootSec: p.avgBootSec,
    bestBootSec: p.bestBootSec,
    samples: p.samples,
    cpuShort: shortenCpu(p.cpuModel, p.cpuCores),
    cpuCores: p.cpuCores,
    cpuThreads: p.cpuThreads,
    cpuGhz: p.cpuGhz,
    ramGb: p.ramGb,
    storageType: p.storageType,
    useCache: !!p.useCache
  };
}

export default async function handler(req, res) {
  res.setHeader('Cache-Control', 'no-store');
  const sb = getSupabaseAdmin();

  if (req.method === 'POST') {
    try {
      const ip = getClientIp(req);
      const rlKey = `boot_submit:${ip}`;
      const rl = await checkRateLimit(rlKey, 15, 10 * 60 * 1000);
      if (rl.blocked) {
        res.setHeader('Retry-After', String(rl.retryAfterSec));
        return res.status(429).json({ ok: false, error: `Rate limited. Retry in ${rl.retryAfterSec}s.` });
      }

      const body = typeof req.body === 'string' ? JSON.parse(req.body) : (req.body || {});
      const hostHash = String(body.hostHash || '').trim().toLowerCase();
      const profileHash = String(body.profileHash || '').trim().toLowerCase();
      if (!/^[a-f0-9]{64}$/.test(hostHash) || !/^[a-f0-9]{64}$/.test(profileHash)) {
        return res.status(400).json({ ok: false, error: 'Invalid hostHash or profileHash.' });
      }

      const bootSec = clampInt(body.bootSec, 0, 10000, 0);
      if (bootSec < 8 || bootSec > 1800) {
        return res.status(400).json({ ok: false, error: 'bootSec must be between 8 and 1800.' });
      }

      const mapName = cleanStr(body.mapName, 64);
      if (!mapName) {
        return res.status(400).json({ ok: false, error: 'Missing mapName.' });
      }
      const mapModId = String(body.mapModId || '').replace(/[^\d]/g, '').slice(0, 20);
      const modIds = cleanModIds(body.modIds);
      const cpuModel = cleanStr(body.cpuModel, 80);
      const cpuCores = clampInt(body.cpuCores, 0, 256, 0);
      const cpuThreads = clampInt(body.cpuThreads, 0, 512, 0);
      const cpuGhz = clampFloat(body.cpuGhz, 0, 10, 2);
      const ramGb = clampInt(body.ramGb, 0, 4096, 0);
      const rawSt = String(body.storageType || 'Unknown').trim();
      const storageType = VALID_STORAGE.has(rawSt) ? rawSt : 'Unknown';
      const useCache = !!body.useCache;
      const useAllCores = !!body.useAllCores;

      // Anti-duplicate guard (identical run within last 2 minutes)
      const sinceIso = new Date(Date.now() - 2 * 60 * 1000).toISOString();
      const { data: recent } = await sb
        .from('boot_benchmarks')
        .select('id, boot_sec, map_name')
        .eq('host_hash', hostHash)
        .eq('profile_hash', profileHash)
        .gte('created_at', sinceIso)
        .order('created_at', { ascending: false })
        .limit(1);

      if (recent && recent[0] && recent[0].boot_sec === bootSec && recent[0].map_name.toLowerCase() === mapName.toLowerCase()) {
        return res.status(200).json({ ok: true, deduplicated: true, id: recent[0].id });
      }

      await recordRateLimitHit(rlKey, 10 * 60 * 1000);
      const { data: ins, error } = await sb
        .from('boot_benchmarks')
        .insert({
          host_hash: hostHash,
          profile_hash: profileHash,
          boot_sec: bootSec,
          map_name: mapName,
          map_mod_id: mapModId,
          mod_ids: modIds,
          mod_count: modIds.length,
          cpu_model: cpuModel,
          cpu_cores: cpuCores,
          cpu_threads: cpuThreads,
          cpu_ghz: cpuGhz,
          ram_gb: ramGb,
          storage_type: storageType,
          use_cache: useCache,
          use_all_cores: useAllCores
        })
        .select('id')
        .single();

      if (error) {
        return res.status(500).json({ ok: false, error: error.message });
      }
      return res.status(200).json({ ok: true, id: ins && ins.id });
    } catch (err) {
      return res.status(500).json({ ok: false, error: err?.message || 'Failed to record benchmark.' });
    }
  }

  if (req.method !== 'GET') {
    return res.status(405).json({ ok: false, error: 'Method not allowed' });
  }

  try {
    const q = req.query || {};
    const myHostHash = /^[a-f0-9]{64}$/i.test(String(q.hostHash || '')) ? String(q.hostHash).toLowerCase() : '';
    const myProfileHash = /^[a-f0-9]{64}$/i.test(String(q.profileHash || '')) ? String(q.profileHash).toLowerCase() : '';
    const myBootSecRaw = clampInt(q.bootSec, 0, 1800, 0);
    const myBootSec = myBootSecRaw >= 8 ? myBootSecRaw : 0;
    const myMap = cleanStr(q.mapName, 64);
    const myModIds = cleanModIds(q.modIds);
    const myModSet = new Set(myModIds);
    const mySpecs = {
      mapName: myMap,
      modIds: myModIds,
      modCount: myModIds.length,
      cpuModel: cleanStr(q.cpuModel, 80),
      cpuCores: clampInt(q.cpuCores, 0, 256, 0),
      cpuThreads: clampInt(q.cpuThreads, 0, 512, 0),
      cpuGhz: clampFloat(q.cpuGhz, 0, 10, 2),
      ramGb: clampInt(q.ramGb, 0, 4096, 0),
      storageType: VALID_STORAGE.has(String(q.storageType || 'Unknown')) ? String(q.storageType || 'Unknown') : 'Unknown',
      useCache: String(q.useCache || '') === '1' || String(q.useCache || '').toLowerCase() === 'true'
    };

    const { data: rows, error } = await sb
      .from('boot_benchmarks')
      .select('host_hash, profile_hash, boot_sec, map_name, map_mod_id, mod_ids, mod_count, cpu_model, cpu_cores, cpu_threads, cpu_ghz, ram_gb, storage_type, use_cache, use_all_cores, created_at')
      .order('created_at', { ascending: false })
      .limit(1000);

    if (error) {
      return res.status(500).json({ ok: false, error: error.message });
    }

    const totalRuns = (rows || []).length;
    const groups = new Map();
    for (const r of (rows || [])) {
      const key = `${r.host_hash}:${r.profile_hash}`;
      if (!groups.has(key)) {
        groups.set(key, {
          key,
          hostHash: r.host_hash,
          profileHash: r.profile_hash,
          tag: `Host #${String(r.host_hash || '').slice(0, 4).toUpperCase()}`,
          mapName: r.map_name || '',
          mapModId: r.map_mod_id || '',
          modIds: Array.isArray(r.mod_ids) ? r.mod_ids : [],
          modCount: Number(r.mod_count || 0),
          cpuModel: r.cpu_model || '',
          cpuCores: Number(r.cpu_cores || 0),
          cpuThreads: Number(r.cpu_threads || 0),
          cpuGhz: Number(r.cpu_ghz || 0),
          ramGb: Number(r.ram_gb || 0),
          storageType: r.storage_type || 'Unknown',
          useCache: !!r.use_cache,
          useAllCores: !!r.use_all_cores,
          runs: []
        });
      }
      const g = groups.get(key);
      if (g.runs.length < 5) g.runs.push(Number(r.boot_sec));
    }

    const setups = Array.from(groups.values()).map(g => {
      const sum = g.runs.reduce((a, b) => a + b, 0);
      const avgBootSec = Math.round(sum / Math.max(1, g.runs.length));
      const bestBootSec = Math.min(...g.runs);
      return { ...g, avgBootSec, bestBootSec, samples: g.runs.length };
    });

    const myKey = (myHostHash && myProfileHash) ? `${myHostHash}:${myProfileHash}` : '';
    const mySubmitted = myKey ? setups.find(s => s.key === myKey) : null;
    const effBootSec = mySubmitted ? mySubmitted.avgBootSec : myBootSec;
    const peers = setups.filter(s => !myKey || s.key !== myKey);

    setups.sort((a, b) => a.avgBootSec - b.avgBootSec);
    const globalAvgSec = setups.length
      ? Math.round(setups.reduce((a, s) => a + s.avgBootSec, 0) / setups.length)
      : null;

    let globalRank = null;
    const globalTotal = setups.length + (!mySubmitted && effBootSec > 0 ? 1 : 0);
    if (effBootSec > 0) {
      if (mySubmitted) {
        globalRank = setups.findIndex(s => s.key === myKey) + 1;
      } else {
        globalRank = setups.filter(s => s.avgBootSec < effBootSec).length + 1;
      }
    }
    const percentile = (globalRank && globalTotal > 0)
      ? Math.max(1, Math.round((globalRank / globalTotal) * 100))
      : null;

    const mapLower = myMap.toLowerCase();
    const sameMapSetups = mapLower ? setups.filter(s => s.mapName.toLowerCase() === mapLower) : [];
    const sameMapAvgSec = sameMapSetups.length
      ? Math.round(sameMapSetups.reduce((a, s) => a + s.avgBootSec, 0) / sameMapSetups.length)
      : null;
    let sameMapRank = null;
    const sameMapTotal = sameMapSetups.length + (!mySubmitted && effBootSec > 0 && mapLower ? 1 : 0);
    if (effBootSec > 0 && mapLower) {
      if (mySubmitted) {
        sameMapRank = sameMapSetups.findIndex(s => s.key === myKey) + 1;
      } else {
        sameMapRank = sameMapSetups.filter(s => s.avgBootSec < effBootSec).length + 1;
      }
    }

    // Expected boot time from similar specs
    let expectedSec = null;
    let deltaSec = null;
    let similarPeerCount = 0;
    let weightedPeers = [];
    if (peers.length > 0) {
      const scored = peers.map(p => ({ p, sim: computeSimilarity(mySpecs, p) })).sort((a, b) => b.sim - a.sim);
      const close = scored.filter(x => x.sim >= 3);
      weightedPeers = close.length > 0 ? close : scored;
      similarPeerCount = close.length;
      let wSum = 0;
      let vSum = 0;
      for (const { p, sim } of weightedPeers) {
        const w = Math.max(1, sim);
        wSum += w;
        vSum += w * p.avgBootSec;
      }
      expectedSec = Math.round(vSum / Math.max(1, wSum));
      if (effBootSec > 0) deltaSec = effBootSec - expectedSec;
    }

    // Heaviest mods globally (mods seen on >= 2 unique setups)
    const modStats = new Map();
    for (const s of setups) {
      for (const mid of (s.modIds || [])) {
        if (!modStats.has(mid)) modStats.set(mid, { modId: mid, sum: 0, count: 0 });
        const ms = modStats.get(mid);
        ms.sum += s.avgBootSec;
        ms.count += 1;
      }
    }
    const heavyMods = [];
    if (globalAvgSec !== null) {
      for (const ms of modStats.values()) {
        if (ms.count < 2) continue;
        const avgWith = Math.round(ms.sum / ms.count);
        const without = setups.filter(s => !(s.modIds || []).includes(ms.modId));
        const base = without.length
          ? Math.round(without.reduce((a, x) => a + x.avgBootSec, 0) / without.length)
          : globalAvgSec;
        heavyMods.push({
          modId: ms.modId,
          avgBootSec: avgWith,
          deltaSec: avgWith - base,
          hostCount: ms.count
        });
      }
      heavyMods.sort((a, b) => b.deltaSec - a.deltaSec);
    }

    // Build fun comparison insights
    const insights = [];
    if (setups.length === 0) {
      insights.push({
        kind: 'info',
        text: 'No global benchmarks recorded yet — yours will be the #1 baseline once a server finishes booting!'
      });
    } else if (peers.length === 0) {
      insights.push({
        kind: 'info',
        text: `You are currently the pioneer benchmark (${fmtSec(effBootSec)} avg)! As more hosts submit runs, similar-spec comparisons & mod culprit analysis will light up automatically.`
      });
    } else if (effBootSec > 0 && expectedSec !== null) {
      const peerDesc = similarPeerCount > 0 ? `${similarPeerCount} similar-spec setup(s)` : `${peers.length} global setup(s)`;
      if (deltaSec <= -10) {
        insights.push({
          kind: 'good',
          text: `${fmtSec(Math.abs(deltaSec))} faster than expected (${fmtSec(expectedSec)}) compared to ${peerDesc}!`
        });
      } else if (deltaSec >= 10) {
        insights.push({
          kind: 'slow',
          text: `${fmtSec(deltaSec)} slower than expected (${fmtSec(expectedSec)}) compared to ${peerDesc}.`
        });
      } else {
        insights.push({
          kind: 'info',
          text: `Right on par with expected boot time (${fmtSec(expectedSec)}) across ${peerDesc}.`
        });
      }

      // Compare against faster peers for possible mod / spec explanations
      const fasterPeers = peers.filter(p => p.avgBootSec < effBootSec - 5);
      if (fasterPeers.length > 0) {
        // 1. Mod culprit diff
        const modDiffs = [];
        for (const mid of myModSet) {
          const withoutCount = fasterPeers.filter(p => !(p.modIds || []).includes(mid)).length;
          if (withoutCount / fasterPeers.length >= 0.6) {
            const hm = heavyMods.find(x => x.modId === mid);
            modDiffs.push({
              modId: mid,
              withoutCount,
              totalFaster: fasterPeers.length,
              extraSec: hm ? hm.deltaSec : null
            });
          }
        }
        modDiffs.sort((a, b) => (b.extraSec || -999) - (a.extraSec || -999));
        for (const md of modDiffs.slice(0, 2)) {
          const extra = md.extraSec !== null && md.extraSec > 5 ? ` (+${fmtSec(md.extraSec)} avg globally)` : '';
          insights.push({
            kind: 'mod',
            modId: md.modId,
            extraSec: md.extraSec,
            text: `Mod ${md.modId} isn't installed on ${md.withoutCount}/${md.totalFaster} faster host(s)${extra}.`
          });
        }

        // 2. Mod count gap
        const avgFasterMods = Math.round(fasterPeers.reduce((a, p) => a + p.modCount, 0) / fasterPeers.length);
        if (mySpecs.modCount - avgFasterMods >= 3) {
          insights.push({
            kind: 'modcount',
            text: `You load ${mySpecs.modCount} mod(s) vs ${avgFasterMods} avg on faster hosts.`
          });
        }

        // 3. Hardware & flag comparisons
        const nvmeCount = fasterPeers.filter(p => p.storageType === 'NVMe').length;
        if (mySpecs.storageType !== 'NVMe' && nvmeCount / fasterPeers.length >= 0.5) {
          insights.push({
            kind: 'spec',
            text: `${nvmeCount}/${fasterPeers.length} faster host(s) run on NVMe (yours: ${mySpecs.storageType}).`
          });
        }
        const avgFasterRam = Math.round(fasterPeers.reduce((a, p) => a + p.ramGb, 0) / fasterPeers.length);
        if (mySpecs.ramGb > 0 && avgFasterRam - mySpecs.ramGb >= 12) {
          insights.push({
            kind: 'spec',
            text: `Faster hosts average ${avgFasterRam} GB RAM (yours: ${mySpecs.ramGb} GB).`
          });
        }
        const avgFasterCores = Math.round(fasterPeers.reduce((a, p) => a + p.cpuCores, 0) / fasterPeers.length);
        if (mySpecs.cpuCores > 0 && avgFasterCores - mySpecs.cpuCores >= 4) {
          insights.push({
            kind: 'spec',
            text: `Faster hosts average ${avgFasterCores} CPU cores (yours: ${mySpecs.cpuCores} cores).`
          });
        }
        const cacheCount = fasterPeers.filter(p => p.useCache).length;
        if (!mySpecs.useCache && cacheCount / fasterPeers.length >= 0.5) {
          insights.push({
            kind: 'flag',
            text: `${cacheCount}/${fasterPeers.length} faster host(s) enable -usecache for quicker repeat loads.`
          });
        }
      }
    } else if (globalAvgSec !== null) {
      insights.push({
        kind: 'info',
        text: `Global average is ${fmtSec(globalAvgSec)} across ${setups.length} host setup(s). Boot your server once to get ranked!`
      });
    }

    const leaderboard = setups.slice(0, 10).map((s, i) => toBoardRow(s, i + 1, myKey && s.key === myKey));
    const sameMapLeaderboard = sameMapSetups.slice(0, 10).map((s, i) => toBoardRow(s, i + 1, myKey && s.key === myKey));
    const tier = effBootSec > 0 ? tierFor(effBootSec, percentile) : null;

    return res.status(200).json({
      ok: true,
      globalRank,
      globalTotal,
      totalRuns,
      globalAvgSec,
      percentile,
      sameMapRank,
      sameMapTotal,
      sameMapAvgSec,
      expectedSec,
      deltaSec,
      similarPeerCount,
      myBootSec: effBootSec || null,
      mySubmitted: !!mySubmitted,
      tier,
      insights,
      heavyMods: heavyMods.slice(0, 5),
      leaderboard,
      sameMapLeaderboard
    });
  } catch (err) {
    return res.status(500).json({ ok: false, error: err?.message || 'Failed to compute boot benchmark.' });
  }
}
