// Extracted from manager/index.html (Mods Manager, Collection Importer & Global Mod Profiles)
// --- MODS ---
const ORIGINAL_QOL_MODS = [
  { id: '731604991', name: 'Structures Plus (S+)' },
  { id: '1609138312', name: 'Dino Storage v2' },
  { id: '1404697612', name: 'Awesome SpyGlass!' },
  { id: '1967741708', name: 'Lethals Reusables' },
  { id: '1428596566', name: 'Auto Engrams!' },
  { id: '2859999627', name: 'Player finder' },
  { id: '566885854', name: 'Death Helper' },
  { id: '761535755', name: 'Ultra Stacks' }
];
const QOL_LITE_MODS = [
  { id: '731604991', name: 'Structures Plus (S+)' },
  { id: '1609138312', name: 'Dino Storage v2' },
  { id: '1404697612', name: 'Awesome SpyGlass!' },
  { id: '761535755', name: 'Ultra Stacks' }
];

const SUGGESTED_COLLECTION_ID = '3865157426';

let modsInSyncState = true;
let modsDirtyState = false;
let modsSavedBaseline = null;
let installedVaultModsCache = [];
let modSyncPollTimer = null;
let prevModSyncRunning = false;
let currentMapMod = null; // { id, name, status }
let modCatalogCache = [];
let modProfilesState = { builtin: [], custom: [] };
let fetchedCollectionState = null; // Player Subscribe Collection validation state: { collectionId, title, items }
let importCollectionState = null;  // Admin Collection Importer state: { collectionId, title, items }
let lastCollectionMissingIds = [];
let selectedModIds = new Set();
let lastClickedModId = null;
let modSearchQuery = '';
let draggedModId = null;

function parseMultipleModIds(raw) {
  const text = String(raw || '');
  const found = [];
  const seen = new Set();
  const urlRe = /[?&]id=(\d{6,})/g;
  let m;
  while ((m = urlRe.exec(text)) !== null) {
    if (!seen.has(m[1])) { seen.add(m[1]); found.push(m[1]); }
  }
  const stripped = text.replace(/https?:\/\/\S+/g, ' ');
  const numRe = /\b(\d{6,})\b/g;
  while ((m = numRe.exec(stripped)) !== null) {
    if (!seen.has(m[1])) { seen.add(m[1]); found.push(m[1]); }
  }
  return found;
}

function updateModCollectionButtons(colId) {
  const csb = document.getElementById('modColSteamBtn');
  const cwb = document.getElementById('modColWebBtn');
  const clr = document.getElementById('btnClearModCol');
  const sug = document.getElementById('modColSuggestChip');
  if (colId) {
    if (csb) { csb.href = `steam://url/CommunityFilePage/${colId}`; csb.style.display = 'inline-block'; }
    if (cwb) { cwb.href = `https://steamcommunity.com/sharedfiles/filedetails/?id=${colId}`; cwb.style.display = 'inline-block'; }
    if (clr) clr.style.display = 'inline-block';
    if (sug) sug.style.display = 'none';
  } else {
    if (csb) csb.style.display = 'none';
    if (cwb) cwb.style.display = 'none';
    if (clr) clr.style.display = 'none';
    if (sug) sug.style.display = 'inline-flex';
  }
}

function onModCollectionInputChange() {
  const colId = extractModId((document.getElementById('modCollectionInput') || {}).value);
  updateModCollectionButtons(colId);
  if (fetchedCollectionState && fetchedCollectionState.collectionId !== colId) {
    fetchedCollectionState = null;
    renderCollectionDiffBox();
  }
  modsDirtyState = true;
  updateModSyncUi();
}

function applySuggestedCollection(id) {
  const colId = extractModId(id || SUGGESTED_COLLECTION_ID);
  if (!colId) return;
  document.getElementById('modCollectionInput').value = colId;
  updateModCollectionButtons(colId);
  modsDirtyState = true;
  updateModSyncUi();
  validateAndSavePlayerCollection();
}

function clearModCollection() {
  const inp = document.getElementById('modCollectionInput');
  if (inp) inp.value = '';
  fetchedCollectionState = null;
  lastCollectionMissingIds = [];
  updateModCollectionButtons('');
  renderCollectionDiffBox();
  modsDirtyState = true;
  updateModSyncUi();
  toast('Cleared Player Collection link (click Save Config).', 'warn');
}

function getCollectionDiff(colItems) {
  const items = asArr(colItems);
  const colIds = new Set(items.map(i => i.id));
  const mapId = currentMapMod ? currentMapMod.id : extractModId((document.getElementById('modMapInput') || {}).value);
  const activeIds = new Set(currentMods.filter(m => m.enabled).map(m => m.id));
  if (mapId) activeIds.add(mapId);

  const missingFromServer = items.filter(i => !activeIds.has(i.id));
  const extraOnServer = [];
  if (mapId && !colIds.has(mapId)) extraOnServer.push(mapId);
  currentMods.filter(m => m.enabled && !colIds.has(m.id)).forEach(m => extraOnServer.push(m.id));
  return { missingFromServer, extraOnServer };
}

async function validateAndSavePlayerCollection() {
  const inp = document.getElementById('modCollectionInput');
  const colId = extractModId(inp ? inp.value : '');
  if (!colId) {
    // Empty input -> save cleared collection link directly
    fetchedCollectionState = null;
    lastCollectionMissingIds = [];
    renderCollectionDiffBox();
    await saveMods();
    return;
  }
  if (inp) inp.value = colId;
  updateModCollectionButtons(colId);
  const btn = document.getElementById('btnFetchModCol');
  if (btn) { btn.disabled = true; btn.textContent = 'Validating...'; }
  try {
    const { data } = await api('/api/mods/collection/fetch', 'POST', { collectionId: colId });
    if (!data || !data.ok) {
      fetchedCollectionState = null;
      const box = document.getElementById('modColDiffBox');
      if (box) {
        box.style.display = 'block';
        box.className = 'mod-col-diff err';
        box.innerHTML = `<div style="margin-bottom:6px;">${escHtml((data && data.error) || 'Failed to fetch Steam Collection.')}</div>
          <div class="btn-row">
            <button type="button" class="btn btn-sm btn-amber" onclick="savePlayerCollectionAnyway()">Save Link Anyway</button>
            <button type="button" class="btn btn-sm" onclick="dismissPlayerCollectionDiff()">Cancel</button>
          </div>`;
      }
      return toast((data && data.error) || 'Collection validation failed.', 'err');
    }
    fetchedCollectionState = data;
    asArr(data.items).forEach(it => { if (it.id && it.name) knownMap[it.id] = it.name; });
    const diff = getCollectionDiff(data.items);
    lastCollectionMissingIds = diff.extraOnServer;
    if (diff.missingFromServer.length === 0 && diff.extraOnServer.length === 0) {
      // Perfect match -> direct save!
      await saveMods();
      const box = document.getElementById('modColDiffBox');
      if (box) {
        box.style.display = 'block';
        box.className = 'mod-col-diff ok';
        box.innerHTML = `<strong>&#10003; Verified Match with "${escHtml(data.title)}" (${asArr(data.items).length}/${asArr(data.items).length}) &mdash; saved!</strong>`;
      }
    } else {
      renderCollectionDiffBox(true);
      toast('Collection mismatch detected — review options below before saving.', 'warn');
    }
  } finally {
    if (btn) { btn.disabled = false; btn.textContent = 'Validate & Save'; }
  }
}

