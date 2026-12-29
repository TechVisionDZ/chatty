import assert from 'node:assert/strict';
import fs from 'node:fs';
import path from 'node:path';
import test from 'node:test';
import {
  BASELINE_VERSIONS,
  V13,
  V14,
  V15,
  makeTempDir,
  removeTempDir,
  runScript,
  statusPayload,
  writeStatus,
} from './helpers.mjs';

function runPrecheck(t, remoteVersions, options = {}) {
  const dir = makeTempDir();
  t.after(() => removeTempDir(dir));
  const status = writeStatus(dir, 'before.json', statusPayload(remoteVersions, options));
  const planPath = path.join(dir, 'recovery-plan.json');
  const result = runScript('recovery-plan.mjs', ['precheck', status, planPath]);
  return { dir, status, planPath, result };
}

test('recovery precheck accepts migration 14 SQL present but history missing', (t) => {
  const { planPath, result } = runPrecheck(t, BASELINE_VERSIONS);
  assert.equal(result.status, 0, result.stderr);
  assert.match(result.stdout, /Migration 14 .* is not recorded remotely/);
  assert.match(result.stdout, /Migration 15 .* is not recorded remotely/);
  const plan = JSON.parse(fs.readFileSync(planPath, 'utf8'));
  assert.equal(plan.version, V14);
  assert.deepEqual(plan.remoteAppliedBefore, BASELINE_VERSIONS);
  assert.deepEqual(plan.expectedAfter, [...BASELINE_VERSIONS, V14]);
  assert.equal(plan.optional13Applied, false);
});

test('recovery precheck keeps optional migration 13 unchanged', (t) => {
  const { planPath, result } = runPrecheck(t, [...BASELINE_VERSIONS, V13]);
  assert.equal(result.status, 0, result.stderr);
  const plan = JSON.parse(fs.readFileSync(planPath, 'utf8'));
  assert.equal(plan.optional13Applied, true);
  assert.deepEqual(plan.expectedAfter, [...BASELINE_VERSIONS, V13, V14]);
});

test('recovery precheck refuses when migration 14 is already recorded', (t) => {
  const { result } = runPrecheck(t, [...BASELINE_VERSIONS, V14]);
  assert.notEqual(result.status, 0);
  assert.match(result.stderr, /Migration 14 .* is already recorded remotely/);
});

test('recovery precheck refuses when migration 15 is already recorded', (t) => {
  const { result } = runPrecheck(t, [...BASELINE_VERSIONS, V15]);
  assert.notEqual(result.status, 0);
  assert.match(result.stderr, /Migration 15 .* is already recorded remotely/);

  const both = runPrecheck(t, [...BASELINE_VERSIONS, V14, V15]);
  assert.notEqual(both.result.status, 0);
});

test('recovery precheck refuses incomplete baseline or unexpected remote versions', (t) => {
  const missing = runPrecheck(t, BASELINE_VERSIONS.slice(1));
  assert.notEqual(missing.result.status, 0);
  assert.match(missing.result.stderr, /Baseline migrations 01-12 are not fully recorded/);

  const unexpected = runPrecheck(t, BASELINE_VERSIONS, { extraRemote: '20260301000099' });
  assert.notEqual(unexpected.result.status, 0);
  assert.match(unexpected.result.stderr, /Unexpected remote migration versions/);
});

test('recovery postcheck accepts only the exact expected history with 14 recorded and 15 pending', (t) => {
  const { dir, planPath, result: precheck } = runPrecheck(t, BASELINE_VERSIONS);
  assert.equal(precheck.status, 0, precheck.stderr);
  const after = writeStatus(dir, 'after.json', statusPayload([...BASELINE_VERSIONS, V14]));
  const result = runScript('recovery-plan.mjs', ['postcheck', after, planPath]);
  assert.equal(result.status, 0, result.stderr);
  assert.match(result.stdout, /Migration 15 .* is still pending/);
});

test('recovery postcheck refuses missing 14, unexpected 15, or other history changes', (t) => {
  const { dir, planPath, result: precheck } = runPrecheck(t, BASELINE_VERSIONS);
  assert.equal(precheck.status, 0, precheck.stderr);

  let after = writeStatus(dir, 'no-14.json', statusPayload(BASELINE_VERSIONS));
  let result = runScript('recovery-plan.mjs', ['postcheck', after, planPath]);
  assert.notEqual(result.status, 0);
  assert.match(result.stderr, /Migration 14 .* was not recorded remotely/);

  after = writeStatus(dir, 'has-15.json', statusPayload([...BASELINE_VERSIONS, V14, V15]));
  result = runScript('recovery-plan.mjs', ['postcheck', after, planPath]);
  assert.notEqual(result.status, 0);
  assert.match(result.stderr, /Migration 15 .* must remain pending/);

  after = writeStatus(dir, 'extra-13.json', statusPayload([...BASELINE_VERSIONS, V13, V14]));
  result = runScript('recovery-plan.mjs', ['postcheck', after, planPath]);
  assert.notEqual(result.status, 0);
  assert.match(result.stderr, /Unexpected remote migration versions after recovery/);
});
