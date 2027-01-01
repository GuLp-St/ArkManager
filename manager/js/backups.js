// Extracted from manager/index.html (Backups, Cloud Storage & Schedule)
// --- BACKUPS & BYO CLOUD STORAGE (SIMPLIFIED UNIFIED UI) ---
let cloudConfigState = {};
let cloudProfilesCache = [];
let unifiedBackupsCache = [];
let activeBackupState = null;

function onCloudProviderChange() {
  const pid = document.getElementById('clProvider').value;
  const prov = asArr(cloudConfigState.supportedProviders).find(p => p.id === pid);
  if (prov) {
    document.getElementById('clProtocol').value = prov.protocol;
    if (prov.region !== undefined) document.getElementById('clRegion').value = prov.region;
    document.getElementById('clEndpoint').placeholder = prov.endpointHint || '';
  }
  toggleCloudBucketFields();
}
function toggleCloudBucketFields() {
  const isS3 = document.getElementById('clProtocol').value === 's3';
  document.getElementById('clBucketWrap').style.display = isS3 ? 'flex' : 'none';
  document.getElementById('clRegionWrap').style.display = isS3 ? 'flex' : 'none';
  document.getElementById('clEndpointLabel').textContent = isS3 ? 'Endpoint Host / URL' : 'WebDAV Base URL';
  document.getElementById('clAccessLabel').textContent = isS3 ? 'Access Key ID' : 'WebDAV Username';
  document.getElementById('clSecretLabel').textContent = isS3 ? 'Secret Access Key' : 'WebDAV Password / App Token';
}

function populateCloudForm(cfg, link) {
  document.getElementById('clProvider').value = cfg.provider || 'r2';
  document.getElementById('clProtocol').value = cfg.protocol || 's3';
  document.getElementById('clEndpoint').value = cfg.endpoint || '';
  document.getElementById('clBucket').value = cfg.bucket || '';
  document.getElementById('clRegion').value = cfg.region || (cfg.protocol === 'webdav' ? '' : 'auto');
  document.getElementById('clAccessKey').value = cfg.accessKey || '';
  document.getElementById('clSecretKey').value = cfg.secretKey || '';
  document.getElementById('clPrefix').value = cfg.basePrefix || 'arkmanager';
  const qEl = document.getElementById('clQuotaGB');
  if (qEl) qEl.value = (cfg.quotaGB !== undefined && cfg.quotaGB !== null) ? cfg.quotaGB : 0;
  const sqEl = document.getElementById('schedCloudQuotaGB');
  if (sqEl) sqEl.value = (cfg.quotaGB !== undefined && cfg.quotaGB !== null) ? cfg.quotaGB : 0;
  document.getElementById('clEnabled').checked = !!cfg.enabled;
  document.getElementById('cloudConnLink').value = link || '';
  toggleCloudBucketFields();

  const enabled = !!cfg.enabled;
  const hasCreds = !!(cfg.endpoint && cfg.accessKey);
  const verified = !!(enabled && cfg.verified && hasCreds);
  const bodyEl = document.getElementById('cloudConnBody');
  if (bodyEl) bodyEl.style.display = enabled ? 'block' : 'none';

  const b = document.getElementById('cloudBadge');
  if (b) {
    if (verified) { b.className = 'badge online'; b.innerHTML = '<span class="dot"></span>CONNECTED'; }
    else if (enabled) { b.className = 'badge warn'; b.innerHTML = '<span class="dot"></span>NOT VERIFIED'; }
    else { b.className = 'badge offline'; b.innerHTML = '<span class="dot"></span>OFF'; }
  }
  const sumEl = document.getElementById('cloudConnSummaryText');
  if (sumEl) {
    if (verified) sumEl.textContent = `${(cfg.provider || cfg.protocol || 'S3').toUpperCase()} • ${cfg.endpoint}${cfg.bucket ? ' / ' + cfg.bucket : ''} (verified)`;
    else if (enabled) sumEl.textContent = 'Paste your connection link below and click Test & Save to verify.';
    else sumEl.textContent = 'Backups stay local on this PC. Turn on to connect S3 / R2 / WebDAV.';
  }
  const detEl = document.getElementById('cloudConnDetails');
  if (detEl) detEl.open = (enabled && !verified);
  onSchedCloudSyncUiChange();
  updateBackupPortableVisibility();
}

async function toggleCloudStorageQuick(enabled) {
  const el = document.getElementById('clEnabled');
  if (el) el.disabled = true;
  try {
    const { data } = await api('/api/cloud/config', 'POST', { enabled: !!enabled });
    if (data.ok) {
      cloudConfigState = data;
      populateCloudForm(data.config || {}, data.connectionLink || '');
      toast(enabled ? 'Cloud Storage ON.' : 'Cloud Storage OFF (backups stay local).', 'ok');
      if (enabled && isCloudReady()) await refreshCloudProfilesList();
      else { cloudProfilesCache = []; cloudOnlyProfilesCache = []; updateBackupPortableVisibility(); }
      await loadUnifiedBackups();
    } else {
      toast(data.error || 'Failed to update Cloud Storage.', 'err');
    }
  } finally {
    if (el) el.disabled = false;
  }
}

function gatherCloudPayload(includeLink) {
  const payload = {
    enabled: document.getElementById('clEnabled').checked,
    provider: document.getElementById('clProvider').value,
    protocol: document.getElementById('clProtocol').value,
    endpoint: document.getElementById('clEndpoint').value.trim(),
    bucket: document.getElementById('clBucket').value.trim(),
    region: document.getElementById('clRegion').value.trim(),
    accessKey: document.getElementById('clAccessKey').value.trim(),
    secretKey: document.getElementById('clSecretKey').value.trim(),
    basePrefix: document.getElementById('clPrefix').value.trim() || 'arkmanager',
    quotaGB: parseFloat((document.getElementById('clQuotaGB') || {}).value) || 0
  };
  if (includeLink) {
    const lnk = document.getElementById('cloudConnLink').value.trim();
    if (lnk) payload.connectionLink = lnk;
  }
  return payload;
}

async function loadCloudConfig() {
  const { data } = await api('/api/cloud/config');
  if (!data.ok) return;
  cloudConfigState = data;
  populateCloudForm(data.config || {}, data.connectionLink || '');
  populateProfileMetaForm(activeProfileMetaState);
  if (isCloudReady()) {
    await refreshCloudProfilesList();
  } else {
    cloudProfilesCache = [];
    cloudOnlyProfilesCache = [];
    updateBackupPortableVisibility();
  }
  await loadUnifiedBackups();
  if (typeof resetBackupScheduleDirtyBaseline === 'function') resetBackupScheduleDirtyBaseline();
}

async function applyCloudLink() {
  const lnk = document.getElementById('cloudConnLink').value.trim();
  if (!lnk) return toast('Paste a connection link first.', 'warn');
  const { data } = await api('/api/cloud/config', 'POST', { connectionLink: lnk, enabled: true });
  if (data.ok) {
    cloudConfigState = data;
    populateCloudForm(data.config, data.connectionLink);
    document.getElementById('cloudStatusText').textContent = 'Applied link — click Test & Save to verify.';
    toast('Applied connection link! Click Test & Save to verify.', 'ok');
  } else toast(data.error || 'Invalid connection link.', 'err');
}
function copyCloudLink() {
  const lnk = document.getElementById('cloudConnLink').value.trim();
  if (!lnk) return toast('No connection link yet — save settings first.', 'warn');
  navigator.clipboard.writeText(lnk).then(() => toast('Copied connection link!', 'ok'));
}
async function testAndSaveCloudConfig() {
  const st = document.getElementById('cloudStatusText');
  if (st) st.textContent = 'Testing connection...';
  const payload = gatherCloudPayload(true);
  payload.saveOnSuccess = true;
  const { data } = await api('/api/cloud/test', 'POST', payload);
  if (data.ok) {
    if (data.config) {
      cloudConfigState.config = data.config;
      if (data.connectionLink) cloudConfigState.connectionLink = data.connectionLink;
      populateCloudForm(data.config, data.connectionLink || '');
    }
    if (st) st.textContent = data.message;
    toast(data.message, 'ok');
    await refreshCloudProfilesList();
    await loadUnifiedBackups();
  } else {
    if (st) st.textContent = 'Connection error: ' + (data.error || 'failed');
    toast(data.error || 'Connection failed.', 'err');
  }
}
async function saveCloudConfig() {
  const payload = gatherCloudPayload(false);
  const { data } = await api('/api/cloud/config', 'POST', payload);
  if (data.ok) {
    cloudConfigState = data;
    populateCloudForm(data.config, data.connectionLink);
    document.getElementById('cloudStatusText').textContent = 'Saved cloud settings (click Test & Save to verify).';
    toast(data.message, 'ok');
    if (isCloudReady()) await refreshCloudProfilesList();
    loadUnifiedBackups();
  } else toast(data.error || 'Failed to save cloud settings.', 'err');
}

async function refreshCloudProfilesList() {
  const { data } = await api('/api/cloud/profiles');
  if (!data.ok) {
    cloudProfilesCache = [];
    cloudOnlyProfilesCache = [];
    updateBackupPortableVisibility();
    return;
  }
  cloudProfilesCache = asArr(data.profiles);
  cloudOnlyProfilesCache = cloudProfilesCache.filter(p => !p.isLocal);
  populatePortableCloudDropdown();
  updateBackupPortableVisibility();
}

// --- BACKUPS STATE: SMART ALLOCATION, TIME TABS, GROUPS & MULTI-SELECT ---
let storageScanState = null;
let selectedBackupNames = new Set();
let lastClickedBackupName = null;
let backupTimeTab = 'all';
let backupLocFilter = 'all';
let backupSearchQuery = '';
let collapsedBackupGroups = new Set();
let backupGroupsInitialized = false;
let schedBodyExpanded = false;
let visibleBackupItemsCache = [];
let visibleBackupGroupsCache = [];

function fmtBytes(bytes) {
  const b = Number(bytes || 0);
  if (!isFinite(b) || b <= 0) return '0 B';
  if (b >= 1073741824) return (b / 1073741824).toFixed(b >= 10737418240 ? 1 : 2) + ' GB';
  if (b >= 1048576) return (b / 1048576).toFixed(b >= 104857600 ? 0 : 1) + ' MB';
  return Math.round(b / 1024) + ' KB';
}

function toggleSchedConfigPanel() {
  schedBodyExpanded = !schedBodyExpanded;
  const body = document.getElementById('schedSettingsBody');
  const btn = document.getElementById('btnToggleSchedBody');
  if (body) body.style.display = schedBodyExpanded ? 'block' : 'none';
  if (btn) btn.textContent = schedBodyExpanded ? 'Hide Options' : 'Configure';
}