function renderCollectionDiffBox(showSavePrompt = false) {
  const box = document.getElementById('modColDiffBox');
  if (!box) return;
  if (!fetchedCollectionState || !fetchedCollectionState.items) {
    box.style.display = 'none';
    box.innerHTML = '';
    return;
  }
  const colItems = asArr(fetchedCollectionState.items);
  const { missingFromServer, extraOnServer } = getCollectionDiff(colItems);
  lastCollectionMissingIds = extraOnServer;

  box.style.display = 'block';
  if (missingFromServer.length === 0 && extraOnServer.length === 0) {
    box.className = 'mod-col-diff ok';
    box.innerHTML = `<strong>&#10003; Matches "${escHtml(fetchedCollectionState.title)}" (${colItems.length}/${colItems.length})</strong>`;
  } else {
    box.className = 'mod-col-diff warn';
    const lines = [];
    if (missingFromServer.length > 0) {
      lines.push(`<div>&bull; <strong>${missingFromServer.length}</strong> mod(s) in this collection are not active on your server.</div>`);
    }
    if (extraOnServer.length > 0) {
      lines.push(`<div>&bull; <strong>${extraOnServer.length}</strong> active server mod(s) are missing from this Steam Collection &mdash; players using this link won&rsquo;t get them.</div>`);
    }
    const btns = [];
    if (missingFromServer.length > 0) {
      btns.push(`<button type="button" class="btn btn-sm btn-green" onclick="addCollectionMissingAndSave()">Add ${missingFromServer.length} Missing &amp; Save Link</button>`);
    }
    if (extraOnServer.length > 0) {
      btns.push(`<button type="button" class="btn btn-sm" onclick="copyMissingFromCollectionIds()">Copy Missing IDs</button>`);
    }
    if (showSavePrompt) {
      btns.push(`<button type="button" class="btn btn-sm btn-amber" onclick="savePlayerCollectionAnyway()">Save Link Anyway</button>`);
      btns.push(`<button type="button" class="btn btn-sm" onclick="dismissPlayerCollectionDiff()">Cancel</button>`);
    } else {
      btns.push(`<button type="button" class="btn btn-sm btn-amber" onclick="savePlayerCollectionAnyway()">Save Link Anyway</button>`);
    }
    box.innerHTML = `<div style="margin-bottom:5px;"><strong>Mismatch with "${escHtml(fetchedCollectionState.title)}" (${colItems.length} in collection):</strong></div>
      <div style="margin-bottom:7px;">${lines.join('')}</div>
      <div class="btn-row">${btns.join('')}</div>`;
  }
}

async function addCollectionMissingAndSave() {
  if (!fetchedCollectionState) return;
  const mapId = currentMapMod ? currentMapMod.id : extractModId((document.getElementById('modMapInput') || {}).value);
  let added = 0, enabledExisting = 0;
  asArr(fetchedCollectionState.items).forEach(it => {
    if (it.id === mapId) return;
    const ex = currentMods.find(m => m.id === it.id);
    if (ex) {
      if (!ex.enabled) { ex.enabled = true; enabledExisting++; }
      if (it.name) ex.name = it.name;
    } else {
      currentMods.push({ id: it.id, name: it.name || ('Workshop Mod ' + it.id), enabled: true, status: it.status || 'missing' });
      added++;
    }
  });
  modsDirtyState = true;
  renderModsTable();
  await saveMods();
  toast(`Added ${added}, re-enabled ${enabledExisting}, and saved Player Collection link!`, 'ok');
}

async function savePlayerCollectionAnyway() {
  await saveMods();
}

function dismissPlayerCollectionDiff() {
  fetchedCollectionState = null;
  lastCollectionMissingIds = [];
  renderCollectionDiffBox();
}

async function copyMissingFromCollectionIds() {
  if (!lastCollectionMissingIds || lastCollectionMissingIds.length === 0) return toast('No missing IDs to copy.', 'warn');
  const txt = lastCollectionMissingIds.join(',');
  try {
    await navigator.clipboard.writeText(txt);
    toast(`Copied ${lastCollectionMissingIds.length} ID(s) missing from Steam Collection.`, 'ok');
  } catch (e) {
    await uiPrompt({ title: 'Copy Missing Mod IDs', message: 'Copy these IDs and add them to your Steam Collection:', defaultValue: txt, confirmText: 'Close' });
  }
}

// --- ADMIN STEAM COLLECTION IMPORTER (SEPARATE FROM PLAYER LINK) ---
function quickFetchImportCollection(id) {
  const inp = document.getElementById('modColImportInput');
  if (inp) inp.value = extractModId(id || SUGGESTED_COLLECTION_ID);
  fetchImportCollection();
}

function clearImportCollection() {
  const inp = document.getElementById('modColImportInput');
  if (inp) inp.value = '';
  importCollectionState = null;
  const box = document.getElementById('modColImportBox');
  if (box) { box.style.display = 'none'; box.innerHTML = ''; }
  const clr = document.getElementById('btnClearColImport');
  if (clr) clr.style.display = 'none';
}

