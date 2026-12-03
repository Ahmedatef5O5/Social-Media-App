import { test } from 'node:test';
import assert from 'node:assert/strict';
import { runBatch, parseResponse, stablePatch, targets } from './shorebird-stable.mjs';

test('a failed preflight prevents uploads to every release', async () => {
  const uploads = [];
  await assert.rejects(runBatch(targets, async v => { if (v === targets[1]) throw Error('native diff'); }, async v => uploads.push(v), async () => {}));
  assert.deepEqual(uploads, []);
});
test('all preflights precede uploads; publish failure stops remaining releases', async () => {
  const calls = [];
  await assert.rejects(runBatch(targets, async v => calls.push(`check ${v}`), async v => { calls.push(`publish ${v}`); if (v === targets[1]) throw Error('network'); }, async () => {}));
  assert.deepEqual(calls, [...targets.map(v => `check ${v}`), ...targets.slice(0, 2).map(v => `publish ${v}`)]);
});
test('check mode never uploads', async () => {
  await runBatch(targets, async () => {}, async () => assert.fail('upload'), async () => {}, true);
});
test('parses CLI progress surrounding JSON and rejects failed responses', () => {
  assert.deepEqual(parseResponse('Starting...\n{"status":"success","data":{"patches":[]}}\nDone'), { patches: [] });
  assert.throws(() => parseResponse('{"status":"error"}'));
});
test('only latest active stable Android patch counts', () => {
  const p = (number, channel = 'stable', is_rolled_back = false, platform = 'android') => ({ number, channel, is_rolled_back, artifacts: [{ platform }] });
  assert.equal(stablePatch([p(1), p(2), p(3, 'beta'), p(4, 'stable', true), p(5, 'stable', false, 'ios')]).number, 2);
});
