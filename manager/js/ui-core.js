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

  let _bootTickTimer = null;
  let _lastBootServerObj = null;

  function _fmtBootDur(sec) {
    const s = Math.max(0, Math.floor(Number(sec) || 0));
    const m = Math.floor(s / 60);
    const r = s % 60;
    return m > 0 ? `${m}m ${String(r).padStart(2, '0')}s` : `${r}s`;
  }

  function _paintBootBar(serverObj) {
    const card = document.getElementById('dashBootProgressCard');
    if (!card) return false;
    if (!serverObj || serverObj.state !== 'starting' || !serverObj.bootStage) {
      card.style.display = 'none';
      return false;
    }
    const bs = serverObj.bootStage;
    const total = bs.totalSteps || 5;
    const step = Math.min(total, Math.max(1, parseInt(bs.step, 10) || 1));
    let elSec = Math.max(0, parseInt(bs.elapsedSec, 10) || 0);
    if (bs.startedAtUtc) {
      const startMs = Date.parse(bs.startedAtUtc);
      if (Number.isFinite(startMs)) {
        elSec = Math.max(elSec, Math.floor((Date.now() - startMs) / 1000));
      }
    }
    const estSec = Number(bs.estimatedBootSec || 0);
    let pct = Math.round((step / total) * 100);
    let etaPart = 'Learning boot time...';
    if (estSec > 0) {
      const avgTxt = _fmtBootDur(estSec);
      if (elSec < estSec) {
        const remTxt = _fmtBootDur(estSec - elSec);
        etaPart = `Est. ~${remTxt} left (avg ${avgTxt})`;
        pct = Math.min(98, Math.max(4, Math.round((elSec / estSec) * 100)));
        if (step >= 5 && pct < 92) pct = 92;
      } else {
        etaPart = `Almost ready (avg ${avgTxt})`;
        pct = 96;
      }
    }

    card.style.display = 'block';
    const lbl = document.getElementById('bootStageLabel');
    const meta = document.getElementById('bootStageMeta');
    const fill = document.getElementById('bootStageFill');
    const stepsEl = document.getElementById('bootStageSteps');
    if (lbl) lbl.textContent = bs.stageLabel || 'Starting server...';
    if (meta) meta.textContent = `Step ${step}/${total} • Elapsed ${_fmtBootDur(elSec)} • ${etaPart}`;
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
    return true;
  }

  window.renderBootProgressBar = function renderBootProgressBar(serverObj) {
    _lastBootServerObj = serverObj;
    const active = _paintBootBar(serverObj);
    if (active && !_bootTickTimer) {
      _bootTickTimer = setInterval(() => {
        if (!_paintBootBar(_lastBootServerObj)) {
          clearInterval(_bootTickTimer);
          _bootTickTimer = null;
        }
      }, 1000);
    } else if (!active && _bootTickTimer) {
      clearInterval(_bootTickTimer);
      _bootTickTimer = null;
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

  window.getSettingsDirtyCount = function getSettingsDirtyCountFallback() {
    return 0;
  };

  window.getCurrentTabDirtyLabel = function getCurrentTabDirtyLabel() {
    const active = document.querySelector('.nav button.active');
    const tab = active ? active.dataset.tab : '';
    if (tab === 'settings' && typeof window.getSettingsDirtyCount === 'function' && window.getSettingsDirtyCount() > 0) {
      return `Server Settings (${window.getSettingsDirtyCount()} unsaved)`;
    }
    if (tab === 'mods' && typeof modsDirtyState !== 'undefined' && modsDirtyState) {
      return 'Mods Manager';
    }
    if (tab === 'backups' && typeof window.backupScheduleDirtyCount === 'number' && window.backupScheduleDirtyCount > 0) {
      return `Backup Schedule (${window.backupScheduleDirtyCount} unsaved)`;
    }
    return '';
  };

  window.getAnyUnsavedLabel = function getAnyUnsavedLabel() {
    const parts = [];
    if (typeof window.getSettingsDirtyCount === 'function' && window.getSettingsDirtyCount() > 0) {
      parts.push(`Server Settings (${window.getSettingsDirtyCount()})`);
    }
    if (typeof modsDirtyState !== 'undefined' && modsDirtyState) {
      parts.push('Mods Manager');
    }
    if (typeof window.backupScheduleDirtyCount === 'number' && window.backupScheduleDirtyCount > 0) {
      parts.push(`Backup Schedule (${window.backupScheduleDirtyCount})`);
    }
    return parts.join(', ');
  };

  window.initUnsavedAndShortcuts = function initUnsavedAndShortcuts() {
    window.addEventListener('beforeunload', (e) => {
      const label = window.getAnyUnsavedLabel();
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

  // --- Offline QR Code Encoder (Byte Mode, ECC Level L, Versions 1-8) ---
  // Pure JS, zero external network requests so pairing keys never leave the host PC.
  const _QR_VER = [
    null,
    { size: 21, dataCW: 19, eccCW: 7, align: [] },
    { size: 25, dataCW: 34, eccCW: 10, align: [6, 18] },
    { size: 29, dataCW: 55, eccCW: 15, align: [6, 22] },
    { size: 33, dataCW: 80, eccCW: 20, align: [6, 26] },
    { size: 37, dataCW: 108, eccCW: 26, align: [6, 30] },
    { size: 41, dataCW: 136, eccCW: 18, blocks: 2, align: [6, 34] },
    { size: 45, dataCW: 156, eccCW: 20, blocks: 2, align: [6, 22, 38] },
    { size: 49, dataCW: 194, eccCW: 24, blocks: 2, align: [6, 24, 42] }
  ];
  const _GF_EXP = new Uint8Array(512);
  const _GF_LOG = new Uint8Array(256);
  (function () {
    let x = 1;
    for (let i = 0; i < 255; i++) {
      _GF_EXP[i] = x;
      _GF_LOG[x] = i;
      x <<= 1;
      if (x & 256) x ^= 0x11d;
    }
    for (let i = 255; i < 512; i++) _GF_EXP[i] = _GF_EXP[i - 255];
  })();
  function _gfMul(a, b) { return (a === 0 || b === 0) ? 0 : _GF_EXP[_GF_LOG[a] + _GF_LOG[b]]; }
  function _rsGen(deg) {
    let p = [1];
    for (let i = 0; i < deg; i++) {
      const next = new Array(p.length + 1).fill(0);
      for (let j = 0; j < p.length; j++) {
        next[j] ^= p[j];
        next[j + 1] ^= _gfMul(p[j], _GF_EXP[i]);
      }
      p = next;
    }
    return p;
  }
  function _rsEncode(data, eccLen) {
    const gen = _rsGen(eccLen);
    const out = new Uint8Array(data.length + eccLen);
    out.set(data, 0);
    for (let i = 0; i < data.length; i++) {
      const coef = out[i];
      if (coef !== 0) {
        for (let j = 0; j < gen.length; j++) {
          out[i + j] ^= _gfMul(gen[j], coef);
        }
      }
    }
    return out.slice(data.length);
  }
  function _makeQrMatrix(text) {
    const utf8 = new TextEncoder().encode(String(text || ''));
    let ver = 0;
    for (let v = 1; v < _QR_VER.length; v++) {
      if (utf8.length <= _QR_VER[v].dataCW - 2) { ver = v; break; }
    }
    if (!ver) throw new Error('Text too long for QR (max 192 bytes).');
    const info = _QR_VER[ver];
    const bits = [];
    const pushBits = (val, len) => { for (let i = len - 1; i >= 0; i--) bits.push((val >> i) & 1); };
    pushBits(4, 4); // byte mode
    pushBits(utf8.length, 8); // v1..v9 char count = 8 bits
    for (const b of utf8) pushBits(b, 8);
    const maxBits = info.dataCW * 8;
    const term = Math.min(4, maxBits - bits.length);
    for (let i = 0; i < term; i++) bits.push(0);
    while (bits.length % 8 !== 0) bits.push(0);
    const data = new Uint8Array(info.dataCW);
    for (let i = 0; i < bits.length / 8; i++) {
      let byte = 0;
      for (let j = 0; j < 8; j++) byte = (byte << 1) | bits[i * 8 + j];
      data[i] = byte;
    }
    let padIdx = bits.length / 8;
    let toggle = true;
    while (padIdx < info.dataCW) { data[padIdx++] = toggle ? 0xec : 0x11; toggle = !toggle; }

    // Split into RS blocks (v1-5: 1 block; v6-8: 2 equal blocks)
    const numBlocks = info.blocks || 1;
    const bLen = Math.floor(info.dataCW / numBlocks);
    const blocks = [];
    const eccs = [];
    for (let i = 0; i < numBlocks; i++) {
      const slice = data.slice(i * bLen, (i + 1) * bLen);
      blocks.push(slice);
      eccs.push(_rsEncode(slice, info.eccCW));
    }
    const stream = [];
    for (let i = 0; i < bLen; i++) for (const bl of blocks) stream.push(bl[i]);
    for (let i = 0; i < info.eccCW; i++) for (const ec of eccs) stream.push(ec[i]);
    const streamBits = [];
    for (const b of stream) for (let i = 7; i >= 0; i--) streamBits.push((b >> i) & 1);

    const N = info.size;
    const mat = Array.from({ length: N }, () => new Int8Array(N).fill(-1));
    const isFunc = Array.from({ length: N }, () => new Uint8Array(N));
    const setM = (r, c, val, fn = true) => { if (r >= 0 && r < N && c >= 0 && c < N) { mat[r][c] = val ? 1 : 0; if (fn) isFunc[r][c] = 1; } };
    const drawFinder = (r0, c0) => {
      for (let dr = -1; dr <= 7; dr++) for (let dc = -1; dc <= 7; dc++) {
        const r = r0 + dr, c = c0 + dc;
        if (r < 0 || r >= N || c < 0 || c >= N) continue;
        const on = (dr >= 0 && dr <= 6 && dc >= 0 && dc <= 6) && (dr === 0 || dr === 6 || dc === 0 || dc === 6 || (dr >= 2 && dr <= 4 && dc >= 2 && dc <= 4));
        setM(r, c, on ? 1 : 0, true);
      }
    };
    drawFinder(0, 0);
    drawFinder(0, N - 7);
    drawFinder(N - 7, 0);
    for (let i = 8; i < N - 8; i++) {
      setM(6, i, i % 2 === 0 ? 1 : 0, true);
      setM(i, 6, i % 2 === 0 ? 1 : 0, true);
    }
    setM(N - 8, 8, 1, true); // dark module
    for (const ar of info.align) for (const ac of info.align) {
      if ((ar === 6 && ac === 6) || (ar === 6 && ac === N - 7) || (ar === N - 7 && ac === 6)) continue;
      for (let dr = -2; dr <= 2; dr++) for (let dc = -2; dc <= 2; dc++) {
        const on = (Math.abs(dr) === 2 || Math.abs(dc) === 2 || (dr === 0 && dc === 0));
        setM(ar + dr, ac + dc, on ? 1 : 0, true);
      }
    }
    // Reserve format info cells
    for (let i = 0; i < 9; i++) { if (i !== 6) { isFunc[8][i] = 1; isFunc[i][8] = 1; } }
    for (let i = 0; i < 8; i++) { isFunc[8][N - 1 - i] = 1; if (i < 7) isFunc[N - 1 - i][8] = 1; }
    // Reserve version info for v >= 7
    if (ver >= 7) {
      const vInfo = [0,0,0,0,0,0,0, 0x07c94, 0x085bc][ver];
      for (let i = 0; i < 18; i++) {
        const bit = (vInfo >> i) & 1;
        const a = N - 11 + (i % 3), b = Math.floor(i / 3);
        setM(a, b, bit, true);
        setM(b, a, bit, true);
      }
    }
    // Place data bits (zigzag) + mask 0 ((r+c)%2 === 0)
    let bi = 0;
    let up = true;
    for (let col = N - 1; col >= 1; col -= 2) {
      if (col === 6) col = 5;
      for (let step = 0; step < N; step++) {
        const r = up ? (N - 1 - step) : step;
        for (let k = 0; k < 2; k++) {
          const c = col - k;
          if (!isFunc[r][c]) {
            const bit = bi < streamBits.length ? streamBits[bi++] : 0;
            const masked = ((r + c) % 2 === 0) ? (bit ^ 1) : bit;
            mat[r][c] = masked;
          }
        }
      }
      up = !up;
    }
    // Format info for ECC Level L (01) + mask 0 (000) => precomputed BCH = 0x77c4
    const fmt = 0x77c4;
    for (let i = 0; i < 15; i++) {
      const bit = (fmt >> i) & 1;
      if (i < 6) mat[i][8] = bit;
      else if (i < 8) mat[i + 1][8] = bit;
      else mat[N - 15 + i][8] = bit;
      if (i < 8) mat[8][N - 1 - i] = bit;
      else if (i < 9) mat[8][7] = bit;
      else mat[8][14 - i] = bit;
    }
    return { size: N, mat };
  }

  window.renderQrCanvas = function renderQrCanvas(canvas, text, scale = 5) {
    if (!canvas) return false;
    const qr = _makeQrMatrix(text);
    const pad = 4;
    const px = (qr.size + pad * 2) * scale;
    canvas.width = px;
    canvas.height = px;
    const ctx = canvas.getContext('2d');
    ctx.fillStyle = '#ffffff';
    ctx.fillRect(0, 0, px, px);
    ctx.fillStyle = '#0c0f15';
    for (let r = 0; r < qr.size; r++) {
      for (let c = 0; c < qr.size; c++) {
        if (qr.mat[r][c] === 1) ctx.fillRect((c + pad) * scale, (r + pad) * scale, scale, scale);
      }
    }
    return true;
  };
})();
