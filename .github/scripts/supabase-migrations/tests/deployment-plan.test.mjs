import assert from 'node:assert/strict';
import fs from 'node:fs';
import path from 'node:path';
import test from 'node:test';
import {
  ALL_VERSIONS,
  BASELINE_VERSIONS,
  V13,
  V14,
  V15,
  V23,
  V29,
  V30,
  V31,
  V32,
  makeTempDir,
  removeTempDir,
  runScript,
  statusPayload,
  writeStatus,
} from './helpers.mjs';

function withEnv(t, dir) {
  t.after(() => removeTempDir(dir));
}

test('planner accepts 14-15 when baseline is applied and 13-15 are pending', (t) => {
  const dir = makeTempDir();
  withEnv(t, dir);
  const status = writeStatus(dir, 'status.json', statusPayload(BASELINE_VERSIONS));
  const planPath = path.join(dir, 'plan.json');
  const result = runScript('deployment-plan.mjs', ['plan', status, planPath, '14-15']);
  assert.equal(result.status, 0, result.stderr);
  const plan = JSON.parse(fs.readFileSync(planPath, 'utf8'));
  assert.deepEqual(
    plan.selected.map((item) => item.version),
    [V14, V15],
  );
  assert.equal(plan.skippedOptional13, true);
  const list = runScript('deployment-plan.mjs', ['list', planPath]);
  assert.equal(list.status, 0, list.stderr);
  assert.match(list.stdout, new RegExp(`^${V14}\\tsupabase/migrations/.*\\.sql$`, 'm'));
  assert.match(list.stdout, new RegExp(`^${V15}\\tsupabase/migrations/.*\\.sql$`, 'm'));
});

test('planner accepts 13-15 and 13 alone', (t) => {
  const dir = makeTempDir();
  withEnv(t, dir);
  const status = writeStatus(dir, 'status.json', statusPayload(BASELINE_VERSIONS));
  for (const [range, expected] of [
    ['13-15', [V13, V14, V15]],
    ['13', [V13]],
  ]) {
    const planPath = path.join(dir, `plan-${range}.json`);
    const result = runScript('deployment-plan.mjs', ['plan', status, planPath, range]);
    assert.equal(result.status, 0, result.stderr);
    const plan = JSON.parse(fs.readFileSync(planPath, 'utf8'));
    assert.deepEqual(
      plan.selected.map((item) => item.version),
      expected,
    );
  }
});

test('planner refuses range 14 alone', (t) => {
  const dir = makeTempDir();
  withEnv(t, dir);
  const status = writeStatus(dir, 'status.json', statusPayload(BASELINE_VERSIONS));
  const result = runScript('deployment-plan.mjs', [
    'plan',
    status,
    path.join(dir, 'plan.json'),
    '14',
  ]);
  assert.notEqual(result.status, 0);
  assert.match(result.stderr, /Range '14' is refused/);
});

test('planner refuses 15 before 14 is recorded', (t) => {
  const dir = makeTempDir();
  withEnv(t, dir);
  const status = writeStatus(dir, 'status.json', statusPayload(BASELINE_VERSIONS));
  const result = runScript('deployment-plan.mjs', [
    'plan',
    status,
    path.join(dir, 'plan.json'),
    '15',
  ]);
  assert.notEqual(result.status, 0);
  assert.match(result.stderr, /must be applied before migration 15/);
});

test('planner accepts 15 alone after recovery records 14', (t) => {
  const dir = makeTempDir();
  withEnv(t, dir);
  const status = writeStatus(dir, 'status.json', statusPayload([...BASELINE_VERSIONS, V14]));
  const planPath = path.join(dir, 'plan.json');
  const result = runScript('deployment-plan.mjs', ['plan', status, planPath, '15']);
  assert.equal(result.status, 0, result.stderr);
  const plan = JSON.parse(fs.readFileSync(planPath, 'utf8'));
  assert.deepEqual(
    plan.selected.map((item) => item.version),
    [V15],
  );
  assert.deepEqual(plan.remoteAppliedBefore, [...BASELINE_VERSIONS, V14]);
});

test('planner refuses reapplying 14 after recovery', (t) => {
  const dir = makeTempDir();
  withEnv(t, dir);
  const status = writeStatus(dir, 'status.json', statusPayload([...BASELINE_VERSIONS, V14]));
  for (const range of ['14-15', '13-15']) {
    const result = runScript('deployment-plan.mjs', [
      'plan',
      status,
      path.join(dir, `plan-${range}.json`),
      range,
    ]);
    assert.notEqual(result.status, 0);
    assert.match(result.stderr, /Refusing to reapply already-applied migration/);
  }
});

test('planner refuses missing baseline, unexpected remote, and duplicate remote versions', (t) => {
  const dir = makeTempDir();
  withEnv(t, dir);
  const missingBaseline = writeStatus(
    dir,
    'missing-baseline.json',
    statusPayload(BASELINE_VERSIONS.slice(1)),
  );
  let result = runScript('deployment-plan.mjs', [
    'plan',
    missingBaseline,
    path.join(dir, 'p1.json'),
    '14-15',
  ]);
  assert.notEqual(result.status, 0);
  assert.match(result.stderr, /Baseline migrations 01-12 are not fully recorded/);

  const unexpected = writeStatus(
    dir,
    'unexpected.json',
    statusPayload(BASELINE_VERSIONS, { extraRemote: '20260301000099' }),
  );
  result = runScript('deployment-plan.mjs', [
    'plan',
    unexpected,
    path.join(dir, 'p2.json'),
    '14-15',
  ]);
  assert.notEqual(result.status, 0);
  assert.match(result.stderr, /Unexpected remote migration versions/);

  const duplicate = writeStatus(
    dir,
    'duplicate.json',
    statusPayload([...BASELINE_VERSIONS, V13], { duplicateRemote: V13 }),
  );
  result = runScript('deployment-plan.mjs', [
    'plan',
    duplicate,
    path.join(dir, 'p3.json'),
    '14-15',
  ]);
  assert.notEqual(result.status, 0);
  assert.match(result.stderr, /Duplicate remote migration versions/);
});

