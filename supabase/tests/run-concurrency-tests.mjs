#!/usr/bin/env node
// Concurrency tests for migration 000006 using multiple live psql sessions.
//
// The gate session holds FOR UPDATE locks on both profile rows while the two
// test transactions enter the RPCs and block on the same deterministic profile
// locks. Releasing the gate lets them race inside genuinely concurrent
// transactions. Requires a disposable database with all migrations applied.
//
// Connection: PSQL (path to psql), PGHOST, PGPORT, PGUSER, PGDATABASE.
// No password is read from the repository; use a trusted local connection or
// pass credentials through the normal libpq environment when needed.

import { spawn } from 'node:child_process';
import process from 'node:process';

const psqlBin = process.env.PSQL || 'psql';
const host = process.env.PGHOST || '127.0.0.1';
const port = process.env.PGPORT || '54322';
const user = process.env.PGUSER || 'postgres';
const database = process.env.PGDATABASE || 'postgres';
const psqlArgs = [
  '-h',
  host,
  '-p',
  port,
  '-U',
  user,
  '-d',
  database,
  '-X',
  '-v',
  'ON_ERROR_STOP=1',
  '-q',
  '-At',
  '-F',
  '|',
  '-f',
  '-',
];

const sleep = (ms) => new Promise((resolve) => setTimeout(resolve, ms));

function runSql(sql, label) {
  return new Promise((resolve, reject) => {
    const child = spawn(psqlBin, psqlArgs, { env: process.env, stdio: ['pipe', 'pipe', 'pipe'] });
    let stdout = '';
    let stderr = '';

    child.stdout.on('data', (chunk) => {
      stdout += chunk;
    });
    child.stderr.on('data', (chunk) => {
      stderr += chunk;
    });
    child.on('error', (error) => {
      reject(new Error(`${label}: failed to start psql (${psqlBin}): ${error.message}`));
    });
    child.on('close', (code) => {
      if (code !== 0) {
        reject(new Error(`${label}: psql exited with ${code}\n${stderr}${stdout}`.trim()));
        return;
      }
      resolve(stdout.trim());
    });

    child.stdin.end(sql);
  });
}

function assertEqual(actual, expected, label) {
  if (actual !== expected) {
    throw new Error(`${label}: expected "${expected}", got "${actual}"`);
  }
}

async function expectScalar(sql, expected, label) {
  const actual = (await runSql(sql, label)).replace(/\r/g, '').trim();
  assertEqual(actual, expected, label);
}

const A = 'c1000000-0000-4000-8000-000000000001';
const B = 'c1000000-0000-4000-8000-000000000002';
const F = 'c1000000-0000-4000-8000-000000000003';
const T = 'c1000000-0000-4000-8000-000000000004';
const ALL_IDS = [A, B, F, T];
const idList = ALL_IDS.map((id) => `'${id}'`).join(', ');

function sqlString(value) {
  return `'${value.replace(/'/g, "''")}'`;
}