async function fetchImportCollection() {
  const inp = document.getElementById('modColImportInput');
  const colId = extractModId(inp ? inp.value : '');
  if (!colId) return toast('Paste a Steam Collection URL or ID to import.', 'warn');
  if (inp) inp.value = colId;
  const btn = document.getElementById('btnFetchColImport');
  if (btn) { btn.disabled = true; btn.textContent = 'Fetching...'; }
  try {
    const { data } = await api('/api/mods/collection/fetch', 'POST', { collectionId: colId });
    const clr = document.getElementById('btnClearColImport');
    if (clr) clr.style.display = 'inline-block';
    const box = document.getElementById('modColImportBox');
    if (!data || !data.ok) {
      importCollectionState = null;
      if (box) {
        box.style.display = 'block';
        box.className = 'col-import-preview err';
        box.textContent = (data && data.error) || 'Failed to fetch Steam Collection.';
      }
      return toast((data && data.error) || 'Collection fetch failed.', 'err');
    }
    importCollectionState = data;
    asArr(data.items).forEach(it => { if (it.id && it.name) knownMap[it.id] = it.name; });
    renderImportCollectionBox();
    toast(`Fetched "${data.title}" (${asArr(data.items).length} mods) — choose Merge, Overwrite, or New Profile.`, 'ok');
  } finally {
    if (btn) { btn.disabled = false; btn.textContent = 'Fetch'; }
  }
}

function renderImportCollectionBox() {
  const box = document.getElementById('modColImportBox');
  if (!box) return;
  if (!importCollectionState || !importCollectionState.items) {
    box.style.display = 'none';
    box.innerHTML = '';
    return;
  }
  const items = asArr(importCollectionState.items);
  const mapId = currentMapMod ? currentMapMod.id : '';
  const activeSet = new Set(currentMods.filter(m => m.enabled).map(m => m.id));
  if (mapId) activeSet.add(mapId);
  const newCnt = items.filter(i => !activeSet.has(i.id)).length;
  const alreadyCnt = items.length - newCnt;

  box.style.display = 'block';
  box.className = 'col-import-preview';
  box.innerHTML = `<div style="margin-bottom:7px;">
      <strong>${escHtml(importCollectionState.title)}</strong>
      <div class="muted" style="font-size:11.5px; margin-top:2px;">${items.length} mod(s) &bull; ${newCnt} new/inactive &bull; ${alreadyCnt} already active</div>
    </div>
    <div class="btn-row">
      <button type="button" class="btn btn-sm btn-green" onclick="importCollectionMerge()">Merge into Current</button>
      <button type="button" class="btn btn-sm btn-amber" onclick="importCollectionOverwrite()">Overwrite Current</button>
      <button type="button" class="btn btn-sm btn-primary" onclick="importCollectionAsNewProfile()">Create New Profile</button>
    </div>`;
}

function importCollectionMerge() {
  if (!importCollectionState) return;
  const mapId = currentMapMod ? currentMapMod.id : extractModId((document.getElementById('modMapInput') || {}).value);
  let added = 0, enabledExisting = 0;
  asArr(importCollectionState.items).forEach(it => {
    if (it.id === mapId) return;
    const ex = currentMods.find(m => m.id === it.id);
    if (ex) {
      if (!ex.enabled) { ex.enabled = true; enabledExisting++; }
      if (it.name) ex.name = it.name;
    } else {
      currentMods.push({ id: it.id, name: it.name || ('Workshop Mod ' + it.id), enabled: true, status: it.status || 'missing' });
      added++;
    }
  });
  modsDirtyState = true;
  renderModsTable();
  renderImportCollectionBox();
  toast(`Merged "${importCollectionState.title}": added ${added}, re-enabled ${enabledExisting} (click Save Config).`, 'warn');
}

async function importCollectionOverwrite() {
  if (!importCollectionState) return;
  const colItems = asArr(importCollectionState.items);
  if (!await uiConfirm({ title: 'Overwrite Mod List', message: `Replace your current mod list with all ${colItems.length} item(s) from "${importCollectionState.title}"?\n\nYour Player Collection link will NOT be changed. Click Save Config when ready.`, confirmText: 'Overwrite List', variant: 'amber' })) return;
  const curMapId = currentMapMod ? currentMapMod.id : extractModId((document.getElementById('modMapInput') || {}).value);
  const hasCurMap = curMapId && colItems.some(i => i.id === curMapId);
  const knownCaballus = colItems.find(i => i.id === '1679826889');
  let nextMapId = hasCurMap ? curMapId : (knownCaballus ? knownCaballus.id : '');
  currentMapMod = nextMapId ? (colItems.find(i => i.id === nextMapId) || { id: nextMapId, name: knownMap[nextMapId] || ('Workshop Map ' + nextMapId), status: 'missing' }) : null;
  currentMods = colItems
    .filter(i => i.id !== nextMapId)
    .map(i => ({ id: i.id, name: i.name || ('Workshop Mod ' + i.id), enabled: true, status: i.status || 'missing' }));
  selectedModIds.clear();
  modsDirtyState = true;
  renderModsTable();
  renderImportCollectionBox();
  toast(`Overwrote mod list with "${importCollectionState.title}" (${colItems.length} item(s)) — click Save Config.`, 'warn');
}

async function importCollectionAsNewProfile() {
  if (!importCollectionState) return;
  const colItems = asArr(importCollectionState.items);
  const defaultName = String(importCollectionState.title || ('Collection ' + importCollectionState.collectionId)).trim();
  const name = await uiPrompt({ title: 'Create Mod Profile from Collection', message: 'Name for the new global Mod Profile:', defaultValue: defaultName, placeholder: 'Mod profile name...', confirmText: 'Create Profile' });
  if (!name || !name.trim()) return;
  const curMapId = currentMapMod ? currentMapMod.id : '';
  const hasCurMap = curMapId && colItems.some(i => i.id === curMapId);
  const knownCaballus = colItems.find(i => i.id === '1679826889');
  const mapModId = hasCurMap ? curMapId : (knownCaballus ? knownCaballus.id : '');
  const modIds = colItems.filter(i => i.id !== mapModId).map(i => i.id);
  const payload = {
    name: name.trim(),
    description: `Imported from Steam Collection ${importCollectionState.collectionId}`,
    mapModId,
    collectionId: importCollectionState.collectionId,
    mods: modIds,
    disabledMods: []
  };
  const { data } = await api('/api/mods/profiles/save', 'POST', payload);
  if (!data || !data.ok) return toast((data && data.error) || 'Failed to create mod profile.', 'err');
  modProfilesState.custom = asArr(data.custom);
  populateModProfilesSelect(data.profile ? data.profile.id : '');
  toast(`Created global Mod Profile "${name.trim()}" (${colItems.length} mods) — active server unchanged!`, 'ok');
}

