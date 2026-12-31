// ArkManager Live Mod Sync Progress, Mod Vault Storage Manager & Last Crash Diagnostics
(function () {
  let _wasModSyncActive = false;
  let _lastVaultReport = null;
  let _vaultLoading = false;

  function _esc(s) {
    if (typeof escHtml === 'function') return escHtml(String(s == null ? '' : s));
    return String(s == null ? '' : s)
      .replace(/&/g, '&amp;').replace(/</g, '&lt;').replace(/>/g, '&gt;')
      .replace(/"/g, '&quot;').replace(/'/g, '&#39;');
  }

  function _escA(s) {
    if (typeof escAttr === 'function') return escAttr(String(s == null ? '' : s));
    return _esc(s);
  }

  function _fmtSizeMB(mb) {
    const n = Number(mb || 0);
    if (n >= 1024) return (n / 1024).toFixed(2) + ' GB';
    return n.toFixed(1) + ' MB';
  }

  function _stageLabel(stage) {
    const st = String(stage || '').toLowerCase();
    if (st === 'checking') return 'Checking Mod Vault...';
    if (st === 'downloading') return 'Downloading Workshop Mods...';
    if (st === 'extracting') return 'Extracting Mod Files...';
    if (st === 'verifying') return 'Verifying & Linking Mods...';
    if (st === 'done') return 'Mod Sync Complete';
    if (st === 'error') return 'Mod Sync Failed';
    return 'Syncing Mods...';
  }

  function _updateSingleBanner(prefix, prog, running) {
    const wrap = document.getElementById(prefix + 'Banner');
    if (!wrap) return;
    const p = prog || null;
    const show = !!(running || (p && (p.active || p.stage === 'done' || p.stage === 'error')));
    if (!show) {
      wrap.style.display = 'none';
      return;
    }

    const titleEl = document.getElementById(prefix + 'Title');
    const pctEl = document.getElementById(prefix + 'PctBadge');
    const txtEl = document.getElementById(prefix + 'Detail');
    const barEl = document.getElementById(prefix + 'BarFill');

    const stage = p ? String(p.stage || '') : 'checking';
    const isErr = (stage === 'error');
    const isDone = (stage === 'done' && !running);
    const pct = p && typeof p.percent === 'number' ? Math.max(0, Math.min(100, Math.round(p.percent))) : (isDone ? 100 : 10);

    wrap.style.display = 'block';
    if (titleEl) {
      let t = _stageLabel(stage);
      if (p && p.modId && !isDone && !isErr) {
        const ord = (p.totalMods > 0 && p.modIndex > 0) ? ` (${p.modIndex}/${p.totalMods})` : '';
        t = `${_stageLabel(stage)} Mod ${p.modId}${ord}`;
      }
      titleEl.textContent = t;
    }
    if (pctEl) {
      if (isErr) {
        pctEl.className = 'badge err';
        pctEl.innerHTML = '<span class="dot"></span>FAILED';
      } else if (isDone) {
        pctEl.className = 'badge online';
        pctEl.innerHTML = '<span class="dot"></span>DONE';
      } else {
        pctEl.className = 'badge warn';
        pctEl.innerHTML = `<span class="dot"></span>${pct}%`;
      }
    }
    if (txtEl) {
      let det = (p && p.detail) ? p.detail : (running ? 'SteamCMD / extractor running...' : '');
      if (p && !isDone && !isErr && p.speedMBs > 0 && det.indexOf('MB/s') === -1) {
        det += ` (${Number(p.speedMBs).toFixed(1)} MB/s)`;
      }
      if (isErr && p && p.error) det = p.error;
      txtEl.textContent = det;
    }
    if (barEl) {
      const indet = !isDone && !isErr && stage === 'downloading' && pct <= 15;
      barEl.className = 'boot-fill' + (indet ? ' indeterminate' : '');
      barEl.style.width = indet ? '42%' : (pct + '%');
      barEl.style.background = isErr
        ? '#ef4444'
        : (isDone ? '#22c55e' : 'linear-gradient(90deg,#38bdf8,#22c55e)');
    }
  }

  window.renderModSyncProgressBanners = function renderModSyncProgressBanners(prog, running) {
    const active = !!(running || (prog && prog.active));
    _updateSingleBanner('dashModSync', prog, running);
    _updateSingleBanner('modsLiveProgress', prog, running);

    if (_wasModSyncActive && !active) {
      // One-shot refresh when sync finishes
      if (typeof loadModVault === 'function') {
        const modsTab = document.getElementById('tab-mods');
        if (modsTab && modsTab.classList.contains('active')) {
          setTimeout(() => { loadModVault(); }, 600);
        }
      }
    }
    _wasModSyncActive = active;
  };

  window.loadModVault = async function loadModVault() {
    if (_vaultLoading) return;
    _vaultLoading = true;
    const summaryEl = document.getElementById('modVaultSummary');
    try {
      const { data } = await api('/api/mods/vault');
      if (data && data.ok) {
        _lastVaultReport = data;
        window.renderModVaultCard(data);
      } else if (summaryEl) {
        summaryEl.textContent = (data && data.error) ? data.error : 'Unable to read Mod Vault.';
      }
    } catch (e) {
      if (summaryEl) summaryEl.textContent = 'Unable to load Mod Vault storage report.';
    } finally {
      _vaultLoading = false;
    }
  };

  window.renderModVaultCard = function renderModVaultCard(report) {
    const r = report || _lastVaultReport;
    if (!r) return;
    const sumEl = document.getElementById('modVaultSummary');
    const cleanBtn = document.getElementById('btnCleanUnusedVault');
    const cacheEl = document.getElementById('modVaultCachePill');
    const bodyEl = document.getElementById('modVaultTableBody');

    const mods = Array.isArray(r.mods) ? r.mods : [];
    const unusedCount = Number(r.unusedCount || 0);
    const unusedMB = Number(r.unusedMB || 0);
    const totalMB = Number(r.totalMB || 0);
    const wsMB = Number(r.workshopCacheMB || 0);

    if (sumEl) {
      sumEl.textContent = `${mods.length} mod(s) stored (${_fmtSizeMB(totalMB)} total) \u2022 ${unusedCount} unused (${_fmtSizeMB(unusedMB)} reclaimable)`;
    }
    if (cacheEl) {
      cacheEl.style.display = wsMB > 1 ? 'inline-flex' : 'none';
      cacheEl.textContent = `Temp download cache: ${_fmtSizeMB(wsMB)}`;
    }
    if (cleanBtn) {
      cleanBtn.disabled = (unusedCount <= 0);
      cleanBtn.textContent = unusedCount > 0
        ? `Clean Unused Mods (${_fmtSizeMB(unusedMB)})`
        : 'No Unused Mods';
    }
    if (!bodyEl) return;

    if (!mods.length) {
      bodyEl.innerHTML = '<tr><td colspan="4" class="muted">No extracted mods in the shared Mod Vault yet.</td></tr>';
      return;
    }

    bodyEl.innerHTML = mods.map(m => {
      const usedBy = Array.isArray(m.usedBy) ? m.usedBy : [];
      const badges = usedBy.length
        ? usedBy.map(u => {
            const label = u.displayName || u.profileId;
            const cls = u.active ? 'badge online' : 'badge warn';
            const tip = u.active ? 'Active in this profile' : 'Disabled in this profile';
            return `<span class="${cls}" style="padding:2px 7px;font-size:10.5px;margin-right:4px;" title="${_escA(tip)}">${_esc(label)}${u.active ? '' : ' (off)'}</span>`;
          }).join('')
        : '<span class="badge offline" style="padding:2px 7px;font-size:10.5px;">Unused</span>';

      const actionHtml = usedBy.length
        ? '<span class="muted" style="font-size:11.5px;">In use</span>'
        : `<button type="button" class="btn btn-sm btn-red" onclick="pruneUnusedVaultMods('${_escA(m.id)}')">Delete</button>`;

      const fallbackTitle = (typeof knownMap !== 'undefined' && knownMap && knownMap[m.id]) ? knownMap[m.id] : '';
      const displayTitle = (m.title && m.title !== ('Workshop Mod ' + m.id)) ? m.title : (fallbackTitle || ('Workshop Mod ' + m.id));
      return `<tr>
        <td>
          <div style="font-weight:600;">${_esc(displayTitle)}</div>
          <div class="muted mono" style="font-size:11px;">${_esc(m.id)}</div>
        </td>
        <td class="mono" style="white-space:nowrap;">${_fmtSizeMB(m.sizeMB)}</td>
        <td>${badges}</td>
        <td style="text-align:right;white-space:nowrap;">${actionHtml}</td>
      </tr>`;
    }).join('');
  };

  window.pruneUnusedVaultMods = async function pruneUnusedVaultMods(singleModId) {
    const r = _lastVaultReport;
    const isSingle = !!singleModId;
    const targetMod = isSingle && r && Array.isArray(r.mods)
      ? r.mods.find(m => String(m.id) === String(singleModId))
      : null;

    const confirmMsg = isSingle
      ? `Delete unused mod ${singleModId}${targetMod && targetMod.title ? ' (' + targetMod.title + ')' : ''} from the shared Mod Vault?\n\nThis frees ${_fmtSizeMB(targetMod ? targetMod.sizeMB : 0)}. Active server profiles are NOT affected.`
      : `Delete all ${r ? r.unusedCount : ''} unused mod(s) from the shared Mod Vault?\n\nThis frees approximately ${_fmtSizeMB(r ? r.unusedMB : 0)}. Mods referenced by any profile (active or disabled) are kept safe.`;

    if (typeof uiConfirm === 'function') {
      const ok = await uiConfirm({
        title: isSingle ? 'Delete Unused Mod' : 'Clean Unused Mods',
        message: confirmMsg,
        confirmText: isSingle ? 'Delete Mod' : 'Clean Unused',
        variant: 'red'
      });
      if (!ok) return;
    }

    const payload = isSingle ? { modIds: [String(singleModId)] } : {};
    const { data } = await api('/api/mods/vault/prune', 'POST', payload);
    if (!data || !data.ok) {
      toast((data && data.error) || 'Failed to clean Mod Vault.', 'err');
      return;
    }
    const cnt = Array.isArray(data.removedIds) ? data.removedIds.length : 0;
    toast(cnt > 0
      ? `Removed ${cnt} unused mod(s), freeing ${_fmtSizeMB(data.freedMB)}.`
      : 'No unused mods needed removal.', 'ok');
    await loadModVault();
    if (typeof loadMods === 'function') loadMods();
  };

  window.renderLastCrashCard = function renderLastCrashCard(lastCrash, crashLoopPaused) {
    const card = document.getElementById('dashLastCrashCard');
    if (!card) return;
    const isPaused = !!(crashLoopPaused && crashLoopPaused.paused);
    const hasCrash = !!(lastCrash && !lastCrash.dismissed && lastCrash.at);
    if (!hasCrash && !isPaused) {
      card.style.display = 'none';
      return;
    }
    card.style.display = 'flex';
    const titleEl = document.getElementById('dashLastCrashTitle');
    const timeEl = document.getElementById('dashLastCrashTime');
    const reasonEl = document.getElementById('dashLastCrashReason');
    const loopEl = document.getElementById('dashCrashLoopBanner');
    const resumeBtn = document.getElementById('btnDashResumeCrashLoop');

    if (titleEl) titleEl.textContent = isPaused ? 'Crash-Loop Guard Paused' : 'Last Unexpected Crash';
    if (loopEl) {
      loopEl.style.display = isPaused ? 'block' : 'none';
      if (isPaused) {
        loopEl.textContent = `Auto-restart paused after ${crashLoopPaused.count || 3} crashes within ${crashLoopPaused.windowMinutes || 10} minutes.`;
      }
    }
    if (resumeBtn) resumeBtn.style.display = isPaused ? 'inline-flex' : 'none';
    if (timeEl) {
      const ts = (isPaused && crashLoopPaused.pausedAt) || (lastCrash && lastCrash.at) || '';
      try {
        const dt = new Date(ts);
        timeEl.textContent = Number.isNaN(dt.getTime()) ? String(ts) : dt.toLocaleString();
      } catch (e) {
        timeEl.textContent = String(ts);
      }
    }
    if (reasonEl) {
      reasonEl.textContent = (isPaused && crashLoopPaused.reason) || (lastCrash && lastCrash.reason) || 'Server exited unexpectedly before auto-restart.';
    }
  };

  window.resumeCrashWatchdog = async function resumeCrashWatchdog(startNow) {
    const { data } = await api('/api/crash-loop/resume', 'POST', { startServer: !!startNow });
    if (data && data.ok) {
      toast(data.message || 'Crash-loop guard resumed!', 'ok');
      if (typeof refreshStatus === 'function') refreshStatus();
    } else {
      toast((data && data.error) || 'Failed to resume watchdog.', 'err');
    }
  };

  window.stopAllRunningServers = async function stopAllRunningServers() {
    if (typeof uiConfirm === 'function') {
      const ok = await uiConfirm({
        title: 'Save & Stop All Servers',
        message: 'Broadcast shutdown, save world, and gracefully stop ALL currently running ARK server profiles?',
        confirmText: 'Save & Stop All',
        variant: 'amber'
      });
      if (!ok) return;
    }
    const btn = document.getElementById('btnStopAllServers');
    if (btn) { btn.disabled = true; btn.textContent = 'Stopping All...'; }
    try {
      const { data } = await api('/api/server/stop-all', 'POST', {});
      if (data && data.ok) {
        toast(data.message || 'Save & Stop All sent!', 'ok');
      } else {
        toast((data && data.error) || 'Failed to stop all servers.', 'err');
      }
    } finally {
      if (btn) btn.disabled = false;
      if (typeof refreshStatus === 'function') refreshStatus();
    }
  };

  const _NOTIF_LS_KEY = 'arkmgr_browserNotifs';
  let _prevSrvStateByProf = {};
  let _seenCrashAtByProf = {};

  function _syncNotifBtn() {
    const btn = document.getElementById('btnBrowserNotifToggle');
    if (!btn) return;
    let on = false;
    try { on = localStorage.getItem(_NOTIF_LS_KEY) === '1'; } catch (e) { }
    if (typeof Notification !== 'undefined' && Notification.permission === 'denied') on = false;
    btn.textContent = on ? 'Alerts: ON' : 'Alerts: OFF';
    btn.className = on ? 'btn btn-sm btn-green' : 'btn btn-sm';
  }

  window.toggleBrowserNotifs = async function toggleBrowserNotifs() {
    if (typeof Notification === 'undefined') {
      toast('Browser notifications are not supported here.', 'warn');
      return;
    }
    let cur = false;
    try { cur = localStorage.getItem(_NOTIF_LS_KEY) === '1'; } catch (e) { }
    if (cur) {
      try { localStorage.setItem(_NOTIF_LS_KEY, '0'); } catch (e) { }
      _syncNotifBtn();
      toast('Browser alerts turned off.', 'ok');
      return;
    }
    const perm = Notification.permission === 'granted' ? 'granted' : await Notification.requestPermission();
    if (perm !== 'granted') {
      toast('Notification permission denied by browser.', 'warn');
      _syncNotifBtn();
      return;
    }
    try { localStorage.setItem(_NOTIF_LS_KEY, '1'); } catch (e) { }
    _syncNotifBtn();
    toast('Browser alerts enabled! You will be notified on server online & crashes.', 'ok');
  };

  window.checkServerBrowserNotifications = function checkServerBrowserNotifications(statusData) {
    _syncNotifBtn();
    if (!statusData || !statusData.activeProfileId) return;
    let on = false;
    try { on = localStorage.getItem(_NOTIF_LS_KEY) === '1'; } catch (e) { }
    if (!on || typeof Notification === 'undefined' || Notification.permission !== 'granted') return;

    const pid = statusData.activeProfileId;
    const srvState = (statusData.server && statusData.server.state) || 'offline';
    const prevState = _prevSrvStateByProf[pid];
    if (prevState === 'starting' && srvState === 'online') {
      try {
        new Notification('ARK Server Online', {
          body: `${(statusData.config && statusData.config.sessionName) || pid} is ready to join!`,
          icon: '/icon.png'
        });
      } catch (e) { }
    }
    _prevSrvStateByProf[pid] = srvState;

    const lc = statusData.lastCrash;
    const crashAt = lc && !lc.dismissed && lc.at ? String(lc.at) : '';
    if (crashAt && _seenCrashAtByProf[pid] && _seenCrashAtByProf[pid] !== crashAt) {
      try {
        new Notification('ARK Server Crash Detected', {
          body: `${pid}: ${(lc.reason || 'Unexpected exit').slice(0, 120)}`,
          icon: '/icon.png'
        });
      } catch (e) { }
    }
    if (crashAt) _seenCrashAtByProf[pid] = crashAt;
  };

  if (document.readyState === 'loading') {
    document.addEventListener('DOMContentLoaded', _syncNotifBtn);
  } else {
    _syncNotifBtn();
  }

  window.openLastCrashModal = async function openLastCrashModal() {
    const modal = document.getElementById('crashLogModal');
    const metaEl = document.getElementById('crashLogMeta');
    const preEl = document.getElementById('crashLogPre');
    if (!modal || !preEl) return;
    if (metaEl) metaEl.textContent = 'Loading crash snapshot...';
    preEl.textContent = 'Loading...';
    modal.classList.add('open');
    try {
      const { data } = await api('/api/crash-log');
      if (!data || !data.ok) {
        if (metaEl) metaEl.textContent = (data && data.error) || 'No crash log found.';
        preEl.textContent = (data && data.error) || 'Unable to load crash log.';
        return;
      }
      if (metaEl) {
        const cs = data.lastCrash && data.lastCrash.crashStackFound ? ' (includes .crashstack)' : '';
        metaEl.textContent = `${data.file || 'crash log'}${cs}`;
      }
      preEl.textContent = data.text || '(Empty log snapshot)';
    } catch (e) {
      if (metaEl) metaEl.textContent = 'Error loading crash log';
      preEl.textContent = String(e && e.message || e);
    }
  };

  window.closeLastCrashModal = function closeLastCrashModal() {
    const modal = document.getElementById('crashLogModal');
    if (modal) modal.classList.remove('open');
  };

  window.dismissLastCrash = async function dismissLastCrash() {
    const { data } = await api('/api/crash-log/dismiss', 'POST', {});
    if (data && data.ok) {
      const card = document.getElementById('dashLastCrashCard');
      if (card) card.style.display = 'none';
      toast('Last crash alert dismissed.', 'ok');
    } else {
      toast('Failed to dismiss crash alert.', 'err');
    }
  };
})();

