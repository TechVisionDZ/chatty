import assert from 'node:assert/strict';
import fs from 'node:fs';
import path from 'node:path';
import test from 'node:test';
import { REPO_ROOT, SCRIPT_DIR } from './helpers.mjs';

const RECOVERY_WORKFLOW = path.join(
  REPO_ROOT,
  '.github',
  'workflows',
  'recover-migration-14-history.yml',
);
const DEPLOY_WORKFLOW = path.join(
  REPO_ROOT,
  '.github',
  'workflows',
  'deploy-supabase-migrations.yml',
);

function readWorkflow(file) {
  return fs.readFileSync(file, 'utf8');
}

function stripSqlCommentsAndStrings(sql) {
  let result = '';
  let i = 0;
  while (i < sql.length) {
    const char = sql[i];
    const next = sql[i + 1];
    if (char === '-' && next === '-') {
      while (i < sql.length && sql[i] !== '\n') {
        i += 1;
      }
      continue;
    }
    if (char === '/' && next === '*') {
      i += 2;
      while (i < sql.length && !(sql[i] === '*' && sql[i + 1] === '/')) {
        i += 1;
      }
      i += 2;
      continue;
    }
    if (char === "'") {
      i += 1;
      while (i < sql.length) {
        if (sql[i] === "'" && sql[i + 1] === "'") {
          i += 2;
          continue;
        }
        if (sql[i] === "'") {
          i += 1;
          break;
        }
        i += 1;
      }
      result += ' ';
      continue;
    }
    result += char;
    i += 1;
  }
  return result;
}

const verifyFiles = [
  'verify_13.sql',
  'verify_14.sql',
  'verify_15.sql',
  'verify_history.sql',
  'verify_15_not_applied.sql',
  'verify_22.sql',
  'verify_23.sql',
  'verify_24.sql',
  'verify_25.sql',
  'verify_26.sql',
  'verify_27.sql',
  'verify_28.sql',
  'verify_29.sql',
  'verify_30.sql',
  'verify_31.sql',
  'verify_32.sql',
  'verify_33.sql',
  'verify_34.sql',
];

test('all verification SQL files are SELECT-only and read-only compatible', () => {
  for (const name of verifyFiles) {
    const raw = fs.readFileSync(path.join(SCRIPT_DIR, name), 'utf8');
    const stripped = stripSqlCommentsAndStrings(raw);
    const statements = stripped
      .split(';')
      .map((statement) => statement.trim())
      .filter(Boolean);
    assert.ok(statements.length >= 1, `${name} must contain a statement`);
    for (const statement of statements) {
      assert.match(
        statement,
        /^(WITH|SELECT)\b/i,
        `${name} must use only SELECT-compatible statements`,
      );
    }
    assert.doesNotMatch(
      stripped,
      /\b(DO|BEGIN|COMMIT|ROLLBACK|INSERT|UPDATE|DELETE|CREATE|ALTER|DROP|TRUNCATE|COPY|CALL|PERFORM|GRANT|REVOKE|VACUUM|ANALYZE|SET|RESET)\b/i,
      `${name} must not contain non-SELECT statements`,
    );
  }
});

