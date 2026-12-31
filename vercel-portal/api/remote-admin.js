import {
  sha256Hex,
  isRemoteHostOnline,
  getRemoteHostByKeyHash,
  touchRemoteAdminSeen,
  enqueueRemoteCommand,
  listRecentRemoteCommands,
  getClientIp,
  checkRateLimit,
  recordRateLimitHit,
  resetRateLimit
} from './_lib.js';

const ALLOWED_ACTIONS = new Set([
  'start',
  'stop',
  'force_stop',
  'restart',
  'save_world',
  'dino_wipe',
  'update_server',
  'backup_create',
  'backup_restore',
  'backup_delete',
  'rcon',
  'chat',
  'broadcast',
  'player_kick',
  'player_ban',
  'player_unban',
  'whitelist_add',
  'whitelist_remove',
  'admin_add',
  'admin_remove',
  'player_whisper',
  'update_quick_settings',
  'run_maintenance',
  'check_updates',
  'update_manager',
  'load_mod_profile',
  'toggle_backup_schedule',
  'auto_start_when_ready',
  'mods_sync_files',
  'dismiss_crash',
  'refresh_mod_vault',
  'prune_mod_vault',
  'refresh_cloud_backups',
  'backup_upload_cloud',
  'backup_delete_cloud',
  'resume_crash_watchdog',
  'stop_all_servers'
]);

export default async function handler(req, res) {
  res.setHeader('Cache-Control', 'no-store');

  const rlKey = `ra:${getClientIp(req)}`;
  const rl = await checkRateLimit(rlKey, 12, 5 * 60 * 1000);
  if (rl.blocked) {
    res.setHeader('Retry-After', String(rl.retryAfterSec));
    return res.status(429).json({ ok: false, error: `Too many failed auth attempts. Try again in ${rl.retryAfterSec}s.` });
  }

  const authHeader = String(req.headers?.authorization || '');
  const key = authHeader.toLowerCase().startsWith('bearer ') ? authHeader.slice(7).trim() : '';
  if (key.length < 16) {
    await recordRateLimitHit(rlKey, 5 * 60 * 1000);
    return res.status(401).json({ ok: false, error: 'Enter your Remote Admin Key (at least 16 characters).' });
  }

  const keyHash = sha256Hex(key);
  const nowIso = new Date().toISOString();

  try {
    const host = await getRemoteHostByKeyHash(keyHash);
    if (!host) {
      await recordRateLimitHit(rlKey, 5 * 60 * 1000);
      return res.status(401).json({
        ok: false,
        error: 'No ArkManager host found for this Remote Key. Enable Remote Phone Web Manager on your host PC and double-check the key.'
      });
    }

    await resetRateLimit(rlKey);
    await touchRemoteAdminSeen(keyHash, nowIso);

    if (req.method === 'GET') {
      const recentCommands = await listRecentRemoteCommands(keyHash, 15);
      return res.status(200).json({
        ok: true,
        hostOnline: isRemoteHostOnline(host.last_beacon_at),
        hostLabel: host.host_label || 'ARK Host',
        lastBeaconAt: host.last_beacon_at || null,
        snapshot: host.snapshot || {},
        recentCommands
      });
    }

    if (req.method === 'POST') {
      const body = typeof req.body === 'string' ? JSON.parse(req.body) : (req.body || {});
      const action = String(body.action || '').trim().toLowerCase();
      if (!ALLOWED_ACTIONS.has(action)) {
        return res.status(400).json({ ok: false, error: `Unsupported remote action: ${action}` });
      }
      const profileId = String(body.profileId || '').trim().slice(0, 64);
      const payload = body.payload && typeof body.payload === 'object' ? body.payload : {};
      const cmd = await enqueueRemoteCommand(keyHash, profileId, action, payload);
      return res.status(200).json({ ok: true, command: cmd });
    }

    return res.status(405).json({ ok: false, error: 'Method not allowed' });
  } catch (err) {
    return res.status(500).json({ ok: false, error: err?.message || 'Remote admin API error' });
  }
}