function formatIntervalMinutes(mins) {
  const mTotal = Math.max(15, parseInt(mins, 10) || 120);
  if (mTotal < 60) return `${mTotal}m`;
  const h = Math.floor(mTotal / 60);
  const m = mTotal % 60;
  return m === 0 ? `${h}h` : `${h}h ${m}m`;
}

function onSchedIntervalUnitChange() {
  const valEl = document.getElementById('schedIntervalVal');
  const unitEl = document.getElementById('schedIntervalUnit');
  if (!valEl || !unitEl) return;
  const cur = Math.max(1, parseInt(valEl.value, 10) || 2);
  if (unitEl.value === 'minutes') {
    valEl.min = 15; valEl.max = 1440;
    valEl.value = Math.min(1440, Math.max(15, cur <= 24 ? cur * 60 : cur));
  } else {
    valEl.min = 1; valEl.max = 168;
    valEl.value = Math.min(168, Math.max(1, Math.round(cur / 60) || 1));
  }
}

function updateSchedSummary(enabled, intervalMinutes, retentionPolicy, keepToday, keepPerDay, keepDays, keepPerWeek, keepWeeks, keepCount, localAllocOn, localAllocPct, cloudAllocOn, cloudAllocPct, incMgr = true, incGame = true, incSave = true) {
  const sum = document.getElementById('schedSummaryText');
  const body = document.getElementById('schedSettingsBody');
  const btn = document.getElementById('btnToggleSchedBody');
  if (btn) {
    btn.style.display = enabled ? 'inline-flex' : 'none';
    btn.textContent = schedBodyExpanded ? 'Hide Options' : 'Configure';
  }
  if (body) body.style.display = (enabled && schedBodyExpanded) ? 'block' : 'none';
  if (!sum) return;
  if (!enabled) {
    sum.textContent = 'Automatic backups are off. Click Create Backup Now anytime.';
  } else {
    const todayTxt = keepToday > 0 ? `latest ${keepToday} today` : 'all today';
    let ret = '';
    if (retentionPolicy === 'smart') ret = `${todayTxt} + ${keepPerDay}/day past ${keepDays}d`;
    else if (retentionPolicy === 'tiered') ret = `${todayTxt} + ${keepPerDay}/day ${keepDays}d` + (keepWeeks > 0 ? ` + ${keepPerWeek}/wk ${keepWeeks}w` : '');
    else ret = (keepCount === 0 ? 'unlimited' : `keep latest ${keepCount}`);
    const caps = [];
    if (localAllocOn) caps.push(`local ${localAllocPct}%`);
    if (cloudAllocOn && isCloudReady()) caps.push(`cloud ${cloudAllocPct}%`);
    const cats = [];
    if (incMgr) cats.push('Mgr');
    if (incGame) cats.push('Game');
    if (incSave) cats.push('Save');
    const catTxt = cats.length > 0 && cats.length < 3 ? ` • [${cats.join('/')}]` : '';
    const ivTxt = formatIntervalMinutes(intervalMinutes);
    sum.textContent = `Every ${ivTxt} • ${ret}` + (caps.length ? ` • cap: ${caps.join(', ')}` : '') + catTxt;
  }
}

function syncAllocInputs(which, val) {
  let n = parseInt(val, 10);
  if (isNaN(n)) n = which === 'local' ? 10 : 80;
  n = Math.min(90, Math.max(1, n));
  const r = document.getElementById(which + 'AllocRange');
  const p = document.getElementById(which + 'AllocPercent');
  if (r && String(r.value) !== String(n)) r.value = n;
  if (p && String(p.value) !== String(n)) p.value = n;
  renderStorageAllocationUI();
  updateBackupScheduleDirtyUi();
}

function onCloudQuotaInputChange(val) {
  const num = Math.max(0, parseFloat(val) || 0);
  const clQ = document.getElementById('clQuotaGB');
  if (clQ && String(clQ.value) !== String(num)) clQ.value = num;
  renderStorageAllocationUI();
}

function onStorageAllocUiChange() {
  const lOn = !!(document.getElementById('localAllocEnabled') || {}).checked;
  const cOn = !!(document.getElementById('cloudAllocEnabled') || {}).checked;
  const lw = document.getElementById('localAllocSliderWrap');
  const cw = document.getElementById('cloudAllocSliderWrap');
  if (lw) lw.style.display = lOn ? 'block' : 'none';
  if (cw) cw.style.display = (cOn && isCloudReady()) ? 'block' : 'none';
  renderStorageAllocationUI();
}

function highlightActiveRetentionTier() {
  const pol = (document.getElementById('schedRetentionPolicy') || {}).value || 'smart';
  const todayCnt = parseInt((document.getElementById('schedKeepToday') || {}).value, 10) || 0;
  const perDay = parseInt((document.getElementById('schedKeepPerDay') || {}).value, 10) || 1;
  const days = parseInt((document.getElementById('schedKeepDays') || {}).value, 10) || 7;
  const perWeek = parseInt((document.getElementById('schedKeepPerWeek') || {}).value, 10) || 1;
  const weeks = parseInt((document.getElementById('schedKeepWeeks') || {}).value, 10) || 0;
  const cnt = parseInt((document.getElementById('schedKeep') || {}).value, 10) || 0;
  const map = {
    tierCardSmall: (pol === 'count' && cnt === 5),
    tierCardMedium: (pol === 'smart' && todayCnt === 0 && perDay === 1 && days === 7),
    tierCardLarge: (pol === 'tiered' && todayCnt === 0 && perDay === 1 && days === 14 && perWeek === 1 && weeks === 4)
  };
  Object.keys(map).forEach(id => {
    const el = document.getElementById(id);
    if (el) el.classList.toggle('active', !!map[id]);
  });
}

function applyRetentionPreset(tier) {
  const polEl = document.getElementById('schedRetentionPolicy');
  const todayEl = document.getElementById('schedKeepToday');
  const perDayEl = document.getElementById('schedKeepPerDay');
  const daysEl = document.getElementById('schedKeepDays');
  const perWeekEl = document.getElementById('schedKeepPerWeek');
  const weeksEl = document.getElementById('schedKeepWeeks');
  const cntEl = document.getElementById('schedKeep');
  if (tier === 'small') {
    if (polEl) polEl.value = 'count';
    if (cntEl) cntEl.value = 5;
  } else if (tier === 'medium') {
    if (polEl) polEl.value = 'smart';
    if (todayEl) todayEl.value = 0;
    if (perDayEl) perDayEl.value = 1;
    if (daysEl) daysEl.value = 7;
  } else if (tier === 'large') {
    if (polEl) polEl.value = 'tiered';
    if (todayEl) todayEl.value = 0;
    if (perDayEl) perDayEl.value = 1;
    if (daysEl) daysEl.value = 14;
    if (perWeekEl) perWeekEl.value = 1;
    if (weeksEl) weeksEl.value = 4;
  }
  onSchedRetentionUiChange();
  updateBackupScheduleDirtyUi();
}

function evaluateAllocWarnings(label, enabled, usedBytes, budgetBytes, avgBytes, pct) {
  if (!enabled || !budgetBytes || budgetBytes <= 0) return [];
  const warns = [];
  if (avgBytes > 0) {
    const est = Math.floor(budgetBytes / avgBytes);
    if (budgetBytes < avgBytes * 2) {
      warns.push({
        level: 'err',
        msg: `${label} budget (${fmtBytes(budgetBytes)} at ${pct}%) is too small to hold even 2 backups (avg ${fmtBytes(avgBytes)}). Increase the percentage or free up space.`
      });
    } else if (budgetBytes < avgBytes * 5) {
      warns.push({
        level: 'warn',
        msg: `${label} budget (${fmtBytes(budgetBytes)} at ${pct}%) only fits ~${est} backups (avg ${fmtBytes(avgBytes)}). Consider increasing the percentage or freeing up space.`
      });
    }
  }
  const usedPctOfBudget = Math.round((usedBytes / budgetBytes) * 100);
  if (usedBytes >= budgetBytes) {
    warns.push({
      level: 'err',
      msg: `${label} backups (${fmtBytes(usedBytes)}) reached/exceeded your ${pct}% budget (${fmtBytes(budgetBytes)}, ${usedPctOfBudget}%) — oldest backups will be pruned. Increase the percentage or free up space.`
    });
  } else if (usedBytes >= Math.floor(budgetBytes * 0.80)) {
    warns.push({
      level: 'warn',
      msg: `${label} backups (${fmtBytes(usedBytes)}) are at ${usedPctOfBudget}% of your ${pct}% budget (${fmtBytes(budgetBytes)}) — approaching max limit. Increase the percentage or free up space to keep more history.`
    });
  }
  return warns;
}

function renderAllocAlertBox(elId, warns) {
  const el = document.getElementById(elId);
  if (!el) return;
  if (!warns || !warns.length) {
    el.style.display = 'none';
    el.innerHTML = '';
    el.className = 'bkp-alloc-alert';
    return;
  }
  const hasErr = warns.some(w => w.level === 'err');
  el.className = 'bkp-alloc-alert ' + (hasErr ? 'err' : 'warn');
  el.innerHTML = warns.map(w => `<div>${hasErr && w.level === 'err' ? '&#9888; ' : '&#9888; '}${escHtml(w.msg)}</div>`).join('');
  el.style.display = 'flex';
}

function openStorageLimitControls() {
  schedBodyExpanded = true;
  const body = document.getElementById('schedSettingsBody');
  const btn = document.getElementById('btnToggleSchedBody');
  if (body) body.style.display = 'block';
  if (btn) btn.textContent = 'Hide Options';
  const box = document.getElementById('localAllocCard');
  if (box && box.scrollIntoView) box.scrollIntoView({ behavior: 'smooth', block: 'center' });
}

