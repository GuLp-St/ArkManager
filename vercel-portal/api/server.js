import {
  readBlobJson, parseCookies, cookieNameFor, verifyToken, toUnlockedPayload
} from './_lib.js';

export default async function handler(req, res) {
  if (req.method !== 'GET') {
    return res.status(405).json({ ok: false, error: 'Method not allowed' });
  }
  try {
    const serverId = String(req.query?.id || '').trim().toLowerCase();
    if (!/^[a-z0-9-]{2,48}$/.test(serverId)) {
      return res.status(400).json({ ok: false, error: 'Invalid server id' });
    }

    const snap = await readBlobJson(`servers/${serverId}.json`);
    if (!snap) {
      return res.status(404).json({ ok: false, error: 'Server not found' });
    }

    if (snap.hasPassword) {
      const cookies = parseCookies(req);
      const token = req.headers?.['x-portal-token'] || cookies[cookieNameFor(serverId)] || '';
      if (!verifyToken(token, serverId)) {
        return res.status(401).json({ ok: false, locked: true, error: 'Server password required' });
      }
    }

    res.setHeader('Cache-Control', 'no-store');
    return res.status(200).json({ ok: true, server: toUnlockedPayload(snap) });
  } catch (err) {
    return res.status(500).json({ ok: false, error: err?.message || 'Failed to load server' });
  }
}