// --- MOD PROFILES (GLOBAL) ---
function getAllModProfiles() {
  return [...asArr(modProfilesState.custom), ...asArr(modProfilesState.builtin)];
}

function populateModProfilesSelect(selectId) {
  const sel = document.getElementById(selectId || 'modProfileSelect');
  if (!sel) return;
  const prev = selectId ? '' : sel.value;
  const custom = asArr(modProfilesState.custom);
  const builtin = asArr(modProfilesState.builtin);
  let html = '<option value="">Select a mod profile or preset...</option>';
  if (custom.length > 0) {
    html += '<optgroup label="Your Saved Profiles">';
    custom.forEach(p => {
      html += `<option value="${escAttr(p.id)}">${escHtml(p.name)} (${asArr(p.mods).length} mods)</option>`;
    });
    html += '</optgroup>';
  }
  if (builtin.length > 0) {
    html += '<optgroup label="Built-in Presets">';
    builtin.forEach(p => {
      html += `<option value="${escAttr(p.id)}">${escHtml(p.name)} (${asArr(p.mods).length} mods)</option>`;
    });
    html += '</optgroup>';
  }
  sel.innerHTML = html;
  const target = selectId || prev;
  if (target && getAllModProfiles().some(p => p.id === target)) sel.value = target;
  onModProfileSelectChange();
}

function onModProfileSelectChange() {
  const sel = document.getElementById('modProfileSelect');
  const id = sel ? sel.value : '';
  const prof = getAllModProfiles().find(p => p.id === id) || null;
  const btnLoad = document.getElementById('btnLoadModProfile');
  const btnUpd = document.getElementById('btnUpdateModProfile');
  const btnDel = document.getElementById('btnDeleteModProfile');
  const prev = document.getElementById('modProfilePreviewText');
  if (btnLoad) btnLoad.disabled = !prof;
  if (btnUpd) btnUpd.disabled = (!prof || !!prof.builtin);
  if (btnDel) btnDel.disabled = (!prof || !!prof.builtin);
  if (prev) {
    if (!prof) {
      prev.textContent = 'Save your current modpack to reuse it on any server profile.';
    } else {
      const mCnt = asArr(prof.mods).length;
      const dCnt = asArr(prof.disabledMods).length;
      const mapTxt = prof.mapModId ? ` • Map: ${knownMap[prof.mapModId] || prof.mapModId}` : '';
      prev.textContent = `${prof.description || (mCnt + ' active mods')}${dCnt ? ` • ${dCnt} disabled` : ''}${mapTxt}`;
    }
  }
}

async function loadSelectedModProfile() {
  const id = (document.getElementById('modProfileSelect') || {}).value;
  const prof = getAllModProfiles().find(p => p.id === id);
  if (!prof) return;
  const incMap = !!(document.getElementById('modProfileIncludeMap') || {}).checked;
  const lookupIds = [...asArr(prof.mods), ...asArr(prof.disabledMods)];
  if (incMap && prof.mapModId) lookupIds.push(prof.mapModId);

  let infoMap = {};
  if (lookupIds.length > 0) {
    const { data } = await api('/api/mods/lookup', 'POST', { ids: lookupIds });
    if (data && data.ok) {
      asArr(data.items).forEach(it => { infoMap[it.id] = it; knownMap[it.id] = it.name; });
    }
  }

  if (incMap) {
    if (prof.mapModId) {
      const info = infoMap[prof.mapModId];
      currentMapMod = { id: prof.mapModId, name: (info && info.name) || knownMap[prof.mapModId] || ('Workshop Map ' + prof.mapModId), status: (info && info.status) || 'missing' };
    } else {
      currentMapMod = null;
    }
  }
  const curMapId = currentMapMod ? currentMapMod.id : '';
  const colInp = document.getElementById('modCollectionInput');
  if (prof.collectionId !== undefined && (incMap || prof.collectionId || prof.id === 'builtin-vanilla')) {
    if (colInp) colInp.value = prof.collectionId || '';
    updateModCollectionButtons(prof.collectionId || '');
    fetchedCollectionState = null;
  }

  const nextMods = [];
  asArr(prof.mods).forEach(mid => {
    if (mid === curMapId) return;
    const info = infoMap[mid];
    nextMods.push({ id: mid, name: (info && info.name) || knownMap[mid] || ('Workshop Mod ' + mid), enabled: true, status: (info && info.status) || 'missing' });
  });
  asArr(prof.disabledMods).forEach(mid => {
    if (mid === curMapId || nextMods.some(m => m.id === mid)) return;
    const info = infoMap[mid];
    nextMods.push({ id: mid, name: (info && info.name) || knownMap[mid] || ('Workshop Mod ' + mid), enabled: false, status: (info && info.status) || 'missing' });
  });
  currentMods = nextMods;
  selectedModIds.clear();
  modsDirtyState = true;
  renderModsTable();
  toast(`Loaded "${prof.name}" — click Save Config to apply.`, 'warn');
}

async function saveNewModProfile() {
  const name = await uiPrompt({ title: 'Save New Mod Profile', message: 'Name for this global Mod Profile (reusable across all server profiles):', defaultValue: '', placeholder: 'e.g. PvE QoL Pack', confirmText: 'Save Profile' });
  if (!name || !name.trim()) return;
  const payload = {
    name: name.trim(),
    mapModId: currentMapMod ? currentMapMod.id : '',
    collectionId: extractModId((document.getElementById('modCollectionInput') || {}).value),
    mods: currentMods.filter(m => m.enabled).map(m => m.id),
    disabledMods: currentMods.filter(m => !m.enabled).map(m => m.id)
  };
  const { data } = await api('/api/mods/profiles/save', 'POST', payload);
  if (!data || !data.ok) return toast((data && data.error) || 'Failed to save mod profile.', 'err');
  modProfilesState.custom = asArr(data.custom);
  populateModProfilesSelect(data.profile ? data.profile.id : '');
  toast(data.message, 'ok');
}