function renderStorageAllocationUI() {
  const localCard = document.getElementById('localAllocCard');
  const cloudCard = document.getElementById('cloudAllocCard');
  const lOn = !!(document.getElementById('localAllocEnabled') || {}).checked;
  const lPct = Math.min(90, Math.max(1, parseInt((document.getElementById('localAllocPercent') || {}).value, 10) || 10));
  const cOn = !!(document.getElementById('cloudAllocEnabled') || {}).checked;
  const cPct = Math.min(90, Math.max(1, parseInt((document.getElementById('cloudAllocPercent') || {}).value, 10) || 80));
  const cloudReady = isCloudReady();

  const scan = storageScanState || {};
  const loc = scan.local || null;
  const cld = scan.cloud || null;

  let avgBytes = 50 * 1048576;
  let effectiveBudgetBytes = 0;
  let localWarns = [];
  let cloudWarns = [];

  // Local card
  if (loc && !loc.error) {
    avgBytes = loc.avgBackupBytes || avgBytes;
    const budgetBytes = Math.floor((loc.usableBytes || 0) * (lPct / 100));
    const estCount = Math.max(1, Math.floor(budgetBytes / Math.max(1, avgBytes)));
    const drvEl = document.getElementById('localDriveLabel');
    if (drvEl) drvEl.textContent = loc.driveName || '';
    const statsEl = document.getElementById('localStorageStats');
    if (statsEl) statsEl.textContent = `${fmtBytes(loc.profileUsedBytes)} used by this profile • ${fmtBytes(loc.usableBytes)} usable (${fmtBytes(loc.freeBytes)} free)`;
    const usedPct = loc.usableBytes > 0 ? Math.min(100, (loc.profileUsedBytes / loc.usableBytes) * 100) : 0;
    const usedBar = document.getElementById('localMeterUsed');
    if (usedBar) {
      usedBar.style.width = usedPct.toFixed(1) + '%';
      usedBar.classList.toggle('over', lOn && loc.profileUsedBytes > budgetBytes && budgetBytes > 0);
      usedBar.classList.toggle('warn', lOn && budgetBytes > 0 && loc.profileUsedBytes > budgetBytes * 0.8 && loc.profileUsedBytes <= budgetBytes);
    }
    const bMark = document.getElementById('localMeterBudget');
    if (bMark) {
      bMark.style.display = lOn ? 'block' : 'none';
      bMark.style.left = lPct + '%';
    }
    const hint = document.getElementById('localBudgetHint');
    if (hint) hint.textContent = `Budget: ${fmtBytes(budgetBytes)} (${lPct}% of ${fmtBytes(loc.usableBytes)}) • est. ~${estCount} backup${estCount === 1 ? '' : 's'} (avg ${fmtBytes(avgBytes)})`;
    localWarns = evaluateAllocWarnings('Local', lOn, loc.profileUsedBytes || 0, budgetBytes, avgBytes, lPct);
    if (lOn && budgetBytes > 0) effectiveBudgetBytes = budgetBytes;
  } else if (loc && loc.error) {
    const statsEl = document.getElementById('localStorageStats');
    if (statsEl) statsEl.textContent = 'Scan error: ' + loc.error;
  }
  renderAllocAlertBox('localAllocAlert', localWarns);

  // Cloud card
  if (cloudCard) cloudCard.classList.toggle('disabled', !cloudReady);
  const cToggle = document.getElementById('cloudAllocEnabled');
  if (cToggle) cToggle.disabled = !cloudReady;
  const cCtrls = document.getElementById('cloudAllocControls');
  if (cCtrls) cCtrls.style.display = cloudReady ? 'block' : 'none';
  const qBadge = document.getElementById('cloudQuotaSourceBadge');

  if (!cloudReady) {
    const statsEl = document.getElementById('cloudStorageStats');
    if (statsEl) statsEl.textContent = 'Connect & verify Cloud Storage above to scan cloud space.';
    if (qBadge) qBadge.style.display = 'none';
  } else if (cld && !cld.error) {
    const manualGB = Math.max(0, parseFloat((document.getElementById('schedCloudQuotaGB') || {}).value) || 0);
    let totalBytes = cld.totalBytes || 0;
    let srcLabel = cld.quotaSource || 'unknown';
    if (manualGB > 0) {
      totalBytes = Math.round(manualGB * 1073741824);
      srcLabel = 'manual';
    } else if (cld.detectedTotalBytes > 0) {
      totalBytes = cld.detectedTotalBytes;
      srcLabel = 'webdav-auto';
    }
    const otherBytes = Math.max(0, (cld.usedBytes || 0) - (cld.profileUsedBytes || 0));
    const usableBytes = totalBytes > 0 ? Math.max(0, totalBytes - otherBytes) : 0;
    const budgetBytes = Math.floor(usableBytes * (cPct / 100));
    const estCount = totalBytes > 0 ? Math.max(1, Math.floor(budgetBytes / Math.max(1, avgBytes))) : 0;

    if (qBadge) {
      const txtMap = { manual: 'Manual Cap', 'webdav-auto': 'Auto-Detected', 'provider-default': 'Default 10 GB', unknown: 'Set Cap GB' };
      qBadge.textContent = txtMap[srcLabel] || srcLabel;
      qBadge.style.display = 'inline-flex';
    }
    const statsEl = document.getElementById('cloudStorageStats');
    if (statsEl) {
      statsEl.textContent = totalBytes > 0
        ? `${fmtBytes(cld.profileUsedBytes)} profile • ${fmtBytes(cld.usedBytes)} total used of ${fmtBytes(totalBytes)} (${fmtBytes(usableBytes)} usable)`
        : `${fmtBytes(cld.profileUsedBytes)} profile • ${fmtBytes(cld.usedBytes)} total used (${cld.objectCount} objects) — set Max Cap GB below to enable % budget`;
    }
    const usedPct = totalBytes > 0 ? Math.min(100, (cld.profileUsedBytes / Math.max(1, usableBytes)) * 100) : 0;
    const usedBar = document.getElementById('cloudMeterUsed');
    if (usedBar) {
      usedBar.style.width = usedPct.toFixed(1) + '%';
      usedBar.classList.toggle('over', cOn && budgetBytes > 0 && cld.profileUsedBytes > budgetBytes);
      usedBar.classList.toggle('warn', cOn && budgetBytes > 0 && cld.profileUsedBytes > budgetBytes * 0.8 && cld.profileUsedBytes <= budgetBytes);
    }
    const bMark = document.getElementById('cloudMeterBudget');
    if (bMark) {
      bMark.style.display = (cOn && totalBytes > 0) ? 'block' : 'none';
      bMark.style.left = cPct + '%';
    }
    const hint = document.getElementById('cloudBudgetHint');
    if (hint) {
      hint.textContent = totalBytes > 0
        ? `Budget: ${fmtBytes(budgetBytes)} (${cPct}% of ${fmtBytes(usableBytes)}) • est. ~${estCount} backup${estCount === 1 ? '' : 's'}`
        : 'Set Max Cap (GB) above to calculate a cloud % budget.';
    }
    if (totalBytes > 0) {
      cloudWarns = evaluateAllocWarnings('Cloud', cOn, cld.profileUsedBytes || 0, budgetBytes, avgBytes, cPct);
    }
    if (cOn && budgetBytes > 0) {
      effectiveBudgetBytes = effectiveBudgetBytes > 0 ? Math.min(effectiveBudgetBytes, budgetBytes) : budgetBytes;
    }
  } else if (cld && cld.error) {
    const statsEl = document.getElementById('cloudStorageStats');
    if (statsEl) statsEl.textContent = 'Cloud scan error: ' + cld.error;
  }
  renderAllocAlertBox('cloudAllocAlert', cloudWarns);

  // Combined persistent banner + sidebar alert dot
  const allWarns = [...localWarns, ...cloudWarns];
  const banner = document.getElementById('bkpStorageAlertBanner');
  if (banner) {
    if (!allWarns.length) {
      banner.style.display = 'none';
      banner.innerHTML = '';
    } else {
      const hasErr = allWarns.some(w => w.level === 'err');
      banner.style.display = 'block';
      banner.innerHTML = `<div class="alert ${hasErr ? 'err' : 'warn'}" style="align-items:flex-start;">
        <div style="flex:1; display:flex; flex-direction:column; gap:3px;">
          <strong>${hasErr ? 'Backup Storage Limit Warning' : 'Backup Storage Approaching Limit'}</strong>
          ${allWarns.map(w => `<div style="font-size:12px;">${escHtml(w.msg)}</div>`).join('')}
        </div>
        <button type="button" class="btn btn-sm" onclick="openStorageLimitControls()">Adjust Limit</button>
      </div>`;
    }
  }
  const bkpDot = document.getElementById('navBackupsAlertDot');
  if (bkpDot) {
    bkpDot.classList.toggle('visible', allWarns.length > 0);
    bkpDot.title = allWarns.length > 0 ? allWarns.map(w => w.msg).join(' | ') : 'Backup storage warning';
  }

  // Recommend retention tier from effective budget
  let recTier = 'medium';
  let recReason = 'Based on default balance.';
  if (effectiveBudgetBytes > 0) {
    const est = Math.floor(effectiveBudgetBytes / Math.max(1, avgBytes));
    const gb = effectiveBudgetBytes / 1073741824;
    if (est < 12 || gb < 1.5) {
      recTier = 'small';
      recReason = `Budget (${fmtBytes(effectiveBudgetBytes)}, ~${est} backups) is tight — Compact recommended.`;
    } else if (est <= 40 && gb <= 10) {
      recTier = 'medium';
      recReason = `Budget (${fmtBytes(effectiveBudgetBytes)}, ~${est} backups) fits Balanced retention.`;
    } else {
      recTier = 'large';
      recReason = `Budget (${fmtBytes(effectiveBudgetBytes)}, ~${est} backups) comfortably supports Archive (GFS).`;
    }
  }
  const recHint = document.getElementById('retentionRecHint');
  if (recHint) recHint.textContent = recReason;
  [['small', 'tierCardSmall', 'tierRecSmall'], ['medium', 'tierCardMedium', 'tierRecMedium'], ['large', 'tierCardLarge', 'tierRecLarge']].forEach(([t, cid, bid]) => {
    const card = document.getElementById(cid);
    const badge = document.getElementById(bid);
    if (card) card.classList.toggle('recommended', recTier === t);
    if (badge) badge.style.display = (recTier === t) ? 'inline-block' : 'none';
  });
  highlightActiveRetentionTier();
}

async function scanBackupStorage(skipCloud) {
  const btn = document.getElementById('btnRescanStorage');
  if (btn) { btn.disabled = true; btn.textContent = 'Scanning...'; }
  try {
    const { data } = await api('/api/backups/storage-scan' + (skipCloud ? '?skipCloud=1' : ''));
    if (data && data.ok) {
      storageScanState = data;
      renderStorageAllocationUI();
    }
  } finally {
    if (btn) { btn.disabled = false; btn.textContent = 'Rescan Storage'; }
  }
}

async function toggleAutoBackupQuick(enabled) {
  const el = document.getElementById('schedEnabled');
  if (el) el.disabled = true;
  try {
    if (enabled) schedBodyExpanded = true;
    const payload = { enabled: !!enabled };
    const { data } = await api('/api/backups/schedule', 'POST', payload);
    toast(data.ok ? data.message : (data.error || 'Failed to toggle auto-backup.'), data.ok ? 'ok' : 'err');
    await loadBackupSchedule();
    if (enabled) await scanBackupStorage(false);
  } finally {
    if (el) el.disabled = false;
  }
}

