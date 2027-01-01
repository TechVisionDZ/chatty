#!/usr/bin/env node
import fs from 'node:fs';
import process from 'node:process';

const MIGRATIONS_DIR = 'supabase/migrations';
const VERSION_PREFIX = '202603010000';
const BASELINE_COUNT = 12;
const EXPECTED_VERSIONS = Array.from(
  { length: 32 },
  (_, index) => `${VERSION_PREFIX}${String(index + 1).padStart(2, '0')}`,
);
const EXPECTED_SET = new Set(EXPECTED_VERSIONS);
const V13 = EXPECTED_VERSIONS[12];
const V14 = EXPECTED_VERSIONS[13];
const V15 = EXPECTED_VERSIONS[14];
const BASELINE_VERSIONS = EXPECTED_VERSIONS.slice(0, BASELINE_COUNT);

function fail(message) {
  console.error(`ERROR: ${message}`);
  process.exit(1);
}

function loadLocalMigrations() {
  let entries;
  try {
    entries = fs.readdirSync(MIGRATIONS_DIR, { withFileTypes: true });
  } catch (error) {
    fail(`Cannot read ${MIGRATIONS_DIR}: ${error.message}`);
  }

  const byVersion = new Map();
  for (const entry of entries) {
    if (!entry.isFile() || !entry.name.endsWith('.sql')) {
      continue;
    }
    const match = /^(\d{14})_([A-Za-z0-9_]+)\.sql$/.exec(entry.name);
    if (!match) {
      fail(`Unexpected migration filename: ${MIGRATIONS_DIR}/${entry.name}`);
    }
    const version = match[1];
    if (!EXPECTED_SET.has(version)) {
      continue;
    }
    const files = byVersion.get(version) ?? [];
    files.push(entry.name);
    byVersion.set(version, files);
  }

  const localFiles = new Map();
  for (const version of EXPECTED_VERSIONS) {
    const files = byVersion.get(version) ?? [];
    if (files.length === 0) {
      fail(`Missing local migration file for version ${version}.`);
    }
    if (files.length > 1) {
      fail(`Duplicate local migration files for version ${version}: ${files.join(', ')}`);
    }
    localFiles.set(version, `${MIGRATIONS_DIR}/${files[0]}`);
  }
  return localFiles;
}

function parseStatus(statusPath) {
  let raw;
  try {
    raw = fs.readFileSync(statusPath, 'utf8');
  } catch (error) {
    fail(`Cannot read status file ${statusPath}: ${error.message}`);
  }

  let data;
  try {
    data = JSON.parse(raw);
  } catch (error) {
    fail(`Invalid JSON in status file ${statusPath}: ${error.message}`);
  }

  const rows = data.migrations ?? data;
  if (!Array.isArray(rows)) {
    fail('Status JSON must contain a migrations array.');
  }

  const remoteVersions = [];
  const remoteSet = new Set();
  for (const row of rows) {
    const version = row.remote ?? row.version;
    if (typeof version === 'string' && version.trim() !== '') {
      const trimmed = version.trim();
      if (!remoteSet.has(trimmed)) {
        remoteSet.add(trimmed);
        remoteVersions.push(trimmed);
      }
    }
  }
  return { remoteVersions, remoteSet };
}

function readPlan(planPath) {
  let raw;
  try {
    raw = fs.readFileSync(planPath, 'utf8');
  } catch (error) {
    fail(`Cannot read plan file ${planPath}: ${error.message}`);
  }
  try {
    return JSON.parse(raw);
  } catch (error) {
    fail(`Invalid JSON in plan file ${planPath}: ${error.message}`);
  }
}

function appendSummary(lines) {
  const summaryPath = process.env.GITHUB_STEP_SUMMARY;
  if (!summaryPath) {
    return;
  }
  try {
    fs.appendFileSync(summaryPath, lines.join('\n') + '\n', 'utf8');
  } catch {
    // Best effort.
  }
}

