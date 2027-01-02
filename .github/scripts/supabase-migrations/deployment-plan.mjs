#!/usr/bin/env node
import fs from 'node:fs';
import process from 'node:process';

const MIGRATIONS_DIR = 'supabase/migrations';
const VERSION_PREFIX = '202603010000';
const BASELINE_COUNT = 12;
const EXPECTED_VERSIONS = Array.from(
  { length: 34 },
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
const V33 = EXPECTED_VERSIONS[32];
const V34 = EXPECTED_VERSIONS[33];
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
  ['33', [V33]],
  ['34', [V34]],
  ['33-34', [V33, V34]],
  ['32-34', [V32, V33, V34]],
  ['31-34', [V31, V32, V33, V34]],
  ['30-34', [V30, V31, V32, V33, V34]],
  ['23-34', [V23, V24, V25, V26, V27, V28, V29, V30, V31, V32, V33, V34]],
  ['32-33', [V32, V33]],
  ['31-33', [V31, V32, V33]],
  ['30-33', [V30, V31, V32, V33]],
  ['31-32', [V31, V32]],
  ['30-32', [V30, V31, V32]],
  ['23-32', [V23, V24, V25, V26, V27, V28, V29, V30, V31, V32]],
  ['23-33', [V23, V24, V25, V26, V27, V28, V29, V30, V31, V32, V33]],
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
    const rawVal = row.remote || row.version;
    if (typeof rawVal === 'string' && rawVal.trim() !== '') {
      const trimmed = rawVal.trim();
      if (remoteSet.has(trimmed)) {
        fail(`Duplicate remote migration versions found: ${trimmed}`);
      }
      remoteSet.add(trimmed);
      remoteVersions.push(trimmed);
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

function commandPlan(statusPath, planPath, range) {
  const { remoteSet, remoteVersions } = parseStatus(statusPath);
  const localFiles = loadLocalMigrations();

  if (!SELECTABLE_RANGES.has(range)) {
    fail(`Range '${range}' is refused.`);
  }

  for (const baselineVersion of BASELINE_VERSIONS) {
    if (!remoteSet.has(baselineVersion)) {
      fail('Baseline migrations 01-12 are not fully recorded.');
    }
  }

  for (const version of remoteVersions) {
    if (!EXPECTED_SET.has(version)) {
      fail(`Unexpected remote migration versions found: ${version}`);
    }
  }

  const selectedVersions = SELECTABLE_RANGES.get(range);
  const firstVersion = selectedVersions[0];
  const firstIndex = EXPECTED_VERSIONS.indexOf(firstVersion);
  if (firstIndex > BASELINE_COUNT) {
    const previousVersion = EXPECTED_VERSIONS[firstIndex - 1];
    const prevSuffix = previousVersion.slice(-2);
    const firstSuffix = firstVersion.slice(-2);
    if (!remoteSet.has(previousVersion) && previousVersion !== V13) {
      fail(`Migration ${previousVersion} must be applied before migration ${firstSuffix}. requires migration ${prevSuffix}`);
    }
  }

  const selected = [];
  for (const version of selectedVersions) {
    if (remoteSet.has(version)) {
      fail(`Refusing to reapply already-applied migration(s): ${version}. Select only pending versions.`);
    }
    selected.push({
      version,
      file: localFiles.get(version),
    });
  }

  const remoteAppliedBefore = remoteVersions.filter((v) => EXPECTED_SET.has(v));
  const pendingBefore = EXPECTED_VERSIONS.filter((v) => !remoteSet.has(v));

  const plan = {
    range,
    remoteAppliedBefore,
    pendingBefore,
    selected,
    skippedOptional13: !remoteSet.has(V13) && firstIndex > 12,
  };

  fs.writeFileSync(planPath, JSON.stringify(plan, null, 2), 'utf8');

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