async function updateSelectedModProfile() {
  const id = (document.getElementById('modProfileSelect') || {}).value;
  const prof = asArr(modProfilesState.custom).find(p => p.id === id);
  if (!prof) return;
  if (!await uiConfirm({ title: 'Update Mod Profile', message: `Overwrite saved mod profile "${prof.name}" with the current load order?`, confirmText: 'Overwrite', variant: 'amber' })) return;
  const payload = {
    id: prof.id,
    name: prof.name,
    mapModId: currentMapMod ? currentMapMod.id : '',
    collectionId: extractModId((document.getElementById('modCollectionInput') || {}).value),
    mods: currentMods.filter(m => m.enabled).map(m => m.id),
    disabledMods: currentMods.filter(m => !m.enabled).map(m => m.id)
  };
  const { data } = await api('/api/mods/profiles/save', 'POST', payload);
  if (!data || !data.ok) return toast((data && data.error) || 'Failed to update mod profile.', 'err');
  modProfilesState.custom = asArr(data.custom);
  populateModProfilesSelect(prof.id);
  toast(`Updated mod profile "${prof.name}".`, 'ok');
}

async function deleteSelectedModProfile() {
  const id = (document.getElementById('modProfileSelect') || {}).value;
  const prof = asArr(modProfilesState.custom).find(p => p.id === id);
  if (!prof) return;
  if (!await uiConfirm({ title: 'Delete Mod Profile', message: `Delete global mod profile "${prof.name}"?\n\nYour server's active mods will NOT be changed.`, confirmText: 'Delete', variant: 'red' })) return;
  const { data } = await api('/api/mods/profiles/delete', 'POST', { id: prof.id });
  if (!data || !data.ok) return toast((data && data.error) || 'Failed to delete mod profile.', 'err');
  modProfilesState.custom = asArr(data.custom);
  populateModProfilesSelect('');
  toast('Deleted mod profile.', 'ok');
}

function getModsStateSnapshot() {
  return {
    mapModId: currentMapMod ? String(currentMapMod.id || '') : '',
    collectionId: extractModId((document.getElementById('modCollectionInput') || {}).value),
    mods: currentMods.map(m => `${m.id}:${m.enabled ? 1 : 0}`)
  };
}

function getModsUnsavedChangeCount() {
  if (!modsSavedBaseline) return modsDirtyState ? 1 : 0;
  const cur = getModsStateSnapshot();
  let changes = 0;
  if (cur.mapModId !== modsSavedBaseline.mapModId) changes++;
  if (cur.collectionId !== modsSavedBaseline.collectionId) changes++;
  const baseMap = new Map();
  modsSavedBaseline.mods.forEach((s, i) => {
    const [id, en] = s.split(':');
    baseMap.set(id, { en, idx: i });
  });
  const curIds = new Set();
  let orderChanged = false;
  cur.mods.forEach((s, i) => {
    const [id, en] = s.split(':');
    curIds.add(id);
    if (!baseMap.has(id)) {
      changes++;
    } else {
      const b = baseMap.get(id);
      if (b.en !== en) changes++;
      if (b.idx !== i) orderChanged = true;
    }
  });
  baseMap.forEach((_, id) => {
    if (!curIds.has(id)) changes++;
  });
  if (changes === 0 && orderChanged) changes = 1;
  return changes;
}

function renderInstalledModsDropdown() {
  const sel = document.getElementById('installedModDropdown');
  if (!sel) return;
  const mapId = currentMapMod ? String(currentMapMod.id) : '';
  const addedSet = new Set(currentMods.map(m => String(m.id)));
  if (mapId) addedSet.add(mapId);
  const lib = asArr(installedVaultModsCache);
  const availCount = lib.filter(x => !addedSet.has(String(x.id))).length;
  const opts = [`<option value="">+ Installed Mods (${availCount}/${lib.length})...</option>`];
  lib.forEach(item => {
    const id = String(item.id || '');
    const nm = item.name || knownMap[id] || ('Workshop Mod ' + id);
    const already = addedSet.has(id);
    opts.push(`<option value="${escAttr(id)}" ${already ? 'disabled' : ''}>${escHtml(nm)} (${escHtml(id)})${already ? ' — Added' : ''}</option>`);
  });
  sel.innerHTML = opts.join('');
}

function addModFromInstalledDropdown(sel) {
  if (!sel || !sel.value) return;
  const id = String(sel.value).trim();
  sel.value = '';
  const mapId = currentMapMod ? String(currentMapMod.id) : '';
  if (!id || id === mapId || currentMods.some(m => String(m.id) === id)) return;
  const item = asArr(installedVaultModsCache).find(x => String(x.id) === id);
  const name = (item && item.name) || knownMap[id] || ('Workshop Mod ' + id);
  currentMods.push({ id, name, enabled: true, status: 'installed' });
  modsDirtyState = true;
  renderModsTable();
  toast(`Added installed mod "${name}" (0 extra disk space — click Save Config).`, 'ok');
}

function updateModSyncUi() {
  const chg = getModsUnsavedChangeCount();
  modsDirtyState = (chg > 0);
  const pill = document.getElementById('modSyncPill');
  if (pill) {
    if (chg > 0) {
      pill.className = 'badge warn';
      pill.innerHTML = `<span class="dot"></span>${chg} Unsaved Change${chg === 1 ? '' : 's'}`;
    } else if (!modsInSyncState) {
      pill.className = 'badge warn';
      pill.innerHTML = '<span class="dot"></span>Out of Sync';
    } else {
      pill.className = 'badge online';
      pill.innerHTML = '&#10003; Synced';
    }
  }
  const saveBtn = document.getElementById('btnSaveMods');
  if (saveBtn && saveBtn.dataset.busy !== '1') {
    if (chg > 0) {
      saveBtn.className = 'btn btn-amber';
      saveBtn.textContent = `Save Config (${chg} change${chg === 1 ? '' : 's'})`;
    } else {
      saveBtn.className = 'btn btn-primary';
      saveBtn.textContent = 'Save Config';
    }
  }
}

function extractModId(input) { const s = (input || '').trim(); const m = s.match(/[?&]id=(\d+)/); return m ? m[1] : s.replace(/[^\d]/g, ''); }

