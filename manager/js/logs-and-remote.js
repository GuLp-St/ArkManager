// Extracted from manager/index.html (Manager Activity Logs & Remote Phone Manager UI)
// --- MANAGER ACTIVITY LOGS ---
let activeMgrLogCat = 'all';
let mgrLogEntriesCache = [];
let mgrLogSearchTimer = null;
const MGR_LOG_CAT_META = {
  all:         { label: 'All',            bg: 'rgba(56,189,248,0.14)', color: '#7dd3fc' },
  server:      { label: 'Server',         bg: 'rgba(34,197,94,0.15)',  color: '#86efac' },
  backups:     { label: 'Backups',        bg: 'rgba(56,189,248,0.15)', color: '#7dd3fc' },
  maintenance: { label: 'Maintenance',    bg: 'rgba(168,85,247,0.16)', color: '#d8b4fe' },
  rcon:        { label: 'RCON',           bg: 'rgba(245,158,11,0.16)', color: '#fcd34d' },
  updates:     { label: 'Updates',        bg: 'rgba(20,184,166,0.16)', color: '#5eead4' },
  config:      { label: 'Config',         bg: 'rgba(99,102,241,0.18)', color: '#a5b4fc' },
  system:      { label: 'System',         bg: 'rgba(148,163,184,0.18)', color: '#cbd5e1' }
};
const MGR_LOG_LVL_DOT = { ok: '#22c55e', info: '#38bdf8', warn: '#f59e0b', error: '#ef4444' };

function switchManagerLogTab(cat) {
  activeMgrLogCat = cat || 'all';
  document.querySelectorAll('#mlCategoryTabs button').forEach(b => b.classList.toggle('active', b.dataset.mltab === activeMgrLogCat));
  const titleEl = document.getElementById('mlTableTitle');
  if (titleEl) {
    const names = { all: 'All Activity Logs', server: 'Server Logs', backups: 'Backup & Cloud Logs', maintenance: 'Maintenance & Dino Wipe Logs', rcon: 'RCON & Player Logs', updates: 'Update Logs', config: 'Config, Mod & Profile Logs', system: 'System Logs' };
    titleEl.textContent = names[activeMgrLogCat] || 'Manager Logs';
  }
  const clrBtn = document.getElementById('btnClearMgrLogs');
  if (clrBtn) {
    clrBtn.textContent = activeMgrLogCat === 'all' ? 'Clear All Logs' : `Clear ${(MGR_LOG_CAT_META[activeMgrLogCat] || {}).label || activeMgrLogCat} Logs`;
  }
  loadManagerLogs();
}

function onManagerLogSearchInput() {
  if (mgrLogSearchTimer) clearTimeout(mgrLogSearchTimer);
  mgrLogSearchTimer = setTimeout(() => loadManagerLogs(), 220);
}

async function loadManagerLogs(silent = false) {
  try {
    const profSel = document.getElementById('mlProfileFilter');
    const lvlSel = document.getElementById('mlLevelFilter');
    const searchEl = document.getElementById('mlSearch');
    const qs = new URLSearchParams({
      category: activeMgrLogCat || 'all',
      profileId: profSel ? profSel.value : 'all',
      level: lvlSel ? lvlSel.value : 'all',
      search: searchEl ? searchEl.value.trim() : '',
      limit: '500'
    });
    const { data } = await api('/api/manager/logs?' + qs.toString());
    if (!data || !data.ok) {
      if (!silent) toast((data && data.error) || 'Failed to load manager logs.', 'err');
      return;
    }
    mgrLogEntriesCache = asArr(data.entries);
    const counts = data.counts || {};
    Object.keys(MGR_LOG_CAT_META).forEach(k => {
      const el = document.getElementById('mlCnt-' + k);
      if (el) el.textContent = String(counts[k] ?? 0);
    });

    if (profSel) {
      const prevVal = profSel.value || 'all';
      const profs = asArr(data.profiles);
      profSel.innerHTML = '<option value="all">All Profiles</option><option value="__global__">Global / Manager</option>'
        + profs.map(p => `<option value="${escAttr(p)}">${escHtml(p)}</option>`).join('');
      if ([...profSel.options].some(o => o.value === prevVal)) profSel.value = prevVal;
    }

    const ret = data.retention || { days: 14, maxEntries: 2000 };
    const retSum = document.getElementById('mlRetentionSummary');
    if (retSum) {
      const dTxt = Number(ret.days) === 0 ? 'Unlimited days' : `${ret.days} day${Number(ret.days) === 1 ? '' : 's'}`;
      const mTxt = Number(ret.maxEntries) === 0 ? 'unlimited entries' : `max ${Number(ret.maxEntries).toLocaleString()} entries`;
      retSum.textContent = `${dTxt} • ${mTxt}`;
    }
    const retDetails = document.getElementById('mlRetentionDetails');
    if (!silent || !retDetails || !retDetails.open) {
      const dInp = document.getElementById('mlRetDays');
      const mInp = document.getElementById('mlRetMax');
      if (dInp && document.activeElement !== dInp) dInp.value = ret.days ?? 14;
      if (mInp && document.activeElement !== mInp) mInp.value = ret.maxEntries ?? 2000;
    }

    const metaLine = document.getElementById('mlMetaLine');
    if (metaLine) {
      metaLine.textContent = `Showing ${mgrLogEntriesCache.length} of ${data.matched ?? 0} matching (${data.totalStored ?? 0} stored) • ${data.fileSizeKB ?? 0} KB`;
    }
    renderManagerLogs();
  } catch (e) {
    if (!silent) toast('Failed to load manager logs.', 'err');
  }
}