async function loadBackupSchedule() {
  const { data } = await api('/api/backups/schedule');
  if (!data.ok) return;
  const s = data.settings || {}, t = data.task || {};
  const enabled = !!s.enabled;
  const intervalMins = Math.max(15, parseInt(s.intervalMinutes, 10) || ((s.intervalHours ?? 2) * 60));
  const pol = s.retentionPolicy || 'smart';
  const todayCnt = s.keepTodayCount ?? 0;
  const perDay = s.keepPerDay ?? 1;
  const days = s.keepDays ?? 7;
  const perWeek = s.keepPerWeek ?? 1;
  const weeks = s.keepWeeks ?? 4;
  const cnt = s.keepCount ?? 12;
  const lOn = (s.localAllocEnabled !== undefined && s.localAllocEnabled !== null) ? !!s.localAllocEnabled : true;
  const lPct = s.localAllocPercent ?? 10;
  const cOn = (s.cloudAllocEnabled !== undefined && s.cloudAllocEnabled !== null) ? !!s.cloudAllocEnabled : true;
  const cPct = s.cloudAllocPercent ?? 80;

  document.getElementById('schedEnabled').checked = enabled;
  const ivVal = document.getElementById('schedIntervalVal');
  const ivUnit = document.getElementById('schedIntervalUnit');
  if (intervalMins >= 60 && intervalMins % 60 === 0) {
    if (ivUnit) ivUnit.value = 'hours';
    if (ivVal) { ivVal.min = 1; ivVal.max = 168; ivVal.value = intervalMins / 60; }
  } else {
    if (ivUnit) ivUnit.value = 'minutes';
    if (ivVal) { ivVal.min = 15; ivVal.max = 1440; ivVal.value = intervalMins; }
  }
  const sp = document.getElementById('schedRetentionPolicy');
  const st = document.getElementById('schedKeepToday');
  const spd = document.getElementById('schedKeepPerDay');
  const sd = document.getElementById('schedKeepDays');
  const spw = document.getElementById('schedKeepPerWeek');
  const sw = document.getElementById('schedKeepWeeks');
  if (sp) sp.value = pol;
  if (st) st.value = todayCnt;
  if (spd) spd.value = perDay;
  if (sd) sd.value = days;
  if (spw) spw.value = perWeek;
  if (sw) sw.value = weeks;
  document.getElementById('schedKeep').value = cnt;

  const lae = document.getElementById('localAllocEnabled');
  const lap = document.getElementById('localAllocPercent');
  const lar = document.getElementById('localAllocRange');
  const cae = document.getElementById('cloudAllocEnabled');
  const cap = document.getElementById('cloudAllocPercent');
  const car = document.getElementById('cloudAllocRange');
  if (lae) lae.checked = lOn;
  if (lap) lap.value = lPct;
  if (lar) lar.value = lPct;
  if (cae) cae.checked = cOn;
  if (cap) cap.value = cPct;
  if (car) car.value = cPct;

  const incMgr = s.includeManagerConfig !== false;
  const incGame = s.includeGameConfig !== false;
  const incSave = s.includeGameSave !== false;
  const smChk = document.getElementById('schedIncMgr');
  const sgChk = document.getElementById('schedIncGame');
  const ssChk = document.getElementById('schedIncSave');
  if (smChk) smChk.checked = incMgr;
  if (sgChk) sgChk.checked = incGame;
  if (ssChk) ssChk.checked = incSave;

  onSchedRetentionUiChange();
  onSchedCloudSyncUiChange();
  onStorageAllocUiChange();
  document.getElementById('schedOnlyRunning').checked = !!s.onlyIfRunning;
  const badge = document.getElementById('schedBadge');
  badge.className = 'badge ' + (enabled && t.exists ? 'online' : (enabled ? 'warn' : 'offline'));
  badge.innerHTML = `<span class="dot"></span>${enabled && t.exists ? 'ENABLED' : (enabled ? 'ON' : 'OFF')}`;
  document.getElementById('schedNextRun').textContent = (enabled && t.nextRunTime) ? t.nextRunTime : '—';
  document.getElementById('schedLastRun').textContent = t.lastRunTime || '—';
  updateSchedSummary(enabled, intervalMins, pol, todayCnt, perDay, days, perWeek, weeks, cnt, lOn, lPct, cOn, cPct, incMgr, incGame, incSave);
  resetBackupScheduleDirtyBaseline();
}

let backupScheduleBaseline = null;
window.backupScheduleDirtyCount = 0;

function getBackupScheduleSnapshot() {
  const val = (id) => {
    const el = document.getElementById(id);
    if (!el) return '';
    return el.type === 'checkbox' ? !!el.checked : String(el.value ?? '').trim();
  };
  return {
    localAllocEnabled: val('localAllocEnabled'),
    localAllocPercent: val('localAllocPercent'),
    cloudAllocEnabled: val('cloudAllocEnabled'),
    cloudAllocPercent: val('cloudAllocPercent'),
    schedCloudQuotaGB: val('schedCloudQuotaGB'),
    schedIntervalVal: val('schedIntervalVal'),
    schedIntervalUnit: val('schedIntervalUnit'),
    schedRetentionPolicy: val('schedRetentionPolicy'),
    schedKeep: val('schedKeep'),
    schedKeepToday: val('schedKeepToday'),
    schedKeepPerDay: val('schedKeepPerDay'),
    schedKeepDays: val('schedKeepDays'),
    schedKeepPerWeek: val('schedKeepPerWeek'),
    schedKeepWeeks: val('schedKeepWeeks'),
    schedOnlyRunning: val('schedOnlyRunning'),
    schedIncMgr: val('schedIncMgr'),
    schedIncGame: val('schedIncGame'),
    schedIncSave: val('schedIncSave'),
    schedCloudSync: val('schedCloudSync'),
    schedCloudDeleteLocal: val('schedCloudDeleteLocal')
  };
}

function resetBackupScheduleDirtyBaseline() {
  backupScheduleBaseline = getBackupScheduleSnapshot();
  window.backupScheduleDirtyCount = 0;
  const btn = document.getElementById('btnSaveBackupSchedule');
  const txt = document.getElementById('btnSaveSchedText');
  const badge = document.getElementById('btnSaveSchedDirtyBadge');
  if (btn) btn.className = 'btn btn-primary btn-save-full';
  if (txt) txt.textContent = 'Save Schedule';
  if (badge) badge.style.display = 'none';
}

function updateBackupScheduleDirtyUi() {
  if (!backupScheduleBaseline) return;
  const cur = getBackupScheduleSnapshot();
  let diff = 0;
  Object.keys(backupScheduleBaseline).forEach(k => {
    if (String(cur[k]) !== String(backupScheduleBaseline[k])) diff++;
  });
  window.backupScheduleDirtyCount = diff;
  const btn = document.getElementById('btnSaveBackupSchedule');
  const txt = document.getElementById('btnSaveSchedText');
  const badge = document.getElementById('btnSaveSchedDirtyBadge');
  if (diff > 0) {
    if (btn) btn.className = 'btn btn-amber btn-save-full';
    if (txt) txt.textContent = 'Save Schedule';
    if (badge) {
      badge.textContent = `${diff} unsaved change${diff === 1 ? '' : 's'}`;
      badge.style.display = 'inline-flex';
    }
  } else {
    if (btn) btn.className = 'btn btn-primary btn-save-full';
    if (txt) txt.textContent = 'Save Schedule';
    if (badge) badge.style.display = 'none';
  }
}

(function bindBackupScheduleDirtyListeners() {
  const host = document.getElementById('schedSettingsBody');
  if (!host || host.dataset.dirtyBound === '1') return;
  host.dataset.dirtyBound = '1';
  const handler = (e) => {
    if (!e.target || e.target.id === 'btnSaveBackupSchedule') return;
    setTimeout(updateBackupScheduleDirtyUi, 0);
  };
  host.addEventListener('input', handler);
  host.addEventListener('change', handler);
})();

async function saveBackupSchedule() {
  const cs = document.getElementById('schedCloudSync');
  const dl = document.getElementById('schedCloudDeleteLocal');
  let backupMode = 'local';
  if (isCloudReady() && cs && cs.checked) {
    backupMode = (dl && dl.checked) ? 'cloud' : 'both';
  }
  const incMgr = !!(document.getElementById('schedIncMgr') || {}).checked;
  const incGame = !!(document.getElementById('schedIncGame') || {}).checked;
  const incSave = !!(document.getElementById('schedIncSave') || {}).checked;
  if (!incMgr && !incGame && !incSave) {
    return toast('Select at least one backup category (Manager Config, Game Config, or Game Save File).', 'warn');
  }
  const rawKeepToday = parseInt((document.getElementById('schedKeepToday') || {}).value, 10);
  const rawKeepPerDay = parseInt((document.getElementById('schedKeepPerDay') || {}).value, 10);
  const rawKeepPerWeek = parseInt((document.getElementById('schedKeepPerWeek') || {}).value, 10);
  const rawKeepWeeks = parseInt((document.getElementById('schedKeepWeeks') || {}).value, 10);
  const rawKeepCount = parseInt(document.getElementById('schedKeep').value, 10);
  const rawIvVal = parseInt((document.getElementById('schedIntervalVal') || {}).value, 10) || 2;
  const ivUnit = (document.getElementById('schedIntervalUnit') || {}).value || 'hours';
  const intervalMinutes = ivUnit === 'minutes'
    ? Math.min(10080, Math.max(15, rawIvVal))
    : Math.min(10080, Math.max(60, rawIvVal * 60));
  const payload = {
    enabled: document.getElementById('schedEnabled').checked,
    intervalMinutes,
    intervalHours: Math.max(1, Math.round(intervalMinutes / 60)),
    retentionPolicy: (document.getElementById('schedRetentionPolicy') || {}).value || 'smart',
    keepTodayCount: isNaN(rawKeepToday) ? 0 : Math.max(0, rawKeepToday),
    keepPerDay: isNaN(rawKeepPerDay) ? 1 : Math.max(1, rawKeepPerDay),
    keepDays: parseInt((document.getElementById('schedKeepDays') || {}).value, 10) || 7,
    keepPerWeek: isNaN(rawKeepPerWeek) ? 1 : Math.max(1, rawKeepPerWeek),
    keepWeeks: isNaN(rawKeepWeeks) ? 4 : Math.max(0, rawKeepWeeks),
    keepCount: isNaN(rawKeepCount) ? 0 : Math.max(0, rawKeepCount),
    onlyIfRunning: document.getElementById('schedOnlyRunning').checked,
    localAllocEnabled: !!(document.getElementById('localAllocEnabled') || {}).checked,
    localAllocPercent: parseInt((document.getElementById('localAllocPercent') || {}).value, 10) || 10,
    cloudAllocEnabled: !!(document.getElementById('cloudAllocEnabled') || {}).checked,
    cloudAllocPercent: parseInt((document.getElementById('cloudAllocPercent') || {}).value, 10) || 80,
    cloudQuotaGB: Math.max(0, parseFloat((document.getElementById('schedCloudQuotaGB') || {}).value) || 0),
    includeManagerConfig: incMgr,
    includeGameConfig: incGame,
    includeGameSave: incSave,
    backupMode
  };
  const { data } = await api('/api/backups/schedule', 'POST', payload);
  toast(data.ok ? data.message : data.error, data.ok ? 'ok' : 'err');
  if (data.ok) {
    backupModeState = backupMode;
    if (cloudConfigState && cloudConfigState.config) {
      cloudConfigState.config.quotaGB = payload.cloudQuotaGB;
    }
    const clQ = document.getElementById('clQuotaGB');
    if (clQ) clQ.value = payload.cloudQuotaGB;
    await loadBackupSchedule();
    await loadUnifiedBackups();
    await scanBackupStorage(false);
  }
}

