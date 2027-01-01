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
const V16 = EXPECTED_VERSIONS[15];
const V17 = EXPECTED_VERSIONS[16];
const V18 = EXPECTED_VERSIONS[17];
const V19 = EXPECTED_VERSIONS[18];
const V20 = EXPECTED_VERSIONS[19];
const V21 = EXPECTED_VERSIONS[20];
const V22 = EXPECTED_VERSIONS[21];
const V23 = EXPECTED_VERSIONS[22];
const V24 = EXPECTED_VERSIONS[23];
const V25 = EXPECTED_VERSIONS[24];
const V26 = EXPECTED_VERSIONS[25];
const V27 = EXPECTED_VERSIONS[26];
const V28 = EXPECTED_VERSIONS[27];
const V29 = EXPECTED_VERSIONS[28];
const V30 = EXPECTED_VERSIONS[29];
const V31 = EXPECTED_VERSIONS[30];
const V32 = EXPECTED_VERSIONS[31];
const BASELINE_VERSIONS = EXPECTED_VERSIONS.slice(0, BASELINE_COUNT);

const SELECTABLE_RANGES = new Map([
  ['13', [V13]],
  ['15', [V15]],
  ['16', [V16]],
  ['17', [V17]],
  ['18', [V18]],
  ['19', [V19]],
  ['20', [V20]],
  ['21', [V21]],
  ['22', [V22]],
  ['23', [V23]],
  ['24', [V24]],
  ['25', [V25]],
  ['26', [V26]],
  ['27', [V27]],
  ['28', [V28]],
  ['29', [V29]],
  ['30', [V30]],
  ['31', [V31]],
  ['32', [V32]],
  ['31-32', [V31, V32]],
  ['30-32', [V30, V31, V32]],
  ['23-32', [V23, V24, V25, V26, V27, V28, V29, V30, V31, V32]],
  ['30-31', [V30, V31]],
  ['29-30', [V29, V30]],
  ['23-30', [V23, V24, V25, V26, V27, V28, V29, V30]],
  ['23-31', [V23, V24, V25, V26, V27, V28, V29, V30, V31]],
  ['14-15', [V14, V15]],
  ['13-15', [V13, V14, V15]],
  ['15-16', [V15, V16]],
  ['14-16', [V14, V15, V16]],
  ['13-16', [V13, V14, V15, V16]],
]);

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
        'Run the dedicated Sync Supabase Migration History workflow first.',
    );
  }

  return { remoteVersions, remoteSet };
}

function appendSummary(markdownLines) {
  const summaryPath = process.env.GITHUB_STEP_SUMMARY;
  if (!summaryPath) {
    return;
  }
  fs.appendFileSync(summaryPath, `${markdownLines.join('\n')}\n`);
}

function readPlan(planPath) {
  let plan;
  try {
    plan = JSON.parse(fs.readFileSync(planPath, 'utf8'));
  } catch (error) {
    fail(`Cannot read deployment plan ${planPath}: ${error.message}`);
  }
  if (!plan || !Array.isArray(plan.selected) || !Array.isArray(plan.remoteAppliedBefore)) {
    fail('Invalid deployment plan.');
  }
  for (const item of plan.selected) {
    if (
      !item ||
      typeof item.version !== 'string' ||
      !EXPECTED_SET.has(item.version) ||
      typeof item.file !== 'string' ||
      !item.file.startsWith(`${MIGRATIONS_DIR}/`) ||
      item.file.includes('\n')
    ) {
      fail('Invalid entry in deployment plan.');
    }
  }
  return plan;
}