async function loadMods() {
  const [modsRes, profRes] = await Promise.all([
    api('/api/mods'),
    api('/api/mods/profiles')
  ]);
  if (profRes && profRes.data && profRes.data.ok) {
    modProfilesState = { builtin: asArr(profRes.data.builtin), custom: asArr(profRes.data.custom) };
  }
  const data = modsRes && modsRes.data;
  if (!data || !data.ok) return;
  knownMap = {};
  modCatalogCache = asArr(data.knownCatalog);
  modCatalogCache.forEach(c => { knownMap[c.id] = c.name; });
  currentMapMod = data.mapMod ? { id: data.mapMod.id, name: data.mapMod.name || knownMap[data.mapMod.id] || ('Workshop Map ' + data.mapMod.id), status: data.mapMod.status || 'missing' } : null;
  if (currentMapMod) knownMap[currentMapMod.id] = currentMapMod.name;

  const activeArr = asArr(data.mods).map(m => {
    const nm = m.name || knownMap[m.id] || ('Workshop Mod ' + m.id);
    knownMap[m.id] = nm;
    return { id: m.id, name: nm, enabled: true, status: m.status || 'missing' };
  });
  const disArr = asArr(data.disabledMods).map(m => {
    const nm = m.name || knownMap[m.id] || ('Workshop Mod ' + m.id);
    knownMap[m.id] = nm;
    return { id: m.id, name: nm, enabled: false, status: m.status || 'missing' };
  });
  currentMods = [...activeArr, ...disArr];
  const validIds = new Set(currentMods.map(m => m.id));
  selectedModIds.forEach(id => { if (!validIds.has(id)) selectedModIds.delete(id); });

  const colId = data.collectionId || '';
  const colInp = document.getElementById('modCollectionInput');
  if (colInp) colInp.value = colId;
  updateModCollectionButtons(colId);

  installedVaultModsCache = asArr(data.installedLibrary);
  installedVaultModsCache.forEach(it => { if (it && it.id && it.name) knownMap[it.id] = it.name; });

  const syncRunning = !!data.modSyncRunning;
  const syncBtn = document.getElementById('btnSyncModFiles');
  if (syncBtn) {
    syncBtn.disabled = syncRunning;
    syncBtn.textContent = syncRunning ? 'Syncing Mods...' : 'Install / Update Mods';
  }
  if (prevModSyncRunning && !syncRunning) {
    toast('Mod install / update finished!', 'ok');
  }
  prevModSyncRunning = syncRunning;
  if (syncRunning && !modSyncPollTimer) {
    modSyncPollTimer = setInterval(() => loadMods(), 3000);
  } else if (!syncRunning && modSyncPollTimer) {
    clearInterval(modSyncPollTimer);
    modSyncPollTimer = null;
  }

  if (typeof window.renderModSyncProgressBanners === 'function') {
    window.renderModSyncProgressBanners(data.modSyncProgress, syncRunning);
  }
  modsInSyncState = !!data.inSync;
  modsDirtyState = false;
  modsSavedBaseline = getModsStateSnapshot();
  populateModProfilesSelect();
  renderModsTable();
  if (!syncRunning && typeof window.loadModVault === 'function') {
    window.loadModVault();
  }
}

function renderQuickAddChips() {
  const wrap = document.getElementById('quickAddMods');
  if (!wrap) return;
  const mapId = currentMapMod ? currentMapMod.id : '';
  const avail = modCatalogCache.filter(c => c.id !== mapId && !currentMods.some(m => m.id === c.id));
  wrap.innerHTML = avail.length
    ? avail.map(c => `<span class="chip" onclick="quickAddMod('${escAttr(c.id)}','${escAttr(c.name)}')">+ ${escHtml(c.name)}</span>`).join('')
    : '<span class="muted" style="font-size:12px;">All popular QoL mods are already in your list.</span>';
}

function modStatusPillHtml(status, enabled) {
  if (!enabled) return '<span class="mod-status-pill mod-status-disabled">Disabled</span>';
  if (status === 'installed') return '<span class="mod-status-pill mod-status-installed">Installed</span>';
  if (status === 'outdated') return '<span class="mod-status-pill mod-status-outdated">Update Avail</span>';
  return '<span class="mod-status-pill mod-status-missing">Not Downloaded</span>';
}

function onModSearchChange(val) {
  modSearchQuery = String(val || '').trim().toLowerCase();
  renderModsTable();
}

function onMapModInputApply() {
  const inp = document.getElementById('modMapInput');
  const id = extractModId(inp ? inp.value : '');
  if (!id) {
    currentMapMod = null;
    modsDirtyState = true;
    renderModsTable();
    return;
  }
  api('/api/mods/lookup', 'POST', { ids: [id] }).then(({ data }) => {
    const it = data && data.ok && asArr(data.items)[0];
    currentMapMod = { id, name: (it && it.name) || knownMap[id] || ('Workshop Map ' + id), status: (it && it.status) || 'missing' };
    if (currentMapMod.name) knownMap[id] = currentMapMod.name;
    // Remove duplicate from regular list if promoted to map slot
    currentMods = currentMods.filter(m => m.id !== id);
    modsDirtyState = true;
    renderModsTable();
    toast(`Set map mod to ${currentMapMod.name} (click Save Config).`, 'warn');
  });
}

function clearMapMod() {
  currentMapMod = null;
  modsDirtyState = true;
  renderModsTable();
}

function toggleModEnabled(id, enabled) {
  const m = currentMods.find(x => x.id === id);
  if (!m) return;
  m.enabled = !!enabled;
  modsDirtyState = true;
  renderModsTable();
}

function onModRowCheck(id, checked, ev) {
  const vis = getVisibleMods();
  if (ev && ev.shiftKey && lastClickedModId && lastClickedModId !== id) {
    const ids = vis.map(m => m.id);
    const a = ids.indexOf(lastClickedModId);
    const b = ids.indexOf(id);
    if (a >= 0 && b >= 0) {
      const [lo, hi] = a < b ? [a, b] : [b, a];
      for (let i = lo; i <= hi; i++) {
        if (checked) selectedModIds.add(ids[i]);
        else selectedModIds.delete(ids[i]);
      }
    }
  } else {
    if (checked) selectedModIds.add(id);
    else selectedModIds.delete(id);
  }
  lastClickedModId = id;
  renderModsTable();
}

function getVisibleMods() {
  if (!modSearchQuery) return currentMods;
  return currentMods.filter(m => (`${m.name} ${m.id}`).toLowerCase().includes(modSearchQuery));
}

function toggleSelectAllMods(checked) {
  getVisibleMods().forEach(m => {
    if (checked) selectedModIds.add(m.id);
    else selectedModIds.delete(m.id);
  });
  renderModsTable();
}

function clearModSelection() {
  selectedModIds.clear();
  lastClickedModId = null;
  renderModsTable();
}

function updateModBulkBar() {
  const bar = document.getElementById('modBulkBar');
  if (!bar) return;
  const cnt = selectedModIds.size;
  if (cnt === 0) { bar.classList.remove('open'); return; }
  bar.classList.add('open');
  const lbl = document.getElementById('modBulkCount');
  if (lbl) lbl.textContent = `${cnt} selected`;
}