async function syncAllLocalBackupsToCloud() {
  if (!isCloudReady()) return toast('Turn on and verify Cloud Storage first.', 'warn');
  showTransferLoading('Syncing Local Backups to Cloud...', 'Uploading any local backups not yet in cloud...');
  try {
    const { data } = await api('/api/cloud/backups/sync-all-local', 'POST', { profileId: activeProfileIdState });
    toast(data.message || (data.ok ? 'Synced!' : 'Sync had errors'), data.ok ? 'ok' : 'warn');
    await loadUnifiedBackups();
    await refreshCloudProfilesList();
    await scanBackupStorage(false);
  } finally {
    hideTransferLoading();
  }
}

function parseBackupTimestamp(b) {
  const m = String(b.name || '').match(/^ark-backup-(\d{4})(\d{2})(\d{2})-(\d{2})(\d{2})(\d{2})\.zip$/);
  if (m) {
    return new Date(+m[1], +m[2] - 1, +m[3], +m[4], +m[5], +m[6]);
  }
  if (b.created) {
    const d = new Date(String(b.created).replace(' ', 'T'));
    if (!isNaN(d.getTime())) return d;
  }
  return new Date(0);
}

function getBackupBucket(dt, now) {
  const todayStart = new Date(now.getFullYear(), now.getMonth(), now.getDate()).getTime();
  const weekStart = todayStart - (6 * 86400000);
  const monthStart = todayStart - (29 * 86400000);
  const t = new Date(dt.getFullYear(), dt.getMonth(), dt.getDate()).getTime();
  if (t >= todayStart) return 'today';
  if (t >= weekStart) return 'week';
  if (t >= monthStart) return 'month';
  return 'older';
}

function getBackupGroupInfo(dt, now) {
  const todayStart = new Date(now.getFullYear(), now.getMonth(), now.getDate());
  const dDay = new Date(dt.getFullYear(), dt.getMonth(), dt.getDate());
  const diffDays = Math.round((todayStart.getTime() - dDay.getTime()) / 86400000);
  if (dt.getTime() <= 0) return { key: 'unknown', label: 'Unknown Date' };
  const dateFmt = dDay.toLocaleDateString(undefined, { weekday: 'short', month: 'short', day: 'numeric', year: dDay.getFullYear() !== now.getFullYear() ? 'numeric' : undefined });
  if (diffDays <= 0) return { key: `d-${dDay.getFullYear()}-${dDay.getMonth()+1}-${dDay.getDate()}`, label: `Today — ${dateFmt}` };
  if (diffDays === 1) return { key: `d-${dDay.getFullYear()}-${dDay.getMonth()+1}-${dDay.getDate()}`, label: `Yesterday — ${dateFmt}` };
  if (diffDays < 7) return { key: `d-${dDay.getFullYear()}-${dDay.getMonth()+1}-${dDay.getDate()}`, label: dateFmt };
  const wkStart = new Date(dDay);
  wkStart.setDate(wkStart.getDate() - wkStart.getDay());
  const wkFmt = wkStart.toLocaleDateString(undefined, { month: 'short', day: 'numeric', year: wkStart.getFullYear() !== now.getFullYear() ? 'numeric' : undefined });
  return { key: `w-${wkStart.getFullYear()}-${wkStart.getMonth()+1}-${wkStart.getDate()}`, label: `Week of ${wkFmt}` };
}

function setBackupTimeTab(tab) {
  backupTimeTab = tab;
  document.querySelectorAll('#bkpTimeTabs button').forEach(b => b.classList.toggle('active', b.dataset.btab === tab));
  renderUnifiedBackups(unifiedBackupsCache, (cloudConfigState && cloudConfigState.config) || {});
}

function setBackupLocFilter(loc) {
  backupLocFilter = loc;
  document.querySelectorAll('#bkpLocTabs button').forEach(b => b.classList.toggle('active', b.dataset.bloc === loc));
  renderUnifiedBackups(unifiedBackupsCache, (cloudConfigState && cloudConfigState.config) || {});
}

function onBackupSearchChange(val) {
  backupSearchQuery = String(val || '').trim().toLowerCase();
  renderUnifiedBackups(unifiedBackupsCache, (cloudConfigState && cloudConfigState.config) || {});
}

function toggleBackupGroup(key) {
  if (collapsedBackupGroups.has(key)) collapsedBackupGroups.delete(key);
  else collapsedBackupGroups.add(key);
  renderUnifiedBackups(unifiedBackupsCache, (cloudConfigState && cloudConfigState.config) || {});
}

function toggleAllBackupGroups() {
  const keys = visibleBackupGroupsCache.map(g => g.key);
  const allCollapsed = keys.length > 0 && keys.every(k => collapsedBackupGroups.has(k));
  if (allCollapsed) keys.forEach(k => collapsedBackupGroups.delete(k));
  else keys.forEach(k => collapsedBackupGroups.add(k));
  renderUnifiedBackups(unifiedBackupsCache, (cloudConfigState && cloudConfigState.config) || {});
}

function onBackupRowCheck(name, checked, ev) {
  if (ev && ev.shiftKey && lastClickedBackupName && lastClickedBackupName !== name) {
    const names = visibleBackupItemsCache.map(b => b.name);
    const a = names.indexOf(lastClickedBackupName);
    const b = names.indexOf(name);
    if (a >= 0 && b >= 0) {
      const [lo, hi] = a < b ? [a, b] : [b, a];
      for (let i = lo; i <= hi; i++) {
        if (checked) selectedBackupNames.add(names[i]);
        else selectedBackupNames.delete(names[i]);
      }
    }
  } else {
    if (checked) selectedBackupNames.add(name);
    else selectedBackupNames.delete(name);
  }
  lastClickedBackupName = name;
  renderUnifiedBackups(unifiedBackupsCache, (cloudConfigState && cloudConfigState.config) || {});
}

function toggleGroupCheck(groupKey, checked) {
  const grp = visibleBackupGroupsCache.find(g => g.key === groupKey);
  if (!grp) return;
  grp.items.forEach(it => {
    if (checked) selectedBackupNames.add(it.name);
    else selectedBackupNames.delete(it.name);
  });
  renderUnifiedBackups(unifiedBackupsCache, (cloudConfigState && cloudConfigState.config) || {});
}

function toggleSelectAllVisible(checked) {
  visibleBackupItemsCache.forEach(it => {
    if (checked) selectedBackupNames.add(it.name);
    else selectedBackupNames.delete(it.name);
  });
  renderUnifiedBackups(unifiedBackupsCache, (cloudConfigState && cloudConfigState.config) || {});
}

function clearBackupSelection() {
  selectedBackupNames.clear();
  lastClickedBackupName = null;
  renderUnifiedBackups(unifiedBackupsCache, (cloudConfigState && cloudConfigState.config) || {});
}

function updateBulkActionBar() {
  const bar = document.getElementById('bkpBulkBar');
  if (!bar) return;
  const selItems = unifiedBackupsCache.filter(b => selectedBackupNames.has(b.name));
  if (selItems.length === 0) {
    bar.classList.remove('open');
    return;
  }
  bar.classList.add('open');
  const totalBytes = selItems.reduce((acc, b) => acc + (Number(b.sizeBytes) || Math.round((Number(b.sizeMB) || 0) * 1048576)), 0);
  const canCloud = isCloudReady();
  const hasLocalOnly = selItems.some(b => b.local && !b.cloud);
  const hasCloudOnly = selItems.some(b => b.cloud && !b.local);
  const hasLocal = selItems.some(b => b.local);
  const hasCloud = selItems.some(b => b.cloud);
  document.getElementById('bkpBulkCount').textContent = `${selItems.length} selected`;
  document.getElementById('bkpBulkSize').textContent = `(${fmtBytes(totalBytes)})`;
  document.getElementById('btnBulkUpload').style.display = (canCloud && hasLocalOnly) ? 'inline-flex' : 'none';
  document.getElementById('btnBulkDownload').style.display = (canCloud && hasCloudOnly) ? 'inline-flex' : 'none';
  document.getElementById('btnBulkDelLocal').style.display = hasLocal ? 'inline-flex' : 'none';
  document.getElementById('btnBulkDelCloud').style.display = (canCloud && hasCloud) ? 'inline-flex' : 'none';
  document.getElementById('btnBulkDelBoth').style.display = (canCloud && hasLocal && hasCloud) ? 'inline-flex' : 'none';
}

async function bulkDeleteBackups(scope) {
  const names = Array.from(selectedBackupNames);
  if (!names.length) return;
  const label = scope === 'both' ? 'BOTH Local & Cloud' : (scope === 'cloud' ? 'Cloud' : 'Local');
  if (!await uiConfirm({ title: 'Bulk Delete Backups', message: `Delete ${names.length} selected backup(s) from ${label}?\n\nThis cannot be undone.`, confirmText: 'Delete Backups', variant: 'red' })) return;
  showTransferLoading(`Deleting ${names.length} Backup(s)...`, `Removing from ${label}...`);
  try {
    const { data } = await api('/api/backups/bulk-delete', 'POST', { profileId: activeProfileIdState, names, scope });
    toast(data.message || (data.ok ? 'Deleted!' : 'Delete had errors'), data.ok ? 'ok' : 'warn');
    if (scope === 'both' || scope === 'local' || scope === 'cloud') selectedBackupNames.clear();
    await loadUnifiedBackups();
    if (scope !== 'local') refreshCloudProfilesList();
    scanBackupStorage(scope === 'local');
  } finally {
    hideTransferLoading();
  }
}

