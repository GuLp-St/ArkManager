import crypto from 'node:crypto';
import { createClient } from '@supabase/supabase-js';

export const TOKEN_TTL_MS = 7 * 24 * 60 * 60 * 1000;
export const ONLINE_WINDOW_MS = 180 * 1000;
export const REMOTE_HOST_ONLINE_WINDOW_MS = 45 * 1000;
export const REMOTE_ADMIN_ACTIVE_WINDOW_MS = 120 * 1000;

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
    bootStage: snap.bootStage || null,
    avgBootSec: snap.avgBootSec || null,
    managerOnline: isManagerOnline(snap.pushedAt),
    playersOnline: Number(snap.playersOnline || 0),
    maxPlayers: Number(snap.maxPlayers || 20),
    modCount: Array.isArray(snap.mods) ? snap.mods.length : Number(snap.modCount || 0),
    connectionType: snap.connectionType || '',
    connectionLabel: snap.connectionLabel || '',
    crossplay: !!snap.crossplay,
    epicOnly: !!snap.epicOnly,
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
    bootStage: snap.bootStage || null,
    avgBootSec: snap.avgBootSec || null,
    managerOnline: isManagerOnline(snap.pushedAt),
    uptime: snap.uptime || null,
    playersOnline: Number(snap.playersOnline || 0),
    maxPlayers: Number(snap.maxPlayers || 20),
    players: Array.isArray(snap.players) ? snap.players : [],
    recentActivity: Array.isArray(snap.recentActivity) ? snap.recentActivity : [],
    joinHost: snap.joinHost || '',
    gamePort: snap.gamePort || '7777',
    queryPort: snap.queryPort || '27015',
    steamConnectUrl: snap.steamConnectUrl || '',
    connectionType: snap.connectionType || '',
    connectionLabel: snap.connectionLabel || '',
    connectionNote: snap.connectionNote || '',
    crossplay: !!snap.crossplay,
    epicOnly: !!snap.epicOnly,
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

// --- Remote Phone Web Manager relay helpers ---

export function isRemoteHostOnline(lastBeaconAt) {
  if (!lastBeaconAt) return false;
  const t = Date.parse(lastBeaconAt);
  if (!Number.isFinite(t)) return false;
  return (Date.now() - t) <= REMOTE_HOST_ONLINE_WINDOW_MS;
}

export function isRemoteAdminActive(lastAdminSeenAt) {
  if (!lastAdminSeenAt) return false;
  const t = Date.parse(lastAdminSeenAt);
  if (!Number.isFinite(t)) return false;
  return (Date.now() - t) <= REMOTE_ADMIN_ACTIVE_WINDOW_MS;
}

export async function getRemoteHostByKeyHash(keyHash) {
  const sb = getSupabaseAdmin();
  const { data, error } = await sb
    .from('remote_hosts')
    .select('key_hash, host_label, snapshot, last_beacon_at, last_admin_seen_at, updated_at')
    .eq('key_hash', keyHash)
    .maybeSingle();
  if (error) throw new Error(`Database read failed: ${error.message}`);
  return data || null;
}

export async function upsertRemoteHostBeacon(keyHash, hostLabel, snapshot, nowIso) {
  const sb = getSupabaseAdmin();
  const { data, error } = await sb
    .from('remote_hosts')
    .upsert(
      {
        key_hash: keyHash,
        host_label: String(hostLabel || '').slice(0, 80),
        snapshot: snapshot && typeof snapshot === 'object' ? snapshot : {},
        last_beacon_at: nowIso,
        updated_at: nowIso
      },
      { onConflict: 'key_hash' }
    )
    .select('last_admin_seen_at')
    .maybeSingle();
  if (error) throw new Error(`Database beacon write failed: ${error.message}`);
  return data || null;
}

export async function touchRemoteHostBeacon(keyHash, nowIso) {
  const sb = getSupabaseAdmin();
  const { data, error } = await sb
    .from('remote_hosts')
    .update({ last_beacon_at: nowIso, updated_at: nowIso })
    .eq('key_hash', keyHash)
    .select('last_admin_seen_at')
    .maybeSingle();
  if (error) throw new Error(`Database beacon touch failed: ${error.message}`);
  return data || null;
}

export async function touchRemoteAdminSeen(keyHash, nowIso) {
  const sb = getSupabaseAdmin();
  const { error } = await sb
    .from('remote_hosts')
    .update({ last_admin_seen_at: nowIso })
    .eq('key_hash', keyHash);
  if (error) throw new Error(`Database admin touch failed: ${error.message}`);
}

export async function claimPendingRemoteCommands(keyHash, nowIso) {
  const sb = getSupabaseAdmin();
  // Expire stale pending commands first
  await sb
    .from('remote_commands')
    .update({ status: 'expired', completed_at: nowIso, result: { ok: false, error: 'Command expired (host offline > 2m).' } })
    .eq('key_hash', keyHash)
    .eq('status', 'pending')
    .lt('expires_at', nowIso);

  const { data: pending, error } = await sb
    .from('remote_commands')
    .select('id, profile_id, action, payload, created_at, expires_at')
    .eq('key_hash', keyHash)
    .eq('status', 'pending')
    .order('created_at', { ascending: true })
    .limit(10);
  if (error) throw new Error(`Database command read failed: ${error.message}`);
  if (!pending || pending.length === 0) return [];

  const ids = pending.map(c => c.id);
  await sb
    .from('remote_commands')
    .update({ status: 'running' })
    .eq('key_hash', keyHash)
    .in('id', ids)
    .eq('status', 'pending');

  return pending;
}