function bulkToggleMods(enabled) {
  currentMods.forEach(m => { if (selectedModIds.has(m.id)) m.enabled = !!enabled; });
  modsDirtyState = true;
  renderModsTable();
}

async function bulkRemoveMods() {
  const cnt = selectedModIds.size;
  if (!cnt) return;
  if (!await uiConfirm({ title: 'Remove Selected Mods', message: `Remove ${cnt} selected mod(s) from this server? (Click Save Config to apply.)`, confirmText: 'Remove', variant: 'red' })) return;
  currentMods = currentMods.filter(m => !selectedModIds.has(m.id));
  selectedModIds.clear();
  modsDirtyState = true;
  renderModsTable();
}

async function clearAllModsPrompt() {
  if (!currentMapMod && currentMods.length === 0) return;
  if (!await uiConfirm({ title: 'Clear All Mods', message: 'Clear the map mod and ALL mods from this server? (Click Save Config to apply.)', confirmText: 'Clear All', variant: 'red' })) return;
  currentMapMod = null;
  currentMods = [];
  selectedModIds.clear();
  modsDirtyState = true;
  renderModsTable();
  toast('Cleared all mods — click Save Config.', 'warn');
}

function copyActiveModIds() {
  const ids = [];
  if (currentMapMod && currentMapMod.id) ids.push(currentMapMod.id);
  currentMods.filter(m => m.enabled).forEach(m => ids.push(m.id));
  if (!ids.length) return toast('No active mods to copy.', 'warn');
  navigator.clipboard.writeText(ids.join(',')).then(() => toast(`Copied ${ids.length} active mod ID(s)!`, 'ok'));
}

function onModDragStart(id, ev) {
  draggedModId = id;
  if (ev.dataTransfer) { ev.dataTransfer.effectAllowed = 'move'; ev.dataTransfer.setData('text/plain', id); }
}
function onModDragOver(ev) {
  ev.preventDefault();
  if (ev.dataTransfer) ev.dataTransfer.dropEffect = 'move';
  const tr = ev.currentTarget;
  if (tr) tr.classList.add('mod-drag-over');
}
function onModDragLeave(ev) {
  const tr = ev.currentTarget;
  if (tr) tr.classList.remove('mod-drag-over');
}
function onModDrop(targetId, ev) {
  ev.preventDefault();
  const tr = ev.currentTarget;
  if (tr) tr.classList.remove('mod-drag-over');
  if (!draggedModId || draggedModId === targetId) return;
  const fromIdx = currentMods.findIndex(m => m.id === draggedModId);
  const toIdx = currentMods.findIndex(m => m.id === targetId);
  if (fromIdx < 0 || toIdx < 0) return;
  const [moved] = currentMods.splice(fromIdx, 1);
  currentMods.splice(toIdx, 0, moved);
  draggedModId = null;
  modsDirtyState = true;
  renderModsTable();
}

function renderModsTable() {
  const tbody = document.getElementById('modsTableBody');
  updateModSyncUi();
  renderInstalledModsDropdown();
  renderQuickAddChips();
  renderCollectionDiffBox();
  if (importCollectionState) renderImportCollectionBox();

  const activeCount = currentMods.filter(m => m.enabled).length + (currentMapMod ? 1 : 0);
  const disabledCount = currentMods.filter(m => !m.enabled).length;
  const sumEl = document.getElementById('modsSummaryLine');
  if (sumEl) {
    sumEl.textContent = `${activeCount} active mod${activeCount === 1 ? '' : 's'}` + (disabledCount > 0 ? ` • ${disabledCount} disabled` : '') + (currentMapMod ? ' (includes Map Mod)' : ' (Official Map)');
  }

  const rows = [];
  // Pinned Slot #0: Map Mod
  rows.push(`<tr class="mod-row-map">
    <td></td>
    <td class="mono" style="font-size:11.5px; color:var(--accent); font-weight:700;">#0 Map</td>
    <td><span class="mod-status-pill" style="background:rgba(56,189,248,0.16); color:var(--accent);">1st</span></td>
    <td>
      <div style="display:flex; align-items:center; gap:8px; flex-wrap:wrap;">
        <input id="modMapInput" value="${escAttr(currentMapMod ? currentMapMod.id : '')}" placeholder="Official map (or paste Map Mod ID / URL)" onkeydown="if(event.key==='Enter') onMapModInputApply()" style="width:205px; background:#0a0d12; border:1px solid var(--border); border-radius:6px; color:var(--text); padding:4px 8px; font-family:var(--mono); font-size:12px;">
        <span id="modMapLabel" class="muted" style="font-size:12px;">${currentMapMod ? escHtml(currentMapMod.name) : '(Official map)'}</span>
      </div>
    </td>
    <td>${currentMapMod ? modStatusPillHtml(currentMapMod.status, true) : '<span class="muted" style="font-size:11.5px;">&mdash;</span>'}</td>
    <td>
      <div class="btn-row">
        <button type="button" class="btn btn-sm" onclick="onMapModInputApply()">Set</button>
        ${currentMapMod ? `<a class="btn btn-sm btn-green" href="steam://url/CommunityFilePage/${escAttr(currentMapMod.id)}" style="text-decoration:none;">Steam</a><button type="button" class="btn btn-sm btn-red" onclick="clearMapMod()">Clear</button>` : ''}
      </div>
    </td>
  </tr>`);

  const visible = getVisibleMods();
  let activeSlot = 0;
  const activeSlotById = {};
  currentMods.forEach(m => { if (m.enabled) { activeSlot++; activeSlotById[m.id] = activeSlot; } });

  if (visible.length === 0) {
    const emptyMsg = currentMods.length === 0 ? 'No extra mods yet. Paste IDs/URLs above, use Quick-Add, or load a Mod Profile.' : 'No mods match your filter.';
    rows.push(`<tr><td colspan="6" class="muted" style="text-align:center; padding:18px;">${emptyMsg}</td></tr>`);
  } else {
    visible.forEach(m => {
      const idx = currentMods.findIndex(x => x.id === m.id);
      const checked = selectedModIds.has(m.id);
      const slotTxt = m.enabled ? `#${activeSlotById[m.id]}` : '—';
      const rowCls = [m.enabled ? '' : 'mod-row-disabled', checked ? 'mod-row-selected' : ''].filter(Boolean).join(' ');
      rows.push(`<tr class="${rowCls}" draggable="true" ondragstart="onModDragStart('${escAttr(m.id)}', event)" ondragover="onModDragOver(event)" ondragleave="onModDragLeave(event)" ondrop="onModDrop('${escAttr(m.id)}', event)">
        <td><input type="checkbox" class="bkp-chk" ${checked ? 'checked' : ''} onclick="event.stopPropagation(); onModRowCheck('${escAttr(m.id)}', this.checked, event)"></td>
        <td class="mono" style="font-size:12px; white-space:nowrap;"><span class="mod-grip" title="Drag to reorder">&#8942;&#8942;</span>${slotTxt}</td>
        <td>
          <label class="switch-toggle" style="width:38px; height:20px;" title="${m.enabled ? 'Disable mod (keeps ID in list)' : 'Enable mod'}">
            <input type="checkbox" ${m.enabled ? 'checked' : ''} onchange="toggleModEnabled('${escAttr(m.id)}', this.checked)">
            <span class="switch-slider"></span>
          </label>
        </td>
        <td>
          <div><a href="https://steamcommunity.com/sharedfiles/filedetails/?id=${escAttr(m.id)}" target="_blank" rel="noopener" style="font-weight:600;">${escHtml(m.name)}</a></div>
          <div class="mono muted" style="font-size:11px;">${escHtml(m.id)}</div>
        </td>
        <td>${modStatusPillHtml(m.status, m.enabled)}</td>
        <td>
          <div class="btn-row">
            <a class="btn btn-sm btn-green" href="steam://url/CommunityFilePage/${escAttr(m.id)}" title="Open in Steam client" style="text-decoration:none;">Steam</a>
            <button type="button" class="btn btn-sm" onclick="moveMod(${idx},-1)" ${idx === 0 ? 'disabled' : ''} title="Move up">&uarr;</button>
            <button type="button" class="btn btn-sm" onclick="moveMod(${idx},1)" ${idx === currentMods.length - 1 ? 'disabled' : ''} title="Move down">&darr;</button>
            <button type="button" class="btn btn-sm btn-red" onclick="removeMod(${idx})">Remove</button>
          </div>
        </td>
      </tr>`);
    });
  }

  tbody.innerHTML = rows.join('');

  const mChk = document.getElementById('modSelectAllChk');
  if (mChk) {
    const selVis = visible.filter(m => selectedModIds.has(m.id)).length;
    mChk.checked = (visible.length > 0 && selVis === visible.length);
    mChk.indeterminate = (selVis > 0 && selVis < visible.length);
  }
  updateModBulkBar();
}

