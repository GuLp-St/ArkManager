import { list } from '@vercel/blob';
import { readBlobJson, toPublicSummary } from './_lib.js';

export default async function handler(req, res) {
  if (req.method !== 'GET') {
    return res.status(405).json({ ok: false, error: 'Method not allowed' });
  }
  try {
    const { blobs } = await list({ prefix: 'servers/' });
    const items = await Promise.all(
      (blobs || []).map(async (b) => {
        const snap = await readBlobJson(b.pathname);
        return snap ? toPublicSummary(snap) : null;
      })
    );
    const servers = items.filter(Boolean).sort((a, b) => {
      if (a.managerOnline !== b.managerOnline) return a.managerOnline ? -1 : 1;
      if (a.gameOnline !== b.gameOnline) return a.gameOnline ? -1 : 1;
      return a.sessionName.localeCompare(b.sessionName);
    });
    res.setHeader('Cache-Control', 'no-store');
    return res.status(200).json({ ok: true, servers });
  } catch (err) {
    return res.status(500).json({ ok: false, error: err?.message || 'Failed to list servers' });
  }
}

