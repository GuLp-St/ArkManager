import {
  getServerSnapshot, sha256Hex, timingSafeEq, signToken, setAuthCookie, toUnlockedPayload,
  getClientIp, checkRateLimit, recordRateLimitHit, resetRateLimit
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

    const rlKey = `unlock:${getClientIp(req)}:${serverId}`;
    const rl = await checkRateLimit(rlKey, 10, 5 * 60 * 1000);
    if (rl.blocked) {
      res.setHeader('Retry-After', String(rl.retryAfterSec));
      return res.status(429).json({ ok: false, error: `Too many wrong password attempts. Try again in ${rl.retryAfterSec}s.` });
    }

    const snap = await getServerSnapshot(serverId);
    if (!snap) {
      return res.status(404).json({ ok: false, error: 'Server not found' });
    }

    if (snap.hasPassword) {
      const providedHash = sha256Hex(password);
      if (!timingSafeEq(providedHash, snap.passwordHash)) {
        await recordRateLimitHit(rlKey, 5 * 60 * 1000);
        return res.status(401).json({ ok: false, error: 'Incorrect server password.' });
      }
    }

    await resetRateLimit(rlKey);
    const token = signToken(serverId);
    setAuthCookie(res, serverId, token);
    res.setHeader('Cache-Control', 'no-store');
    return res.status(200).json({ ok: true, token, server: toUnlockedPayload(snap) });
  } catch (err) {
    return res.status(500).json({ ok: false, error: err?.message || 'Unlock failed' });
  }
}