async function addModFromInput() {
  const inp = document.getElementById('newModInput');
  const raw = inp ? inp.value : '';
  const ids = parseMultipleModIds(raw);
  if (!ids.length) return toast('Enter a valid Mod ID, Steam URL, or comma-separated list.', 'err');
  const mapId = currentMapMod ? currentMapMod.id : '';
  const toAdd = ids.filter(id => id !== mapId && !currentMods.some(m => m.id === id));
  if (!toAdd.length) return toast('All entered mod(s) are already in your list.', 'warn');

  const btn = document.getElementById('btnAddMods');
  if (btn) { btn.disabled = true; btn.textContent = 'Looking up...'; }
  try {
    let infoMap = {};
    const { data } = await api('/api/mods/lookup', 'POST', { ids: toAdd });
    if (data && data.ok) {
      asArr(data.items).forEach(it => { infoMap[it.id] = it; knownMap[it.id] = it.name; });
    }
    toAdd.forEach(id => {
      const it = infoMap[id];
      currentMods.push({ id, name: (it && it.name) || knownMap[id] || ('Workshop Mod ' + id), enabled: true, status: (it && it.status) || 'missing' });
    });
    if (inp) inp.value = '';
    modsDirtyState = true;
    renderModsTable();
    toast(`Added ${toAdd.length} mod(s) — click Save Config.`, 'warn');
  } finally {
    if (btn) { btn.disabled = false; btn.textContent = 'Add Mod(s)'; }
  }
}

function quickAddMod(id, name) {
  if ((currentMapMod && currentMapMod.id === id) || currentMods.some(m => m.id === id)) return;
  currentMods.push({ id, name, enabled: true, status: 'missing' });
  modsDirtyState = true;
  renderModsTable();
  toast('Added ' + name + ' (click Save Config)', 'warn');
}
function moveMod(i, d) { const j = i + d; if (j < 0 || j >= currentMods.length) return; [currentMods[i], currentMods[j]] = [currentMods[j], currentMods[i]]; modsDirtyState = true; renderModsTable(); }
function removeMod(i) { const rm = currentMods[i]; if (rm) selectedModIds.delete(rm.id); currentMods.splice(i, 1); modsDirtyState = true; renderModsTable(); }
async function saveMods(quiet = false) {
  const mapModId = currentMapMod ? currentMapMod.id : extractModId((document.getElementById('modMapInput') || {}).value);
  const collectionId = extractModId((document.getElementById('modCollectionInput') || {}).value);
  const activeIds = currentMods.filter(m => m.enabled).map(m => m.id);
  const disabledIds = currentMods.filter(m => !m.enabled).map(m => m.id);
  const { data } = await api('/api/mods', 'POST', { mapModId, collectionId, mods: activeIds, disabledMods: disabledIds });
  if (!quiet || !data.ok) toast(data.ok ? data.message : data.error, data.ok ? 'ok' : 'err');
  await loadMods(); refreshStatus(); loadPortalSync(); loadSaveHistory(); loadChat();
  return !!(data && data.ok);
}

async function installOrUpdateModsNow() {
  const chg = getModsUnsavedChangeCount();
  if (chg > 0) {
    const saved = await saveMods(true);
    if (!saved) return;
  }
  const btn = document.getElementById('btnSyncModFiles');
  if (btn) { btn.disabled = true; btn.textContent = 'Starting...'; }
  const { data } = await api('/api/mods/sync-files', 'POST', {});
  toast(data && data.ok ? data.message : ((data && data.error) || 'Failed to launch mod sync.'), data && data.ok ? 'ok' : 'err');
  if (data && data.ok) {
    prevModSyncRunning = true;
    await loadMods();
  } else if (btn) {
    btn.disabled = false;
    btn.textContent = 'Install / Update Mods';
  }
}

