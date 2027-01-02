import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import { spawnSync } from 'node:child_process';

export const REPO_ROOT = path.resolve(import.meta.dirname, '..', '..', '..', '..');
export const SCRIPT_DIR = path.join(REPO_ROOT, '.github', 'scripts', 'supabase-migrations');
export const PREFIX = '202603010000';

export const ALL_VERSIONS = Array.from(
  { length: 34 },
  (_, index) => `${PREFIX}${String(index + 1).padStart(2, '0')}`,
);
export const BASELINE_VERSIONS = ALL_VERSIONS.slice(0, 12);
export const V13 = ALL_VERSIONS[12];
export const V14 = ALL_VERSIONS[13];
export const V15 = ALL_VERSIONS[14];
export const V16 = ALL_VERSIONS[15];
export const V17 = ALL_VERSIONS[16];
export const V18 = ALL_VERSIONS[17];
export const V22 = ALL_VERSIONS[21];
export const V23 = ALL_VERSIONS[22];
export const V29 = ALL_VERSIONS[28];
export const V30 = ALL_VERSIONS[29];
export const V31 = ALL_VERSIONS[30];
export const V32 = ALL_VERSIONS[31];
export const V33 = ALL_VERSIONS[32];
export const V34 = ALL_VERSIONS[33];

export function makeTempDir() {
  return fs.mkdtempSync(path.join(os.tmpdir(), 'chatty-migration-test-'));
}

export function removeTempDir(dir) {
  fs.rmSync(dir, { recursive: true, force: true });
}

export function statusPayload(remoteVersions, options = {}) {
  const remote = new Set(remoteVersions);
  const rows = ALL_VERSIONS.map((version) => ({
    local: version,
    remote: remote.has(version) ? version : '',
    time: remote.has(version) ? '2026-01-01 00:00:00' : '',
  }));
  if (options.extraRemote) {
    rows.push({ local: '', remote: options.extraRemote, time: '2026-01-01 00:00:00' });
  }
  if (options.duplicateRemote) {
    rows.push({ local: '', remote: options.duplicateRemote, time: '2026-01-01 00:00:00' });
  }
  if (options.missingLocal) {
    const index = rows.findIndex((row) => row.local === options.missingLocal);
    if (index >= 0) {
      rows.splice(index, 1);
    }
  }
  return { migrations: rows, message: 'Migrations listed' };
}

export function writeStatus(dir, name, payload) {
  const file = path.join(dir, name);
  fs.writeFileSync(file, JSON.stringify(payload));
  return file;
}

export function runScript(scriptName, args, cwd = REPO_ROOT) {
  return spawnSync(process.execPath, [path.join(SCRIPT_DIR, scriptName), ...args], {
    cwd,
    encoding: 'utf8',
  });
}
