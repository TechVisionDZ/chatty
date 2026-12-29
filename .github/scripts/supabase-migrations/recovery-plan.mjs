#!/usr/bin/env node
import fs from 'node:fs';
import process from 'node:process';

const MIGRATIONS_DIR = 'supabase/migrations';
const VERSION_PREFIX = '202603010000';
const BASELINE_COUNT = 12;
const EXPECTED_VERSIONS = Array.from(
  { length: 15 },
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
      // Extra migrations outside the managed 01-15 set are not part of this
      // recovery scope and must not block it.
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
  let data;
  try {
    data = JSON.parse(fs.readFileSync(statusPath, 'utf8'));
  } catch (error) {
    fail(`Cannot read migration status JSON ${statusPath}: ${error.message}`);
  }
  if (!data || !Array.isArray(data.migrations) || data.message !== 'Migrations listed') {
    fail('Unexpected JSON output from supabase migration list.');
  }
  const rows = data.migrations;
  if (
    !rows.every((row) => row && typeof row.local === 'string' && typeof row.remote === 'string')
  ) {
    fail('Unexpected row shape from supabase migration list.');
  }

  const localVersions = [];
  const remoteVersions = [];
  for (const row of rows) {
    if (row.local) {
      if (!EXPECTED_SET.has(row.local)) {
        fail(`Unexpected local version in remote status listing: ${row.local}`);
      }
      localVersions.push(row.local);
    }
    if (row.remote) {
      remoteVersions.push(row.remote);
    }
  }

  const localMissing = EXPECTED_VERSIONS.filter((version) => !localVersions.includes(version));
  if (localMissing.length > 0) {
    fail(`Local migration versions missing from status listing: ${localMissing.join(', ')}`);
  }
  if (new Set(localVersions).size !== localVersions.length) {
    fail('Duplicate local migration versions in remote status listing.');
  }
  if (new Set(remoteVersions).size !== remoteVersions.length) {
    fail('Duplicate remote migration versions in migration history.');
  }

  const remoteSet = new Set(remoteVersions);
  const unexpectedRemote = remoteVersions.filter((version) => !EXPECTED_SET.has(version));
  if (unexpectedRemote.length > 0) {
    fail(`Unexpected remote migration versions found: ${unexpectedRemote.sort().join(', ')}`);
  }
  const missingBaseline = BASELINE_VERSIONS.filter((version) => !remoteSet.has(version));
  if (missingBaseline.length > 0) {
    fail(
      `Baseline migrations 01-12 are not fully recorded remotely: ${missingBaseline.join(', ')}. ` +
        'Stop and inspect production history before recovery.',
    );
  }

  return { remoteVersions, remoteSet };
}

function readPlan(planPath) {
  let plan;
  try {
    plan = JSON.parse(fs.readFileSync(planPath, 'utf8'));
  } catch (error) {
    fail(`Cannot read recovery plan ${planPath}: ${error.message}`);
  }
  if (
    !plan ||
    plan.version !== V14 ||
    !Array.isArray(plan.remoteAppliedBefore) ||
    !Array.isArray(plan.expectedAfter) ||
    plan.expectedAfter.length !== plan.remoteAppliedBefore.length + 1 ||
    !plan.expectedAfter.includes(V14) ||
    plan.expectedAfter.includes(V15)
  ) {
    fail('Invalid recovery plan.');
  }
  return plan;
}

function commandPrecheck(statusPath, planPath) {
  loadLocalMigrations();
  const { remoteSet } = parseStatus(statusPath);

  if (remoteSet.has(V14)) {
    fail(
      `Migration 14 (${V14}) is already recorded remotely. Recovery must not run again. ` +
        'If migration 15 is still pending, run the normal deployment workflow with migration_range=15.',
    );
  }
  if (remoteSet.has(V15)) {
    fail(
      `Migration 15 (${V15}) is already recorded remotely without migration 14. ` +
        'Stop and inspect the migration history manually.',
    );
  }

  const remoteAppliedBefore = EXPECTED_VERSIONS.filter((version) => remoteSet.has(version));
  const expectedAfter = [...remoteAppliedBefore, V14].sort();
  const plan = {
    version: V14,
    remoteAppliedBefore,
    expectedAfter,
    optional13Applied: remoteSet.has(V13),
    pendingBefore: EXPECTED_VERSIONS.filter((version) => !remoteSet.has(version)),
  };
  fs.writeFileSync(planPath, `${JSON.stringify(plan, null, 2)}\n`);

  console.log('Recovery pre-check passed.');
  console.log(`Remote applied before recovery: ${remoteAppliedBefore.join(', ') || '(none)'}`);
  console.log(`Migration 14 (${V14}) is not recorded remotely.`);
  console.log(`Migration 15 (${V15}) is not recorded remotely.`);
  console.log(`Optional migration 13 recorded: ${plan.optional13Applied ? 'yes' : 'no'}`);
  console.log(`Expected remote history after recovery: ${expectedAfter.join(', ')}`);
}

function commandPostcheck(statusPath, planPath) {
  const plan = readPlan(planPath);
  const { remoteSet } = parseStatus(statusPath);

  if (!remoteSet.has(V14)) {
    fail(`Migration 14 (${V14}) was not recorded remotely after recovery.`);
  }
  if (remoteSet.has(V15)) {
    fail(`Migration 15 (${V15}) is recorded remotely after recovery, but it must remain pending.`);
  }

  const expectedAfter = new Set(plan.expectedAfter);
  const unexpectedAfter = [...remoteSet].filter((version) => !expectedAfter.has(version)).sort();
  const missingAfter = [...expectedAfter].filter((version) => !remoteSet.has(version)).sort();
  if (unexpectedAfter.length > 0) {
    fail(`Unexpected remote migration versions after recovery: ${unexpectedAfter.join(', ')}`);
  }
  if (missingAfter.length > 0) {
    fail(
      `Expected remote migration versions are missing after recovery: ${missingAfter.join(', ')}`,
    );
  }

  const remainingPending = EXPECTED_VERSIONS.filter((version) => !remoteSet.has(version));
  console.log('Recovery post-check passed.');
  console.log(`Migration 14 (${V14}) is recorded remotely.`);
  console.log(`Migration 15 (${V15}) is still pending.`);
  console.log(`Remaining pending versions: ${remainingPending.join(', ') || '(none)'}`);
}

const [command, ...args] = process.argv.slice(2);
if (command === 'precheck') {
  if (args.length !== 2) {
    fail('Usage: recovery-plan.mjs precheck <status-before.json> <recovery-plan.json>');
  }
  commandPrecheck(args[0], args[1]);
} else if (command === 'postcheck') {
  if (args.length !== 2) {
    fail('Usage: recovery-plan.mjs postcheck <status-after.json> <recovery-plan.json>');
  }
  commandPostcheck(args[0], args[1]);
} else {
  fail('Expected command: precheck or postcheck.');
}
