import test from 'node:test';
import assert from 'node:assert/strict';
import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import { incidentContentState, incidentCounts, liveActivityEvent, liveActivityPayload, liveAlert, validLiveActivityToken, LIVE_TOKEN_MAX_AGE_MS } from './liveActivity.ts';
import { classifyApnsAnswer, type ApnsEnv } from './apns.ts';
import { createPushService } from './pushService.ts';

const rows = (...tones: Array<'bad' | 'warn' | 'ok' | 'local'>) => tones.map(tone => ({ tone }));

test('counts match the app: local programs are not verifiable', () => {
  assert.deepEqual(incidentCounts(rows('bad', 'warn', 'ok', 'ok', 'local')), { bad: 1, warn: 1, working: 2, total: 4 });
  assert.equal(liveActivityEvent({ bad: 1, warn: 0, working: 0, total: 1 }), 'update');
  assert.equal(liveActivityEvent({ bad: 0, warn: 3, working: 0, total: 3 }), 'end');
});

test('content state is the app OrbitIncidentState: since in seconds since 2001, counts only', () => {
  const since = Date.UTC(2026, 11, 9, 8, 0, 0);
  const state = incidentContentState({ counts: { bad: 2, warn: 1, working: 5, total: 8 }, since, english: false, recovered: false });
  assert.deepEqual(Object.keys(state).sort(), ['bad', 'english', 'recovered', 'since', 'total', 'warn', 'working']);
  assert.equal(state.since, since / 1000 - 978_307_200);
  const recovered = incidentContentState({ counts: { bad: 0, warn: 1, working: 7, total: 8 }, since, english: true, recovered: true });
  assert.equal(recovered.recovered, true);
  assert.equal(recovered.bad, 0);
  // The real recovery moment rides only on the recovered state, and only when the caller names the run's own clock.
  assert.equal('recoveredAt' in recovered, false, 'no clock given: no recoveredAt, no fallback');
  assert.equal('recoveredAt' in state, false);
  const now = Date.UTC(2026, 11, 9, 9);
  const withClock = incidentContentState({ counts: { bad: 0, warn: 0, working: 8, total: 8 }, since, english: false, recovered: true, now });
  assert.equal(withClock.recoveredAt, now / 1000 - 978_307_200);
  const slow = incidentContentState({ counts: { bad: 0, warn: 1, working: 7, total: 8 }, since, english: false, recovered: true, now });
  assert.equal('recoveredAt' in slow, false, 'partial recovery must not trigger a full recovery celebration');
  assert.equal(liveAlert('recovered', 0, true, true, 1).body, 'No programs down; 1 slow');
  assert.equal('recoveredAt' in incidentContentState({ counts: { bad: 1, warn: 0, working: 7, total: 8 }, since, english: false, recovered: false, now }), false);
});

test('a stop alert names the program; names off or missing keeps the count-only text', () => {
  assert.equal(liveAlert('down', 1, false, false, 0, ['NAHJ']).body, 'NAHJ متوقف');
  assert.equal(liveAlert('down', 1, true, false, 0, ['NAHJ']).body, 'NAHJ is down');
  assert.equal(liveAlert('down', 5, false, false, 0, ['NAHJ', 'MIRAS', 'ORDER']).body, '5 برامج متوقفة: NAHJ، MIRAS، ORDER +2');
  assert.equal(liveAlert('down', 3, false, false, 0, ['NAHJ', 'MIRAS', 'ORDER']).body, '3 برامج متوقفة: NAHJ، MIRAS، ORDER');
  assert.equal(liveAlert('down', 1, false, false).body, 'برنامج واحد متوقف');
  assert.equal(liveAlert('down', 2, false, false, 0, []).body, 'برنامجان متوقفان');
  assert.equal(liveAlert('recovered', 0, false, false, 0, ['NAHJ']).body, 'عادت كل البرامج للعمل');
});

test('a payload without an alert is silent and carries the event', () => {
  const update = JSON.parse(liveActivityPayload('update', { bad: 1 }, 1000));
  assert.equal(update.aps.event, 'update');
  assert.equal(update.aps['stale-date'], 1000 + 1800);
  assert.equal(update.aps.alert, undefined);
  assert.equal(update.aps.sound, undefined);
  const end = JSON.parse(liveActivityPayload('end', { bad: 0 }, 1000));
  assert.equal(end.aps['dismissal-date'], 1000 + 300);
});

test('only hex activity tokens are accepted', () => {
  assert.equal(validLiveActivityToken('ab'.repeat(40)), true);
  assert.equal(validLiveActivityToken('zz'.repeat(40)), false);
  assert.equal(validLiveActivityToken(42), false);
});