async function bulkUploadBackups() {
  const names = unifiedBackupsCache.filter(b => selectedBackupNames.has(b.name) && b.local && !b.cloud).map(b => b.name);
  if (!names.length) return;
  showTransferLoading(`Uploading ${names.length} Backup(s)...`, 'Syncing selected backups to cloud...');
  try {
    const { data } = await api('/api/cloud/backups/bulk-upload', 'POST', { profileId: activeProfileIdState, names });
    toast(data.message || (data.ok ? 'Uploaded!' : 'Upload had errors'), data.ok ? 'ok' : 'warn');
    selectedBackupNames.clear();
    await loadUnifiedBackups();
    refreshCloudProfilesList();
    scanBackupStorage(false);
  } finally {
    hideTransferLoading();
  }
}

async function bulkDownloadBackups() {
  const names = unifiedBackupsCache.filter(b => selectedBackupNames.has(b.name) && b.cloud && !b.local).map(b => b.name);
  if (!names.length) return;
  showTransferLoading(`Downloading ${names.length} Backup(s)...`, 'Downloading selected backups from cloud...');
  try {
    const { data } = await api('/api/cloud/backups/bulk-download', 'POST', { profileId: activeProfileIdState, names });
    toast(data.message || (data.ok ? 'Downloaded!' : 'Download had errors'), data.ok ? 'ok' : 'warn');
    selectedBackupNames.clear();
    await loadUnifiedBackups();
    scanBackupStorage(true);
  } finally {
    hideTransferLoading();
  }
}

async function loadUnifiedBackups() {
  const cc = (cloudConfigState && cloudConfigState.config) || {};
  const cloudReady = isCloudReady();

  if (cloudReady && activeProfileIdState) {
    document.getElementById('backupsContextLabel').textContent = `Profile '${activeProfileIdState}' • Local & Cloud`;
    const { data } = await api(`/api/cloud/backups?profileId=${encodeURIComponent(activeProfileIdState)}`);
    if (data.ok) {
      unifiedBackupsCache = asArr(data.backups);
      activeBackupState = data.activeBackup || null;
      const validNames = new Set(unifiedBackupsCache.map(b => b.name));
      selectedBackupNames.forEach(n => { if (!validNames.has(n)) selectedBackupNames.delete(n); });
      renderUnifiedBackups(unifiedBackupsCache, cc);
      return;
    }
  }
  document.getElementById('backupsContextLabel').textContent = `Profile '${activeProfileIdState || 'default'}' • Local`;
  const { data } = await api('/api/backups');
  if (!data.ok) return;
  activeBackupState = data.activeBackup || null;
  unifiedBackupsCache = asArr(data.backups).map(b => ({ name: b.name, sizeBytes: b.sizeBytes || 0, sizeMB: b.sizeMB, created: b.created, local: true, cloud: false, includes: b.includes || null, hasManifest: !!b.hasManifest, modProfileCount: b.modProfileCount || 0 }));
  const validNames = new Set(unifiedBackupsCache.map(b => b.name));
  selectedBackupNames.forEach(n => { if (!validNames.has(n)) selectedBackupNames.delete(n); });
  renderUnifiedBackups(unifiedBackupsCache, cc);
}

function renderUnifiedBackups(list, cc) {
  const tbody = document.getElementById('backupsTableBody');
  const allList = asArr(list);
  const now = new Date();

  const abBanner = document.getElementById('bkpActiveRestoreBanner');
  if (abBanner) {
    if (activeBackupState && activeBackupState.name) {
      const ab = activeBackupState;
      const isMod = !!ab.modifiedSinceRestore;
      const pillHtml = isMod
        ? '<span class="pill-active-bkp base" style="margin-left:0;">Restored Base (new saves since)</span>'
        : '<span class="pill-active-bkp" style="margin-left:0;">Currently Active</span>';
      const worldTxt = ab.liveWorldFile ? ` • Live world: <span class="mono">${escHtml(ab.liveWorldFile)}</span> (${ab.liveWorldSizeMB} MB)` : '';
      const whenTxt = ab.restoredAt ? (() => { try { return new Date(ab.restoredAt).toLocaleString(); } catch { return ab.restoredAt; } })() : '';
      abBanner.style.display = 'flex';
      abBanner.innerHTML = `<div style="display:flex;align-items:center;gap:8px;flex-wrap:wrap;">${pillHtml}<span>Last restored: <strong class="mono">${escHtml(ab.name)}</strong>${worldTxt}</span></div><span class="muted" style="font-size:11.5px;">${whenTxt ? 'Restored ' + escHtml(whenTxt) : ''}</span>`;
    } else {
      abBanner.style.display = 'none';
    }
  }

  let localBytes = 0, cloudBytes = 0;
  const counts = { all: allList.length, today: 0, week: 0, month: 0, older: 0 };
  const enriched = allList.map(b => {
    const dt = parseBackupTimestamp(b);
    const szB = Number(b.sizeBytes) || Math.round((Number(b.sizeMB) || 0) * 1048576);
    if (b.local) localBytes += szB;
    if (b.cloud) cloudBytes += szB;
    const bucket = getBackupBucket(dt, now);
    if (bucket === 'today') { counts.today++; counts.week++; counts.month++; }
    else if (bucket === 'week') { counts.week++; counts.month++; }
    else if (bucket === 'month') { counts.month++; }
    else counts.older++;
    return { ...b, _dt: dt, _szB: szB, _bucket: bucket };
  });

  ['All', 'Today', 'Week', 'Month', 'Older'].forEach(lbl => {
    const el = document.getElementById('btabCnt' + lbl);
    if (el) el.textContent = counts[lbl.toLowerCase()];
  });
  const totEl = document.getElementById('backupsTotalSummary');
  if (totEl) {
    const parts = [`${allList.length} backup${allList.length === 1 ? '' : 's'}`];
    if (localBytes > 0) parts.push(`${fmtBytes(localBytes)} Local`);
    if (cloudBytes > 0) parts.push(`${fmtBytes(cloudBytes)} Cloud`);
    totEl.textContent = parts.join(' • ');
  }

  // Filter by time tab, location, search
  const filtered = enriched.filter(b => {
    if (backupTimeTab === 'today' && b._bucket !== 'today') return false;
    if (backupTimeTab === 'week' && b._bucket !== 'today' && b._bucket !== 'week') return false;
    if (backupTimeTab === 'month' && b._bucket !== 'today' && b._bucket !== 'week' && b._bucket !== 'month') return false;
    if (backupTimeTab === 'older' && b._bucket !== 'older') return false;
    if (backupLocFilter === 'local' && !b.local) return false;
    if (backupLocFilter === 'cloud' && !b.cloud) return false;
    if (backupLocFilter === 'both' && !(b.local && b.cloud)) return false;
    if (backupSearchQuery) {
      const hay = `${b.name} ${b.created || ''}`.toLowerCase();
      if (!hay.includes(backupSearchQuery)) return false;
    }
    return true;
  });

  visibleBackupItemsCache = filtered;

  if (filtered.length === 0) {
    visibleBackupGroupsCache = [];
    const msg = allList.length === 0 ? 'No backups yet.' : 'No backups match the current filter.';
    tbody.innerHTML = `<tr><td colspan="6" class="muted" style="text-align:center; padding:24px;">${msg}</td></tr>`;
    const mChk = document.getElementById('bkpSelectAllChk');
    if (mChk) { mChk.checked = false; mChk.indeterminate = false; }
    updateBulkActionBar();
    return;
  }

  // Group by Day (last 7d) / Week (older)
  const groupsMap = new Map();
  filtered.forEach(b => {
    const info = getBackupGroupInfo(b._dt, now);
    if (!groupsMap.has(info.key)) groupsMap.set(info.key, { key: info.key, label: info.label, items: [], totalBytes: 0 });
    const g = groupsMap.get(info.key);
    g.items.push(b);
    g.totalBytes += b._szB;
  });
  const groups = Array.from(groupsMap.values());
  visibleBackupGroupsCache = groups;

  // Auto-collapse groups beyond first 2 on initial render when list is large
  if (!backupGroupsInitialized && allList.length > 15) {
    groups.slice(2).forEach(g => collapsedBackupGroups.add(g.key));
    backupGroupsInitialized = true;
  } else if (!backupGroupsInitialized && allList.length > 0) {
    backupGroupsInitialized = true;
  }

  const allCollapsed = groups.length > 0 && groups.every(g => collapsedBackupGroups.has(g.key));
  const toggleBtn = document.getElementById('btnToggleAllGroups');
  if (toggleBtn) toggleBtn.textContent = allCollapsed ? 'Expand All' : 'Collapse All';

  const forceExpand = !!backupSearchQuery;
  const canCloud = isCloudReady();
  const rows = [];

  groups.forEach(g => {
    const isCollapsed = !forceExpand && collapsedBackupGroups.has(g.key);
    const selInGrp = g.items.filter(it => selectedBackupNames.has(it.name)).length;
    const grpChecked = selInGrp === g.items.length && g.items.length > 0;
    const grpIndet = selInGrp > 0 && selInGrp < g.items.length;
    rows.push(`<tr class="bkp-group-row${isCollapsed ? ' collapsed' : ''}" onclick="toggleBackupGroup('${escAttr(g.key)}')">
      <td onclick="event.stopPropagation();"><input type="checkbox" class="bkp-chk bkp-grp-chk" data-gkey="${escAttr(g.key)}" ${grpChecked ? 'checked' : ''} data-indet="${grpIndet ? '1' : '0'}" onchange="toggleGroupCheck('${escAttr(g.key)}', this.checked)"></td>
      <td colspan="5"><span class="bkp-group-chev">&#9660;</span>${escHtml(g.label)} <span class="muted" style="font-weight:500; margin-left:6px;">${g.items.length} backup${g.items.length === 1 ? '' : 's'} &bull; ${fmtBytes(g.totalBytes)}</span></td>
    </tr>`);
    if (isCollapsed) return;
    g.items.forEach(b => {
      const checked = selectedBackupNames.has(b.name);
      const pill = (b.local && b.cloud)
        ? '<span class="pill-sync pill-both">Local + Cloud</span>'
        : (b.cloud ? '<span class="pill-sync pill-cloud">Cloud Only</span>' : '<span class="pill-sync pill-local">Local Only</span>');
      const btns = [];
      if (b.cloud && !b.local) {
        btns.push(`<button class="btn btn-sm btn-amber" onclick="restoreCloudBackup('${escAttr(b.name)}')">Restore</button>`);
        btns.push(`<button class="btn btn-sm btn-primary" onclick="downloadCloudBackup('${escAttr(b.name)}')">Download</button>`);
      } else {
        btns.push(`<button class="btn btn-sm btn-amber" onclick="restoreBackup('zip','${escAttr(b.name)}')">Restore</button>`);
      }
      if (b.local) btns.push(`<button class="btn btn-sm" onclick="browseLocalBackup('${escAttr(b.name)}')" title="Open folder and select this backup file in File Explorer">Browse</button>`);
      if (b.local && !b.cloud && canCloud) {
        btns.push(`<button class="btn btn-sm btn-green" onclick="uploadLocalBackup('${escAttr(b.name)}')">Upload</button>`);
      }
      if (b.local) btns.push(`<button class="btn btn-sm btn-red" onclick="deleteBackup('${escAttr(b.name)}')">Del L</button>`);
      if (b.cloud && canCloud) btns.push(`<button class="btn btn-sm btn-red" onclick="deleteCloudBackup('${escAttr(b.name)}')">Del C</button>`);
      if (b.local && b.cloud && canCloud) btns.push(`<button class="btn btn-sm btn-red" onclick="deleteBackupBoth('${escAttr(b.name)}')" title="Delete from both Local PC and Cloud Storage">Del Both</button>`);
      const catPills = (() => {
        if (!b.includes) return '';
        const cp = [];
        if (b.includes.managerConfig) cp.push('<span class="bkp-cat-pill bkp-cat-mgr" title="Manager Config (incl. Mod Profiles)">Mgr</span>');
        if (b.includes.gameConfig) cp.push('<span class="bkp-cat-pill bkp-cat-game" title="Game Config (INIs, config.bat, player lists)">Game</span>');
        if (b.includes.gameSave) cp.push('<span class="bkp-cat-pill bkp-cat-save" title="Game Save File (SavedArks)">Save</span>');
        return cp.length ? `<span class="bkp-cat-pills">${cp.join('')}</span>` : '';
      })();
      const isActiveBkp = !!(activeBackupState && activeBackupState.name === b.name);
      const activePill = isActiveBkp
        ? (activeBackupState.modifiedSinceRestore
            ? '<span class="pill-active-bkp base" title="This backup was restored earlier; newer world saves have been written since.">Last Restored</span>'
            : '<span class="pill-active-bkp" title="Your live world save currently matches this restored backup.">Currently Active</span>')
        : '';
      const rowClasses = [];
      if (checked) rowClasses.push('bkp-row-selected');
      if (isActiveBkp) rowClasses.push('bkp-row-active');
      rows.push(`<tr class="${rowClasses.join(' ')}">
        <td><input type="checkbox" class="bkp-chk" ${checked ? 'checked' : ''} onclick="event.stopPropagation(); onBackupRowCheck('${escAttr(b.name)}', this.checked, event)"></td>
        <td class="mono" style="font-size:12px;">${escHtml(b.name)}${activePill}${catPills}</td>
        <td>${pill}</td>
        <td>${b.sizeMB} MB</td>
        <td class="muted" style="font-size:12px;">${escHtml(b.created || '—')}</td>
        <td><div class="btn-row">${btns.join('')}</div></td>
      </tr>`);
    });
  });

  tbody.innerHTML = rows.join('');

  // Set indeterminate states cleanly
  tbody.querySelectorAll('.bkp-grp-chk').forEach(chk => {
    chk.indeterminate = (chk.dataset.indet === '1');
  });
  const mChk = document.getElementById('bkpSelectAllChk');
  if (mChk) {
    const selVis = filtered.filter(b => selectedBackupNames.has(b.name)).length;
    mChk.checked = (selVis === filtered.length && filtered.length > 0);
    mChk.indeterminate = (selVis > 0 && selVis < filtered.length);
  }
  updateBulkActionBar();
}

