import assert from 'node:assert/strict';
import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import { spawnSync } from 'node:child_process';
import test from 'node:test';
import { SCRIPT_DIR, V14 } from './helpers.mjs';

const enabled = process.env.CHATTY_SQL_VERIFICATION_TEST === '1';

function readVerification(name) {
  return fs.readFileSync(path.join(SCRIPT_DIR, name), 'utf8');
}

function buildCaseSql(label, sql) {
  return `SELECT 'CASE:${label}';\n${sql}\n`;
}

function runSqlScript(script) {
  const tempFile = path.join(
    fs.mkdtempSync(path.join(os.tmpdir(), 'chatty-verify-sql-')),
    'script.sql',
  );
  fs.writeFileSync(tempFile, script);
  const psql = process.env.PSQL || 'psql';
  const result = spawnSync(
    psql,
    ['-v', 'ON_ERROR_STOP=1', '-X', '-q', '-A', '-t', '-f', tempFile],
    { encoding: 'utf8', env: process.env },
  );
  fs.rmSync(path.dirname(tempFile), { recursive: true, force: true });
  assert.equal(result.status, 0, `${result.stderr}\n${result.stdout}`);
  const results = new Map();
  let currentCase = null;
  for (const rawLine of result.stdout.split(/\r?\n/)) {
    const line = rawLine.trim();
    if (!line) {
      continue;
    }
    if (line.startsWith('CASE:')) {
      currentCase = line.slice('CASE:'.length);
      continue;
    }
    if (line.startsWith('CHATTY_') && currentCase) {
      results.set(currentCase, line);
    }
  }
  return results;
}

test(
  'verification SQL passes for applied migrations and fails clearly for missing objects/history',
  {
    skip: !enabled
      ? 'Set CHATTY_SQL_VERIFICATION_TEST=1 and connect psql to a migrated test database.'
      : false,
  },
  () => {
    const verify13 = readVerification('verify_13.sql');
    const verify14 = readVerification('verify_14.sql');
    const verify15 = readVerification('verify_15.sql');
    const verifyHistory = readVerification('verify_history.sql').replaceAll('__VERSION__', V14);
    const verify15Absent = readVerification('verify_15_not_applied.sql');
    const laterVerifications = [23, 24, 25, 26, 27, 28, 29, 30]
      .map((version) => readVerification(`verify_${version}.sql`))
      .map((sql, index) => buildCaseSql(`verify_${index + 23}_ok`, sql))
      .join('\n');

    const script = `
BEGIN;

${buildCaseSql('verify_13_ok', verify13)}
${buildCaseSql('verify_14_ok', verify14)}
${buildCaseSql('verify_15_ok', verify15)}
${laterVerifications}

SAVEPOINT sp_13_missing;
DROP TABLE chatty.device_tokens CASCADE;
${buildCaseSql('verify_13_missing_table', verify13)}
ROLLBACK TO SAVEPOINT sp_13_missing;
RELEASE SAVEPOINT sp_13_missing;

SAVEPOINT sp_14_missing;
DROP FUNCTION chatty.delete_community(uuid);
${buildCaseSql('verify_14_missing_function', verify14)}
ROLLBACK TO SAVEPOINT sp_14_missing;
RELEASE SAVEPOINT sp_14_missing;

SAVEPOINT sp_15_missing;
DROP VIEW chatty.profiles_public;
${buildCaseSql('verify_15_missing_view', verify15)}
ROLLBACK TO SAVEPOINT sp_15_missing;
RELEASE SAVEPOINT sp_15_missing;

SAVEPOINT sp_15_pre;
DROP VIEW chatty.profiles_public;
DROP FUNCTION chatty.get_my_profile();
DROP FUNCTION chatty.get_feed_posts(timestamp with time zone, uuid, integer, boolean, uuid, uuid);
DROP FUNCTION chatty.search_communities(text, timestamp with time zone, uuid, integer);
${buildCaseSql('verify_15_absent_pre_15', verify15Absent)}
ROLLBACK TO SAVEPOINT sp_15_pre;
RELEASE SAVEPOINT sp_15_pre;

SAVEPOINT sp_history;
CREATE SCHEMA IF NOT EXISTS supabase_migrations;
CREATE TABLE IF NOT EXISTS supabase_migrations.schema_migrations (
    version TEXT PRIMARY KEY
);
DELETE FROM supabase_migrations.schema_migrations WHERE version = '${V14}';
INSERT INTO supabase_migrations.schema_migrations (version) VALUES ('${V14}');
${buildCaseSql('verify_history_ok', verifyHistory)}
DELETE FROM supabase_migrations.schema_migrations WHERE version = '${V14}';
${buildCaseSql('verify_history_missing', verifyHistory)}
ROLLBACK TO SAVEPOINT sp_history;
RELEASE SAVEPOINT sp_history;

ROLLBACK;
`;

    const results = runSqlScript(script);
    assert.equal(results.get('verify_13_ok'), 'CHATTY_DEPLOY_VERIFY_13_OK');
    assert.equal(results.get('verify_14_ok'), 'CHATTY_DEPLOY_VERIFY_14_OK');
    assert.equal(results.get('verify_15_ok'), 'CHATTY_DEPLOY_VERIFY_15_OK');
    for (const version of [23, 24, 25, 26, 27, 28, 29, 30]) {
      assert.equal(
        results.get(`verify_${version}_ok`),
        `CHATTY_DEPLOY_VERIFY_${version}_OK`,
      );
    }
    assert.match(results.get('verify_13_missing_table'), /^CHATTY_DEPLOY_VERIFY_13_FAILED:/);
    assert.match(results.get('verify_13_missing_table'), /chatty\.device_tokens/);
    assert.match(results.get('verify_14_missing_function'), /^CHATTY_DEPLOY_VERIFY_14_FAILED:/);
    assert.match(results.get('verify_14_missing_function'), /delete_community/);
    assert.match(results.get('verify_15_missing_view'), /^CHATTY_DEPLOY_VERIFY_15_FAILED:/);
    assert.match(results.get('verify_15_missing_view'), /profiles_public/);
    assert.equal(results.get('verify_15_absent_pre_15'), 'CHATTY_RECOVERY_15_ABSENT_OK');
    assert.equal(results.get('verify_history_ok'), `CHATTY_DEPLOY_HISTORY_OK_${V14}`);
    assert.match(results.get('verify_history_missing'), /^CHATTY_DEPLOY_HISTORY_FAILED_/);
  },
);