function renderManagerLogs() {
  const tbody = document.getElementById('mlTableBody');
  if (!tbody) return;
  if (!mgrLogEntriesCache.length) {
    tbody.innerHTML = '<tr><td colspan="5" class="muted">No matching manager log entries yet.</td></tr>';
    return;
  }
  tbody.innerHTML = mgrLogEntriesCache.map(e => {
    const cm = MGR_LOG_CAT_META[e.category] || MGR_LOG_CAT_META.system;
    const dotCol = MGR_LOG_LVL_DOT[e.level] || '#38bdf8';
    const profHtml = e.profileId ? `<span class="mono" style="font-size:11.5px; background:#12151e; border:1px solid var(--border); padding:2px 6px; border-radius:6px;">${escHtml(e.profileId)}</span>` : '<span class="muted">&mdash;</span>';
    return `<tr>
      <td class="mono muted" style="font-size:11.5px; white-space:nowrap;">${escHtml(e.ts || '')}</td>
      <td><span class="badge" style="background:${cm.bg}; color:${cm.color}; font-size:11px; padding:2px 8px;">${escHtml(cm.label)}</span></td>
      <td>${profHtml}</td>
      <td style="font-size:12.5px; font-weight:600; white-space:nowrap;"><span style="display:inline-block; width:7px; height:7px; border-radius:50%; background:${dotCol}; margin-right:6px; vertical-align:middle;" title="${escAttr(e.level || 'info')}"></span>${escHtml(e.action || '')}</td>
      <td style="font-size:12px; color:#cbd5e1; word-break:break-word;">${escHtml(e.detail || '')}</td>
    </tr>`;
  }).join('');
}

async function saveManagerLogSettings() {
  const rawDays = parseInt((document.getElementById('mlRetDays') || {}).value, 10);
  const rawMax = parseInt((document.getElementById('mlRetMax') || {}).value, 10);
  if (!Number.isFinite(rawDays) || rawDays < 0 || rawDays > 365) {
    return toast('Retention days must be 0 (unlimited) to 365.', 'err');
  }
  if (!Number.isFinite(rawMax) || (rawMax !== 0 && (rawMax < 50 || rawMax > 20000))) {
    return toast('Max entries must be 0 (unlimited) or between 50 and 20000.', 'err');
  }
  const { data } = await api('/api/manager/logs/settings', 'POST', {
    logRetentionDays: rawDays,
    logMaxEntries: rawMax
  });
  toast(data.ok ? data.message : (data.error || 'Failed to save retention settings.'), data.ok ? 'ok' : 'err');
  if (data.ok) loadManagerLogs();
}

async function clearManagerLogs() {
  const label = activeMgrLogCat === 'all' ? 'ALL manager logs' : `all '${activeMgrLogCat}' logs`;
  if (!await uiConfirm({ title: 'Clear Manager Logs', message: `Clear ${label}? This cannot be undone.`, confirmText: 'Clear Logs', variant: 'red' })) return;
  const { data } = await api('/api/manager/logs/clear', 'POST', { category: activeMgrLogCat });
  toast(data.ok ? data.message : (data.error || 'Failed to clear logs.'), data.ok ? 'ok' : 'err');
  if (data.ok) loadManagerLogs();
}

function exportManagerLogs() {
  const stamp = new Date().toISOString().replace(/[-:T]/g, '').slice(0, 15);
  const blob = new Blob([JSON.stringify({ exportedAt: new Date().toISOString(), category: activeMgrLogCat, entries: mgrLogEntriesCache }, null, 2)], { type: 'application/json' });
  const a = document.createElement('a');
  a.href = URL.createObjectURL(blob);
  a.download = `arkmanager-logs-${activeMgrLogCat}-${stamp}.json`;
  a.click();
  setTimeout(() => URL.revokeObjectURL(a.href), 1000);
}

let lastBootAutoStartStatus = null;