function commandPlan(statusPath, planPath, range) {
  if (range === '14') {
    fail(
      `Range '14' is refused because migration 15 (${V15}) is required after migration 14. ` +
        'Select 14-15 to apply both, or select 15 only after 14 is recorded remotely.',
    );
  }
  if (!SELECTABLE_RANGES.has(range)) {
    fail(
      `Invalid migration_range '${range}'. Supported ranges: ${[...SELECTABLE_RANGES.keys()].join(', ')}`,
    );
  }
  const localFiles = loadLocalMigrations();
  const { remoteSet } = parseStatus(statusPath);
  const selectedVersions = SELECTABLE_RANGES.get(range);
  const selected = selectedVersions.map((version) => {
    const file = localFiles.get(version);
    if (!file) {
      fail(`Missing local migration file for selected version ${version}.`);
    }
    return { version, file };
  });

  const alreadyApplied = selected.filter((item) => remoteSet.has(item.version));
  if (alreadyApplied.length > 0) {
    fail(
      `Refusing to reapply already-applied migration(s): ${alreadyApplied
        .map((item) => item.version)
        .join(', ')}. Select only pending versions.`,
    );
  }

  if (selectedVersions.includes(V15) && !remoteSet.has(V14) && !selectedVersions.includes(V14)) {
    fail(`Migration 14 (${V14}) must be applied before migration 15 (${V15}).`);
  }

  if (selectedVersions.includes(V16) && !remoteSet.has(V15) && !selectedVersions.includes(V15)) {
    fail(
      `Migration 16 (${V16}) requires migration 15 (${V15}) to be applied first. Include 15 in the range.`,
    );
  }

  if (selectedVersions.includes(V17) && !remoteSet.has(V16) && !selectedVersions.includes(V16)) {
    fail(`Migration 17 (${V17}) requires migration 16 (${V16}) to be applied first.`);
  }

  if (selectedVersions.includes(V18) && !remoteSet.has(V17) && !selectedVersions.includes(V17)) {
    fail(`Migration 18 (${V18}) requires migration 17 (${V17}) to be applied first.`);
  }

  if (selectedVersions.includes(V20) && !remoteSet.has(V19) && !selectedVersions.includes(V19)) {
    fail(`Migration 20 (${V20}) requires migration 19 (${V19}) to be applied first.`);
  }

  if (selectedVersions.includes(V21) && !remoteSet.has(V20) && !selectedVersions.includes(V20)) {
    fail(`Migration 21 (${V21}) requires migration 20 (${V20}) to be applied first.`);
  }

  if (selectedVersions.includes(V22) && !remoteSet.has(V21) && !selectedVersions.includes(V21)) {
    fail(`Migration 22 (${V22}) requires migration 21 (${V21}) to be applied first.`);
  }

  for (const [previous, current] of [
    [V22, V23],
    [V23, V24],
    [V24, V25],
    [V25, V26],
    [V26, V27],
    [V27, V28],
    [V28, V29],
    [V29, V30],
    [V30, V31],
    [V31, V32],
  ]) {
    if (
      selectedVersions.includes(current) &&
      !remoteSet.has(previous) &&
      !selectedVersions.includes(previous)
    ) {
      fail(
        `Migration ${current.slice(-2)} (${current}) requires migration ${previous.slice(-2)} (${previous}) to be applied first.`,
      );
    }
  }

  const remoteAppliedBefore = EXPECTED_VERSIONS.filter((version) => remoteSet.has(version));
  const pendingBefore = EXPECTED_VERSIONS.filter((version) => !remoteSet.has(version));
  const plan = {
    range,
    selected,
    remoteAppliedBefore,
    pendingBefore,
    skippedOptional13: pendingBefore.includes(V13) && !selectedVersions.includes(V13),
  };
  fs.writeFileSync(planPath, `${JSON.stringify(plan, null, 2)}\n`);

  console.log(`Selected migration range: ${range}`);
  console.log(`Remote applied before deployment: ${remoteAppliedBefore.join(', ') || '(none)'}`);
  console.log(`Pending before deployment: ${pendingBefore.join(', ') || '(none)'}`);
  console.log('Selected migration versions and files (execution order):');
  selected.forEach((item, index) => {
    console.log(`  ${index + 1}. ${item.version}  ${item.file}`);
  });
  if (plan.skippedOptional13) {
    console.log(`Optional migration 13 (${V13}) is pending and is NOT selected.`);
  }

  const summary = [
    '### Supabase migration deployment plan',
    '',
    `- Project: \`${process.env.PROJECT_REF ?? 'unknown'}\``,
    `- Selected range: \`${range}\``,
    '- Execution order:',
    ...selected.map((item, index) => `  ${index + 1}. \`${item.version}\` — \`${item.file}\``),
    `- Optional migration 13 skipped: ${plan.skippedOptional13 ? 'yes' : 'no'}`,
  ];
  appendSummary(summary);
}

function commandList(planPath) {
  const plan = readPlan(planPath);
  const localFiles = loadLocalMigrations();
  if (plan.selected.length === 0) {
    fail('Deployment plan contains no selected migrations.');
  }
  for (const item of plan.selected) {
    const expectedFile = localFiles.get(item.version);
    if (!expectedFile || expectedFile !== item.file) {
      fail(
        `Deployment plan file mismatch for version ${item.version}: expected ${expectedFile}, got ${item.file}`,
      );
    }
    process.stdout.write(`${item.version}\t${item.file}\n`);
  }
}

function commandVerify(statusPath, planPath) {
  const plan = readPlan(planPath);
  const { remoteSet, remoteVersions } = parseStatus(statusPath);
  const localFiles = loadLocalMigrations();
  for (const item of plan.selected) {
    if (localFiles.get(item.version) !== item.file) {
      fail(`Deployment plan entry for ${item.version} does not match the local migration file.`);
    }
  }
  const missing = plan.selected.filter((item) => !remoteSet.has(item.version));
  if (missing.length > 0) {
    fail(
      `Deployment verification failed. The following selected migrations are not recorded as applied remotely: ${missing
        .map((item) => item.version)
        .join(', ')}`,
    );
  }
  const allowed = new Set([
    ...plan.remoteAppliedBefore,
    ...plan.selected.map((item) => item.version),
  ]);
  const unexpected = remoteVersions.filter((version) => !allowed.has(version));
  if (unexpected.length > 0) {
    fail(`Unexpected remote migration versions found: ${unexpected.sort().join(', ')}`);
  }
  console.log('Deployment verification passed successfully.');
  const summary = [
    '### Supabase migration deployment verification',
    '',
    '- Status: **SUCCESS**',
    '- All selected migrations are recorded as applied remotely.',
  ];
  appendSummary(summary);
}

const args = process.argv.slice(2);
const command = args[0];
if (command === 'plan') {
  if (args.length < 4) {
    fail('Usage: deployment-plan.mjs plan <status-json> <plan-json> <range>');
  }
  commandPlan(args[1], args[2], args[3]);
} else if (command === 'list') {
  if (args.length < 2) {
    fail('Usage: deployment-plan.mjs list <plan-json>');
  }
  commandList(args[1]);
} else if (command === 'verify') {
  if (args.length < 3) {
    fail('Usage: deployment-plan.mjs verify <status-json> <plan-json>');
  }
  commandVerify(args[1], args[2]);
} else {
  fail(`Unknown command: ${command}`);
}
