// Shared UI Core Module: themed dialogs, boot progress bar, SVG sparklines, unsaved guard & Ctrl+S

(function () {
  let _dlgResolver = null;
  let _dlgMode = 'confirm';

  function _ensureDialogDom() {
    let backdrop = document.getElementById('uiDialogModal');
    if (backdrop) return backdrop;
    backdrop = document.createElement('div');
    backdrop.id = 'uiDialogModal';
    backdrop.className = 'bkp-modal-backdrop';
    backdrop.innerHTML = `
      <div class="ui-dialog-card" role="dialog" aria-modal="true" aria-labelledby="uiDlgTitle">
        <div style="display:flex; justify-content:space-between; align-items:center; gap:8px;">
          <h3 style="margin:0; font-size:15.5px;" id="uiDlgTitle">Confirm</h3>
          <button type="button" class="btn btn-sm" id="uiDlgCloseBtn" style="padding:2px 8px;">&times;</button>
        </div>
        <div class="ui-dialog-msg" id="uiDlgMsg"></div>
        <input type="text" class="ui-dialog-input" id="uiDlgInput" style="display:none;">
        <div style="display:flex; justify-content:flex-end; gap:8px;">
          <button type="button" class="btn btn-sm" id="uiDlgCancelBtn">Cancel</button>
          <button type="button" class="btn btn-sm btn-primary" id="uiDlgOkBtn">Confirm</button>
        </div>
      </div>`;
    document.body.appendChild(backdrop);

    const close = (val) => {
      backdrop.classList.remove('open');
      const r = _dlgResolver;
      _dlgResolver = null;
      if (r) r(val);
    };

    backdrop.addEventListener('click', (e) => {
      if (e.target === backdrop) close(_dlgMode === 'prompt' ? null : false);
    });
    document.getElementById('uiDlgCloseBtn').addEventListener('click', () => close(_dlgMode === 'prompt' ? null : false));
    document.getElementById('uiDlgCancelBtn').addEventListener('click', () => close(_dlgMode === 'prompt' ? null : false));
    document.getElementById('uiDlgOkBtn').addEventListener('click', () => {
      if (_dlgMode === 'prompt') {
        const val = document.getElementById('uiDlgInput').value;
        close(val);
      } else {
        close(true);
      }
    });
    document.getElementById('uiDlgInput').addEventListener('keydown', (e) => {
      if (e.key === 'Enter') {
        e.preventDefault();
        document.getElementById('uiDlgOkBtn').click();
      } else if (e.key === 'Escape') {
        e.preventDefault();
        close(null);
      }
    });
    document.addEventListener('keydown', (e) => {
      if (e.key === 'Escape' && backdrop.classList.contains('open')) {
        close(_dlgMode === 'prompt' ? null : false);
      }
    });
    return backdrop;
  }

  window.uiConfirm = function uiConfirm(opts) {
    const o = (typeof opts === 'string') ? { message: opts } : (opts || {});
    const backdrop = _ensureDialogDom();
    _dlgMode = 'confirm';
    document.getElementById('uiDlgTitle').textContent = o.title || 'Confirm Action';
    document.getElementById('uiDlgMsg').textContent = o.message || '';
    const inp = document.getElementById('uiDlgInput');
    inp.style.display = 'none';
    const okBtn = document.getElementById('uiDlgOkBtn');
    const cancelBtn = document.getElementById('uiDlgCancelBtn');
    cancelBtn.textContent = o.cancelText || 'Cancel';
    okBtn.textContent = o.confirmText || 'Confirm';
    const variant = o.variant || 'amber';
    okBtn.className = 'btn btn-sm ' + (variant === 'red' ? 'btn-red' : (variant === 'green' ? 'btn-green' : (variant === 'primary' ? 'btn-primary' : 'btn-amber')));
    return new Promise((resolve) => {
      _dlgResolver = resolve;
      backdrop.classList.add('open');
      setTimeout(() => okBtn.focus(), 20);
    });
  };

  window.uiPrompt = function uiPrompt(opts, maybeDefault) {
    const o = (typeof opts === 'string') ? { message: opts, defaultValue: maybeDefault || '' } : (opts || {});
    const backdrop = _ensureDialogDom();
    _dlgMode = 'prompt';
    document.getElementById('uiDlgTitle').textContent = o.title || 'Enter Value';
    document.getElementById('uiDlgMsg').textContent = o.message || '';
    const inp = document.getElementById('uiDlgInput');
    inp.style.display = 'block';
    inp.value = o.defaultValue !== undefined && o.defaultValue !== null ? String(o.defaultValue) : '';
    inp.placeholder = o.placeholder || '';
    const okBtn = document.getElementById('uiDlgOkBtn');
    const cancelBtn = document.getElementById('uiDlgCancelBtn');
    cancelBtn.textContent = o.cancelText || 'Cancel';
    okBtn.textContent = o.confirmText || 'OK';
    okBtn.className = 'btn btn-sm btn-primary';
    return new Promise((resolve) => {
      _dlgResolver = resolve;
      backdrop.classList.add('open');
      setTimeout(() => { inp.focus(); inp.select(); }, 20);
    });
  };

  window.renderBootProgressBar = function renderBootProgressBar(serverObj) {
    const card = document.getElementById('dashBootProgressCard');
    if (!card) return;
    if (!serverObj || serverObj.state !== 'starting' || !serverObj.bootStage) {
      card.style.display = 'none';
      return;
    }
    const bs = serverObj.bootStage;
    const step = Math.min(bs.totalSteps || 5, Math.max(1, parseInt(bs.step, 10) || 1));
    const total = bs.totalSteps || 5;
    const pct = Math.round((step / total) * 100);
    const elSec = Math.max(0, parseInt(bs.elapsedSec, 10) || 0);
    const mm = Math.floor(elSec / 60);
    const ss = String(elSec % 60).padStart(2, '0');

    card.style.display = 'block';
    const lbl = document.getElementById('bootStageLabel');
    const meta = document.getElementById('bootStageMeta');
    const fill = document.getElementById('bootStageFill');
    const stepsEl = document.getElementById('bootStageSteps');
    if (lbl) lbl.textContent = bs.stageLabel || 'Starting server...';
    if (meta) meta.textContent = `Step ${step}/${total} • Elapsed ${mm}m ${ss}s`;
    if (fill) fill.style.width = `${pct}%`;
    if (stepsEl) {
      const names = ['Prepare', 'Init', 'Map Data', 'BattlEye', 'Query'];
      stepsEl.innerHTML = names.map((nm, i) => {
        const idx = i + 1;
        const cls = idx < step ? 'done' : (idx === step ? 'active' : '');
        const prefix = idx < step ? '&#10003; ' : '';
        return `<span class="${cls}">${prefix}${nm}</span>`;
      }).join('');
    }
  };

  function _buildSparkSvg(values, color, fillColor, maxOverride) {
    const w = 240, h = 48, pad = 3;
    if (!values || values.length === 0) {
      return `<svg class="spark-svg" viewBox="0 0 ${w} ${h}" preserveAspectRatio="none"><line x1="0" y1="${h - pad}" x2="${w}" y2="${h - pad}" stroke="rgba(148,163,184,0.22)" stroke-width="1"/></svg>`;
    }
    const maxVal = Math.max(maxOverride || 1, ...values, 1);
    const pts = values.map((v, i) => {
      const x = values.length === 1 ? w / 2 : (i / (values.length - 1)) * w;
      const y = (h - pad) - ((Math.max(0, v) / maxVal) * (h - pad * 2));
      return `${x.toFixed(1)},${y.toFixed(1)}`;
    });
    const linePath = values.length === 1 ? `M0,${pts[0].split(',')[1]} L${w},${pts[0].split(',')[1]}` : `M${pts.join(' L')}`;
    const areaPath = values.length === 1
      ? `M0,${pts[0].split(',')[1]} L${w},${pts[0].split(',')[1]} L${w},${h} L0,${h} Z`
      : `M${pts[0].split(',')[0]},${h} L${pts.join(' L')} L${pts[pts.length - 1].split(',')[0]},${h} Z`;
    return `<svg class="spark-svg" viewBox="0 0 ${w} ${h}" preserveAspectRatio="none">
      <path d="${areaPath}" fill="${fillColor}" />
      <path d="${linePath}" fill="none" stroke="${color}" stroke-width="2" stroke-linejoin="round" stroke-linecap="round" />
    </svg>`;
  }

  window.renderDashboardSparklines = function renderDashboardSparklines(historyArr) {
    const wrap = document.getElementById('dashTelemetryCard');
    if (!wrap) return;
    const arr = Array.isArray(historyArr) ? historyArr : [];
    const rams = arr.map(x => Number(x.ramMB || 0));
    const cpus = arr.map(x => Number(x.cpuPct || 0));
    const players = arr.map(x => Number(x.players || 0));
    const last = arr.length ? arr[arr.length - 1] : { ramMB: 0, cpuPct: 0, players: 0 };

    const spanEl = document.getElementById('telemetrySpanNote');
    if (spanEl) {
      spanEl.textContent = arr.length > 1 ? `${arr.length} samples (~${Math.max(1, Math.round(arr.length * 0.5))} min)` : 'Collecting samples (every 30s)...';
    }
    const rVal = document.getElementById('sparkRamVal');
    const cVal = document.getElementById('sparkCpuVal');
    const pVal = document.getElementById('sparkPlayersVal');
    if (rVal) rVal.textContent = last.ramMB > 0 ? `${(last.ramMB / 1024).toFixed(2)} GB` : '0 MB';
    if (cVal) cVal.textContent = `${Number(last.cpuPct || 0).toFixed(1)}%`;
    if (pVal) pVal.textContent = `${Number(last.players || 0)}`;

    const rBox = document.getElementById('sparkRamSvg');
    const cBox = document.getElementById('sparkCpuSvg');
    const pBox = document.getElementById('sparkPlayersSvg');
    if (rBox) rBox.innerHTML = _buildSparkSvg(rams, '#38bdf8', 'rgba(56,189,248,0.16)', 512);
    if (cBox) cBox.innerHTML = _buildSparkSvg(cpus, '#f59e0b', 'rgba(245,158,11,0.16)', 100);
    if (pBox) pBox.innerHTML = _buildSparkSvg(players, '#22c55e', 'rgba(34,197,94,0.16)', 4);
  };

  window.getCurrentTabDirtyLabel = function getCurrentTabDirtyLabel() {
    const active = document.querySelector('.nav button.active');
    const tab = active ? active.dataset.tab : '';
    if (tab === 'settings' && typeof settingsDirtyState !== 'undefined' && settingsDirtyState && settingsDirtyState.size > 0) {
      return 'Server Settings';
    }
    if (tab === 'mods' && typeof modsDirtyState !== 'undefined' && modsDirtyState) {
      return 'Mods Manager';
    }
    return '';
  };

  window.initUnsavedAndShortcuts = function initUnsavedAndShortcuts() {
    window.addEventListener('beforeunload', (e) => {
      const label = window.getCurrentTabDirtyLabel();
      if (label) {
        e.preventDefault();
        e.returnValue = `You have unsaved changes in ${label}.`;
        return e.returnValue;
      }
    });
    document.addEventListener('keydown', (e) => {
      if ((e.ctrlKey || e.metaKey) && e.key.toLowerCase() === 's') {
        const active = document.querySelector('.nav button.active');
        const tab = active ? active.dataset.tab : '';
        if (tab === 'settings' && typeof saveAllSettings === 'function') {
          e.preventDefault();
          saveAllSettings();
        } else if (tab === 'mods' && typeof saveMods === 'function') {
          e.preventDefault();
          saveMods();
        } else if (tab === 'backups' && typeof saveBackupSchedule === 'function') {
          e.preventDefault();
          saveBackupSchedule();
        }
      }
    });
  };
})();