function renderBootAutoStartUI(status) {
  lastBootAutoStartStatus = status || null;
  const listEl = document.getElementById('bootAutoStartProfilesList');
  if (!listEl) return;
  const selected = new Set(asArr(status && status.profiles).map(s => String(s).toLowerCase()));
  const taskExists = !!(status && status.taskExists);
  const profs = asArr(localProfilesCache);
  if (!profs.length) {
    listEl.innerHTML = '<span class="muted" style="font-size:11.5px;">No local profiles yet.</span>';
    return;
  }
  listEl.innerHTML = profs.map(p => {
    const pid = p.profileId;
    const isOn = taskExists && selected.has(String(pid).toLowerCase());
    return `<div style="display:flex; justify-content:space-between; align-items:center; gap:8px; background:#0f131c; border:1px solid var(--border); padding:6px 10px; border-radius:7px;">
      <span style="font-size:12.5px; font-weight:600;">${escHtml(p.displayName || pid)}</span>
      <div class="btn-row">
        ${isOn
          ? `<span class="badge online" style="padding:2px 8px; font-size:10.5px;"><span class="dot"></span>ON</span><button type="button" class="btn btn-sm btn-red" onclick="toggleBootAutoStartProfile('${escAttr(pid)}', false)">Delete</button>`
          : `<button type="button" class="btn btn-sm btn-green" onclick="toggleBootAutoStartProfile('${escAttr(pid)}', true)">Create Task</button>`}
      </div>
    </div>`;
  }).join('');
}

async function toggleBootAutoStartProfile(profileId, enabled) {
  const { data } = await api('/api/system/boot-autostart/toggle-profile', 'POST', { profileId, enabled: !!enabled });
  toast(data.ok ? data.message : (data.error || 'Failed to update boot auto-start task.'), data.ok ? 'ok' : 'err');
  if (data.status) renderBootAutoStartUI(data.status);
}

function syncVercelMasterUi() {
  const pOn = !!(document.getElementById('dashPortalToggle') || {}).checked;
  const rOn = !!(document.getElementById('rcEnabled') || {}).checked;
  const anyOn = pOn || rOn;
  const mTog = document.getElementById('dashVercelMasterToggle');
  const mBadge = document.getElementById('dashVercelMasterBadge');
  const mSum = document.getElementById('dashVercelSummary');
  if (mTog) mTog.checked = anyOn;
  if (mBadge) {
    mBadge.className = 'badge ' + (anyOn ? 'online' : 'warn');
    mBadge.innerHTML = `<span class="dot"></span>${anyOn ? 'ACTIVE' : 'OFF'}`;
  }
  if (mSum) {
    const parts = [];
    if (pOn) parts.push('Player Portal ON');
    if (rOn) parts.push('Remote Manager ON');
    mSum.textContent = parts.length ? parts.join(' • ') : 'Turn on Player Portal or Remote Phone Manager below';
  }
}

async function onVercelMasterToggle(enabled) {
  if (!enabled) {
    const pOn = !!(document.getElementById('dashPortalToggle') || {}).checked;
    const rOn = !!(document.getElementById('rcEnabled') || {}).checked;
    if (pOn) await togglePortalSyncQuick(false);
    if (rOn) {
      const rEl = document.getElementById('rcEnabled');
      if (rEl) rEl.checked = false;
      await saveRemoteControlSettings();
    }
  } else {
    await togglePortalSyncQuick(true);
  }
  syncVercelMasterUi();
}

function toggleVercelEditDrawer(which) {
  const id = which === 'remote' ? 'vercelRemoteEditDrawer' : 'vercelPlayerEditDrawer';
  const el = document.getElementById(id);
  if (!el) return;
  el.style.display = (el.style.display === 'none' || !el.style.display) ? 'block' : 'none';
}

// --- REMOTE PHONE WEB MANAGER ---
let remotePairUrlCache = '';

function renderRemoteControlStatus(data) {
  const badge = document.getElementById('rcStatusBadge');
  const errEl = document.getElementById('rcErrorText');
  const en = !!(data && data.settings && data.settings.enabled);
  const st = (data && data.status) || 'off';
  if (badge) {
    if (!en) {
      badge.className = 'badge offline';
      badge.innerHTML = '<span class="dot"></span>OFF';
    } else if (st === 'error') {
      badge.className = 'badge offline';
      badge.innerHTML = '<span class="dot"></span>ERROR';
    } else if (data.adminActive) {
      badge.className = 'badge online';
      badge.innerHTML = '<span class="dot"></span>PHONE LIVE (3s)';
    } else if (st === 'ok') {
      badge.className = 'badge online';
      badge.innerHTML = '<span class="dot"></span>READY (15s)';
    } else {
      badge.className = 'badge warn';
      badge.innerHTML = '<span class="dot"></span>CONNECTING';
    }
  }
  if (errEl) {
    if (en && data && data.lastError) {
      errEl.style.display = 'block';
      errEl.textContent = 'Last beacon error: ' + data.lastError;
    } else {
      errEl.style.display = 'none';
      errEl.textContent = '';
    }
  }
  if (typeof syncVercelMasterUi === 'function') syncVercelMasterUi();
}