test('planner verify accepts exact expected history and rejects mismatches', (t) => {
  const dir = makeTempDir();
  withEnv(t, dir);
  const before = writeStatus(dir, 'before.json', statusPayload(BASELINE_VERSIONS));
  const planPath = path.join(dir, 'plan.json');
  assert.equal(runScript('deployment-plan.mjs', ['plan', before, planPath, '14-15']).status, 0);

  const goodAfter = writeStatus(
    dir,
    'good-after.json',
    statusPayload([...BASELINE_VERSIONS, V14, V15]),
  );
  let result = runScript('deployment-plan.mjs', ['verify', goodAfter, planPath]);
  assert.equal(result.status, 0, result.stderr);

  const missingAfter = writeStatus(
    dir,
    'missing-after.json',
    statusPayload([...BASELINE_VERSIONS, V14]),
  );
  result = runScript('deployment-plan.mjs', ['verify', missingAfter, planPath]);
  assert.notEqual(result.status, 0);
  assert.match(result.stderr, /not recorded/);

  const extraAfter = writeStatus(
    dir,
    'extra-after.json',
    statusPayload([...BASELINE_VERSIONS, V13, V14, V15]),
  );
  result = runScript('deployment-plan.mjs', ['verify', extraAfter, planPath]);
  assert.notEqual(result.status, 0);
  assert.match(result.stderr, /Unexpected remote migration versions/);

  const badPlan = path.join(dir, 'bad-plan.json');
  const tampered = JSON.parse(fs.readFileSync(planPath, 'utf8'));
  tampered.selected[0].file = 'supabase/migrations/20260301000001_initial_schema.sql';
  fs.writeFileSync(badPlan, JSON.stringify(tampered));
  result = runScript('deployment-plan.mjs', ['verify', goodAfter, badPlan]);
  assert.notEqual(result.status, 0);
});

test('planner verifies all local migration versions exist', () => {
  assert.equal(ALL_VERSIONS.length, 32);
  assert.equal(BASELINE_VERSIONS.length, 12);
});

test('planner accepts 23-30 only when 22 is recorded remotely', (t) => {
  const dir = makeTempDir();
  withEnv(t, dir);
  const before22 = writeStatus(dir, 'before22.json', statusPayload(ALL_VERSIONS.slice(0, 21)));
  let result = runScript('deployment-plan.mjs', [
    'plan',
    before22,
    path.join(dir, 'p1.json'),
    '23-30',
  ]);
  assert.notEqual(result.status, 0);
  assert.match(result.stderr, /requires migration 22/);

  const after22 = writeStatus(dir, 'after22.json', statusPayload(ALL_VERSIONS.slice(0, 22)));
  const planPath = path.join(dir, 'plan.json');
  result = runScript('deployment-plan.mjs', ['plan', after22, planPath, '23-30']);
  assert.equal(result.status, 0, result.stderr);
  const plan = JSON.parse(fs.readFileSync(planPath, 'utf8'));
  assert.deepEqual(
    plan.selected.map((item) => item.version),
    ALL_VERSIONS.slice(22, 30),
  );
  assert.equal(plan.selected[0].version, V23);
});

test('planner accepts 29-30 only after 28 is applied and enforces the chain', (t) => {
  const dir = makeTempDir();
  withEnv(t, dir);
  const after27 = writeStatus(dir, 'after27.json', statusPayload(ALL_VERSIONS.slice(0, 27)));
  let result = runScript('deployment-plan.mjs', [
    'plan',
    after27,
    path.join(dir, 'p1.json'),
    '29-30',
  ]);
  assert.notEqual(result.status, 0);
  assert.match(result.stderr, /requires migration 28/);

  const after28 = writeStatus(dir, 'after28.json', statusPayload(ALL_VERSIONS.slice(0, 28)));
  const planPath = path.join(dir, 'plan.json');
  result = runScript('deployment-plan.mjs', ['plan', after28, planPath, '29-30']);
  assert.equal(result.status, 0, result.stderr);
  const plan = JSON.parse(fs.readFileSync(planPath, 'utf8'));
  assert.deepEqual(
    plan.selected.map((item) => item.version),
    [V29, V30],
  );
});

test('planner accepts 31 only after 30 is applied and 23-31 includes 31', (t) => {
  const dir = makeTempDir();
  withEnv(t, dir);
  const after29 = writeStatus(dir, 'after29.json', statusPayload(ALL_VERSIONS.slice(0, 29)));
  let result = runScript('deployment-plan.mjs', [
    'plan',
    after29,
    path.join(dir, 'p1.json'),
    '31',
  ]);
  assert.notEqual(result.status, 0);
  assert.match(result.stderr, /requires migration 30/);

  const after30 = writeStatus(dir, 'after30.json', statusPayload(ALL_VERSIONS.slice(0, 30)));
  const planPath = path.join(dir, 'plan.json');
  result = runScript('deployment-plan.mjs', ['plan', after30, planPath, '31']);
  assert.equal(result.status, 0, result.stderr);
  const plan = JSON.parse(fs.readFileSync(planPath, 'utf8'));
  assert.deepEqual(
    plan.selected.map((item) => item.version),
    [V31],
  );
});
