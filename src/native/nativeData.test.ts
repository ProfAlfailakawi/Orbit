import test from 'node:test';
import assert from 'node:assert/strict';
import { buildNativeData, buildNativeGate, isNativeAction, isNativeApiRequest, isNativeProgramId, NATIVE_ACTIONS } from './nativeData.ts';
import { buildRows, summarize } from '../core/fleetStatus.ts';
import { buildDemoState } from '../server/demoSandbox.ts';

const base = () => {
  const platforms = buildDemoState(Date.UTC(2026, 11, 6)).platforms;
  const rows = buildRows(platforms, [], []);
  return { rows, summary: summarize(rows, null), platforms };
};
const input = (demo: boolean) => {
  const { rows, summary } = base();
  return { demo, loaded: true, rows, summary, lastCheckAt: 1_000, watch: null, token: null, tokenMissing: false, online: true, syncing: false, banner: null, mine: [], push: { state: 'on', devices: 2 }, themePref: 'dark' };
};

test('the snapshot carries what the page computes, with identity by role', () => {
  const op = buildNativeData(input(false));
  assert.equal(op.account, 'operator');
  assert.equal(op.role, 'operator');
  assert.equal(op.canWeekly && op.canPasskeys, true);
  assert.deepEqual(op.push, { state: 'on', devices: 2 });
  assert.equal(op.rows.length, base().rows.length);
  assert.equal(op.summary.headline, base().summary.headline);
  assert.equal(op.themePref, 'dark');
});

test('the isolated demo gets no alerts, no passkeys and no weekly report', () => {
  const demo = buildNativeData(input(true));
  assert.equal(demo.account, 'demo');
  assert.equal(demo.role, null);
  assert.equal(demo.push, null);
  assert.equal(demo.canWeekly || demo.canPasskeys, false);
});

test('no secret rides the snapshot', () => {
  const json = JSON.stringify(buildNativeData(input(false)));
  assert.ok(!/bearer|sessionToken|authorization|x-orbit-demo|demo_[0-9a-f]{16}/i.test(json));
});

test('a theme the page does not know falls back to auto', () => {
  assert.equal(buildNativeData({ ...input(false), themePref: 'sepia' }).themePref, 'auto');
});

test('only the closed list of reads reaches the network', () => {
  assert.equal(isNativeApiRequest('GET', '/api/logos'), true);
  assert.equal(isNativeApiRequest('GET', '/api/weekly-report'), true);
  assert.equal(isNativeApiRequest('POST', '/api/explain'), true);
  assert.equal(isNativeApiRequest('post', '/api/explain'), true);
  assert.equal(isNativeApiRequest('POST', '/api/push/live-activity'), true);
  assert.equal(isNativeApiRequest('POST', '/api/push/live-activity-end'), true);
  assert.equal(isNativeApiRequest('POST', '/api/push/live-device'), true);
  assert.equal(isNativeApiRequest('GET', '/api/push/live-activity'), false);
  // everything else: refused before it leaves the page
  assert.equal(isNativeApiRequest('GET', '/api/state'), false);
  assert.equal(isNativeApiRequest('POST', '/api/auth/logout'), false);
  assert.equal(isNativeApiRequest('POST', '/api/fleet/add'), false);
  assert.equal(isNativeApiRequest('GET', '/api/passkeys'), false);
  assert.equal(isNativeApiRequest('DELETE', '/api/logos'), false);
  assert.equal(isNativeApiRequest('GET', 'https://evil.example/api/logos'), false);
  assert.equal(isNativeApiRequest('GET', '/api/../api/logos'), false);
  assert.equal(isNativeApiRequest('GET', '/api//logos'), false);
  assert.equal(isNativeApiRequest('GET', '/api/logos/../auth/session'), false);
  assert.equal(isNativeApiRequest('GET', undefined as unknown as string), false);
});

test('a query string does not change which path is asked for', () => {
  assert.equal(isNativeApiRequest('GET', '/api/weekly-report?x=1'), true);
  assert.equal(isNativeApiRequest('GET', '/api/state?next=/api/logos'), false);
  assert.equal(isNativeApiRequest('GET', '/api/logos?next=../../x'), true);
});

test('actions are a closed list', () => {
  for (const name of NATIVE_ACTIONS) assert.equal(isNativeAction(name), true);
  for (const bad of ['eval', 'constructor', '__proto__', '', null, undefined, 7]) assert.equal(isNativeAction(bad), false);
  assert.equal(isNativeProgramId('all'), true);
  assert.equal(isNativeProgramId('MIRAS-1'), true);
  assert.equal(isNativeProgramId('../x'), false);
  assert.equal(isNativeProgramId(''), false);
  assert.equal(isNativeProgramId('a'.repeat(81)), false);
});

test('the signed-out gate says whether the session question was answered yet', () => {
  assert.deepEqual(buildNativeGate(), { v: 1, gate: 'out', checked: true });
  assert.deepEqual(buildNativeGate(false), { v: 1, gate: 'out', checked: false });
  // Nothing of a person is ever in a gate.
  assert.deepEqual(Object.keys(buildNativeGate(false)).sort(), ['checked', 'gate', 'v']);
});