async function loadRemoteControl() {
  try {
    const { data } = await api('/api/remote-control');
    if (!data || !data.ok) return;
    const s = data.settings || {};
    const enEl = document.getElementById('rcEnabled');
    const keyEl = document.getElementById('rcRemoteKey');
    if (enEl) enEl.checked = !!s.enabled;
    if (keyEl) keyEl.value = s.remoteKey || '';
    remotePairUrlCache = data.pairUrl || (s.remoteKey ? `${BAKED_VERCEL_PORTAL_URL}/#admin=${s.remoteKey}` : '');
    renderRemoteControlStatus(data);
    const qrWrap = document.getElementById('rcQrWrap');
    if (qrWrap && qrWrap.style.display === 'flex' && remotePairUrlCache && typeof renderQrCanvas === 'function') {
      renderQrCanvas(document.getElementById('rcQrCanvas'), remotePairUrlCache, 4);
    }
  } catch (e) { }
}

async function onRemoteControlToggle() {
  await saveRemoteControlSettings();
}

async function saveRemoteControlSettings() {
  const enabled = !!(document.getElementById('rcEnabled') || {}).checked;
  const remoteKey = ((document.getElementById('rcRemoteKey') || {}).value || '').trim();
  if (enabled && remoteKey.length < 16) {
    document.getElementById('rcEnabled').checked = false;
    return toast('Remote Key must be at least 16 characters.', 'warn');
  }
  const { data } = await api('/api/remote-control', 'POST', { enabled, remoteKey });
  if (!data || !data.ok) {
    toast((data && data.error) || 'Failed to save Remote settings.', 'err');
    return;
  }
  remotePairUrlCache = data.pairUrl || '';
  renderRemoteControlStatus(data);
  toast(data.message || 'Saved Remote Phone Web Manager settings.', 'ok');
  const qrWrap = document.getElementById('rcQrWrap');
  if (qrWrap && qrWrap.style.display === 'flex' && remotePairUrlCache && typeof renderQrCanvas === 'function') {
    renderQrCanvas(document.getElementById('rcQrCanvas'), remotePairUrlCache, 4);
  }
}

async function regenerateRemoteKey() {
  if (!await uiConfirm({ title: 'Regenerate Remote Key', message: 'Generate a new unique Remote Admin Key?\n\nAny phone currently signed in with the old key will be immediately disconnected.', confirmText: 'Regenerate', variant: 'amber' })) return;
  const { data } = await api('/api/remote-control/regenerate', 'POST');
  if (!data || !data.ok) return toast((data && data.error) || 'Failed to regenerate key.', 'err');
  const keyEl = document.getElementById('rcRemoteKey');
  if (keyEl && data.settings) keyEl.value = data.settings.remoteKey || '';
  remotePairUrlCache = data.pairUrl || '';
  renderRemoteControlStatus(data);
  const qrWrap = document.getElementById('rcQrWrap');
  if (qrWrap && qrWrap.style.display === 'flex' && remotePairUrlCache && typeof renderQrCanvas === 'function') {
    renderQrCanvas(document.getElementById('rcQrCanvas'), remotePairUrlCache, 4);
  }
  toast(data.message || 'Key regenerated.', 'ok');
}

function copyRemoteKey() {
  const k = ((document.getElementById('rcRemoteKey') || {}).value || '').trim();
  if (!k) return;
  navigator.clipboard.writeText(k).then(() => toast('Copied Remote Key!', 'ok'));
}

function copyRemotePairLink() {
  const url = remotePairUrlCache || (`${BAKED_VERCEL_PORTAL_URL}/#admin=` + ((document.getElementById('rcRemoteKey') || {}).value || '').trim());
  if (!url) return;
  navigator.clipboard.writeText(url).then(() => toast('Copied Phone Pairing Link!', 'ok'));
}

function toggleRemoteQr() {
  const wrap = document.getElementById('rcQrWrap');
  if (!wrap) return;
  const show = wrap.style.display !== 'flex';
  wrap.style.display = show ? 'flex' : 'none';
  if (show) {
    const url = remotePairUrlCache || (`${BAKED_VERCEL_PORTAL_URL}/#admin=` + ((document.getElementById('rcRemoteKey') || {}).value || '').trim());
    try {
      if (typeof renderQrCanvas === 'function') renderQrCanvas(document.getElementById('rcQrCanvas'), url, 4);
    } catch (e) {
      toast('QR render failed: ' + e.message, 'err');
    }
  }
}