function commandPrecheck(statusPath, planPath) {
  const { remoteSet, remoteVersions } = parseStatus(statusPath);
  const localFiles = loadLocalMigrations();

  for (const baselineVersion of BASELINE_VERSIONS) {
    if (!remoteSet.has(baselineVersion)) {
      fail('Baseline migrations 01-12 are not fully recorded.');
    }
  }

  if (remoteSet.has(V14)) {
    fail(`Migration 14 (${V14}) is already recorded remotely.`);
  }

  if (remoteSet.has(V15)) {
    fail(`Migration 15 (${V15}) is already recorded remotely.`);
  }

  const unexpected = remoteVersions.filter(
    (version) => !BASELINE_VERSIONS.includes(version) && version !== V13,
  );
  if (unexpected.length > 0) {
    fail(`Unexpected remote migration versions found: ${unexpected.join(', ')}`);
  }

  const optional13Applied = remoteSet.has(V13);
  const expectedAfter = [...BASELINE_VERSIONS];
  if (optional13Applied) {
    expectedAfter.push(V13);
  }
  expectedAfter.push(V14);

  const plan = {
    version: V14,
    optional13Applied,
    remoteAppliedBefore: remoteVersions.filter((v) => EXPECTED_SET.has(v)),
    expectedAfter,
    localFile: localFiles.get(V14),
  };

  fs.writeFileSync(planPath, JSON.stringify(plan, null, 2), 'utf8');
  console.log(`Migration 14 (${V14}) is not recorded remotely.`);
  console.log(`Migration 15 (${V15}) is not recorded remotely.`);

  const summary = [
    '### Supabase migration recovery precheck',
    '',
    `- Status: **SUCCESS**`,
    `- Baseline migrations 01-12 verified on remote.`,
    `- Migration 14 (\`${V14}\`) is pending recovery.`,
    `- Optional migration 13 (\`${V13}\`) applied: \`${optional13Applied ? 'yes' : 'no'}\``,
  ];
  appendSummary(summary);
}

function commandPostcheck(statusPath, planPath) {
  const { remoteSet, remoteVersions } = parseStatus(statusPath);
  const plan = readPlan(planPath);

  for (const baselineVersion of BASELINE_VERSIONS) {
    if (!remoteSet.has(baselineVersion)) {
      fail('Baseline migrations 01-12 are not fully recorded.');
    }
  }

  if (!remoteSet.has(plan.version)) {
    fail(`Migration 14 (${V14}) was not recorded remotely.`);
  }

  if (remoteSet.has(V15)) {
    fail(`Migration 15 (${V15}) must remain pending.`);
  }

  if (plan.optional13Applied && !remoteSet.has(V13)) {
    fail(`Previously recorded optional migration 13 (${V13}) is now missing.`);
  }

  if (!plan.optional13Applied && remoteSet.has(V13)) {
    fail('Unexpected remote migration versions after recovery.');
  }

  const allowed = new Set([...BASELINE_VERSIONS, plan.version]);
  if (plan.optional13Applied) {
    allowed.add(V13);
  }

  const unexpected = remoteVersions.filter((version) => !allowed.has(version));
  if (unexpected.length > 0) {
    fail('Unexpected remote migration versions after recovery.');
  }

  console.log(`Migration 15 (${V15}) is still pending.`);
  console.log(`Recovery postcheck passed. Version ${plan.version} is recorded and history is consistent.`);
  const summary = [
    '### Supabase migration recovery postcheck',
    '',
    `- Status: **SUCCESS**`,
    `- Recovered version \`${plan.version}\` successfully verified in remote history.`,
  ];
  appendSummary(summary);
}

const args = process.argv.slice(2);
const command = args[0];
if (command === 'precheck') {
  if (args.length < 3) {
    fail('Usage: recovery-plan.mjs precheck <status-json> <plan-json>');
  }
  commandPrecheck(args[1], args[2]);
} else if (command === 'postcheck') {
  if (args.length < 3) {
    fail('Usage: recovery-plan.mjs postcheck <status-json> <plan-json>');
  }
  commandPostcheck(args[1], args[2]);
} else {
  fail(`Unknown command: ${command}`);
}
