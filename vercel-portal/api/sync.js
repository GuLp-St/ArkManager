import { put } from '@vercel/blob';
import { timingSafeEq } from './_lib.js';

export default async function handler(req, res) {
  if (req.method !== 'POST') {
    return res.status(405).json({ ok: false, error: 'Method not allowed' });
  }

  const secret = process.env.SYNC_SECRET;
  if (!secret) {
    return res.status(500).json({ ok: false, error: 'SYNC_SECRET not configured' });
  }

  const authHeader = req.headers?.authorization || '';
  const expected = `Bearer ${secret}`;
  if (!timingSafeEq(authHeader, expected)) {
    return res.status(401).json({ ok: false, error: 'Unauthorized' });
  }

  try {
    const body = typeof req.body === 'string' ? JSON.parse(req.body) : (req.body || {});
    const serverId = String(body.serverId || '').trim().toLowerCase();
    if (!/^[a-z0-9-]{2,48}$/.test(serverId)) {
      return res.status(400).json({ ok: false, error: 'Invalid serverId (use 2-48 lowercase letters, numbers, hyphens).' });
    }

    const pushedAt = new Date().toISOString();
    const snapshot = {
      serverId,
      sessionName: String(body.sessionName || serverId).slice(0, 80),
      mapName: String(body.mapName || 'Unknown').slice(0, 64),
      mapModId: String(body.mapModId || '').replace(/[^\d]/g, ''),
      gameOnline: !!body.gameOnline,
      uptime: body.uptime ? String(body.uptime) : null,
      playersOnline: Number(body.playersOnline || 0),
      maxPlayers: Number(body.maxPlayers || 20),
      players: Array.isArray(body.players) ? body.players.map(p => String(p).slice(0, 64)).slice(0, 128) : [],
      joinHost: String(body.joinHost || '').slice(0, 128),
      queryPort: String(body.queryPort || '27015').replace(/[^\d]/g, ''),
      steamConnectUrl: String(body.steamConnectUrl || '').slice(0, 200),
      hasPassword: !!body.hasPassword,
      passwordHash: body.hasPassword ? String(body.passwordHash || '') : '',
      mods: Array.isArray(body.mods) ? body.mods.slice(0, 100) : [],
      rates: body.rates && typeof body.rates === 'object' ? body.rates : {},
      customSpawns: Array.isArray(body.customSpawns) ? body.customSpawns.slice(0, 300) : [],
      customDrops: Array.isArray(body.customDrops) ? body.customDrops.slice(0, 300) : [],
      pushedAt
    };

    await put(`servers/${serverId}.json`, JSON.stringify(snapshot), {
      access: 'private',
      allowOverwrite: true,
      addRandomSuffix: false,
      contentType: 'application/json'
    });

    return res.status(200).json({ ok: true, serverId, pushedAt });
  } catch (err) {
    return res.status(500).json({ ok: false, error: err?.message || 'Sync error' });
  }
}

