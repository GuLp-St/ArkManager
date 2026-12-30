import {
  getServerRow,
  upsertServerSnapshot,
  touchServerHeartbeat,
  sha256Hex,
  timingSafeEq
} from './_lib.js';

export default async function handler(req, res) {
  if (req.method !== 'POST') {
    return res.status(405).json({ ok: false, error: 'Method not allowed' });
  }

  const authHeader = String(req.headers?.authorization || '');
  const token = authHeader.toLowerCase().startsWith('bearer ') ? authHeader.slice(7).trim() : '';

  const globalSecret = process.env.SYNC_SECRET;
  if (globalSecret) {
    if (!timingSafeEq(token, globalSecret)) {
      return res.status(401).json({ ok: false, error: 'Unauthorized' });
    }
  } else if (token.length < 16) {
    return res.status(401).json({ ok: false, error: 'Missing manager owner token' });
  }

  try {
    const body = typeof req.body === 'string' ? JSON.parse(req.body) : (req.body || {});
    const serverId = String(body.serverId || '').trim().toLowerCase();
    if (!/^[a-z0-9-]{2,48}$/.test(serverId)) {
      return res.status(400).json({ ok: false, error: 'Invalid serverId (use 2-48 lowercase letters, numbers, hyphens).' });
    }

    const ownerTokenHash = sha256Hex(token);
    const existing = await getServerRow(serverId);
    if (!globalSecret && existing && existing.owner_token_hash && !timingSafeEq(existing.owner_token_hash, ownerTokenHash)) {
      return res.status(403).json({
        ok: false,
        error: 'This serverId is already claimed by another ARK Manager. Choose a different Unique Server ID.'
      });
    }

    const pushedAt = new Date().toISOString();

    if (body.heartbeat === true) {
      if (!existing) {
        return res.status(404).json({
          ok: false,
          needsFullSync: true,
          error: 'Server not registered yet; send full snapshot.'
        });
      }
      await touchServerHeartbeat(serverId, pushedAt);
      return res.status(200).json({ ok: true, serverId, pushedAt, heartbeat: true });
    }

    const rawState = String(body.gameState || '').trim().toLowerCase();
    const gameState = (rawState === 'online' || rawState === 'starting' || rawState === 'offline')
      ? rawState
      : (body.gameOnline ? 'online' : 'offline');

    const snapshot = {
      serverId,
      sessionName: String(body.sessionName || serverId).slice(0, 80),
      mapName: String(body.mapName || 'Unknown').slice(0, 64),
      mapModId: String(body.mapModId || '').replace(/[^\d]/g, ''),
      gameOnline: gameState === 'online',
      gameState,
      uptime: body.uptime ? String(body.uptime) : null,
      playersOnline: Number(body.playersOnline || 0),
      maxPlayers: Number(body.maxPlayers || 20),
      players: Array.isArray(body.players) ? body.players.map(p => String(p).slice(0, 64)).slice(0, 128) : [],
      recentActivity: Array.isArray(body.recentActivity)
        ? body.recentActivity
          .filter(ev => ev && (ev.type === 'join' || ev.type === 'leave') && ev.player)
          .map(ev => ({ type: ev.type, player: String(ev.player).slice(0, 64), at: String(ev.at || '').slice(0, 40) }))
          .slice(0, 25)
        : [],
      joinHost: String(body.joinHost || '').slice(0, 128),
      gamePort: String(body.gamePort || '7777').replace(/[^\d]/g, ''),
      queryPort: String(body.queryPort || '27015').replace(/[^\d]/g, ''),
      steamConnectUrl: String(body.steamConnectUrl || '').slice(0, 200),
      connectionType: String(body.connectionType || '').slice(0, 24),
      connectionLabel: String(body.connectionLabel || '').slice(0, 48),
      connectionNote: String(body.connectionNote || '').slice(0, 180),
      crossplay: !!body.crossplay,
      epicOnly: !!body.epicOnly,
      clusterEnabled: !!body.clusterEnabled,
      clusterId: body.clusterEnabled ? String(body.clusterId || '').replace(/[^a-zA-Z0-9_-]/g, '').slice(0, 48) : '',
      hasPassword: !!body.hasPassword,
      passwordHash: body.hasPassword ? String(body.passwordHash || '') : '',
      modCollectionId: String(body.modCollectionId || '').replace(/[^\d]/g, ''),
      mods: Array.isArray(body.mods) ? body.mods.slice(0, 100) : [],
      rates: body.rates && typeof body.rates === 'object' ? body.rates : {},
      customSpawns: Array.isArray(body.customSpawns) ? body.customSpawns.slice(0, 300) : [],
      customDrops: Array.isArray(body.customDrops) ? body.customDrops.slice(0, 300) : [],
      pushedAt
    };

    await upsertServerSnapshot(serverId, ownerTokenHash, snapshot, pushedAt);
    return res.status(200).json({ ok: true, serverId, pushedAt });
  } catch (err) {
    return res.status(500).json({ ok: false, error: err?.message || 'Sync error' });
  }
}
