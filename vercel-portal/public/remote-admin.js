// Remote Phone Web Manager (integrated into Vercel Portal)
// Communicates solely with /api/remote-admin using the host's unique secret key.

(function () {
  const LS_KEY = 'ark_remote_admin_key';
  let adminKey = '';
  let adminData = null;
  let activeProfileId = '';
  let activeTab = 'control';
  let pollTimer = null;
  let pendingCmdIds = new Map(); // id -> action label

  function _esc(s) {
    return String(s ?? '').replace(/&/g, '&amp;').replace(/</g, '&lt;').replace(/>/g, '&gt;').replace(/"/g, '&quot;');
  }

  function _toast(msg, kind) {
    if (typeof window.toast === 'function') {
      window.toast(msg, kind === 'err' ? 'err' : 'ok');
      return;
    }
    const wrap = document.getElementById('toastWrap');
    if (!wrap) return;
    const el = document.createElement('div');
    el.className = 'toast ' + (kind === 'err' ? 'err' : 'ok');
    el.textContent = msg;
    wrap.appendChild(el);
    setTimeout(() => el.remove(), 3500);
  }

  function _sparkSvg(values, color, fillColor, maxOverride) {
    const w = 180, h = 40, pad = 3;
    if (!values || values.length === 0) {
      return `<svg class="ra-spark" viewBox="0 0 ${w} ${h}" preserveAspectRatio="none"><line x1="0" y1="${h - pad}" x2="${w}" y2="${h - pad}" stroke="rgba(148,163,184,0.25)" stroke-width="1"/></svg>`;
    }
    const maxV = Math.max(maxOverride || 1, ...values, 1);
    const pts = values.map((v, i) => {
      const x = values.length === 1 ? w / 2 : (i / (values.length - 1)) * w;
      const y = (h - pad) - ((Math.max(0, v) / maxV) * (h - pad * 2));
      return `${x.toFixed(1)},${y.toFixed(1)}`;
    });
    const lp = values.length === 1 ? `M0,${pts[0].split(',')[1]} L${w},${pts[0].split(',')[1]}` : `M${pts.join(' L')}`;
    const ap = values.length === 1
      ? `M0,${pts[0].split(',')[1]} L${w},${pts[0].split(',')[1]} L${w},${h} L0,${h} Z`
      : `M${pts[0].split(',')[0]},${h} L${pts.join(' L')} L${pts[pts.length - 1].split(',')[0]},${h} Z`;
    return `<svg class="ra-spark" viewBox="0 0 ${w} ${h}" preserveAspectRatio="none"><path d="${ap}" fill="${fillColor}"/><path d="${lp}" fill="none" stroke="${color}" stroke-width="2" stroke-linecap="round" stroke-linejoin="round"/></svg>`;
  }

  function _getActiveProf() {
    const snap = (adminData && adminData.snapshot) || {};
    const profs = Array.isArray(snap.profiles) ? snap.profiles : [];
    if (!profs.length) return null;
    let found = profs.find(p => p.profileId === activeProfileId);
    if (!found) {
      found = profs.find(p => p.profileId === snap.activeProfileId) || profs[0];
      activeProfileId = found.profileId;
    }
    return found;
  }

  window.openAdminKeyModal = function openAdminKeyModal() {
    const saved = localStorage.getItem(LS_KEY) || '';
    if (saved.length >= 16) {
      adminKey = saved;
      enterRemoteAdminView();
      return;
    }
    const modal = document.getElementById('adminKeyModal');
    const err = document.getElementById('adminKeyErr');
    const inp = document.getElementById('adminKeyInput');
    if (err) { err.style.display = 'none'; err.textContent = ''; }
    if (inp) inp.value = saved;
    if (modal) { modal.classList.add('open'); setTimeout(() => inp && inp.focus(), 50); }
  };

  window.closeAdminKeyModal = function closeAdminKeyModal() {
    const modal = document.getElementById('adminKeyModal');
    if (modal) modal.classList.remove('open');
  };

  window.submitAdminKey = async function submitAdminKey() {
    const inp = document.getElementById('adminKeyInput');
    const err = document.getElementById('adminKeyErr');
    const key = (inp ? inp.value : '').trim();
    if (key.length < 16) {
      if (err) { err.style.display = 'block'; err.textContent = 'Remote Key must be at least 16 characters.'; }
      return;
    }
    if (err) { err.style.display = 'none'; }
    try {
      const res = await fetch('/api/remote-admin', {
        headers: { Authorization: 'Bearer ' + key }
      });
      const data = await res.json().catch(() => ({ ok: false, error: 'Invalid response' }));
      if (!res.ok || !data.ok) {
        if (err) { err.style.display = 'block'; err.textContent = data.error || 'Invalid Remote Key.'; }
        return;
      }
      adminKey = key;
      adminData = data;
      localStorage.setItem(LS_KEY, key);
      closeAdminKeyModal();
      enterRemoteAdminView();
      _toast('Connected to Remote Manager!', 'ok');
    } catch (e) {
      if (err) { err.style.display = 'block'; err.textContent = 'Network error: ' + e.message; }
    }
  };

  window.confirmSignOutRemoteAdmin = function confirmSignOutRemoteAdmin() {
    if (!window.confirm('Sign out of Remote Admin on this device? You will need your Remote Key or QR code to reconnect.')) return;
    signOutRemoteAdmin();
  };

  window.signOutRemoteAdmin = function signOutRemoteAdmin() {
    localStorage.removeItem(LS_KEY);
    adminKey = '';
    adminData = null;
    if (pollTimer) { clearInterval(pollTimer); pollTimer = null; }
    const ra = document.getElementById('remoteAdminView');
    if (ra) ra.style.display = 'none';
    const landing = document.getElementById('landingView');
    if (landing) landing.style.display = 'block';
    _toast('Signed out of Remote Admin.', 'ok');
  };

  window.exitRemoteAdminToPortal = function exitRemoteAdminToPortal() {
    if (pollTimer) { clearInterval(pollTimer); pollTimer = null; }
    const ra = document.getElementById('remoteAdminView');
    if (ra) ra.style.display = 'none';
    const landing = document.getElementById('landingView');
    if (landing) landing.style.display = 'block';
    if (typeof window.loadDirectory === 'function') window.loadDirectory();
  };

  window.switchRemoteAdminTab = function switchRemoteAdminTab(tab) {
    activeTab = tab;
    document.querySelectorAll('#raTabs button').forEach(b => b.classList.toggle('active', b.dataset.ratab === tab));
    renderRemoteAdmin();
  };

  window.onRemoteProfileChange = function onRemoteProfileChange(pid) {
    activeProfileId = pid;
    renderRemoteAdmin();
  };

  function enterRemoteAdminView() {
    const landing = document.getElementById('landingView');
    const portal = document.getElementById('portalShell');
    const ra = document.getElementById('remoteAdminView');
    if (landing) landing.style.display = 'none';
    if (portal) portal.style.display = 'none';
    if (ra) ra.style.display = 'block';
    fetchRemoteAdmin();
    if (pollTimer) clearInterval(pollTimer);
    pollTimer = setInterval(() => {
      if (adminKey && !document.hidden) fetchRemoteAdmin();
    }, 3000);
  }

  async function fetchRemoteAdmin() {
    if (!adminKey) return;
    try {
      const res = await fetch('/api/remote-admin', {
        headers: { Authorization: 'Bearer ' + adminKey },
        cache: 'no-store'
      });
      if (res.status === 401) {
        _toast('Remote key revoked or invalid. Please sign in again.', 'err');
        signOutRemoteAdmin();
        return;
      }
      const data = await res.json().catch(() => null);
      if (!data || !data.ok) return;

      // Notify on completed pending commands
      const cmds = Array.isArray(data.recentCommands) ? data.recentCommands : [];
      cmds.forEach(c => {
        if (pendingCmdIds.has(c.id) && (c.status === 'done' || c.status === 'error' || c.status === 'expired')) {
          pendingCmdIds.delete(c.id);
          const msg = (c.result && (c.result.message || c.result.error)) || `${c.action}: ${c.status}`;
          _toast(msg, c.status === 'done' ? 'ok' : 'err');
          if (c.action === 'rcon' && c.result && c.result.output !== undefined) {
            const outEl = document.getElementById('raRconOut');
            if (outEl) outEl.textContent = c.result.output || '(no output)';
          }
        }
      });

      adminData = data;
      renderRemoteAdmin();
    } catch (e) { }
  }

  window.sendRemoteCmd = async function sendRemoteCmd(action, payload = {}, confirmMsg = '') {
    if (confirmMsg && !window.confirm(confirmMsg)) return;
    if (!adminKey) return;
    try {
      const res = await fetch('/api/remote-admin', {
        method: 'POST',
        headers: {
          Authorization: 'Bearer ' + adminKey,
          'Content-Type': 'application/json'
        },
        body: JSON.stringify({ action, profileId: activeProfileId, payload })
      });
      const data = await res.json().catch(() => ({ ok: false, error: 'Invalid response' }));
      if (!res.ok || !data.ok) {
        _toast(data.error || 'Command failed.', 'err');
        return;
      }
      if (data.command && data.command.id) {
        pendingCmdIds.set(data.command.id, action);
      }
      _toast(`Queued "${action}" — waiting for host...`, 'ok');
      fetchRemoteAdmin();
    } catch (e) {
      _toast('Network error: ' + e.message, 'err');
    }
  };

  window.raSendChat = function raSendChat(mode) {
    const inp = document.getElementById('raChatInput');
    const msg = (inp ? inp.value : '').trim();
    if (!msg) return;
    if (inp) inp.value = '';
    sendRemoteCmd(mode === 'broadcast' ? 'broadcast' : 'chat', { message: msg });
  };

  window.raSendRcon = function raSendRcon() {
    const inp = document.getElementById('raRconInput');
    const cmd = (inp ? inp.value : '').trim();
    if (!cmd) return;
    sendRemoteCmd('rcon', { command: cmd });
  };

  window.raWhisperPlayer = function raWhisperPlayer(steamId, name) {
    const msg = window.prompt(`Send private message to ${name}:`);
    if (!msg || !msg.trim()) return;
    sendRemoteCmd('player_whisper', { steamId, message: msg.trim() });
  };

  window.raApplyModProfile = function raApplyModProfile() {
    const sel = document.getElementById('raModProfileSel');
    const id = sel ? sel.value : '';
    if (!id) return _toast('Select a Mod Profile first.', 'err');
    sendRemoteCmd('load_mod_profile', { modProfileId: id }, 'Apply this Mod Profile to the selected server?\n\nRestart the server afterward to load the new mods.');
  };

  function renderRemoteAdmin() {
    const headerHost = document.getElementById('raHostLabel');
    const hostBadge = document.getElementById('raHostBadge');
    const profSel = document.getElementById('raProfileSelect');
    const body = document.getElementById('raBody');
    if (!body) return;

    if (!adminData) {
      body.innerHTML = '<div class="card"><span class="muted">Connecting to host beacon...</span></div>';
      return;
    }

    const snap = adminData.snapshot || {};
    const profs = Array.isArray(snap.profiles) ? snap.profiles : [];
    const p = _getActiveProf();

    if (headerHost) headerHost.textContent = adminData.hostLabel || 'ARK Host';
    if (hostBadge) {
      const online = !!adminData.hostOnline;
      hostBadge.className = 'badge ' + (online ? 'online' : 'offline');
      hostBadge.innerHTML = `<span class="dot" style="width:6px;height:6px;"></span>${online ? 'LIVE' : 'OFFLINE'}`;
    }
    if (profSel) {
      profSel.innerHTML = profs.map(pr => `<option value="${_esc(pr.profileId)}" ${pr.profileId === activeProfileId ? 'selected' : ''}>${_esc(pr.displayName || pr.profileId)} (${_esc((pr.state || 'offline').toUpperCase())})</option>`).join('');
    }

    // Command queue strip
    const cmds = Array.isArray(adminData.recentCommands) ? adminData.recentCommands : [];
    const activeCmds = cmds.filter(c => c.status === 'pending' || c.status === 'running');
    const cmdBanner = activeCmds.length
      ? `<div class="card mb" style="border-color:rgba(56,189,248,0.4);padding:10px 14px;font-size:12.5px;"><strong>&#9203; Running on host:</strong> ${activeCmds.map(c => `<span class="pill info">${_esc(c.action)} (${_esc(c.status)})</span>`).join(' ')}</div>`
      : '';

    if (!p) {
      body.innerHTML = cmdBanner + '<div class="card"><span class="muted">No server profiles reported by host yet.</span></div>';
      return;
    }

    const h = snap.host || {};
    const st = p.state || (p.running ? 'online' : 'offline');
    const stBadge = `<span class="badge ${st === 'online' ? 'online' : (st === 'starting' ? 'warn' : 'offline')}"><span class="dot"></span>${st === 'online' ? 'ONLINE' : (st === 'starting' ? 'STARTING...' : 'OFFLINE')}</span>`;

    if (activeTab === 'control') {
      const bs = p.bootStage;
      const bootHtml = (st === 'starting' && bs)
        ? `<div class="card mb" style="border-color:rgba(56,189,248,0.42);">
            <div style="display:flex;justify-content:space-between;gap:8px;flex-wrap:wrap;font-size:12.5px;">
              <strong>${_esc(bs.stageLabel || 'Starting...')}</strong>
              <span class="muted">Step ${bs.step || 1}/${bs.totalSteps || 5} &bull; ${Math.floor((bs.elapsedSec || 0) / 60)}m ${String((bs.elapsedSec || 0) % 60).padStart(2, '0')}s</span>
            </div>
            <div style="height:8px;border-radius:999px;background:#10141d;margin-top:8px;overflow:hidden;">
              <div style="height:100%;width:${Math.round(((bs.step || 1) / (bs.totalSteps || 5)) * 100)}%;background:linear-gradient(90deg,#38bdf8,#22c55e);"></div>
            </div>
          </div>`
        : '';
      const metrics = Array.isArray(p.metrics) ? p.metrics : [];
      const rams = metrics.map(m => Number(m.ramMB || 0));
      const cpus = metrics.map(m => Number(m.cpuPct || 0));
      const pls = metrics.map(m => Number(m.players || 0));
      const lastM = metrics.length ? metrics[metrics.length - 1] : { ramMB: p.ramMB || 0, cpuPct: 0, players: p.playersOnline || 0 };

      body.innerHTML = cmdBanner + `
        <div class="card mb">
          <div style="display:flex;justify-content:space-between;align-items:center;gap:10px;flex-wrap:wrap;">
            <div>
              <h3 style="margin:0;font-size:17px;">${_esc(p.sessionName || p.displayName)}</h3>
              <div class="muted" style="font-size:12px;margin-top:2px;">${_esc(p.mapName)} &bull; ${p.modCount || 0} mods &bull; Uptime ${_esc(p.uptime || '—')}</div>
            </div>
            ${stBadge}
          </div>
          <div class="grid grid-4" style="margin-top:12px;gap:10px;">
            <div class="ra-stat"><div class="stat-label">Players</div><div class="stat-value" style="font-size:18px;">${p.playersOnline || 0}/${p.maxPlayers || 20}</div></div>
            <div class="ra-stat"><div class="stat-label">Server RAM</div><div class="stat-value" style="font-size:18px;">${p.running ? ((p.ramMB / 1024).toFixed(2) + ' GB') : '—'}</div></div>
            <div class="ra-stat"><div class="stat-label">Host Free RAM</div><div class="stat-value" style="font-size:18px;">${h.ramFreeGB || 0} GB</div></div>
            <div class="ra-stat"><div class="stat-label">Disk Free</div><div class="stat-value" style="font-size:18px;">${h.diskFreeGB || 0} GB</div></div>
          </div>
        </div>
        ${bootHtml}
        <div class="card mb">
          <h3 style="margin:0 0 10px;">Quick Controls</h3>
          <div class="ra-btn-grid">
            <button class="btn btn-green" ${p.running ? 'disabled' : ''} onclick="sendRemoteCmd('start')">Start Server</button>
            <button class="btn btn-primary" ${st !== 'online' ? 'disabled' : ''} onclick="sendRemoteCmd('save_world')">Save World</button>
            <button class="btn btn-amber" ${!p.running ? 'disabled' : ''} onclick="sendRemoteCmd('restart', { backupFirst: true }, 'Gracefully restart (with backup first)?')">Restart + Backup</button>
            <button class="btn btn-amber" ${!p.running ? 'disabled' : ''} onclick="sendRemoteCmd('restart', { backupFirst: false }, 'Gracefully restart server?')">Quick Restart</button>
            <button class="btn btn-amber" ${!p.running ? 'disabled' : ''} onclick="sendRemoteCmd('stop', {}, 'SaveWorld & gracefully stop server?')">Graceful Stop</button>
            <button class="btn ra-btn-red" ${!p.running ? 'disabled' : ''} onclick="sendRemoteCmd('force_stop', {}, 'Force-kill ShooterGameServer immediately?')">Force Stop</button>
            <button class="btn" ${st !== 'online' ? 'disabled' : ''} onclick="sendRemoteCmd('dino_wipe', {}, 'Run DestroyWildDinos?')">Wild Dino Wipe</button>
            <button class="btn" onclick="sendRemoteCmd('backup_create')">Backup Now</button>
            <button class="btn" ${p.running ? 'disabled' : ''} onclick="sendRemoteCmd('update_server', {}, 'Run ARK Server update?')">Update Server</button>
            <button class="btn" onclick="sendRemoteCmd('run_maintenance', {}, 'Run full Maintenance cycle now?')">Run Maintenance</button>
          </div>
        </div>
        <div class="card">
          <h3 style="margin:0 0 10px;">Live Telemetry</h3>
          <div class="grid grid-3" style="gap:10px;">
            <div class="ra-stat"><div style="display:flex;justify-content:space-between;font-size:11.5px;margin-bottom:4px;"><span class="muted">RAM</span><strong>${(lastM.ramMB / 1024).toFixed(2)} GB</strong></div>${_sparkSvg(rams, '#38bdf8', 'rgba(56,189,248,0.16)', 512)}</div>
            <div class="ra-stat"><div style="display:flex;justify-content:space-between;font-size:11.5px;margin-bottom:4px;"><span class="muted">CPU</span><strong>${Number(lastM.cpuPct || 0).toFixed(1)}%</strong></div>${_sparkSvg(cpus, '#f59e0b', 'rgba(245,158,11,0.16)', 100)}</div>
            <div class="ra-stat"><div style="display:flex;justify-content:space-between;font-size:11.5px;margin-bottom:4px;"><span class="muted">Players</span><strong>${lastM.players || 0}</strong></div>${_sparkSvg(pls, '#22c55e', 'rgba(34,197,94,0.16)', 4)}</div>
          </div>
        </div>`;
      return;
    }

    if (activeTab === 'players') {
      const players = Array.isArray(p.players) ? p.players : [];
      const acts = Array.isArray(p.recentActivity) ? p.recentActivity : [];
      const chat = Array.isArray(p.recentChat) ? p.recentChat : [];
      const prevRconOut = (document.getElementById('raRconOut') || {}).textContent || '';

      body.innerHTML = cmdBanner + `
        <div class="card mb">
          <h3 style="margin:0 0 10px;">Online Players (${players.length}/${p.maxPlayers || 20})</h3>
          ${players.length ? players.map(pl => `
            <div style="display:flex;justify-content:space-between;align-items:center;gap:8px;padding:8px 0;border-bottom:1px solid var(--border);flex-wrap:wrap;">
              <div><strong>${_esc(pl.name)}</strong><div class="muted mono" style="font-size:11px;">${_esc(pl.steamId || '')}</div></div>
              <div class="btn-row">
                <button class="btn btn-sm" onclick="raWhisperPlayer('${_esc(pl.steamId)}','${_esc(pl.name)}')">Whisper</button>
                <button class="btn btn-sm btn-amber" onclick="sendRemoteCmd('player_kick',{steamId:'${_esc(pl.steamId)}'},'Kick ${_esc(pl.name)}?')">Kick</button>
                <button class="btn btn-sm ra-btn-red" onclick="sendRemoteCmd('player_ban',{steamId:'${_esc(pl.steamId)}'},'Ban ${_esc(pl.name)}?')">Ban</button>
              </div>
            </div>`).join('') : '<div class="muted" style="font-size:12.5px;">No players online right now.</div>'}
          ${acts.length ? `<div style="margin-top:12px;padding-top:10px;border-top:1px solid var(--border);">
            <div class="stat-label" style="margin-bottom:4px;">Recent Join / Leave</div>
            ${acts.slice(0, 8).map(ev => `<div style="display:flex;justify-content:space-between;font-size:12px;padding:2px 0;"><span><strong style="color:${ev.type === 'join' ? '#86efac' : '#fca5a5'};">${ev.type === 'join' ? '+' : '&minus;'}</strong> ${_esc(ev.player)} ${ev.type === 'join' ? 'joined' : 'left'}</span><span class="muted">${ev.at ? new Date(ev.at).toLocaleTimeString([], { hour: '2-digit', minute: '2-digit' }) : ''}</span></div>`).join('')}
          </div>` : ''}
        </div>
        <div class="card mb">
          <h3 style="margin:0 0 8px;">In-Game Chat &amp; Broadcast</h3>
          <div style="background:#0c1018;border:1px solid var(--border);border-radius:8px;padding:10px;height:140px;overflow-y:auto;font-family:var(--mono);font-size:11.5px;margin-bottom:8px;">
            ${chat.length ? chat.map(l => `<div>${_esc(l)}</div>`).join('') : '<span class="muted">No recent chat messages.</span>'}
          </div>
          <div style="display:flex;gap:6px;flex-wrap:wrap;">
            <input id="raChatInput" class="input" placeholder="Message players..." style="flex:1;min-width:160px;">
            <button class="btn btn-sm btn-primary" onclick="raSendChat('chat')">Chat</button>
            <button class="btn btn-sm btn-amber" onclick="raSendChat('broadcast')">Broadcast</button>
          </div>
        </div>
        <div class="card">
          <h3 style="margin:0 0 8px;">RCON Command Runner</h3>
          <div style="display:flex;gap:6px;flex-wrap:wrap;margin-bottom:8px;">
            <input id="raRconInput" class="input mono" placeholder="e.g. ListPlayers or SaveWorld" style="flex:1;min-width:160px;">
            <button class="btn btn-sm btn-primary" onclick="raSendRcon()">Run</button>
          </div>
          <pre id="raRconOut" style="background:#0c1018;border:1px solid var(--border);border-radius:8px;padding:10px;font-size:11.5px;min-height:54px;white-space:pre-wrap;margin:0;color:#cbd5e1;">${_esc(prevRconOut || 'Output appears here once host executes command.')}</pre>
        </div>`;
      return;
    }

    if (activeTab === 'backups') {
      const bks = Array.isArray(p.backups) ? p.backups : [];
      body.innerHTML = cmdBanner + `
        <div class="card mb" style="display:flex;justify-content:space-between;align-items:center;gap:10px;flex-wrap:wrap;">
          <div>
            <strong>Auto-Backup Schedule</strong>
            <div class="muted" style="font-size:12px;">${p.backupScheduleEnabled ? `Enabled (every ${p.backupIntervalMinutes || 120}m)` : 'Disabled'}</div>
          </div>
          <div class="btn-row">
            <button class="btn btn-sm" onclick="sendRemoteCmd('toggle_backup_schedule',{enabled:${!p.backupScheduleEnabled}})">${p.backupScheduleEnabled ? 'Turn Off' : 'Turn On'}</button>
            <button class="btn btn-sm btn-primary" onclick="sendRemoteCmd('backup_create')">Backup Now</button>
          </div>
        </div>
        <div class="card">
          <h3 style="margin:0 0 10px;">Local Host Backups (${bks.length})</h3>
          ${bks.length ? bks.map(b => {
            const inc = b.includes || {};
            const pills = [
              inc.managerConfig ? '<span class="pill" style="background:rgba(168,85,247,0.2);color:#d8b4fe;">Mgr</span>' : '',
              inc.gameConfig ? '<span class="pill info">Game</span>' : '',
              inc.gameSave ? '<span class="pill ok">Save</span>' : ''
            ].filter(Boolean).join(' ');
            return `<div style="display:flex;justify-content:space-between;align-items:center;gap:8px;padding:9px 0;border-bottom:1px solid var(--border);flex-wrap:wrap;">
              <div style="min-width:0;">
                <div class="mono" style="font-size:11.5px;word-break:break-all;">${_esc(b.name)}</div>
                <div style="display:flex;gap:6px;align-items:center;flex-wrap:wrap;margin-top:3px;">
                  ${pills}
                  <span class="muted" style="font-size:11px;">${b.sizeMB} MB &bull; ${_esc(b.created)}</span>
                </div>
              </div>
              <div class="btn-row">
                <button class="btn btn-sm btn-amber" onclick="sendRemoteCmd('backup_restore',{name:'${_esc(b.name)}'},'Restore ${_esc(b.name)}? Server must be stopped. Safety backup is created first.')">Restore</button>
                <button class="btn btn-sm ra-btn-red" onclick="sendRemoteCmd('backup_delete',{name:'${_esc(b.name)}'},'Delete ${_esc(b.name)}?')">Del</button>
              </div>
            </div>`;
          }).join('') : '<div class="muted" style="font-size:12.5px;">No local backup zips yet.</div>'}
        </div>`;
      return;
    }

    if (activeTab === 'updates') {
      const mps = Array.isArray(snap.modProfiles) ? snap.modProfiles : [];
      const mgrUpd = snap.managerUpdate || {};
      const srvUpd = p.updates || {};
      body.innerHTML = cmdBanner + `
        <div class="card mb">
          <div style="display:flex;justify-content:space-between;align-items:center;gap:10px;flex-wrap:wrap;margin-bottom:10px;">
            <h3 style="margin:0;">Updates &amp; Maintenance</h3>
            <button class="btn btn-sm btn-primary" onclick="sendRemoteCmd('check_updates')">Check All Updates</button>
          </div>
          <div class="grid grid-2" style="gap:10px;margin-bottom:10px;">
            <div class="ra-stat"><div class="stat-label">ARK Server</div><div style="font-weight:700;">${srvUpd.serverUpdateAvailable ? 'Update Available' : 'Up to date'}</div></div>
            <div class="ra-stat"><div class="stat-label">ArkManager UI</div><div style="font-weight:700;">${mgrUpd.updateAvailable ? 'Update Available' : 'Up to date'}</div></div>
          </div>
          <div class="btn-row">
            <button class="btn btn-sm btn-amber" onclick="sendRemoteCmd('run_maintenance',{},'Run full maintenance restart now?')">Run Maintenance Now</button>
            <button class="btn btn-sm btn-primary" onclick="sendRemoteCmd('update_manager',{},'Update & restart ArkManager UI on host PC? Running game servers stay untouched.')">Update ArkManager UI</button>
          </div>
        </div>
        <div class="card">
          <h3 style="margin:0 0 8px;">Quick Switch Global Mod Profile</h3>
          ${mps.length ? `<div style="display:flex;gap:8px;flex-wrap:wrap;">
            <select id="raModProfileSel" class="input" style="flex:1;min-width:180px;">
              <option value="">Select Mod Profile...</option>
              ${mps.map(m => `<option value="${_esc(m.id)}">${_esc(m.name)} (${m.count || 0} mods)</option>`).join('')}
            </select>
            <button class="btn btn-sm btn-green" onclick="raApplyModProfile()">Apply</button>
          </div><div class="muted" style="font-size:11.5px;margin-top:6px;">Restart the server after applying to load the new mod set.</div>`
          : '<div class="muted" style="font-size:12.5px;">No custom global Mod Profiles saved on host yet.</div>'}
        </div>`;
      return;
    }

    // Logs tab
    const logs = Array.isArray(snap.recentLogs) ? snap.recentLogs : [];
    body.innerHTML = cmdBanner + `
      <div class="card">
        <h3 style="margin:0 0 10px;">Recent Manager Logs</h3>
        ${logs.length ? logs.map(lg => {
          const lvlClr = lg.level === 'error' ? '#fca5a5' : (lg.level === 'warn' ? '#fde68a' : (lg.level === 'ok' ? '#86efac' : '#cbd5e1'));
          return `<div style="padding:7px 0;border-bottom:1px solid var(--border);font-size:12px;">
            <div style="display:flex;justify-content:space-between;gap:8px;flex-wrap:wrap;">
              <strong style="color:${lvlClr};">${_esc(lg.action || lg.category || 'Event')}</strong>
              <span class="muted mono" style="font-size:10.5px;">${_esc(lg.time || '')}</span>
            </div>
            <div class="muted" style="margin-top:2px;">${_esc(lg.detail || '')}</div>
          </div>`;
        }).join('') : '<div class="muted">No logs reported yet.</div>'}
      </div>`;
  }

  // Auto-pair from QR scan hash (#admin=<key>) & clear URL hash immediately
  window.addEventListener('DOMContentLoaded', () => {
    const h = window.location.hash || '';
    const m = h.match(/^#admin=([A-Za-z0-9_-]{16,128})$/);
    if (m) {
      const k = m[1];
      history.replaceState(null, '', window.location.pathname + window.location.search);
      localStorage.setItem(LS_KEY, k);
      adminKey = k;
      enterRemoteAdminView();
      _toast('Paired via QR code!', 'ok');
    }
  });
})();
