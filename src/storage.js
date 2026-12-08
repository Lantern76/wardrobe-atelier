import { invoke } from '@tauri-apps/api/core';
import { open, save } from '@tauri-apps/plugin-dialog';
import { openUrl } from '@tauri-apps/plugin-opener';

const IDB_NAME = 'wardrobe_atelier_db';
const IDB_STORE = 'vault';
const IDB_KEY = 'wardrobe_state_v2';
const LEGACY_LS_KEY = 'wardrobe_atelier_v1';

export function isTauriDesktop() {
  return typeof window !== 'undefined' && Boolean(window.__TAURI_INTERNALS__);
}

function openIndexedDb() {
  return new Promise((resolve, reject) => {
    if (typeof indexedDB === 'undefined') {
      reject(new Error('IndexedDB unavailable'));
      return;
    }
    const req = indexedDB.open(IDB_NAME, 1);
    req.onupgradeneeded = () => {
      const db = req.result;
      if (!db.objectStoreNames.contains(IDB_STORE)) {
        db.createObjectStore(IDB_STORE);
      }
    };
    req.onsuccess = () => resolve(req.result);
    req.onerror = () => reject(req.error);
  });
}

async function idbGet(key) {
  const db = await openIndexedDb();
  return new Promise((resolve, reject) => {
    const tx = db.transaction(IDB_STORE, 'readonly');
    const store = tx.objectStore(IDB_STORE);
    const req = store.get(key);
    req.onsuccess = () => resolve(req.result || null);
    req.onerror = () => reject(req.error);
  });
}

async function idbSet(key, value) {
  const db = await openIndexedDb();
  return new Promise((resolve, reject) => {
    const tx = db.transaction(IDB_STORE, 'readwrite');
    const store = tx.objectStore(IDB_STORE);
    const req = store.put(value, key);
    req.onsuccess = () => resolve();
    req.onerror = () => reject(req.error);
  });
}

export async function loadWardrobeData() {
  if (isTauriDesktop()) {
    const raw = await invoke('load_wardrobe_data');
    if (!raw) return null;
    return JSON.parse(raw);
  }

  try {
    const stored = await idbGet(IDB_KEY);
    if (stored) return stored;
  } catch (err) {
    console.warn('IndexedDB read fallback:', err);
  }

  // One-time migration if browser had legacy localStorage data
  try {
    const legacy = localStorage.getItem(LEGACY_LS_KEY);
    if (legacy) {
      const parsed = JSON.parse(legacy);
      await idbSet(IDB_KEY, parsed);
      return parsed;
    }
  } catch (_) {
    // Ignore storage sandbox errors
  }

  return null;
}

export async function saveWardrobeData(payload) {
  if (isTauriDesktop()) {
    const json = JSON.stringify(payload, null, 2);
    await invoke('save_wardrobe_data', { json });
    return;
  }

  await idbSet(IDB_KEY, payload);
}

export async function getVaultLocationLabel() {
  if (isTauriDesktop()) {
    try {
      return await invoke('get_storage_path');
    } catch (_) {
      return '~/Library/Application Support/com.wardrobeatelier.app/wardrobe.json';
    }
  }
  return 'Browser IndexedDB (Local Offline Vault)';
}

export async function revealVaultInFinder() {
  if (!isTauriDesktop()) return false;
  await invoke('reveal_storage_dir');
  return true;
}

export async function exportFile({ defaultFilename, content, mimeType, filterName, extensions }) {
  if (isTauriDesktop()) {
    const targetPath = await save({
      defaultPath: defaultFilename,
      filters: [{ name: filterName, extensions }],
    });
    if (!targetPath) return false;
    await invoke('write_export_file', { path: targetPath, content });
    return true;
  }

  const blob = new Blob([content], { type: mimeType });
  const url = URL.createObjectURL(blob);
  const a = document.createElement('a');
  a.href = url;
  a.download = defaultFilename;
  document.body.appendChild(a);
  a.click();
  a.remove();
  setTimeout(() => URL.revokeObjectURL(url), 600);
  return true;
}

export async function pickAndReadImportFile() {
  if (isTauriDesktop()) {
    const selected = await open({
      multiple: false,
      directory: false,
      filters: [
        { name: 'Wardrobe Backup or CSV', extensions: ['json', 'csv'] },
      ],
    });
    if (!selected) return null;
    const filePath = Array.isArray(selected) ? selected[0] : selected;
    if (!filePath) return null;
    const content = await invoke('read_import_file', { path: filePath });
    return { name: filePath.split(/[\\/]/).pop() || 'backup', content };
  }

  return new Promise((resolve) => {
    const input = document.createElement('input');
    input.type = 'file';
    input.accept = '.json,.csv,application/json,text/csv';
    input.onchange = () => {
      const file = input.files && input.files[0];
      if (!file) {
        resolve(null);
        return;
      }
      const reader = new FileReader();
      reader.onload = (ev) => resolve({ name: file.name, content: String(ev.target.result || '') });
      reader.onerror = () => resolve(null);
      reader.readAsText(file);
    };
    input.click();
  });
}

export async function launchExternalUrl(url) {
  if (!url) return;
  if (isTauriDesktop()) {
    try {
      await openUrl(url);
      return;
    } catch (err) {
      console.warn('Tauri opener fallback:', err);
    }
  }
  window.open(url, '_blank', 'noopener,noreferrer');
}
