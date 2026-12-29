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
// Range '14' alone is not selectable: migration 14 must not bypass pending migration 15.
const SELECTABLE_RANGES = new Map([
  ['13', [V13]],
  ['15', [V15]],
  ['14-15', [V14, V15]],
  ['13-15', [V13, V14, V15]],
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
      // Extra migrations outside the managed 01-15 set are not part of this
      // deployment/recovery scope and must not block it.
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

  if (selectedVersions.includes(V15)) {
    const selected14 = selectedVersions.includes(V14);
    if (!remoteSet.has(V14) && !selected14) {
      fail(
        `Migration 14 (${V14}) must be applied before migration 15 (${V15}). ` +
          'Select 14-15 or apply 14 first.',
      );
    }
  }
  if (selectedVersions.includes(V14) && !remoteSet.has(V15) && !selectedVersions.includes(V15)) {
    fail(
      `Migration 14 (${V14}) cannot be deployed while migration 15 (${V15}) is pending. ` +
        'Select 14-15 to apply both.',
    );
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
  const seen = new Set();
  for (const item of plan.selected) {
    if (seen.has(item.version)) {
      fail(`Duplicate selected migration version ${item.version}.`);
    }
    seen.add(item.version);
    if (localFiles.get(item.version) !== item.file) {
      fail(
        `Selected file for version ${item.version} does not match the local migration file: ${item.file}`,
      );
    }
    console.log(`${item.version}\t${item.file}`);
  }
}

function commandVerify(statusPath, planPath) {
  const plan = readPlan(planPath);
  const localFiles = loadLocalMigrations();
  const { remoteSet } = parseStatus(statusPath);
  const selectedVersions = plan.selected.map((item) => item.version);
  if (selectedVersions.length === 0) {
    fail('Deployment plan contains no selected migrations.');
  }
  if (new Set(selectedVersions).size !== selectedVersions.length) {
    fail('Deployment plan contains duplicate selected migration versions.');
  }
  const sortedSelected = [...selectedVersions].sort();
  if (JSON.stringify(sortedSelected) !== JSON.stringify(selectedVersions)) {
    fail('Deployment plan selected versions are not in ascending order.');
  }
  if (new Set(selectedVersions).size !== selectedVersions.length) {
    fail('Deployment plan selected versions contain duplicates.');
  }
  for (const item of plan.selected) {
    if (item.file !== localFiles.get(item.version)) {
      fail(
        `Deployment plan file for version ${item.version} does not match the local migration file.`,
      );
    }
  }
  if (remoteSet.has(V15) && !remoteSet.has(V14)) {
    fail(
      `Inconsistent remote history: migration 15 (${V15}) is recorded without migration 14 (${V14}).`,
    );
  }

  const missingSelected = selectedVersions.filter((version) => !remoteSet.has(version));
  if (missingSelected.length > 0) {
    fail(`Selected migration versions are not recorded remotely: ${missingSelected.join(', ')}`);
  }

  const expectedAfter = new Set([...plan.remoteAppliedBefore, ...selectedVersions]);
  const unexpectedAfter = [...remoteSet].filter((version) => !expectedAfter.has(version)).sort();
  const missingAfter = [...expectedAfter].filter((version) => !remoteSet.has(version)).sort();
  if (unexpectedAfter.length > 0) {
    fail(`Unexpected remote migration versions after deployment: ${unexpectedAfter.join(', ')}`);
  }
  if (missingAfter.length > 0) {
    fail(
      `Expected remote migration versions are missing after deployment: ${missingAfter.join(', ')}`,
    );
  }
  const alreadyUnexpected = plan.remoteAppliedBefore.filter((version) => !remoteSet.has(version));
  if (alreadyUnexpected.length > 0) {
    fail(
      `Previously applied versions disappeared from remote history: ${alreadyUnexpected.join(', ')}`,
    );
  }

  const remainingPending = EXPECTED_VERSIONS.filter((version) => !remoteSet.has(version));
  console.log('Post-deployment validation passed.');
  console.log(`Selected versions recorded remotely: ${selectedVersions.join(', ')}`);
  console.log(
    `Remote versions now recorded (${remoteSet.size}): ${[...remoteSet].sort().join(', ') || '(none)'}`,
  );
  console.log(`Remaining pending versions: ${remainingPending.join(', ') || '(none)'}`);
  if (remainingPending.some((version) => version === V14 || version === V15)) {
    console.log('NOTE: Required migrations 14 and 15 are not both applied yet.');
  }

  const summary = [
    '### Supabase migration deployment result',
    '',
    `- Selected versions recorded: ${selectedVersions.map((v) => `\`${v}\``).join(', ')}`,
    `- Remote history count: ${remoteSet.size}`,
    `- Remaining pending: ${
      remainingPending.length > 0 ? remainingPending.map((v) => `\`${v}\``).join(', ') : 'none'
    }`,
  ];
  appendSummary(summary);
}

const [command, ...args] = process.argv.slice(2);
if (command === 'plan') {
  if (args.length !== 3) {
    fail('Usage: deployment-plan.mjs plan <status-before.json> <plan.json> <range>');
  }
  commandPlan(args[0], args[1], args[2]);
} else if (command === 'list') {
  if (args.length !== 1) {
    fail('Usage: deployment-plan.mjs list <plan.json>');
  }
  commandList(args[0]);
} else if (command === 'verify') {
  if (args.length !== 2) {
    fail('Usage: deployment-plan.mjs verify <status-after.json> <plan.json>');
  }
  commandVerify(args[0], args[1]);
} else {
  fail('Expected command: plan, list, or verify.');
}
