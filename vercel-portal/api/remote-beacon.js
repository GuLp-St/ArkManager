import {
  sha256Hex,
  isRemoteAdminActive,
  getRemoteHostByKeyHash,
  upsertRemoteHostBeacon,
  touchRemoteHostBeacon,
  claimPendingRemoteCommands,
  completeRemoteCommand,
  pruneOldRemoteCommands
} from './_lib.js';

let lastPruneAt = 0;

export default async function handler(req, res) {
  if (req.method !== 'POST') {
    return res.status(405).json({ ok: false, error: 'Method not allowed' });
  }

  const authHeader = String(req.headers?.authorization || '');
  const key = authHeader.toLowerCase().startsWith('bearer ') ? authHeader.slice(7).trim() : '';
  if (key.length < 16) {
    return res.status(401).json({ ok: false, error: 'Remote key must be at least 16 characters.' });
  }

  const keyHash = sha256Hex(key);
  const nowIso = new Date().toISOString();

  try {
    const body = typeof req.body === 'string' ? JSON.parse(req.body) : (req.body || {});
    const hostLabel = String(body.hostLabel || 'ARK Host').slice(0, 80);
    const pollOnly = body.pollOnly === true;

    // 1. Report any finished command results first
    if (Array.isArray(body.completed) && body.completed.length > 0) {
      for (const item of body.completed.slice(0, 15)) {
        if (!item || !item.id) continue;
        await completeRemoteCommand(keyHash, String(item.id), item.status === 'done' ? 'done' : 'error', item.result || {}, nowIso);
      }
    }

    // 2. Update host beacon (or lightweight poll-only touch)
    let hostRow = null;
    let needsFullLogs = false;
    if (pollOnly) {
      hostRow = await touchRemoteHostBeacon(keyHash, nowIso);
      if (!hostRow) {
        return res.status(200).json({ ok: true, needsSnapshot: true, adminActive: false, commands: [], serverTime: nowIso });
      }
    } else {
      const snapshot = body.snapshot && typeof body.snapshot === 'object' ? body.snapshot : {};
      if (body.logsUnchanged === true && !Array.isArray(snapshot.recentLogs)) {
        const existingHost = await getRemoteHostByKeyHash(keyHash);
        const existingSnap = (existingHost && existingHost.snapshot && typeof existingHost.snapshot === 'object') ? existingHost.snapshot : null;
        if (existingSnap && Array.isArray(existingSnap.recentLogs)) {
          snapshot.recentLogs = existingSnap.recentLogs;
          if (existingSnap.managerLogMeta && typeof existingSnap.managerLogMeta === 'object') {
            snapshot.managerLogMeta = existingSnap.managerLogMeta;
          }
        } else {
          needsFullLogs = true;
        }
      }
      hostRow = await upsertRemoteHostBeacon(keyHash, hostLabel, snapshot, nowIso);
    }

    // 3. Claim pending non-expired commands
    const commands = await claimPendingRemoteCommands(keyHash, nowIso);

    // 4. Opportunistic 24h cleanup (at most every 15 minutes per warm instance)
    if (Date.now() - lastPruneAt > 15 * 60 * 1000) {
      lastPruneAt = Date.now();
      pruneOldRemoteCommands().catch(() => {});
    }

    return res.status(200).json({
      ok: true,
      needsFullLogs: Boolean(needsFullLogs),
      adminActive: isRemoteAdminActive(hostRow?.last_admin_seen_at),
      commands,
      serverTime: nowIso
    });
  } catch (err) {
    return res.status(500).json({ ok: false, error: err?.message || 'Beacon error' });
  }
}
