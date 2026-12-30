import crypto from 'node:crypto';
import { createClient } from '@supabase/supabase-js';

export const TOKEN_TTL_MS = 7 * 24 * 60 * 60 * 1000;
export const ONLINE_WINDOW_MS = 180 * 1000;

export function sha256Hex(str) {
  return crypto.createHash('sha256').update(String(str || ''), 'utf8').digest('hex');
}

export function timingSafeEq(a, b) {
  const bufA = Buffer.from(String(a || ''), 'utf8');
  const bufB = Buffer.from(String(b || ''), 'utf8');
  if (bufA.length !== bufB.length) return false;
  return crypto.timingSafeEqual(bufA, bufB);
}

function getSigningSecret() {
  const raw =
    process.env.SESSION_SECRET ||
    process.env.SYNC_SECRET ||
    process.env.SUPABASE_SERVICE_ROLE_KEY ||
    process.env.SUPABASE_SECRET_KEY ||
    'ark-portal-default';
  return sha256Hex(`ark-portal-session:${raw}`);
}

export function signToken(serverId) {
  const exp = Date.now() + TOKEN_TTL_MS;
  const payload = `${serverId}.${exp}`;
  const sig = crypto.createHmac('sha256', getSigningSecret()).update(payload).digest('hex');
  return `${payload}.${sig}`;
}

export function verifyToken(token, expectedServerId) {
  if (!token || typeof token !== 'string') return false;
  const parts = token.split('.');
  if (parts.length !== 3) return false;
  const [sid, expStr, sig] = parts;
  if (sid !== expectedServerId) return false;
  const exp = Number(expStr);
  if (!Number.isFinite(exp) || exp < Date.now()) return false;
  const expectedSig = crypto.createHmac('sha256', getSigningSecret()).update(`${sid}.${expStr}`).digest('hex');
  return timingSafeEq(sig, expectedSig);
}

export function parseCookies(req) {
  const out = {};
  const header = req.headers?.cookie || '';
  for (const part of header.split(';')) {
    const idx = part.indexOf('=');
    if (idx < 0) continue;
    const k = part.slice(0, idx).trim();
    const v = part.slice(idx + 1).trim();
    if (k) out[k] = decodeURIComponent(v);
  }
  return out;
}

export function cookieNameFor(serverId) {
  return `ark_portal_${String(serverId || '').replace(/[^a-z0-9-]/gi, '')}`;
}

export function setAuthCookie(res, serverId, token) {
  const name = cookieNameFor(serverId);
  res.setHeader(
    'Set-Cookie',
    `${name}=${encodeURIComponent(token)}; HttpOnly; Path=/; SameSite=Lax; Secure; Max-Age=604800`
  );
}

let _supabaseAdmin = null;
let _supabaseAdminKey = '';

export function getSupabaseAdmin() {
  const url = (process.env.SUPABASE_URL || process.env.NEXT_PUBLIC_SUPABASE_URL || '').trim();
  const key = (process.env.SUPABASE_SERVICE_ROLE_KEY || process.env.SUPABASE_SECRET_KEY || '').trim();
  if (!url || !key) {
    throw new Error(
      'Supabase is not configured on this portal (missing SUPABASE_URL or SUPABASE_SERVICE_ROLE_KEY).'
    );
  }
  const cacheId = `${url}|${key.slice(0, 12)}`;
  if (!_supabaseAdmin || _supabaseAdminKey !== cacheId) {
    _supabaseAdmin = createClient(url, key, {
      auth: { persistSession: false, autoRefreshToken: false }
    });
    _supabaseAdminKey = cacheId;
  }
  return _supabaseAdmin;
}

function rowToSnapshot(row) {
  if (!row) return null;
  const snap = row.snapshot && typeof row.snapshot === 'object' ? row.snapshot : {};
  return {
    ...snap,
    serverId: row.server_id || snap.serverId,
    ownerTokenHash: row.owner_token_hash ?? snap.ownerTokenHash ?? '',
    pushedAt: row.pushed_at || snap.pushedAt || null
  };
}

export async function getServerRow(serverId) {
  const sb = getSupabaseAdmin();
  const { data, error } = await sb
    .from('portal_servers')
    .select('server_id, owner_token_hash, snapshot, pushed_at')
    .eq('server_id', serverId)
    .maybeSingle();
  if (error) {
    throw new Error(`Database read failed: ${error.message}`);
  }
  return data || null;
}