test('verification SQL files return exact success and clear failure markers', () => {
  const expectedMarkers = {
    'verify_13.sql': ['CHATTY_DEPLOY_VERIFY_13_OK', 'CHATTY_DEPLOY_VERIFY_13_FAILED'],
    'verify_14.sql': ['CHATTY_DEPLOY_VERIFY_14_OK', 'CHATTY_DEPLOY_VERIFY_14_FAILED'],
    'verify_15.sql': ['CHATTY_DEPLOY_VERIFY_15_OK', 'CHATTY_DEPLOY_VERIFY_15_FAILED'],
    'verify_history.sql': [
      'CHATTY_DEPLOY_HISTORY_OK___VERSION__',
      'CHATTY_DEPLOY_HISTORY_FAILED___VERSION__',
    ],
    'verify_15_not_applied.sql': [
      'CHATTY_RECOVERY_15_ABSENT_OK',
      'CHATTY_RECOVERY_15_ABSENT_FAILED',
    ],
    'verify_22.sql': ['CHATTY_DEPLOY_VERIFY_22_OK', 'CHATTY_DEPLOY_VERIFY_22_FAILED'],
    'verify_23.sql': ['CHATTY_DEPLOY_VERIFY_23_OK', 'CHATTY_DEPLOY_VERIFY_23_FAILED'],
    'verify_24.sql': ['CHATTY_DEPLOY_VERIFY_24_OK', 'CHATTY_DEPLOY_VERIFY_24_FAILED'],
    'verify_25.sql': ['CHATTY_DEPLOY_VERIFY_25_OK', 'CHATTY_DEPLOY_VERIFY_25_FAILED'],
    'verify_26.sql': ['CHATTY_DEPLOY_VERIFY_26_OK', 'CHATTY_DEPLOY_VERIFY_26_FAILED'],
    'verify_27.sql': ['CHATTY_DEPLOY_VERIFY_27_OK', 'CHATTY_DEPLOY_VERIFY_27_FAILED'],
    'verify_28.sql': ['CHATTY_DEPLOY_VERIFY_28_OK', 'CHATTY_DEPLOY_VERIFY_28_FAILED'],
    'verify_29.sql': ['CHATTY_DEPLOY_VERIFY_29_OK', 'CHATTY_DEPLOY_VERIFY_29_FAILED'],
    'verify_30.sql': ['CHATTY_DEPLOY_VERIFY_30_OK', 'CHATTY_DEPLOY_VERIFY_30_FAILED'],
    'verify_31.sql': ['CHATTY_DEPLOY_VERIFY_31_OK', 'CHATTY_DEPLOY_VERIFY_31_FAILED'],
    'verify_32.sql': ['CHATTY_DEPLOY_VERIFY_32_OK', 'CHATTY_DEPLOY_VERIFY_32_FAILED'],
    'verify_33.sql': ['CHATTY_DEPLOY_VERIFY_33_OK', 'CHATTY_DEPLOY_VERIFY_33_FAILED'],
    'verify_34.sql': ['CHATTY_DEPLOY_VERIFY_34_OK', 'CHATTY_DEPLOY_VERIFY_34_FAILED'],
  };
  for (const [name, markers] of Object.entries(expectedMarkers)) {
    const raw = fs.readFileSync(path.join(SCRIPT_DIR, name), 'utf8');
    for (const marker of markers) {
      assert.ok(raw.includes(marker), `${name} must include ${marker}`);
    }
  }
  assert.ok(
    fs.readFileSync(path.join(SCRIPT_DIR, 'verify_history.sql'), 'utf8').includes('__VERSION__'),
  );
});

test('deployment workflow keeps main branch, confirmation, and pinned project guards', () => {
  const workflow = readWorkflow(DEPLOY_WORKFLOW);
  assert.match(workflow, /TARGET_REF.*refs\/heads\/main/s);
  assert.match(workflow, /if \[ "\$\{TARGET_REF\}" != "refs\/heads\/main" \]/);
  assert.match(workflow, /DEPLOY \$\{PROJECT_REF\}/);
  assert.match(workflow, /PROJECT_REF: eipzeawewoyxtkrxexps/);
  assert.match(workflow, /migration_range/);
  assert.match(workflow, /'15'/);
});