async function loadBackups() {
  await loadBackupSchedule();
  await loadCloudConfig();
  scanBackupStorage(false);
}
async function uploadLocalBackup(name) {
  toast('Uploading ' + name + ' to cloud...', 'warn');
  const { data } = await api('/api/cloud/backups/upload', 'POST', { profileId: activeProfileIdState, name });
  toast(data.ok ? data.message : (data.error || 'Upload failed.'), data.ok ? 'ok' : 'err');
  loadUnifiedBackups(); refreshCloudProfilesList();
}
async function downloadCloudBackup(name) {
  toast('Downloading ' + name + ' from cloud...', 'warn');
  const { data } = await api('/api/cloud/backups/download', 'POST', { profileId: activeProfileIdState, name });
  toast(data.ok ? data.message : (data.error || 'Download failed.'), data.ok ? 'ok' : 'err');
  loadUnifiedBackups();
}
let activeRestoreModalCb = null;

function openBackupRestoreModal({ title, sourceLabel, inspectData, confirmLabel, onConfirm }) {
  const modal = document.getElementById('bkpRestoreModal');
  if (!modal) return;
  const inc = (inspectData && inspectData.includes) || {};
  document.getElementById('rmTitle').textContent = title || 'Restore Backup';
  document.getElementById('rmSourceLabel').textContent = sourceLabel || '—';
  document.getElementById('rmTargetProfile').textContent = activeProfileIdState || 'current profile';
  const dBadge = document.getElementById('rmDetectBadge');
  if (dBadge) {
    dBadge.textContent = inspectData && inspectData.hasManifest ? 'Manifest v2' : 'Auto-detected';
    dBadge.className = 'bkp-cat-pill ' + (inspectData && inspectData.hasManifest ? 'bkp-cat-save' : 'bkp-cat-game');
  }
  const mpNote = document.getElementById('rmModProfNote');
  if (mpNote) {
    const cnt = parseInt((inspectData && inspectData.modProfileCount) || 0, 10);
    mpNote.textContent = cnt > 0
      ? `Includes ${cnt} custom Mod Profile${cnt === 1 ? '' : 's'} (merged with your existing profiles).`
      : 'Includes global Mod Profiles (merged with your existing profiles if present).';
  }
  const det = (inspectData && inspectData.details) || {};
  const gDet = document.getElementById('rmGameDetails');
  if (gDet) {
    gDet.textContent = det.iniCount > 0 ? `(${det.iniCount} INI file${det.iniCount === 1 ? '' : 's'})` : '';
  }
  const sDet = document.getElementById('rmSaveDetails');
  if (sDet) {
    const sp = [];
    if (det.worldFile) sp.push(`${det.worldFile}${det.worldSizeMB > 0 ? ` (${det.worldSizeMB} MB)` : ''}`);
    if (det.playerProfileCount > 0) sp.push(`${det.playerProfileCount} player${det.playerProfileCount === 1 ? '' : 's'}`);
    if (det.tribeCount > 0) sp.push(`${det.tribeCount} tribe${det.tribeCount === 1 ? '' : 's'}`);
    sDet.textContent = sp.length ? `[${sp.join(' • ')}]` : '';
  }
  const rows = [
    { key: 'managerConfig', chk: 'rmIncMgr', opt: 'rmOptMgr', tag: 'rmTagMgr' },
    { key: 'gameConfig', chk: 'rmIncGame', opt: 'rmOptGame', tag: 'rmTagGame' },
    { key: 'gameSave', chk: 'rmIncSave', opt: 'rmOptSave', tag: 'rmTagSave' }
  ];
  rows.forEach(r => {
    const found = !!inc[r.key];
    const chk = document.getElementById(r.chk);
    const opt = document.getElementById(r.opt);
    const tag = document.getElementById(r.tag);
    if (chk) { chk.disabled = !found; chk.checked = found; }
    if (opt) opt.classList.toggle('disabled', !found);
    if (tag) {
      tag.textContent = found ? 'Detected' : 'Not included in this archive';
      tag.className = 'opt-tag ' + (found ? 'found' : 'missing');
    }
  });
  const safetyChk = document.getElementById('rmCreateSafety');
  if (safetyChk) safetyChk.checked = true;
  const btn = document.getElementById('rmConfirmBtn');
  if (btn) btn.textContent = confirmLabel || 'Restore Selected';
  activeRestoreModalCb = onConfirm || null;
  syncRestoreModalConfirmState();
  modal.classList.add('open');
}

function closeBackupRestoreModal() {
  const modal = document.getElementById('bkpRestoreModal');
  if (modal) modal.classList.remove('open');
  activeRestoreModalCb = null;
}

function syncRestoreModalConfirmState() {
  const btn = document.getElementById('rmConfirmBtn');
  if (!btn) return;
  const any = ['rmIncMgr', 'rmIncGame', 'rmIncSave'].some(id => {
    const el = document.getElementById(id);
    return el && !el.disabled && el.checked;
  });
  btn.disabled = !any;
}

async function confirmBackupRestoreModal() {
  const cb = activeRestoreModalCb;
  const sel = {
    includeManagerConfig: !!(document.getElementById('rmIncMgr') && !document.getElementById('rmIncMgr').disabled && document.getElementById('rmIncMgr').checked),
    includeGameConfig: !!(document.getElementById('rmIncGame') && !document.getElementById('rmIncGame').disabled && document.getElementById('rmIncGame').checked),
    includeGameSave: !!(document.getElementById('rmIncSave') && !document.getElementById('rmIncSave').disabled && document.getElementById('rmIncSave').checked),
    createSafetyBackup: !!(document.getElementById('rmCreateSafety') && document.getElementById('rmCreateSafety').checked)
  };
  if (!sel.includeManagerConfig && !sel.includeGameConfig && !sel.includeGameSave) return;
  closeBackupRestoreModal();
  if (typeof cb === 'function') await cb(sel);
}

async function reloadAllSettingsAfterRestore() {
  if (typeof refreshStatus === 'function') await refreshStatus();
  const fns = [
    typeof loadUnifiedBackups === 'function' ? () => loadUnifiedBackups() : null,
    typeof loadSaveHistory === 'function' ? () => loadSaveHistory() : null,
    typeof loadBackupSchedule === 'function' ? () => loadBackupSchedule() : null,
    typeof loadCloudConfig === 'function' ? () => loadCloudConfig() : null,
    typeof loadConfig === 'function' ? () => loadConfig() : null,
    typeof loadLaunchOptions === 'function' ? () => loadLaunchOptions() : null,
    typeof loadMods === 'function' ? () => loadMods() : null,
    typeof loadNetwork === 'function' ? () => loadNetwork() : null,
    typeof loadPortalSync === 'function' ? () => loadPortalSync() : null,
    typeof loadRemoteControl === 'function' ? () => loadRemoteControl() : null,
    typeof loadAutomation === 'function' ? () => loadAutomation() : null,
    typeof scanBackupStorage === 'function' ? () => scanBackupStorage(false) : null
  ].filter(Boolean);
  await Promise.allSettled(fns.map(fn => fn()));
}