export async function completeRemoteCommand(keyHash, commandId, status, resultObj, nowIso) {
  const sb = getSupabaseAdmin();
  const safeStatus = status === 'done' ? 'done' : 'error';
  await sb
    .from('remote_commands')
    .update({
      status: safeStatus,
      result: resultObj && typeof resultObj === 'object' ? resultObj : { ok: safeStatus === 'done' },
      completed_at: nowIso
    })
    .eq('key_hash', keyHash)
    .eq('id', commandId);
}

export async function enqueueRemoteCommand(keyHash, profileId, action, payload) {
  const sb = getSupabaseAdmin();
  const nowIso = new Date().toISOString();
  const expIso = new Date(Date.now() + 120 * 1000).toISOString();
  const { data, error } = await sb
    .from('remote_commands')
    .insert({
      key_hash: keyHash,
      profile_id: String(profileId || '').slice(0, 64),
      action: String(action || '').slice(0, 64),
      payload: payload && typeof payload === 'object' ? payload : {},
      status: 'pending',
      created_at: nowIso,
      expires_at: expIso
    })
    .select('id, profile_id, action, payload, status, result, created_at, expires_at, completed_at')
    .single();
  if (error) throw new Error(`Database command insert failed: ${error.message}`);
  return data;
}

export async function listRecentRemoteCommands(keyHash, limit = 15) {
  const sb = getSupabaseAdmin();
  const { data, error } = await sb
    .from('remote_commands')
    .select('id, profile_id, action, payload, status, result, created_at, expires_at, completed_at')
    .eq('key_hash', keyHash)
    .order('created_at', { ascending: false })
    .limit(limit);
  if (error) throw new Error(`Database command list failed: ${error.message}`);
  return data || [];
}

export async function pruneOldRemoteCommands() {
  const sb = getSupabaseAdmin();
  const cutoffIso = new Date(Date.now() - 24 * 60 * 60 * 1000).toISOString();
  await sb.from('remote_commands').delete().lt('created_at', cutoffIso);
}

// --- Persistent Supabase rate limiting (with graceful in-memory fallback) ---
const _rlBuckets = new Map();
let _rlLastDbPruneAt = 0;

export function getClientIp(req) {
  const xff = String((req && req.headers && req.headers['x-forwarded-for']) || '');
  if (xff) return xff.split(',')[0].trim().slice(0, 64);
  return String((req && req.socket && req.socket.remoteAddress) || 'unknown').slice(0, 64);
}

function _memCheckRateLimit(key, maxHits) {
  const now = Date.now();
  if (_rlBuckets.size > 500) {
    for (const [k, v] of _rlBuckets.entries()) {
      if (!v || v.resetAt <= now) _rlBuckets.delete(k);
    }
  }
  const entry = _rlBuckets.get(key);
  if (!entry || entry.resetAt <= now) return { blocked: false, retryAfterSec: 0 };
  if (entry.count >= maxHits) {
    return { blocked: true, retryAfterSec: Math.max(1, Math.ceil((entry.resetAt - now) / 1000)) };
  }
  return { blocked: false, retryAfterSec: 0 };
}

function _memRecordRateLimitHit(key, windowMs) {
  const now = Date.now();
  const entry = _rlBuckets.get(key);
  if (!entry || entry.resetAt <= now) {
    _rlBuckets.set(key, { count: 1, resetAt: now + windowMs });
    return;
  }
  entry.count += 1;
}

function _memResetRateLimit(key) {
  _rlBuckets.delete(key);
}

export async function checkRateLimit(key, maxHits, windowMs) {
  const mem = _memCheckRateLimit(key, maxHits);
  if (mem.blocked) return mem;
  try {
    const sb = getSupabaseAdmin();
    const { data, error } = await sb
      .from('rate_limits')
      .select('hits, reset_at')
      .eq('bucket_key', key)
      .maybeSingle();
    if (error || !data) return mem;
    const resetMs = Date.parse(data.reset_at);
    const now = Date.now();
    if (!Number.isFinite(resetMs) || resetMs <= now) return { blocked: false, retryAfterSec: 0 };
    if (Number(data.hits) >= maxHits) {
      _rlBuckets.set(key, { count: Number(data.hits), resetAt: resetMs });
      return { blocked: true, retryAfterSec: Math.max(1, Math.ceil((resetMs - now) / 1000)) };
    }
    return { blocked: false, retryAfterSec: 0 };
  } catch {
    return mem;
  }
}

export async function recordRateLimitHit(key, windowMs) {
  _memRecordRateLimitHit(key, windowMs);
  try {
    const sb = getSupabaseAdmin();
    const now = Date.now();
    const nowIso = new Date(now).toISOString();
    const { data, error } = await sb
      .from('rate_limits')
      .select('hits, reset_at')
      .eq('bucket_key', key)
      .maybeSingle();
    if (error) return;
    let nextHits = 1;
    let nextResetIso = new Date(now + windowMs).toISOString();
    if (data) {
      const resetMs = Date.parse(data.reset_at);
      if (Number.isFinite(resetMs) && resetMs > now) {
        nextHits = Number(data.hits) + 1;
        nextResetIso = data.reset_at;
      }
    }
    await sb.from('rate_limits').upsert(
      { bucket_key: key, hits: nextHits, reset_at: nextResetIso, updated_at: nowIso },
      { onConflict: 'bucket_key' }
    );
    if (now - _rlLastDbPruneAt > 15 * 60 * 1000) {
      _rlLastDbPruneAt = now;
      sb.from('rate_limits').delete().lt('reset_at', nowIso).then(() => {}).catch(() => {});
    }
  } catch { }
}

export async function resetRateLimit(key) {
  _memResetRateLimit(key);
  try {
    const sb = getSupabaseAdmin();
    await sb.from('rate_limits').delete().eq('bucket_key', key);
  } catch { }
}