function claimsSql(userId) {
  const claims = JSON.stringify({ sub: userId, role: 'authenticated' }).replace(/'/g, "''");
  return [
    `SELECT set_config('request.jwt.claim.sub', ${sqlString(userId)}, true);`,
    `SELECT set_config('request.jwt.claims', '${claims}', true);`,
  ].join('\n');
}

function authenticatedSession(userId, body) {
  return [
    'BEGIN;',
    'SET LOCAL plpgsql.check_asserts = on;',
    'SET LOCAL ROLE authenticated;',
    claimsSql(userId),
    body,
    'COMMIT;',
  ].join('\n');
}

async function cleanupFixtures() {
  await runSql(`DELETE FROM auth.users WHERE id IN (${idList});`, 'cleanup fixtures');
}

async function createFixtures(users) {
  const values = users
    .map(
      ({ id, username }) =>
        `(${sqlString(id)}, ${sqlString(`${username}@example.com`)}, ${sqlString(
          JSON.stringify({ username, display_name: username }),
        )}::jsonb)`,
    )
    .join(',\n');
  const ids = users.map(({ id }) => `'${id}'`).join(', ');
  await runSql(
    [
      `DELETE FROM auth.users WHERE id IN (${ids});`,
      `INSERT INTO auth.users (id, email, raw_user_meta_data) VALUES ${values};`,
      `UPDATE chatty.profiles SET is_private = FALSE WHERE id IN (${ids});`,
    ].join('\n'),
    'create fixtures',
  );
}

async function withProfileLockGate(profileIds, action) {
  const list = profileIds.map((id) => `'${id}'`).join(', ');
  const gate = runSql(
    [
      'BEGIN;',
      `SELECT 1 FROM chatty.profiles WHERE id IN (${list}) ORDER BY id FOR UPDATE;`,
      'SELECT pg_advisory_xact_lock(770001, 1);',
      'SELECT pg_sleep(2.0);',
      'COMMIT;',
    ].join('\n'),
    'gate',
  );

  try {
    let locked = false;
    const deadline = Date.now() + 5000;
    while (Date.now() < deadline) {
      const count = Number(
        await runSql(
          `SELECT count(*) FROM pg_locks WHERE locktype = 'advisory' AND pid <> pg_backend_pid();`,
          'gate-check',
        ),
      );
      if (count >= 1) {
        locked = true;
        break;
      }
      await sleep(40);
    }
    if (!locked) {
      throw new Error('gate did not acquire profile row locks in time');
    }
    return await action();
  } finally {
    await gate;
  }
}

async function reciprocalFollowsTest() {
  console.log('running: reciprocal follow_user race');
  await createFixtures([
    { id: A, username: 'conc_a' },
    { id: B, username: 'conc_b' },
  ]);

  try {
    await withProfileLockGate([A, B], async () => {
      const followA = runSql(
        authenticatedSession(A, `SELECT chatty.follow_user('${B}');`),
        'reciprocal A->B',
      );
      const followB = runSql(
        authenticatedSession(B, `SELECT chatty.follow_user('${A}');`),
        'reciprocal B->A',
      );
      await Promise.all([followA, followB]);
    });

    await expectScalar(
      `SELECT count(*) FROM chatty.follows WHERE ((follower_id = '${A}' AND following_id = '${B}') OR (follower_id = '${B}' AND following_id = '${A}')) AND status = 'accepted';`,
      '2',
      'reciprocal follows persisted',
    );
    await expectScalar(
      `SELECT followers_count || '|' || following_count FROM chatty.profiles WHERE id = '${A}';`,
      '1|1',
      'A counters after reciprocal follows',
    );
    await expectScalar(
      `SELECT followers_count || '|' || following_count FROM chatty.profiles WHERE id = '${B}';`,
      '1|1',
      'B counters after reciprocal follows',
    );
  } finally {
    await cleanupFixtures();
  }
}

async function followVsBlockTest({ targetBlocksFollower }) {
  const direction = targetBlocksFollower ? 'target blocks follower' : 'follower blocks target';
  console.log(`running: follow vs block race (${direction})`);
  const blocker = targetBlocksFollower ? T : F;
  const blocked = targetBlocksFollower ? F : T;

  await createFixtures([
    { id: F, username: 'conc_f' },
    { id: T, username: 'conc_t' },
  ]);

  try {
    await withProfileLockGate([F, T], async () => {
      const followSession = runSql(
        authenticatedSession(
          F,
          `DO $$
BEGIN
    BEGIN
        PERFORM chatty.follow_user('${T}');
    EXCEPTION WHEN SQLSTATE '42501' THEN
        NULL;
    END;
END $$;`,
        ),
        'follow-vs-block follow session',
      );
      const blockSession = runSql(
        authenticatedSession(blocker, `SELECT chatty.block_user('${blocked}');`),
        'follow-vs-block block session',
      );
      await Promise.all([followSession, blockSession]);
    });

    await expectScalar(
      `SELECT count(*) FROM chatty.follows WHERE (follower_id = '${F}' AND following_id = '${T}') OR (follower_id = '${T}' AND following_id = '${F}');`,
      '0',
      'no follow remains after block race',
    );
    await expectScalar(
      `SELECT count(*) FROM chatty.blocks WHERE blocker_id = '${blocker}' AND blocked_id = '${blocked}';`,
      '1',
      'block row persisted after race',
    );
    await expectScalar(
      `SELECT followers_count || '|' || following_count FROM chatty.profiles WHERE id = '${F}';`,
      '0|0',
      'follower counters after block race',
    );
    await expectScalar(
      `SELECT followers_count || '|' || following_count FROM chatty.profiles WHERE id = '${T}';`,
      '0|0',
      'target counters after block race',
    );
  } finally {
    await cleanupFixtures();
  }
}

async function main() {
  await cleanupFixtures();
  try {
    await reciprocalFollowsTest();
    await followVsBlockTest({ targetBlocksFollower: true });
    await followVsBlockTest({ targetBlocksFollower: false });
    console.log('PASS: social graph concurrency tests');
  } finally {
    await cleanupFixtures();
  }
}

main().catch((error) => {
  console.error(`FAIL: ${error instanceof Error ? error.message : String(error)}`);
  process.exitCode = 1;
});