async function restoreCloudBackup(name) {
  showTransferLoading('Inspecting Cloud Backup...', `Downloading & scanning ${name}...`);
  let inspectData = null;
  try {
    const { data } = await api('/api/backups/inspect', 'POST', { source: 'cloud', profileId: activeProfileIdState, name });
    inspectData = data;
  } finally { hideTransferLoading(); }
  if (!inspectData || !inspectData.ok) {
    return toast((inspectData && inspectData.error) || 'Failed to inspect cloud backup.', 'err');
  }
  openBackupRestoreModal({
    title: 'Restore Cloud Backup',
    sourceLabel: name,
    inspectData,
    confirmLabel: 'Restore Selected',
    onConfirm: async (sel) => {
      showTransferLoading('Restoring Cloud Backup...', sel.createSafetyBackup ? `Creating safety backup and applying selected items from ${name}...` : `Applying selected items from ${name}...`);
      try {
        const { data } = await api('/api/cloud/backups/restore', 'POST', {
          profileId: activeProfileIdState,
          name,
          includeManagerConfig: sel.includeManagerConfig,
          includeGameConfig: sel.includeGameConfig,
          includeGameSave: sel.includeGameSave,
          createSafetyBackup: sel.createSafetyBackup
        });
        toast(data.ok ? data.message : (data.error || 'Restore failed.'), data.ok ? 'ok' : 'err');
        if (data.ok) {
          await reloadAllSettingsAfterRestore();
        }
      } finally { hideTransferLoading(); }
    }
  });
}
async function deleteCloudBackup(name) {
  if (!await uiConfirm({ title: 'Delete Cloud Backup', message: 'Delete cloud backup ' + name + '?', confirmText: 'Delete', variant: 'red' })) return;
  const { data } = await api('/api/cloud/backups/delete', 'POST', { profileId: activeProfileIdState, name });
  toast(data.ok ? data.message : (data.error || 'Delete failed.'), data.ok ? 'ok' : 'err');
  loadUnifiedBackups(); refreshCloudProfilesList();
}
async function loadSaveHistory() {
  try {
    const { data } = await api('/api/saves/history');
    if (!data.ok) return;
    const aw = data.activeWorld;
    const ab = data.activeBackup;
    document.getElementById('shActiveWorld').textContent = aw ? `${aw.name} (${aw.sizeMB} MB)` : 'No save yet';
    const baseSub = aw ? `Updated ${aw.updatedAt}` : 'Start server to generate save';
    document.getElementById('shActiveWorldSub').textContent = (ab && ab.name) ? `${baseSub} • Restored from ${ab.name}` : baseSub;
    document.getElementById('shProfiles').textContent = `${data.profilesCount || 0} Player Profiles`;
    document.getElementById('shTribes').textContent = `${data.tribesCount || 0} Tribes`;
    document.getElementById('shZips').textContent = `${data.zipCount || 0} Zip Backup${data.zipCount === 1 ? '' : 's'}`;
    document.getElementById('shLastZip').textContent = data.lastZip ? `Latest: ${data.lastZip.created} (${data.lastZip.sizeMB} MB)` : 'No zip backups yet';
    const b = document.getElementById('dashLastSaveBadge');
    if (data.lastSaveTime) {
      b.style.display = 'inline-flex';
      b.innerHTML = `<span class="dot"></span>Last save: ${data.lastSaveTime}`;
    } else {
      b.style.display = 'none';
    }
    const events = asArr(data.events).filter(ev => ev && ev.type !== 'snapshot');
    const cntEl = document.getElementById('dashSaveHistoryCount');
    if (cntEl) cntEl.textContent = events.length > 0 ? `${events.length} entr${events.length === 1 ? 'y' : 'ies'}` : '';
    const tbody = document.getElementById('saveHistoryBody');
    if (events.length === 0) {
      tbody.innerHTML = '<tr><td colspan="5" class="muted">No backups found yet.</td></tr>';
      return;
    }
    tbody.innerHTML = events.map(ev => {
      const pill = ev.type === 'world_save'
        ? '<span class="nav-pill ok">World Save</span>'
        : '<span class="nav-pill" style="background:rgba(56,189,248,0.16);color:var(--accent);">Zip Backup</span>';
      return `<tr>
        <td class="mono muted" style="font-size:12px;">${ev.time}</td>
        <td>${pill}</td>
        <td class="${ev.type==='world_save'?'':'mono'}" style="font-size:12.5px;">${ev.label}</td>
        <td class="muted" style="font-size:12px;">${ev.detail}</td>
        <td>${ev.type==='zip_backup'?`<div class="btn-row"><button class="btn btn-sm btn-amber" onclick="restoreBackup('zip','${escAttr(ev.label)}')">Restore</button><button class="btn btn-sm" onclick="browseLocalBackup('${escAttr(ev.label)}')" title="Open folder and select this backup file">Browse</button></div>`:''}</td>
      </tr>`;
    }).join('');
  } catch (e) { }
}
async function createBackup(btn = null) {
  toast('Creating backup zip...', 'warn');
  await runWithActionCountdown(btn, 'Backing up', lastServerRunningState, async () => {
    const { data } = await api('/api/backups/create', 'POST');
    if (data.ok) {
      let msg = `${data.message} (${data.sizeMB} MB)`;
      if (data.cloudUpload) {
        msg += data.cloudUpload.ok ? ' + uploaded to cloud!' : (' | Cloud error: ' + data.cloudUpload.error);
      }
      toast(msg, data.cloudUpload && !data.cloudUpload.ok ? 'warn' : 'ok');
      const sWarns = asArr(data.storageWarnings);
      if (sWarns.length > 0) {
        toast(sWarns[0].message, sWarns.some(w => w.level === 'err') ? 'err' : 'warn');
      }
    } else toast(data.error, 'err');
  });
  loadUnifiedBackups(); loadSaveHistory(); scanBackupStorage(false);
}
async function browseLocalBackup(name) {
  const { data } = await api('/api/backups/open-folder', 'POST', { name });
  if (!data || !data.ok) toast((data && data.error) || 'Failed to open backup file location.', 'err');
}
async function deleteBackup(name) { if (!await uiConfirm({ title: 'Delete Local Backup', message: 'Delete backup ' + name + '?', confirmText: 'Delete', variant: 'red' })) return; const { data } = await api('/api/backups/delete', 'POST', { name }); toast(data.ok ? data.message : data.error, data.ok ? 'ok' : 'err'); loadBackups(); }
async function deleteBackupBoth(name) {
  if (!await uiConfirm({ title: 'Delete Local & Cloud Backup', message: `Permanently delete '${name}' from BOTH this PC and Cloud Storage?`, confirmText: 'Delete Both', variant: 'red' })) return;
  const [lRes, cRes] = await Promise.all([
    api('/api/backups/delete', 'POST', { name }),
    api('/api/cloud/backups/delete', 'POST', { profileId: activeProfileIdState, name })
  ]);
  const lOk = !!(lRes && lRes.data && lRes.data.ok);
  const cOk = !!(cRes && cRes.data && cRes.data.ok);
  if (lOk && cOk) {
    toast(`Deleted ${name} from Local & Cloud.`, 'ok');
  } else if (lOk || cOk) {
    const failed = lOk ? `Cloud: ${(cRes?.data?.error || 'failed')}` : `Local: ${(lRes?.data?.error || 'failed')}`;
    toast(`Partially deleted ${name} (${failed}).`, 'warn');
  } else {
    toast(`Failed to delete ${name} from Local & Cloud.`, 'err');
  }
  await loadUnifiedBackups();
  if (typeof loadSaveHistory === 'function') loadSaveHistory();
  if (typeof scanBackupStorage === 'function') scanBackupStorage(false);
}
async function restoreBackup(kind, name) {
  if (kind !== 'zip') {
    if (!await uiConfirm({ title: 'Rollback World Snapshot', message: `Roll back active world save to ${name}?\n\nA safety backup of your current world will be created automatically first. Server must be stopped.`, confirmText: 'Rollback', variant: 'amber' })) return;
    toast('Creating safety backup and rolling back...', 'warn');
    const { data } = await api('/api/backups/restore', 'POST', { kind, name, restoreConfigs: false });
    toast(data.ok ? data.message : data.error, data.ok ? 'ok' : 'err');
    loadUnifiedBackups(); loadSaveHistory();
    return;
  }
  const { data: inspectData } = await api('/api/backups/inspect', 'POST', { source: 'local', profileId: activeProfileIdState, name });
  if (!inspectData || !inspectData.ok) {
    return toast((inspectData && inspectData.error) || 'Failed to inspect backup archive.', 'err');
  }
  openBackupRestoreModal({
    title: 'Restore Local Backup',
    sourceLabel: name,
    inspectData,
    confirmLabel: 'Restore Selected',
    onConfirm: async (sel) => {
      showTransferLoading('Restoring Backup...', sel.createSafetyBackup ? `Creating safety backup and applying selected items from ${name}...` : `Applying selected items from ${name}...`);
      try {
        const { data } = await api('/api/backups/restore', 'POST', {
          kind: 'zip',
          name,
          includeManagerConfig: sel.includeManagerConfig,
          includeGameConfig: sel.includeGameConfig,
          includeGameSave: sel.includeGameSave,
          createSafetyBackup: sel.createSafetyBackup
        });
        toast(data.ok ? data.message : (data.error || 'Restore failed.'), data.ok ? 'ok' : 'err');
        if (data.ok) {
          await reloadAllSettingsAfterRestore();
        }
      } finally { hideTransferLoading(); }
    }
  });
}
async function loadChat() {
  try {
    const { data } = await api('/api/chat');
    if (!data.ok) return;
    document.getElementById('chatStatusLabel').textContent = data.online ? '(Live RCON)' : '(Server offline)';
    const box = document.getElementById('chatBox');
    const msgs = asArr(data.messages);
    if (!msgs.length) { box.textContent = data.online ? 'No chat messages yet.' : 'Start the server to read/send live in-game chat.'; return; }
    box.innerHTML = msgs.map(m => `<div style="margin-bottom:3px;"><span class="muted">[${m.time}]</span> <span style="color:${m.isAdmin?'#38bdf8':'#e2e8f0'};">${String(m.text).replace(/</g,'&lt;')}</span></div>`).join('');
    box.scrollTop = box.scrollHeight;
  } catch (e) { }
}
async function sendChatMsg(mode) {
  const inp = document.getElementById('chatSendInput');
  const msg = inp.value.trim();
  if (!msg) return;
  const { data } = await api('/api/chat/send', 'POST', { message: msg, mode });
  if (data.ok) { inp.value = ''; loadChat(); toast(mode==='broadcast'?'Broadcast sent!':'Chat sent!', 'ok'); }
  else toast(data.error, 'err');
}
async function openBackupsFolder() { await api('/api/backups/open-folder', 'POST'); }