test('recovery workflow has main branch, exact confirmation, and fixed target guards', () => {
  const workflow = readWorkflow(RECOVERY_WORKFLOW);
  assert.match(workflow, /TARGET_REF.*refs\/heads\/main/s);
  assert.match(workflow, /if \[ "\$\{TARGET_REF\}" != "refs\/heads\/main" \]/);
  assert.match(workflow, /PROJECT_REF: eipzeawewoyxtkrxexps/);
  assert.match(workflow, /TARGET_VERSION: '20260301000014'/);
  assert.match(workflow, /RECOVER HISTORY 20260301000014 eipzeawewoyxtkrxexps/);
  assert.match(
    workflow,
    /expected_confirmation="RECOVER HISTORY \$\{TARGET_VERSION\} \$\{PROJECT_REF\}"/,
  );
  assert.match(workflow, /if \[ "\$\{CONFIRMATION:-\}" != "\$\{expected_confirmation\}" \]/);
  assert.match(workflow, /if \[ "\$\{TARGET_VERSION\}" != "20260301000014" \]/);
  assert.match(workflow, /SUPABASE_ACCESS_TOKEN: \$\{\{ secrets\.SUPABASE_ACCESS_TOKEN \}\}/);
  assert.doesNotMatch(workflow, /eipzeawewoyxtkrxexps_other|secrets\.SUPABASE_DB_PASSWORD/);
});

test('recovery workflow contains no migration SQL execution command', () => {
  const workflow = readWorkflow(RECOVERY_WORKFLOW);
  assert.doesNotMatch(workflow, /supabase\/migrations\//);
  assert.doesNotMatch(workflow, /db push|migration up|db reset|\bpsql\b/);
  assert.doesNotMatch(workflow, /INSERT\s+INTO\s+supabase_migrations/i);

  const dbQueryMatches = workflow.match(/db query/g) ?? [];
  assert.ok(
    dbQueryMatches.length >= 3,
    'recovery workflow must run read-only verification queries',
  );
  for (const match of workflow.matchAll(
    /db query[\s\S]*?(?=\n\n|\n\s+- name:|\n\s+- uses:|\n\s+- run:|$)/g,
  )) {
    assert.match(match[0], /--read-only/, 'every db query in recovery must be read-only');
  }
  for (const match of workflow.matchAll(/--file\s+([^\s\\]+)/g)) {
    assert.doesNotMatch(
      match[1],
      /supabase\/migrations/,
      'recovery must never pass a migration SQL file to db query',
    );
  }
});

test('recovery workflow verifies objects before repair, then verifies exact history, then re-reads history', () => {
  const workflow = readWorkflow(RECOVERY_WORKFLOW);
  const verify14Index = workflow.indexOf('verify_14.sql');
  const absent15Index = workflow.indexOf('verify_15_not_applied.sql');
  const repairCommand = 'npx --yes "supabase@${SUPABASE_CLI_VERSION}" migration repair';
  const repairIndex = workflow.indexOf(repairCommand);
  const verifyHistoryIndex = workflow.indexOf('verify_history.sql');
  const afterListIndex = workflow.indexOf('migration-status-after.json');
  const postcheckIndex = workflow.indexOf('postcheck migration-status-after.json');

  assert.ok(verify14Index >= 0);
  assert.ok(absent15Index >= 0);
  assert.ok(repairIndex >= 0);
  assert.ok(repairIndex > verify14Index);
  assert.ok(repairIndex > absent15Index);
  assert.ok(verifyHistoryIndex > repairIndex);
  assert.ok(afterListIndex > verifyHistoryIndex);
  assert.ok(postcheckIndex > afterListIndex);

  const allRepairCalls = workflow.match(/migration repair\s*\\?\n/g) ?? [];
  assert.equal(allRepairCalls.length, 1, 'recovery must have exactly one migration repair call');
  const repairStepBlock = workflow.slice(
    workflow.indexOf('- name: Record migration 14 history only'),
    workflow.indexOf('Verify exact migration 14 history row'),
  );
  assert.match(repairStepBlock, /if \[ "\$\{TARGET_VERSION\}" != "20260301000014" \]/);
  assert.match(repairStepBlock, /--status applied/);
  assert.match(repairStepBlock, /--remote="\$\{PROJECT_REF\}"/);
  assert.match(repairStepBlock, /"\$\{TARGET_VERSION\}"/);
  const repairBlock = workflow.slice(
    repairIndex,
    workflow.indexOf('Verify exact migration 14 history row'),
  );
  assert.doesNotMatch(repairBlock, /db query/);
});
