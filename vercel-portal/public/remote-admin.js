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
  let activeAccessList = 'banned'; // 'banned' | 'whitelist' | 'admins'
  let settingsDraftByProfile = {};
  let restoreTargetBackup = null;
  let logFilterCat = 'all';
  let logFilterLvl = 'all';
  let logFilterProf = 'all';
  let logSearch = '';
  let logPageLimit = 100;
  let activeLogSubTab = 'manager'; // 'manager' | 'server' | 'gamelog'
  let serverLogSearch = '';
  let serverLogCat = 'all';
  let gameLogSearch = '';
  let gameLogCat = 'all';
  let crashLogOpen = false;
  const RA_NOTIF_LS = 'ra_browserNotifs';
  let _raPrevState = {};
  let _raSeenCrash = {};

  function _raNotifOn() {
    try { return localStorage.getItem(RA_NOTIF_LS) === '1'; } catch (e) { return false; }
  }

  window.raToggleNotifs = async function raToggleNotifs() {
    if (typeof Notification === 'undefined') return _toast('Browser notifications not supported.', 'err');
    if (_raNotifOn()) {
      try { localStorage.setItem(RA_NOTIF_LS, '0'); } catch (e) { }
      renderRemoteAdmin(true);
      return _toast('Alerts turned off.', 'ok');
    }
    const perm = Notification.permission === 'granted' ? 'granted' : await Notification.requestPermission();
    if (perm !== 'granted') return _toast('Notification permission denied.', 'err');
    try { localStorage.setItem(RA_NOTIF_LS, '1'); } catch (e) { }
    renderRemoteAdmin(true);
    _toast('Alerts enabled for server online & crashes!', 'ok');
  };

  window.raQuickRcon = function raQuickRcon(cmd, confirmMsg) {
    const inp = document.getElementById('raRconInput');
    if (inp) inp.value = cmd;
    sendRemoteCmd('rcon', { command: cmd }, confirmMsg || '');
  };

  function _fmtSizeMB(mb) {
    const n = Number(mb || 0);
    return n >= 1024 ? (n / 1024).toFixed(2) + ' GB' : n.toFixed(1) + ' MB';
  }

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
    if (typeof window.closeRaDrawer === 'function') window.closeRaDrawer();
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
    if (typeof window.closeRaDrawer === 'function') window.closeRaDrawer();
    if (pollTimer) { clearInterval(pollTimer); pollTimer = null; }
    const ra = document.getElementById('remoteAdminView');
    if (ra) ra.style.display = 'none';
    const landing = document.getElementById('landingView');
    if (landing) landing.style.display = 'block';
    if (typeof window.loadDirectory === 'function') window.loadDirectory();
  };

  window.switchRemoteAdminTab = function switchRemoteAdminTab(tab) {
    if (typeof window.closeRaDrawer === 'function') window.closeRaDrawer();
    activeTab = tab;
    document.querySelectorAll('[data-ratab]').forEach(b => b.classList.toggle('active', b.dataset.ratab === tab));
    window.scrollTo({ top: 0, behavior: 'instant' });
    renderRemoteAdmin(true);
  };

  window.onRemoteProfileChange = function onRemoteProfileChange(pid) {
    activeProfileId = pid;
    renderRemoteAdmin(true);
  };

  window.switchAccessList = function switchAccessList(kind) {
    activeAccessList = kind;
    renderRemoteAdmin(true);
  };

  window.raAddAccessId = function raAddAccessId() {
    const inp = document.getElementById('raAccessSteamId');
    const sid = (inp ? inp.value : '').trim();
    if (!/^\d{17}$/.test(sid)) {
      _toast('Enter a valid 17-digit Steam64 ID.', 'err');
      return;
    }
    const actionMap = { banned: 'player_ban', whitelist: 'whitelist_add', admins: 'admin_add' };
    const action = actionMap[activeAccessList] || 'player_ban';
    const labelMap = { banned: 'ban', whitelist: 'whitelist', admins: 'admin list' };
    if (inp) inp.value = '';
    sendRemoteCmd(action, { steamId: sid }, `Add ${sid} to ${labelMap[activeAccessList]}?`);
  };

  window.raRemoveAccessId = function raRemoveAccessId(kind, sid) {
    const actionMap = { banned: 'player_unban', whitelist: 'whitelist_remove', admins: 'admin_remove' };
    const msgMap = {
      banned: `Unban ${sid}?`,
      whitelist: `Remove ${sid} from whitelist?`,
      admins: `Remove ${sid} from admin list?`
    };
    sendRemoteCmd(actionMap[kind], { steamId: sid }, msgMap[kind]);
  };

  window.openRaRestoreModal = function openRaRestoreModal(backupName) {
    const p = _getActiveProf();
    if (!p) return;
    const b = (Array.isArray(p.backups) ? p.backups : []).find(x => x.name === backupName);
    if (!b) return;
    restoreTargetBackup = b;
    const modal = document.getElementById('raRestoreModal');
    const metaEl = document.getElementById('raResMeta');
    const warnEl = document.getElementById('raResRunningWarn');
    if (metaEl) metaEl.textContent = `${b.name} • ${b.sizeMB} MB • ${b.created}${b.hasLocal === false ? ' (Cloud Only — downloads automatically before restore)' : ''}`;
    if (warnEl) warnEl.style.display = p.running ? 'block' : 'none';
    const inc = b.includes;
    const setCat = (chkId, hintId, avail) => {
      const chk = document.getElementById(chkId);
      const hint = document.getElementById(hintId);
      const isAvail = inc ? !!avail : true;
      if (chk) { chk.disabled = !isAvail; chk.checked = isAvail; }
      if (hint) {
        hint.className = 'pill ' + (isAvail ? 'ok' : '');
        hint.textContent = inc ? (isAvail ? 'Included' : 'Not in zip') : 'Legacy';
      }
    };
    setCat('raResMgr', 'raResMgrHint', inc && inc.managerConfig);
    setCat('raResGame', 'raResGameHint', inc && inc.gameConfig);
    setCat('raResSave', 'raResSaveHint', inc && inc.gameSave);
    const safetyChk = document.getElementById('raResSafety');
    if (safetyChk) safetyChk.checked = true;
    if (modal) modal.classList.add('open');
  };

  window.closeRaRestoreModal = function closeRaRestoreModal() {
    restoreTargetBackup = null;
    const modal = document.getElementById('raRestoreModal');
    if (modal) modal.classList.remove('open');
  };

  window.confirmRaRestore = function confirmRaRestore() {
    if (!restoreTargetBackup) return;
    const name = restoreTargetBackup.name;
    const source = restoreTargetBackup.hasLocal === false ? 'cloud' : 'local';
    const incMgr = !!(document.getElementById('raResMgr') || {}).checked;
    const incGame = !!(document.getElementById('raResGame') || {}).checked;
    const incSave = !!(document.getElementById('raResSave') || {}).checked;
    const createSafetyBackup = !!(document.getElementById('raResSafety') || {}).checked;
    if (!incMgr && !incGame && !incSave) {
      _toast('Select at least one backup category to restore.', 'err');
      return;
    }
    const parts = [incMgr ? 'Manager Config' : '', incGame ? 'Game Config' : '', incSave ? 'Game Save' : ''].filter(Boolean).join(', ');
    closeRaRestoreModal();
    sendRemoteCmd(
      'backup_restore',
      { name, source, includeManagerConfig: incMgr, includeGameConfig: incGame, includeGameSave: incSave, createSafetyBackup },
      `Restore [${parts}] from ${name}${source === 'cloud' ? ' (will download from cloud first)' : ''}?\n\n${createSafetyBackup ? 'A safety backup will be created first.' : 'No safety backup will be created.'} Server must be stopped.`
    );
  };

  function _getOrInitSettingsDraft(p) {
    if (!settingsDraftByProfile[p.profileId]) {
      const qs = p.quickSettings || {};
      settingsDraftByProfile[p.profileId] = {
        sessionName: qs.sessionName || p.sessionName || '',
        maxPlayers: String(qs.maxPlayers || p.maxPlayers || 20),
        xp: String(qs.xp ?? '1'),
        harvest: String(qs.harvest ?? '1'),
        taming: String(qs.taming ?? '1'),
        eggHatch: String(qs.eggHatch ?? '1'),
        babyMature: String(qs.babyMature ?? '1'),
        serverPassword: '',
        clearServerPassword: false,
        adminPassword: ''
      };
    }
    return settingsDraftByProfile[p.profileId];
  }

  window.raUpdateDraft = function raUpdateDraft(field, value) {
    const p = _getActiveProf();
    if (!p) return;
    const d = _getOrInitSettingsDraft(p);
    d[field] = value;
  };

  window.raResetSettingsDraft = function raResetSettingsDraft() {
    const p = _getActiveProf();
    if (!p) return;
    delete settingsDraftByProfile[p.profileId];
    renderRemoteAdmin(true);
    _toast('Reset to host values.', 'ok');
  };

  window.raSaveQuickSettings = function raSaveQuickSettings(restartAfter) {
    const p = _getActiveProf();
    if (!p) return;
    const d = _getOrInitSettingsDraft(p);
    const numKeys = [['xp', 'XP'], ['harvest', 'Harvest'], ['taming', 'Taming'], ['eggHatch', 'Egg Hatch'], ['babyMature', 'Baby Mature']];
    for (const [k, lbl] of numKeys) {
      const v = parseFloat(d[k]);
      if (isNaN(v) || v <= 0 || v > 1000) {
        _toast(`${lbl} multiplier must be between 0.01 and 1000.`, 'err');
        return;
      }
    }
    const mp = parseInt(d.maxPlayers, 10);
    if (isNaN(mp) || mp < 1 || mp > 200) {
      _toast('Max Players must be between 1 and 200.', 'err');
      return;
    }
    const confirmMsg = restartAfter
      ? `Save settings and restart '${p.displayName || p.profileId}' now?`
      : '';
    sendRemoteCmd('update_quick_settings', {
      sessionName: d.sessionName,
      maxPlayers: mp,
      xp: String(d.xp).trim(),
      harvest: String(d.harvest).trim(),
      taming: String(d.taming).trim(),
      eggHatch: String(d.eggHatch).trim(),
      babyMature: String(d.babyMature).trim(),
      serverPassword: d.clearServerPassword ? '' : (d.serverPassword || ''),
      clearServerPassword: !!d.clearServerPassword,
      adminPassword: d.adminPassword || '',
      restartAfter: !!restartAfter
    }, confirmMsg);
    delete settingsDraftByProfile[p.profileId];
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

      // Optional browser notifications (online / new crash)
      if (_raNotifOn() && typeof Notification !== 'undefined' && Notification.permission === 'granted') {
        const snapP = (data.snapshot && Array.isArray(data.snapshot.profiles)) ? data.snapshot.profiles : [];
        snapP.forEach(pr => {
          const stNow = pr.state || (pr.running ? 'online' : 'offline');
          if (_raPrevState[pr.profileId] === 'starting' && stNow === 'online') {
            try { new Notification('ARK Server Online', { body: `${pr.sessionName || pr.profileId} is ready!`, icon: '/icon.png' }); } catch (e) { }
          }
          _raPrevState[pr.profileId] = stNow;
          const lcAt = pr.lastCrash && !pr.lastCrash.dismissed && pr.lastCrash.at ? String(pr.lastCrash.at) : '';
          if (lcAt && _raSeenCrash[pr.profileId] && _raSeenCrash[pr.profileId] !== lcAt) {
            try { new Notification('ARK Server Crash', { body: `${pr.profileId}: ${(pr.lastCrash.reason || 'Unexpected exit').slice(0, 120)}`, icon: '/icon.png' }); } catch (e) { }
          }
          if (lcAt) _raSeenCrash[pr.profileId] = lcAt;
        });
      }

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

  function _getFilteredManagerLogs() {
    const snap = (adminData && adminData.snapshot) || {};
    const logs = Array.isArray(snap.recentLogs) ? snap.recentLogs : [];
    const q = logSearch.trim().toLowerCase();
    return logs.filter(lg => {
      const cat = String(lg.category || 'system').toLowerCase();
      const lvl = String(lg.level || 'info').toLowerCase();
      const prof = String(lg.profileId || '');
      if (logFilterCat !== 'all' && cat !== logFilterCat) return false;
      if (logFilterLvl !== 'all' && lvl !== logFilterLvl) return false;
      if (logFilterProf !== 'all') {
        if (logFilterProf === '__global__') {
          if (prof) return false;
        } else if (prof.toLowerCase() !== logFilterProf.toLowerCase()) {
          return false;
        }
      }
      if (q) {
        const hay = `${lg.action || ''} ${lg.detail || ''} ${prof} ${cat} ${lvl} ${lg.ts || lg.time || ''}`.toLowerCase();
        if (!hay.includes(q)) return false;
      }
      return true;
    });
  }

  function _renderLogsListHtml() {
    const filtered = _getFilteredManagerLogs();
    const visible = filtered.slice(0, logPageLimit);
    const itemsHtml = visible.length ? visible.map(lg => {
      const lvl = String(lg.level || 'info').toLowerCase();
      const lvlClr = lvl === 'error' ? '#fca5a5' : (lvl === 'warn' ? '#fde68a' : (lvl === 'ok' ? '#86efac' : '#cbd5e1'));
      const cat = String(lg.category || 'system').toLowerCase();
      const ts = lg.ts || lg.time || lg.iso || '';
      const prof = lg.profileId ? `<span class="pill" style="font-size:10px;padding:1px 6px;">${_esc(lg.profileId)}</span>` : '';
      return `<div style="padding:8px 0;border-bottom:1px solid var(--border);font-size:12px;">
        <div style="display:flex;justify-content:space-between;align-items:center;gap:6px;flex-wrap:wrap;">
          <div style="display:flex;align-items:center;gap:6px;flex-wrap:wrap;">
            <strong style="color:${lvlClr};">${_esc(lg.action || cat || 'Event')}</strong>
            <span class="pill info" style="font-size:10px;padding:1px 6px;text-transform:uppercase;">${_esc(cat)}</span>
            ${prof}
          </div>
          <span class="muted mono" style="font-size:10.5px;">${_esc(ts)}</span>
        </div>
        <div class="muted" style="margin-top:3px;word-break:break-word;">${_esc(lg.detail || '')}</div>
      </div>`;
    }).join('') : '<div class="muted" style="padding:10px 0;">No log entries match the current filters.</div>';

    const rem = filtered.length - visible.length;
    const footer = rem > 0
      ? `<div class="btn-row" style="justify-content:center;margin-top:12px;">
          <button class="btn btn-sm" onclick="raLoadMoreLogs(false)">Load +200 More (${rem} left)</button>
          <button class="btn btn-sm btn-primary" onclick="raLoadMoreLogs(true)">Show All (${filtered.length})</button>
        </div>`
      : (filtered.length > 0 ? `<div class="muted" style="font-size:11px;text-align:center;margin-top:10px;">Showing all ${filtered.length} matching log entr${filtered.length === 1 ? 'y' : 'ies'}.</div>` : '');

    return itemsHtml + footer;
  }

  window.raSetLogCat = function raSetLogCat(cat) {
    logFilterCat = cat || 'all';
    logPageLimit = 100;
    renderRemoteAdmin(true);
  };

  window.raSetLogLvl = function raSetLogLvl(lvl) {
    logFilterLvl = lvl || 'all';
    logPageLimit = 100;
    const listWrap = document.getElementById('raLogsListWrap');
    if (listWrap) listWrap.innerHTML = _renderLogsListHtml();
  };

  window.raSetLogProf = function raSetLogProf(prof) {
    logFilterProf = prof || 'all';
    logPageLimit = 100;
    const listWrap = document.getElementById('raLogsListWrap');
    if (listWrap) listWrap.innerHTML = _renderLogsListHtml();
  };

  window.raSetLogSearch = function raSetLogSearch(val) {
    logSearch = String(val || '');
    logPageLimit = 100;
    const listWrap = document.getElementById('raLogsListWrap');
    if (listWrap) listWrap.innerHTML = _renderLogsListHtml();
  };

  window.raLoadMoreLogs = function raLoadMoreLogs(showAll) {
    const filtered = _getFilteredManagerLogs();
    logPageLimit = showAll ? Math.max(filtered.length, 100) : (logPageLimit + 200);
    const listWrap = document.getElementById('raLogsListWrap');
    if (listWrap) listWrap.innerHTML = _renderLogsListHtml();
  };

  window.raDownloadLogs = function raDownloadLogs() {
    const filtered = _getFilteredManagerLogs();
    if (!filtered.length) return _toast('No logs to export.', 'err');
    const lines = filtered.map(lg => {
      const ts = lg.ts || lg.time || lg.iso || '';
      const cat = String(lg.category || 'system').toUpperCase();
      const lvl = String(lg.level || 'info').toUpperCase();
      const prof = lg.profileId ? `[${lg.profileId}] ` : '';
      return `[${ts}] [${lvl}] [${cat}] ${prof}${lg.action || ''} - ${lg.detail || ''}`;
    });
    const blob = new Blob([lines.join('\r\n') + '\r\n'], { type: 'text/plain;charset=utf-8' });
    const a = document.createElement('a');
    a.href = URL.createObjectURL(blob);
    a.download = `arkmanager-logs-${new Date().toISOString().slice(0, 10)}.txt`;
    document.body.appendChild(a);
    a.click();
    setTimeout(() => { URL.revokeObjectURL(a.href); a.remove(); }, 500);
  };

  window.raToggleCrashLog = function raToggleCrashLog() {
    crashLogOpen = !crashLogOpen;
    renderRemoteAdmin(true);
  };

  window.raCopyCrashLog = function raCopyCrashLog() {
    const p = _getActiveProf();
    const txt = (p && p.lastCrashLog && p.lastCrashLog.text) || '';
    if (!txt) return _toast('No crash log text available.', 'err');
    navigator.clipboard.writeText(txt).then(() => _toast('Crash log copied!', 'ok')).catch(() => _toast('Copy failed.', 'err'));
  };

  window.raSwitchLogSubTab = function raSwitchLogSubTab(sub) {
    activeLogSubTab = (sub === 'server' || sub === 'gamelog') ? sub : 'manager';
    renderRemoteAdmin(true);
  };

  function _classifyRaConsoleLine(s) {
    if (/fatal|assertion|exception|crash|\berror\b/i.test(s)) return 'errors';
    if (/warning|\bwarn\b/i.test(s)) return 'warnings';
    if (/full startup|has successfully started|rcon|server started|logworld/i.test(s)) return 'startup';
    if (/mod|workshop|primalload|caballus|map/i.test(s)) return 'mods';
    return 'other';
  }

  function _classifyRaGameLogLine(s) {
    if (/tribe log|tribe\b|demolished|destroyed your|claimed|unclaimed|promoted|demoted|invited|kicked from tribe/i.test(s)) return 'tribe';
    if (/\btamed\b|criopod|cryopod|hatched|starved|was killed by|dino\b|baby\b|bred\b/i.test(s)) return 'tames';
    if (/\bkilled\b|\bdied\b|\bdeath\b|\bslain\b|destroyed|auto-destroyed/i.test(s)) return 'deaths';
    if (/admincmd|cheat |broadcast|giveitem|summon|destroywilddinos|joined|left this ark|connected|disconnected|spawned/i.test(s)) return 'joins';
    if (/:\s|\(chat\)|\[chat\]/i.test(s)) return 'chat';
    return 'other';
  }

  function _renderServerLogHtml(liveLog) {
    const lines = (liveLog && Array.isArray(liveLog.lines)) ? liveLog.lines : [];
    const q = serverLogSearch.trim().toLowerCase();
    const shown = lines.filter(l => {
      const s = String(l);
      if (serverLogCat !== 'all' && _classifyRaConsoleLine(s) !== serverLogCat) return false;
      if (q && !s.toLowerCase().includes(q)) return false;
      return true;
    });
    if (!shown.length) {
      return `<div class="muted" style="padding:10px 0;">${lines.length ? 'No lines match current category/search filter.' : 'No ShooterGame.log lines reported yet.'}</div>`;
    }
    const htmlLines = shown.map(l => {
      const s = String(l);
      const c = _classifyRaConsoleLine(s);
      const clr = c === 'errors' ? '#fca5a5' : (c === 'warnings' ? '#fde68a' : (c === 'startup' ? '#86efac' : (c === 'mods' ? '#7dd3fc' : '#cbd5e1')));
      return `<div style="color:${clr};padding:1px 0;word-break:break-word;">${_esc(s)}</div>`;
    }).join('');
    return `<pre class="mono" style="background:#0c1018;border:1px solid var(--border);border-radius:8px;padding:10px;max-height:460px;overflow:auto;font-size:11px;line-height:1.45;margin:0;white-space:pre-wrap;">${htmlLines}</pre>`;
  }

  function _renderGameLogHtml(gLog) {
    const lines = (gLog && Array.isArray(gLog.lines)) ? gLog.lines : [];
    const q = gameLogSearch.trim().toLowerCase();
    const shown = lines.filter(l => {
      const s = String(l);
      if (gameLogCat !== 'all' && _classifyRaGameLogLine(s) !== gameLogCat) return false;
      if (q && !s.toLowerCase().includes(q)) return false;
      return true;
    });
    if (!shown.length) {
      const emptyMsg = lines.length
        ? 'No events match current category/search filter.'
        : (gLog && gLog.enabled === false
          ? '-servergamelog is disabled on this profile. Enable it in local Manager -> Server Settings -> Launch Options and restart.'
          : 'No ServerGame.*.log events recorded yet.');
      return `<div class="muted" style="padding:10px 0;">${_esc(emptyMsg)}</div>`;
    }
    const htmlLines = shown.map(l => {
      const s = String(l);
      const c = _classifyRaGameLogLine(s);
      const clr = c === 'deaths' ? '#fca5a5' : (c === 'tribe' ? '#d8b4fe' : (c === 'tames' ? '#86efac' : (c === 'chat' ? '#7dd3fc' : (c === 'joins' ? '#fde68a' : '#cbd5e1'))));
      return `<div style="color:${clr};padding:1px 0;word-break:break-word;">${_esc(s)}</div>`;
    }).join('');
    return `<pre class="mono" style="background:#0c1018;border:1px solid var(--border);border-radius:8px;padding:10px;max-height:460px;overflow:auto;font-size:11px;line-height:1.45;margin:0;white-space:pre-wrap;">${htmlLines}</pre>`;
  }

  window.raSetServerLogCat = function raSetServerLogCat(cat) {
    serverLogCat = cat || 'all';
    renderRemoteAdmin(true);
  };

  window.raSetServerLogSearch = function raSetServerLogSearch(val) {
    serverLogSearch = String(val || '');
    const wrap = document.getElementById('raSrvLogWrap');
    const p = _getActiveProf();
    if (wrap) wrap.innerHTML = _renderServerLogHtml(p ? p.liveServerLog : null);
  };

  window.raSetGameLogCat = function raSetGameLogCat(cat) {
    gameLogCat = cat || 'all';
    renderRemoteAdmin(true);
  };

  window.raSetGameLogSearch = function raSetGameLogSearch(val) {
    gameLogSearch = String(val || '');
    const wrap = document.getElementById('raGameLogWrap');
    const p = _getActiveProf();
    if (wrap) wrap.innerHTML = _renderGameLogHtml(p ? p.gameLog : null);
  };

  window.raCopyGameLog = function raCopyGameLog() {
    const p = _getActiveProf();
    const lines = (p && p.gameLog && Array.isArray(p.gameLog.lines)) ? p.gameLog.lines : [];
    if (!lines.length) return _toast('No game log lines yet.', 'err');
    navigator.clipboard.writeText(lines.join('\n')).then(() => _toast('Game & Tribe log copied!', 'ok')).catch(() => _toast('Copy failed.', 'err'));
  };

  window.raDownloadGameLog = function raDownloadGameLog() {
    const p = _getActiveProf();
    const lines = (p && p.gameLog && Array.isArray(p.gameLog.lines)) ? p.gameLog.lines : [];
    if (!lines.length) return _toast('No game log lines yet.', 'err');
    const blob = new Blob([lines.join('\r\n') + '\r\n'], { type: 'text/plain;charset=utf-8' });
    const a = document.createElement('a');
    a.href = URL.createObjectURL(blob);
    a.download = `${(p && p.profileId) || 'server'}-ServerGame.log`;
    document.body.appendChild(a);
    a.click();
    setTimeout(() => { URL.revokeObjectURL(a.href); a.remove(); }, 500);
  };

  window.raCopyServerLog = function raCopyServerLog() {
    const p = _getActiveProf();
    const lines = (p && p.liveServerLog && Array.isArray(p.liveServerLog.lines)) ? p.liveServerLog.lines : [];
    if (!lines.length) return _toast('No server log lines yet.', 'err');
    navigator.clipboard.writeText(lines.join('\n')).then(() => _toast('Server log copied!', 'ok')).catch(() => _toast('Copy failed.', 'err'));
  };

  window.raDownloadServerLog = function raDownloadServerLog() {
    const p = _getActiveProf();
    const lines = (p && p.liveServerLog && Array.isArray(p.liveServerLog.lines)) ? p.liveServerLog.lines : [];
    if (!lines.length) return _toast('No server log lines yet.', 'err');
    const blob = new Blob([lines.join('\r\n') + '\r\n'], { type: 'text/plain;charset=utf-8' });
    const a = document.createElement('a');
    a.href = URL.createObjectURL(blob);
    a.download = `${(p && p.profileId) || 'server'}-ShooterGame-tail.log`;
    document.body.appendChild(a);
    a.click();
    setTimeout(() => { URL.revokeObjectURL(a.href); a.remove(); }, 500);
  };

  window.raPruneModVault = function raPruneModVault(singleModId) {
    const mv = (adminData && adminData.snapshot && adminData.snapshot.modVault) || null;
    if (singleModId) {
      sendRemoteCmd('prune_mod_vault', { modIds: [String(singleModId)] }, `Delete unused mod ${singleModId} from the host Mod Vault?\n\nActive server profiles are NOT affected.`);
      return;
    }
    const cnt = mv ? Number(mv.unusedCount || 0) : 0;
    const mb = mv ? Number(mv.unusedMB || 0) : 0;
    sendRemoteCmd('prune_mod_vault', {}, `Delete all ${cnt} unused mod(s) from the host Mod Vault?\n\nThis frees approximately ${_fmtSizeMB(mb)}. Mods used by any profile are kept safe.`);
  };

  window.raGetCheckUpdatesOnStart = function raGetCheckUpdatesOnStart() {
    try {
      const v = localStorage.getItem('ra_checkUpdatesOnStart');
      return v === null ? true : (v === '1');
    } catch (e) {
      return true;
    }
  };

  window.raSetCheckUpdatesOnStart = function raSetCheckUpdatesOnStart(checked) {
    try { localStorage.setItem('ra_checkUpdatesOnStart', checked ? '1' : '0'); } catch (e) { }
  };

  window.raStartServer = function raStartServer() {
    const chk = document.getElementById('raCheckUpdOnStart');
    const checkUpdates = chk ? !!chk.checked : window.raGetCheckUpdatesOnStart();
    sendRemoteCmd('start', { checkUpdates });
  };

  function renderRemoteAdmin(force = false) {
    const headerHost = document.getElementById('raHostLabel');
    const hostBadge = document.getElementById('raHostBadge');
    const profSel = document.getElementById('raProfileSelect');
    const cmdBannerEl = document.getElementById('raCmdBanner');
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

    // Command queue strip (always updated independently of #raBody)
    const cmds = Array.isArray(adminData.recentCommands) ? adminData.recentCommands : [];
    const activeCmds = cmds.filter(c => c.status === 'pending' || c.status === 'running');
    const cmdBannerHtml = activeCmds.length
      ? `<div class="card mb" style="border-color:rgba(56,189,248,0.4);padding:10px 14px;font-size:12.5px;"><strong>&#9203; Running on host:</strong> ${activeCmds.map(c => `<span class="pill info">${_esc(c.action)} (${_esc(c.status)})</span>`).join(' ')}</div>`
      : '';
    if (cmdBannerEl) cmdBannerEl.innerHTML = cmdBannerHtml;
    const cmdBanner = cmdBannerEl ? '' : cmdBannerHtml;

    // Focus-safe polling: do not clobber #raBody while user is typing in an input/textarea/select
    const ae = document.activeElement;
    if (!force && ae && body.contains(ae) && /^(INPUT|TEXTAREA|SELECT)$/.test(ae.tagName)) {
      return;
    }

    if (!p) {
      body.innerHTML = cmdBanner + '<div class="card"><span class="muted">No server profiles reported by host yet.</span></div>';
      return;
    }

    const h = snap.host || {};
    const st = p.state || (p.running ? 'online' : 'offline');
    const stBadge = `<span class="badge ${st === 'online' ? 'online' : (st === 'starting' ? 'warn' : 'offline')}"><span class="dot"></span>${st === 'online' ? 'ONLINE' : (st === 'starting' ? 'STARTING...' : 'OFFLINE')}</span>`;

    if (activeTab === 'control') {
      const bs = p.bootStage;
      const bootHtml = (() => {
        if (st !== 'starting' || !bs) return '';
        const total = bs.totalSteps || 5;
        const step = Math.min(total, Math.max(1, parseInt(bs.step, 10) || 1));
        let elSec = Math.max(0, parseInt(bs.elapsedSec, 10) || 0);
        if (bs.startedAtUtc) {
          const startMs = Date.parse(bs.startedAtUtc);
          if (Number.isFinite(startMs)) elSec = Math.max(elSec, Math.floor((Date.now() - startMs) / 1000));
        }
        const fmtD = s => {
          const n = Math.max(0, Math.floor(s));
          const m = Math.floor(n / 60);
          return m > 0 ? `${m}m ${String(n % 60).padStart(2, '0')}s` : `${n}s`;
        };
        const estSec = Number(bs.estimatedBootSec || 0);
        let pct = Math.round((step / total) * 100);
        let etaTxt = 'Learning boot time...';
        if (estSec > 0) {
          if (elSec < estSec) {
            etaTxt = `Est. ~${fmtD(estSec - elSec)} left (avg ${fmtD(estSec)})`;
            pct = Math.min(98, Math.max(4, Math.round((elSec / estSec) * 100)));
            if (step >= 5 && pct < 92) pct = 92;
          } else {
            etaTxt = `Almost ready (avg ${fmtD(estSec)})`;
            pct = 96;
          }
        }
        return `<div class="card mb" style="border-color:rgba(56,189,248,0.42);">
            <div style="display:flex;justify-content:space-between;gap:8px;flex-wrap:wrap;font-size:12.5px;">
              <strong>${_esc(bs.stageLabel || 'Starting...')}</strong>
              <span class="muted">Step ${step}/${total} &bull; ${fmtD(elSec)} &bull; ${_esc(etaTxt)}</span>
            </div>
            <div style="height:8px;border-radius:999px;background:#10141d;margin-top:8px;overflow:hidden;">
              <div style="height:100%;width:${pct}%;background:linear-gradient(90deg,#38bdf8,#22c55e);transition:width 0.4s ease;"></div>
            </div>
          </div>`;
      })();
      const metrics = Array.isArray(p.metrics) ? p.metrics : [];
      const rams = metrics.map(m => Number(m.ramMB || 0));
      const cpus = metrics.map(m => Number(m.cpuPct || 0));
      const pls = metrics.map(m => Number(m.players || 0));
      const lastM = metrics.length ? metrics[metrics.length - 1] : { ramMB: p.ramMB || 0, cpuPct: 0, players: p.playersOnline || 0 };

      const inst = snap.installActivity || null;
      const instHtml = (inst && inst.running)
        ? `<div class="card mb" style="border-color:rgba(56,189,248,0.45);background:rgba(14,165,233,0.08);">
            <div style="display:flex;justify-content:space-between;align-items:center;gap:8px;flex-wrap:wrap;">
              <div>
                <strong style="color:#e0f2fe;">${_esc(inst.mode === 'install' ? 'Installing SteamCMD & ARK Server...' : 'Updating ARK Server...')}</strong>
                <div class="muted" style="font-size:12px;margin-top:2px;">${_esc(inst.stage || 'SteamCMD active...')}</div>
              </div>
              <button class="btn btn-sm ${p.autoStartWhenReady ? 'btn-amber' : 'btn-green'}" onclick="sendRemoteCmd('auto_start_when_ready',{enabled:${!p.autoStartWhenReady}})">${p.autoStartWhenReady ? 'Auto-Start: ON (Cancel)' : 'Auto-Start When Ready'}</button>
            </div>
            ${typeof inst.percent === 'number' ? `<div style="height:8px;border-radius:999px;background:#10141d;margin-top:8px;overflow:hidden;"><div style="height:100%;width:${Math.max(4, Math.min(100, Math.round(inst.percent)))}%;background:linear-gradient(90deg,#38bdf8,#22c55e);"></div></div>` : ''}
          </div>`
        : '';

      const msp = p.modSyncProgress || null;
      const modSyncActive = !!(p.modSyncRunning || (msp && msp.active));
      const modSyncHtml = modSyncActive
        ? `<div class="card mb" style="border-color:rgba(56,189,248,0.42);">
            <div style="display:flex;justify-content:space-between;gap:8px;flex-wrap:wrap;font-size:12.5px;">
              <strong>Mod Sync: ${_esc((msp && msp.modId) ? ('Mod ' + msp.modId) : 'Running...')}</strong>
              <span class="pill info">${msp && typeof msp.percent === 'number' ? (Math.round(msp.percent) + '%') : 'ACTIVE'}</span>
            </div>
            <div class="muted" style="font-size:12px;margin-top:3px;">${_esc((msp && msp.detail) || 'Downloading / extracting mods on host PC...')}</div>
            <div style="height:8px;border-radius:999px;background:#10141d;margin-top:8px;overflow:hidden;">
              <div style="height:100%;width:${msp && typeof msp.percent === 'number' ? Math.max(5, Math.min(100, Math.round(msp.percent))) : 25}%;background:linear-gradient(90deg,#38bdf8,#22c55e);"></div>
            </div>
          </div>`
        : '';

      const lc = p.lastCrash || null;
      const clp = p.crashLoopPaused || null;
      const isLoopPaused = !!(clp && clp.paused);
      const lcl = p.lastCrashLog || null;
      const hasCrashText = !!(lcl && lcl.text);
      const crashHtml = ((lc && !lc.dismissed && lc.at) || isLoopPaused)
        ? `<div class="card mb" style="border-color:rgba(239,68,68,0.55);background:rgba(239,68,68,0.09);">
            <div style="display:flex;justify-content:space-between;align-items:center;gap:8px;flex-wrap:wrap;">
              <div style="flex:1;min-width:180px;">
                <strong style="color:#fca5a5;">${isLoopPaused ? 'Crash-Loop Guard Paused' : 'Last Unexpected Crash'}</strong>
                <span class="muted" style="font-size:11px;margin-left:6px;">${_esc(new Date((isLoopPaused && clp.pausedAt) || lc.at).toLocaleString())}</span>
                ${isLoopPaused ? `<div style="color:#fde68a;font-size:12px;font-weight:600;margin-top:3px;">Auto-restart paused after ${clp.count || 3} crashes within ${clp.windowMinutes || 10} min.</div>` : ''}
                <div style="font-size:12px;margin-top:3px;word-break:break-word;">${_esc((isLoopPaused && clp.reason) || (lc && lc.reason) || 'Server exited unexpectedly.')}</div>
              </div>
              <div class="btn-row">
                ${isLoopPaused ? `<button class="btn btn-sm btn-green" onclick="sendRemoteCmd('resume_crash_watchdog',{startServer:true},'Resume watchdog auto-restart and start this server?')">Resume &amp; Start</button>` : ''}
                ${hasCrashText ? `<button class="btn btn-sm btn-primary" onclick="raToggleCrashLog()">${crashLogOpen ? 'Hide Log' : 'View Crash Log'}</button>` : ''}
                ${(lc && !lc.dismissed) ? `<button class="btn btn-sm" onclick="sendRemoteCmd('dismiss_crash')">Dismiss</button>` : ''}
              </div>
            </div>
            ${(hasCrashText && crashLogOpen) ? `<div style="margin-top:10px;border-top:1px solid rgba(239,68,68,0.3);padding-top:10px;">
              <div style="display:flex;justify-content:space-between;align-items:center;gap:8px;margin-bottom:6px;flex-wrap:wrap;">
                <span class="muted mono" style="font-size:11px;">${_esc(lcl.file || 'last-crash.txt')}</span>
                <button class="btn btn-sm" onclick="raCopyCrashLog()">Copy Log</button>
              </div>
              <pre class="mono" style="background:#0c1018;border:1px solid var(--border);border-radius:8px;padding:10px;max-height:280px;overflow:auto;font-size:11px;line-height:1.4;margin:0;white-space:pre-wrap;word-break:break-word;">${_esc(lcl.text)}</pre>
            </div>` : ''}
          </div>`
        : '';

      const chkUpdOn = window.raGetCheckUpdatesOnStart();
      body.innerHTML = cmdBanner + instHtml + modSyncHtml + crashHtml + `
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
            <button class="btn btn-green" ${(p.running || (inst && inst.running)) ? 'disabled' : ''} onclick="raStartServer()">Start Server</button>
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
          <div style="display:flex;justify-content:space-between;align-items:center;gap:10px;flex-wrap:wrap;margin-top:10px;">
            <label style="display:flex;align-items:center;gap:8px;font-size:12.5px;cursor:pointer;">
              <input type="checkbox" id="raCheckUpdOnStart" ${chkUpdOn ? 'checked' : ''} onchange="raSetCheckUpdatesOnStart(this.checked)" style="width:15px;height:15px;">
              <span>Update before Start (ARK, Mods &amp; Manager)</span>
            </label>
            <div class="btn-row">
              <button class="btn btn-sm ${_raNotifOn() ? 'btn-green' : ''}" onclick="raToggleNotifs()">Alerts: ${_raNotifOn() ? 'ON' : 'OFF'}</button>
              ${profs.filter(x => x.running).length > 1 ? `<button class="btn btn-sm btn-amber" onclick="sendRemoteCmd('stop_all_servers',{},'Save & gracefully stop ALL running server profiles?')">Stop All (${profs.filter(x => x.running).length})</button>` : ''}
            </div>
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
        <div class="card mb">
          <h3 style="margin:0 0 8px;">RCON Command Runner</h3>
          <div class="chip-list" style="margin-top:0;margin-bottom:8px;">
            <span class="chip" onclick="raQuickRcon('ListPlayers')">ListPlayers</span>
            <span class="chip" onclick="raQuickRcon('SaveWorld')">SaveWorld</span>
            <span class="chip" onclick="raQuickRcon('SetTimeOfDay 07:00')">Daytime 07:00</span>
            <span class="chip" onclick="raQuickRcon('GetChat')">GetChat</span>
            <span class="chip" onclick="raQuickRcon('Broadcast Maintenance in 5 minutes!','Broadcast 5m maintenance warning?')">Warn 5m</span>
            <span class="chip" onclick="raQuickRcon('DestroyWildDinos','Run DestroyWildDinos?')">Dino Wipe</span>
          </div>
          <div style="display:flex;gap:6px;flex-wrap:wrap;margin-bottom:8px;">
            <input id="raRconInput" class="input mono" placeholder="e.g. ListPlayers or SaveWorld" style="flex:1;min-width:160px;">
            <button class="btn btn-sm btn-primary" onclick="raSendRcon()">Run</button>
          </div>
          <pre id="raRconOut" style="background:#0c1018;border:1px solid var(--border);border-radius:8px;padding:10px;font-size:11.5px;min-height:54px;white-space:pre-wrap;margin:0;color:#cbd5e1;">${_esc(prevRconOut || 'Output appears here once host executes command.')}</pre>
        </div>
        <div class="card">
          <h3 style="margin:0 0 10px;">Ban / Whitelist / Admins</h3>
          ${(() => {
            const banned = Array.isArray(p.banned) ? p.banned : [];
            const whitelist = Array.isArray(p.whitelist) ? p.whitelist : [];
            const admins = Array.isArray(p.admins) ? p.admins : [];
            const listMap = { banned, whitelist, admins };
            const curList = listMap[activeAccessList] || [];
            const remLabel = activeAccessList === 'banned' ? 'Unban' : 'Remove';
            return `<div class="chip-list" style="margin-top:0;margin-bottom:10px;">
              <span class="chip ${activeAccessList === 'banned' ? 'active' : ''}" onclick="switchAccessList('banned')">Banned (${banned.length})</span>
              <span class="chip ${activeAccessList === 'whitelist' ? 'active' : ''}" onclick="switchAccessList('whitelist')">Whitelist (${whitelist.length})</span>
              <span class="chip ${activeAccessList === 'admins' ? 'active' : ''}" onclick="switchAccessList('admins')">Admins (${admins.length})</span>
            </div>
            <div style="display:flex;gap:6px;flex-wrap:wrap;margin-bottom:10px;">
              <input id="raAccessSteamId" class="input mono" placeholder="17-digit Steam64 ID" style="flex:1;min-width:170px;" onkeydown="if(event.key==='Enter') raAddAccessId()">
              <button class="btn btn-sm btn-primary" onclick="raAddAccessId()">Add</button>
            </div>
            ${curList.length ? curList.map(sid => `
              <div style="display:flex;justify-content:space-between;align-items:center;gap:8px;padding:7px 0;border-bottom:1px solid var(--border);">
                <span class="mono" style="font-size:12px;">${_esc(sid)}</span>
                <button class="btn btn-sm ra-btn-red" onclick="raRemoveAccessId('${activeAccessList}','${_esc(sid)}')">${remLabel}</button>
              </div>`).join('') : `<div class="muted" style="font-size:12px;">No Steam IDs in this list.</div>`}`;
          })()}
        </div>`;
      return;
    }

    if (activeTab === 'backups') {
      const bks = Array.isArray(p.backups) ? p.backups : [];
      const cloudOn = !!snap.cloudEnabled;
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
          <div style="display:flex;justify-content:space-between;align-items:center;gap:8px;flex-wrap:wrap;margin-bottom:10px;">
            <h3 style="margin:0;">${cloudOn ? 'Backups (Local &amp; Cloud)' : 'Local Host Backups'} (${bks.length})</h3>
            ${cloudOn ? `<button class="btn btn-sm" onclick="sendRemoteCmd('refresh_cloud_backups')">Refresh Cloud</button>` : ''}
          </div>
          ${bks.length ? bks.map(b => {
            const inc = b.includes || {};
            const hasL = b.hasLocal !== false;
            const hasC = !!b.hasCloud;
            const locPill = (hasL && hasC)
              ? '<span class="pill ok">Local + Cloud</span>'
              : (hasC ? '<span class="pill info">Cloud Only</span>' : '<span class="pill" style="background:rgba(245,158,11,0.18);color:#fcd34d;">Local Only</span>');
            const pills = [
              locPill,
              inc.managerConfig ? '<span class="pill" style="background:rgba(168,85,247,0.2);color:#d8b4fe;">Mgr</span>' : '',
              inc.gameConfig ? '<span class="pill info">Game</span>' : '',
              inc.gameSave ? '<span class="pill ok">Save</span>' : ''
            ].filter(Boolean).join(' ');
            const escName = _esc(b.name);
            return `<div style="display:flex;justify-content:space-between;align-items:center;gap:8px;padding:9px 0;border-bottom:1px solid var(--border);flex-wrap:wrap;">
              <div style="min-width:0;">
                <div class="mono" style="font-size:11.5px;word-break:break-all;">${escName}</div>
                <div style="display:flex;gap:5px;align-items:center;flex-wrap:wrap;margin-top:4px;">
                  ${pills}
                  <span class="muted" style="font-size:11px;">${b.sizeMB} MB &bull; ${_esc(b.created)}</span>
                </div>
              </div>
              <div class="btn-row">
                <button class="btn btn-sm btn-amber" onclick="openRaRestoreModal('${escName}')">Restore</button>
                ${(cloudOn && hasL && !hasC) ? `<button class="btn btn-sm btn-green" onclick="sendRemoteCmd('backup_upload_cloud',{name:'${escName}'})">Upload</button>` : ''}
                ${hasL ? `<button class="btn btn-sm ra-btn-red" onclick="sendRemoteCmd('backup_delete',{name:'${escName}',scope:'local'},'Delete local copy of ${escName}?')">${hasC ? 'Del L' : 'Del'}</button>` : ''}
                ${hasC ? `<button class="btn btn-sm ra-btn-red" onclick="sendRemoteCmd('backup_delete_cloud',{name:'${escName}'},'Delete cloud copy of ${escName}?')">Del C</button>` : ''}
                ${(hasL && hasC) ? `<button class="btn btn-sm ra-btn-red" onclick="sendRemoteCmd('backup_delete',{name:'${escName}',scope:'both'},'Delete BOTH local and cloud copies of ${escName}?')">Del Both</button>` : ''}
              </div>
            </div>`;
          }).join('') : '<div class="muted" style="font-size:12.5px;">No backups found yet.</div>'}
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
            <button class="btn btn-sm btn-green" ${p.modSyncRunning ? 'disabled' : ''} onclick="sendRemoteCmd('mods_sync_files',{},'Install missing mods and update outdated mods on host PC now?')">${p.modSyncRunning ? 'Syncing Mods...' : 'Install / Update Mods'}</button>
            <button class="btn btn-sm btn-amber" onclick="sendRemoteCmd('run_maintenance',{},'Run full maintenance restart now?')">Run Maintenance Now</button>
            <button class="btn btn-sm btn-primary" onclick="sendRemoteCmd('update_manager',{},'Update & restart ArkManager UI on host PC? Running game servers stay untouched.')">Update ArkManager UI</button>
          </div>
        </div>
        <div class="card mb">
          <h3 style="margin:0 0 8px;">Quick Switch Global Mod Profile</h3>
          ${mps.length ? `<div style="display:flex;gap:8px;flex-wrap:wrap;">
            <select id="raModProfileSel" class="input" style="flex:1;min-width:180px;">
              <option value="">Select Mod Profile...</option>
              ${mps.map(m => `<option value="${_esc(m.id)}">${_esc(m.name)} (${m.count || 0} mods)</option>`).join('')}
            </select>
            <button class="btn btn-sm btn-green" onclick="raApplyModProfile()">Apply</button>
          </div><div class="muted" style="font-size:11.5px;margin-top:6px;">Restart the server after applying to load the new mod set.</div>`
          : '<div class="muted" style="font-size:12.5px;">No custom global Mod Profiles saved on host yet.</div>'}
        </div>
        ${(() => {
          const mv = snap.modVault || null;
          const mvMods = (mv && Array.isArray(mv.mods)) ? mv.mods : [];
          const mvUnused = mv ? Number(mv.unusedCount || 0) : 0;
          const mvUnusedMB = mv ? Number(mv.unusedMB || 0) : 0;
          const mvTotalMB = mv ? Number(mv.totalMB || 0) : 0;
          const mvCacheMB = mv ? Number(mv.workshopCacheMB || 0) : 0;
          return `<div class="card">
            <div style="display:flex;justify-content:space-between;align-items:center;gap:8px;flex-wrap:wrap;margin-bottom:10px;">
              <div>
                <h3 style="margin:0;">Shared Mod Vault Storage</h3>
                <div class="muted" style="font-size:11.5px;margin-top:2px;">${mv ? `${mvMods.length} mod(s) &bull; ${_fmtSizeMB(mvTotalMB)} total &bull; ${mvUnused} unused (${_fmtSizeMB(mvUnusedMB)} reclaimable)` : 'No vault scan reported yet.'}</div>
              </div>
              <div class="btn-row">
                ${mvCacheMB > 1 ? `<span class="pill" style="background:rgba(245,158,11,0.18);color:#fcd34d;">Cache: ${_fmtSizeMB(mvCacheMB)}</span>` : ''}
                <button class="btn btn-sm" onclick="sendRemoteCmd('refresh_mod_vault')">Refresh</button>
                <button class="btn btn-sm ra-btn-red" ${mvUnused <= 0 ? 'disabled' : ''} onclick="raPruneModVault()">${mvUnused > 0 ? `Clean Unused (${_fmtSizeMB(mvUnusedMB)})` : 'No Unused'}</button>
              </div>
            </div>
            ${mvMods.length ? mvMods.map(m => {
              const usedBy = Array.isArray(m.usedBy) ? m.usedBy : [];
              const usageHtml = usedBy.length
                ? usedBy.map(u => `<span class="pill ${u.active ? 'ok' : ''}" style="font-size:10px;padding:1px 6px;">${_esc(u.displayName || u.profileId)}${u.active ? '' : ' (off)'}</span>`).join(' ')
                : '<span class="pill" style="font-size:10px;padding:1px 6px;">Unused</span>';
              return `<div style="display:flex;justify-content:space-between;align-items:center;gap:8px;padding:8px 0;border-bottom:1px solid var(--border);flex-wrap:wrap;">
                <div style="min-width:0;flex:1;">
                  <div style="font-weight:600;font-size:12.5px;">${_esc(m.title || ('Workshop Mod ' + m.id))}</div>
                  <div style="display:flex;gap:5px;align-items:center;flex-wrap:wrap;margin-top:3px;">
                    <span class="muted mono" style="font-size:10.5px;">${_esc(m.id)}</span>
                    <span class="muted" style="font-size:11px;">&bull; ${_fmtSizeMB(m.sizeMB)}</span>
                    ${usageHtml}
                  </div>
                </div>
                ${usedBy.length ? '<span class="muted" style="font-size:11px;">In use</span>' : `<button class="btn btn-sm ra-btn-red" onclick="raPruneModVault('${_esc(m.id)}')">Delete</button>`}
              </div>`;
            }).join('') : '<div class="muted" style="font-size:12.5px;">No mods stored in the shared Mod Vault yet.</div>'}
          </div>`;
        })()}`;
      return;
    }

    if (activeTab === 'settings') {
      const qs = p.quickSettings || {};
      const d = _getOrInitSettingsDraft(p);
      body.innerHTML = cmdBanner + `
        <div class="card mb">
          <h3 style="margin:0 0 10px;">Quick Rates</h3>
          <div class="grid grid-3" style="gap:10px;">
            <div class="field" style="margin-bottom:0;">
              <label class="stat-label" style="display:block;">XP Multiplier</label>
              <input class="input mono" type="number" step="0.1" min="0.01" max="1000" value="${_esc(d.xp)}" oninput="raUpdateDraft('xp', this.value)" style="width:100%;">
            </div>
            <div class="field" style="margin-bottom:0;">
              <label class="stat-label" style="display:block;">Harvest Multiplier</label>
              <input class="input mono" type="number" step="0.1" min="0.01" max="1000" value="${_esc(d.harvest)}" oninput="raUpdateDraft('harvest', this.value)" style="width:100%;">
            </div>
            <div class="field" style="margin-bottom:0;">
              <label class="stat-label" style="display:block;">Taming Speed</label>
              <input class="input mono" type="number" step="0.1" min="0.01" max="1000" value="${_esc(d.taming)}" oninput="raUpdateDraft('taming', this.value)" style="width:100%;">
            </div>
            <div class="field" style="margin-bottom:0;">
              <label class="stat-label" style="display:block;">Egg Hatch Speed</label>
              <input class="input mono" type="number" step="0.1" min="0.01" max="1000" value="${_esc(d.eggHatch)}" oninput="raUpdateDraft('eggHatch', this.value)" style="width:100%;">
            </div>
            <div class="field" style="margin-bottom:0;">
              <label class="stat-label" style="display:block;">Baby Mature Speed</label>
              <input class="input mono" type="number" step="0.1" min="0.01" max="1000" value="${_esc(d.babyMature)}" oninput="raUpdateDraft('babyMature', this.value)" style="width:100%;">
            </div>
          </div>
        </div>
        <div class="card mb">
          <h3 style="margin:0 0 10px;">Server Identity &amp; Passwords</h3>
          <div class="grid grid-2" style="gap:10px;margin-bottom:10px;">
            <div class="field" style="margin-bottom:0;">
              <label class="stat-label" style="display:block;">Session Name</label>
              <input class="input" type="text" value="${_esc(d.sessionName)}" oninput="raUpdateDraft('sessionName', this.value)" style="width:100%;">
            </div>
            <div class="field" style="margin-bottom:0;">
              <label class="stat-label" style="display:block;">Max Players (1–200)</label>
              <input class="input mono" type="number" min="1" max="200" value="${_esc(d.maxPlayers)}" oninput="raUpdateDraft('maxPlayers', this.value)" style="width:100%;">
            </div>
          </div>
          <div class="grid grid-2" style="gap:10px;">
            <div class="field" style="margin-bottom:0;">
              <label class="stat-label" style="display:block;">New Server Password <span class="pill ${qs.hasServerPw ? 'ok' : ''}" style="margin-left:4px;">${qs.hasServerPw ? 'SET' : 'NONE'}</span></label>
              <input class="input mono" type="password" placeholder="Leave blank to keep current" value="${_esc(d.serverPassword)}" oninput="raUpdateDraft('serverPassword', this.value)" style="width:100%;" ${d.clearServerPassword ? 'disabled' : ''}>
              <label style="display:flex;align-items:center;gap:6px;margin-top:6px;font-size:12px;cursor:pointer;">
                <input type="checkbox" ${d.clearServerPassword ? 'checked' : ''} onchange="raUpdateDraft('clearServerPassword', this.checked); renderRemoteAdmin(true);">
                <span>Clear server password</span>
              </label>
            </div>
            <div class="field" style="margin-bottom:0;">
              <label class="stat-label" style="display:block;">New Admin Password <span class="pill ${qs.hasAdminPw ? 'ok' : ''}" style="margin-left:4px;">${qs.hasAdminPw ? 'SET' : 'NONE'}</span></label>
              <input class="input mono" type="password" placeholder="Leave blank to keep current" value="${_esc(d.adminPassword)}" oninput="raUpdateDraft('adminPassword', this.value)" style="width:100%;">
            </div>
          </div>
        </div>
        <div class="btn-row" style="justify-content:flex-end;">
          <button class="btn" onclick="raResetSettingsDraft()">Reset</button>
          <button class="btn btn-primary" onclick="raSaveQuickSettings(false)">Save Changes</button>
          <button class="btn btn-amber" ${!p.running ? 'disabled' : ''} onclick="raSaveQuickSettings(true)">Save &amp; Restart</button>
        </div>
        <div class="muted" style="font-size:11.5px;margin-top:8px;text-align:right;">Changes apply on the next server restart. Passwords are never sent back to the browser.</div>`;
      return;
    }

    // Logs tab (sub-tabs: Manager Activity | Server Console | Game & Tribe Log)
    const subSwitcher = `<div class="chip-list" style="margin-top:0;margin-bottom:12px;">
      <span class="chip ${activeLogSubTab === 'manager' ? 'active' : ''}" onclick="raSwitchLogSubTab('manager')">Manager Activity</span>
      <span class="chip ${activeLogSubTab === 'server' ? 'active' : ''}" onclick="raSwitchLogSubTab('server')">Server Console</span>
      <span class="chip ${activeLogSubTab === 'gamelog' ? 'active' : ''}" onclick="raSwitchLogSubTab('gamelog')">Game &amp; Tribe Log</span>
    </div>`;

    if (activeLogSubTab === 'gamelog') {
      const gLog = p.gameLog || null;
      const gLines = (gLog && Array.isArray(gLog.lines)) ? gLog.lines : [];
      const gCounts = { all: gLines.length, tribe: 0, tames: 0, deaths: 0, chat: 0, joins: 0 };
      gLines.forEach(l => { const c = _classifyRaGameLogLine(String(l)); if (gCounts[c] !== undefined) gCounts[c]++; });
      const gLabels = { all: 'All', tribe: 'Tribe', tames: 'Tames', deaths: 'Deaths & Kills', chat: 'Chat', joins: 'Joins / Admin' };
      body.innerHTML = cmdBanner + `
        <div class="card">
          ${subSwitcher}
          <div style="display:flex;justify-content:space-between;align-items:center;gap:10px;flex-wrap:wrap;margin-bottom:10px;">
            <div>
              <h3 style="margin:0;">Game &amp; Tribe Log (${_esc(p.displayName || p.profileId)})</h3>
              <div class="muted mono" style="font-size:11px;margin-top:2px;">${gLog && gLog.file ? `${_esc(gLog.file)} &bull; ${gLines.length} lines &bull; updated ${_esc(gLog.updated)}` : (gLog && gLog.enabled === false ? '-servergamelog is OFF on host' : 'No ServerGame.*.log yet')}</div>
            </div>
            <div class="btn-row">
              <button class="btn btn-sm" onclick="raCopyGameLog()">Copy</button>
              <button class="btn btn-sm" onclick="raDownloadGameLog()">Download .log</button>
            </div>
          </div>
          <div style="display:flex;gap:6px;flex-wrap:wrap;margin-bottom:10px;">
            ${Object.keys(gLabels).map(k => `<button class="btn btn-sm ${gameLogCat === k ? 'btn-primary' : ''}" style="padding:4px 9px;font-size:11.5px;" onclick="raSetGameLogCat('${k}')">${gLabels[k]} <span class="muted" style="margin-left:3px;${gameLogCat === k ? 'color:#e0f2fe;' : ''}">${gCounts[k]}</span></button>`).join('')}
          </div>
          <input id="raGameLogSearch" class="input" type="search" placeholder="Filter game &amp; tribe log lines..." value="${_esc(gameLogSearch)}" oninput="raSetGameLogSearch(this.value)" style="width:100%;margin-bottom:10px;">
          <div id="raGameLogWrap">${_renderGameLogHtml(gLog)}</div>
        </div>`;
      return;
    }

    if (activeLogSubTab === 'server') {
      const liveLog = p.liveServerLog || null;
      const sLines = (liveLog && Array.isArray(liveLog.lines)) ? liveLog.lines : [];
      const lineCnt = sLines.length;
      const sCounts = { all: lineCnt, errors: 0, warnings: 0, startup: 0, mods: 0 };
      sLines.forEach(l => { const c = _classifyRaConsoleLine(String(l)); if (sCounts[c] !== undefined) sCounts[c]++; });
      const sLabels = { all: 'All', errors: 'Errors', warnings: 'Warnings', startup: 'Startup / RCON', mods: 'Mods / Map' };
      body.innerHTML = cmdBanner + `
        <div class="card">
          ${subSwitcher}
          <div style="display:flex;justify-content:space-between;align-items:center;gap:10px;flex-wrap:wrap;margin-bottom:10px;">
            <div>
              <h3 style="margin:0;">Server Console (${_esc(p.displayName || p.profileId)})</h3>
              <div class="muted mono" style="font-size:11px;margin-top:2px;">${liveLog ? `${_esc(liveLog.file)} &bull; ${lineCnt} lines &bull; updated ${_esc(liveLog.updated)}` : 'No ShooterGame.log found for this profile.'}</div>
            </div>
            <div class="btn-row">
              <button class="btn btn-sm" onclick="raCopyServerLog()">Copy</button>
              <button class="btn btn-sm" onclick="raDownloadServerLog()">Download .log</button>
            </div>
          </div>
          <div style="display:flex;gap:6px;flex-wrap:wrap;margin-bottom:10px;">
            ${Object.keys(sLabels).map(k => `<button class="btn btn-sm ${serverLogCat === k ? 'btn-primary' : ''}" style="padding:4px 9px;font-size:11.5px;" onclick="raSetServerLogCat('${k}')">${sLabels[k]} <span class="muted" style="margin-left:3px;${serverLogCat === k ? 'color:#e0f2fe;' : ''}">${sCounts[k]}</span></button>`).join('')}
          </div>
          <input id="raSrvLogSearch" class="input" type="search" placeholder="Filter server console lines..." value="${_esc(serverLogSearch)}" oninput="raSetServerLogSearch(this.value)" style="width:100%;margin-bottom:10px;">
          <div id="raSrvLogWrap">${_renderServerLogHtml(liveLog)}</div>
        </div>`;
      return;
    }

    const logs = Array.isArray(snap.recentLogs) ? snap.recentLogs : [];
    const logMeta = (snap.managerLogMeta && typeof snap.managerLogMeta === 'object') ? snap.managerLogMeta : {};
    const counts = (logMeta.counts && typeof logMeta.counts === 'object') ? Object.assign({}, logMeta.counts) : null;
    const catList = ['all', 'server', 'backups', 'maintenance', 'rcon', 'updates', 'config', 'system'];
    const catCounts = counts || catList.reduce((acc, k) => { acc[k] = 0; return acc; }, {});
    if (!counts) {
      catCounts.all = logs.length;
      logs.forEach(lg => {
        const c = String(lg.category || 'system').toLowerCase();
        catCounts[c] = (catCounts[c] || 0) + 1;
      });
    }
    const profSet = new Set(Array.isArray(logMeta.profiles) ? logMeta.profiles : []);
    logs.forEach(lg => { if (lg.profileId) profSet.add(String(lg.profileId)); });
    const logProfiles = Array.from(profSet).sort();

    const syncedTxt = logMeta.syncedCount != null ? logMeta.syncedCount : logs.length;
    const totalTxt = logMeta.totalStored != null ? logMeta.totalStored : syncedTxt;
    const kbTxt = logMeta.fileSizeKB != null ? ` \u2022 ${Number(logMeta.fileSizeKB).toFixed(1)} KB` : '';
    const truncTxt = logMeta.truncated ? ' (newest synced)' : '';
    const catLabels = { all: 'All', server: 'Server', backups: 'Backups', maintenance: 'Maint', rcon: 'RCON', updates: 'Updates', config: 'Config', system: 'System' };

    body.innerHTML = cmdBanner + `
      <div class="card">
        ${subSwitcher}
        <div style="display:flex;justify-content:space-between;align-items:center;gap:10px;flex-wrap:wrap;margin-bottom:10px;">
          <div>
            <h3 style="margin:0;">Manager Activity Logs</h3>
            <div class="muted" style="font-size:11.5px;margin-top:2px;">${syncedTxt}${totalTxt > syncedTxt ? ' / ' + totalTxt : ''} entries synced${kbTxt}${truncTxt}</div>
          </div>
          <button class="btn btn-sm" onclick="raDownloadLogs()">Download .txt</button>
        </div>
        <div style="display:flex;gap:6px;flex-wrap:wrap;margin-bottom:10px;">
          ${catList.map(c => {
            const active = logFilterCat === c;
            const cnt = catCounts[c] || 0;
            return `<button class="btn btn-sm ${active ? 'btn-primary' : ''}" style="padding:4px 9px;font-size:11.5px;" onclick="raSetLogCat('${c}')">${catLabels[c]} <span class="muted" style="margin-left:3px;${active ? 'color:#e0f2fe;' : ''}">${cnt}</span></button>`;
          }).join('')}
        </div>
        <div class="grid grid-3" style="gap:8px;margin-bottom:10px;">
          <select class="input" onchange="raSetLogLvl(this.value)" style="width:100%;">
            <option value="all" ${logFilterLvl === 'all' ? 'selected' : ''}>All Levels</option>
            <option value="error" ${logFilterLvl === 'error' ? 'selected' : ''}>Errors</option>
            <option value="warn" ${logFilterLvl === 'warn' ? 'selected' : ''}>Warnings</option>
            <option value="ok" ${logFilterLvl === 'ok' ? 'selected' : ''}>Success</option>
            <option value="info" ${logFilterLvl === 'info' ? 'selected' : ''}>Info</option>
          </select>
          <select class="input" onchange="raSetLogProf(this.value)" style="width:100%;">
            <option value="all" ${logFilterProf === 'all' ? 'selected' : ''}>All Profiles</option>
            <option value="__global__" ${logFilterProf === '__global__' ? 'selected' : ''}>Global / System</option>
            ${logProfiles.map(pr => `<option value="${_esc(pr)}" ${logFilterProf === pr ? 'selected' : ''}>${_esc(pr)}</option>`).join('')}
          </select>
          <input id="raLogSearchInput" class="input" type="search" placeholder="Search logs..." value="${_esc(logSearch)}" oninput="raSetLogSearch(this.value)" style="width:100%;">
        </div>
        <div id="raLogsListWrap">${_renderLogsListHtml()}</div>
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