export async function getServerSnapshot(serverId) {
  const row = await getServerRow(serverId);
  return row ? rowToSnapshot(row) : null;
}

export async function listServerSnapshots() {
  const sb = getSupabaseAdmin();
  const { data, error } = await sb
    .from('portal_servers')
    .select('server_id, snapshot, pushed_at')
    .order('pushed_at', { ascending: false });
  if (error) {
    throw new Error(`Database list failed: ${error.message}`);
  }
  return (data || []).map(rowToSnapshot).filter(Boolean);
}

export async function upsertServerSnapshot(serverId, ownerTokenHash, snapshot, pushedAt) {
  const sb = getSupabaseAdmin();
  const { error } = await sb
    .from('portal_servers')
    .upsert(
      {
        server_id: serverId,
        owner_token_hash: ownerTokenHash,
        snapshot,
        pushed_at: pushedAt,
        updated_at: pushedAt
      },
      { onConflict: 'server_id' }
    );
  if (error) {
    throw new Error(`Database write failed: ${error.message}`);
  }
}

export async function touchServerHeartbeat(serverId, pushedAt) {
  const sb = getSupabaseAdmin();
  const { error } = await sb
    .from('portal_servers')
    .update({
      pushed_at: pushedAt,
      updated_at: pushedAt
    })
    .eq('server_id', serverId);
  if (error) {
    throw new Error(`Database heartbeat update failed: ${error.message}`);
  }
}

export function isManagerOnline(pushedAt) {
  if (!pushedAt) return false;
  const t = Date.parse(pushedAt);
  if (!Number.isFinite(t)) return false;
  return (Date.now() - t) <= ONLINE_WINDOW_MS;
}

export function toPublicSummary(snap) {
  const rates = snap.rates || {};
  return {
    serverId: snap.serverId,
    sessionName: snap.sessionName || snap.serverId,
    mapName: snap.mapName || 'Unknown',
    gameOnline: !!snap.gameOnline,
    gameState: snap.gameState || (snap.gameOnline ? 'online' : 'offline'),
    managerOnline: isManagerOnline(snap.pushedAt),
    playersOnline: Number(snap.playersOnline || 0),
    maxPlayers: Number(snap.maxPlayers || 20),
    modCount: Array.isArray(snap.mods) ? snap.mods.length : Number(snap.modCount || 0),
    connectionType: snap.connectionType || '',
    connectionLabel: snap.connectionLabel || '',
    clusterEnabled: !!snap.clusterEnabled,
    clusterId: snap.clusterId || '',
    hasPassword: !!snap.hasPassword,
    ratesSummary: `${rates.XPMultiplier || 1}x XP / ${rates.HarvestAmountMultiplier || 1}x Harvest / ${rates.TamingSpeedMultiplier || 1}x Tame`,
    pushedAt: snap.pushedAt || null
  };
}

export function toUnlockedPayload(snap) {
  return {
    serverId: snap.serverId,
    sessionName: snap.sessionName || snap.serverId,
    mapName: snap.mapName || 'Unknown',
    mapModId: snap.mapModId || '',
    gameOnline: !!snap.gameOnline,
    gameState: snap.gameState || (snap.gameOnline ? 'online' : 'offline'),
    managerOnline: isManagerOnline(snap.pushedAt),
    uptime: snap.uptime || null,
    playersOnline: Number(snap.playersOnline || 0),
    maxPlayers: Number(snap.maxPlayers || 20),
    players: Array.isArray(snap.players) ? snap.players : [],
    joinHost: snap.joinHost || '',
    gamePort: snap.gamePort || '7777',
    queryPort: snap.queryPort || '27015',
    steamConnectUrl: snap.steamConnectUrl || '',
    connectionType: snap.connectionType || '',
    connectionLabel: snap.connectionLabel || '',
    connectionNote: snap.connectionNote || '',
    clusterEnabled: !!snap.clusterEnabled,
    clusterId: snap.clusterId || '',
    hasPassword: !!snap.hasPassword,
    modCollectionId: snap.modCollectionId || '',
    mods: Array.isArray(snap.mods) ? snap.mods : [],
    rates: snap.rates || {},
    customSpawns: Array.isArray(snap.customSpawns) ? snap.customSpawns : [],
    customDrops: Array.isArray(snap.customDrops) ? snap.customDrops : [],
    pushedAt: snap.pushedAt || null
  };
}