function service(now: { t: number }, accepts: Record<string, ApnsEnv | 'gone'>) {
  const dir = fs.mkdtempSync(path.join(os.tmpdir(), 'orbit-live-'));
  const calls: Array<{ token: string; payload: any; env: ApnsEnv }> = [];
  const push = createPushService({
    firestore: null, snapshotPath: path.join(dir, 'push.json'), now: () => now.t,
    apns: async () => ({ sent: false }), webPush: async () => undefined,
    liveActivity: async (token, payload, env) => {
      calls.push({ token, payload: JSON.parse(payload), env });
      const owner = accepts[token];
      if (owner === 'gone') return classifyApnsAnswer(410, 'Unregistered');
      return owner === env ? classifyApnsAnswer(200, '') : classifyApnsAnswer(400, 'BadDeviceToken');
    },
  });
  return { push, calls, dir };
}

test('a registered card is updated only when the counts change, then ended and forgotten', async () => {
  const now = { t: Date.UTC(2026, 11, 9, 9) };
  const token = 'ab'.repeat(40);
  const { push, calls } = service(now, { [token]: 'production' });
  await push.load();
  await push.registerLiveActivity(token, now.t - 60_000, false);
  assert.equal(push.liveActivityCount(), 1);

  assert.deepEqual(await push.pushLiveActivities(rows('bad', 'ok')), { updated: 1, ended: 0, started: 0 });
  assert.equal(calls.at(-1)!.payload.aps['content-state'].bad, 1);
  // Same reading again: nothing is sent.
  assert.deepEqual(await push.pushLiveActivities(rows('bad', 'ok')), { updated: 0, ended: 0, started: 0 });
  assert.equal(calls.length, 1);
  assert.deepEqual(await push.pushLiveActivities(rows('bad', 'bad')), { updated: 1, ended: 0, started: 0 });
  // Nothing down: the card ends with «recovered» and the token is forgotten.
  assert.deepEqual(await push.pushLiveActivities(rows('ok', 'ok')), { updated: 0, ended: 1, started: 0 });
  assert.equal(calls.at(-1)!.payload.aps.event, 'end');
  assert.equal(calls.at(-1)!.payload.aps['content-state'].recovered, true);
  assert.equal(push.liveActivityCount(), 0);
});

test('a sandbox token is learnt, dead and expired tokens are dropped, and forget works', async () => {
  const now = { t: Date.UTC(2026, 11, 9, 9) };
  const sandbox = 'cd'.repeat(40), gone = 'ef'.repeat(40), old = '01'.repeat(40);
  const { push, calls } = service(now, { [sandbox]: 'sandbox', [gone]: 'gone', [old]: 'production' });
  await push.load();
  await push.registerLiveActivity(old, now.t, false);
  now.t += LIVE_TOKEN_MAX_AGE_MS;
  await push.registerLiveActivity(sandbox, now.t, true);
  await push.registerLiveActivity(gone, now.t, false);
  assert.equal(push.liveActivityCount(), 2, 'the expired token is pruned on register');
  await push.pushLiveActivities(rows('bad'));
  assert.equal(push.liveActivityCount(), 1);
  assert.deepEqual(calls.filter(c => c.token === sandbox).map(c => c.env), ['production', 'sandbox']);
  calls.length = 0;
  await push.pushLiveActivities(rows('bad', 'warn'));
  assert.deepEqual(calls.map(c => c.env), ['sandbox']);
  await push.forgetLiveActivity(sandbox);
  assert.equal(push.liveActivityCount(), 0);
});

test('a token registered or forgotten while sends are awaited is kept as the app left it', async () => {
  const now = { t: Date.UTC(2026, 11, 9, 9) };
  const a = 'aa'.repeat(40), b = 'bb'.repeat(40), late = 'cc'.repeat(40);
  const dir = fs.mkdtempSync(path.join(os.tmpdir(), 'orbit-live-'));
  let push: ReturnType<typeof createPushService>;
  push = createPushService({
    firestore: null, snapshotPath: path.join(dir, 'push.json'), now: () => now.t,
    apns: async () => ({ sent: false }), webPush: async () => undefined,
    liveActivity: async (token) => {
      // During the first send the app registers a new card and forgets b.
      if (token === a) { await push.registerLiveActivity(late, now.t, false); await push.forgetLiveActivity(b); }
      return classifyApnsAnswer(200, '');
    },
  });
  await push.load();
  await push.registerLiveActivity(b, now.t, false);
  await push.registerLiveActivity(a, now.t, false);
  await push.pushLiveActivities(rows('bad'));
  assert.equal(push.liveActivityCount(), 2, 'late is kept, b stays forgotten');
});
