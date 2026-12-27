import {
  readBlobJson, sha256Hex, timingSafeEq, signToken, setAuthCookie, toUnlockedPayload
} from './_lib.js';

export default async function handler(req, res) {
  if (req.method !== 'POST') {
    return res.status(405).json({ ok: false, error: 'Method not allowed' });
  }
  try {
    const body = typeof req.body === 'string' ? JSON.parse(req.body) : (req.body || {});
    const serverId = String(body.serverId || '').trim().toLowerCase();
    const password = String(body.password || '');

    if (!/^[a-z0-9-]{2,48}$/.test(serverId)) {
      return res.status(400).json({ ok: false, error: 'Invalid serverId' });
    }

    const snap = await readBlobJson(`servers/${serverId}.json`);
    if (!snap) {
      return res.status(404).json({ ok: false, error: 'Server not found' });
    }

    if (snap.hasPassword) {
      const providedHash = sha256Hex(password);
      if (!timingSafeEq(providedHash, snap.passwordHash)) {
        return res.status(401).json({ ok: false, error: 'Incorrect server password.' });
      }
    }

    const token = signToken(serverId);
    setAuthCookie(res, serverId, token);
    res.setHeader('Cache-Control', 'no-store');
    return res.status(200).json({ ok: true, token, server: toUnlockedPayload(snap) });
  } catch (err) {
    return res.status(500).json({ ok: false, error: err?.message || 'Unlock failed' });
  }
}

