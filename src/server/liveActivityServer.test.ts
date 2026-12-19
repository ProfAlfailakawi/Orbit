import test from 'node:test';
import assert from 'node:assert/strict';
import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import express from 'express';
import { createPushService } from '../core/pushService.ts';
import { classifyApnsAnswer } from '../core/apns.ts';
import { incidentContentState, liveActivityPayload, liveAlert, observeIncident, outagesToday, LIVE_REFRESH_AFTER_MS, type LiveRow } from '../core/liveActivity.ts';
import { createHeartbeatBooker, createHeartbeatRun, heartbeatConfig, triggerClaimsAllowed, withinMs, HEARTBEAT_EVERY_MS, notifyWhenUnsaved, releaseThenNotify } from './liveTrigger.ts';
import { registerLiveRoutes } from './liveRoutes.ts';

const CARD = 'ab'.repeat(40), START = 'cd'.repeat(40), NEXT = 'ef'.repeat(40);
const row = (id: string, tone: LiveRow['tone']) => ({ tone, platform: { id, codeName: id.toUpperCase(), nameAr: id } }) as LiveRow;

function service() {
  const now = { t: Date.UTC(2026, 11, 9, 9) };
  const sent: Array<{ token: string; aps: any; priority: number }> = [];
  const android: Array<{ token: string; data: Record<string, string> }> = [];
  const dir = fs.mkdtempSync(path.join(os.tmpdir(), 'orbit-live-'));
  const push = createPushService({
    firestore: null, snapshotPath: path.join(dir, 'push.json'), now: () => now.t,
    apns: async () => ({ sent: false }), webPush: async () => undefined,
    liveActivity: async (token, payload, _env, priority) => { sent.push({ token, aps: JSON.parse(payload).aps, priority }); return classifyApnsAnswer(200, ''); },
    androidLive: async (token, data) => { android.push({ token, data }); return { sent: true }; },
  });
  return { push, sent, android, now };
}

test('Android FCM uses the authenticated device and sends one private start, update and end', async () => {
  const { push, android, now } = service();
  await push.load();
  const key = await push.createLiveDevice();
  const token = 'fcm:' + 'A'.repeat(90);
  assert.equal(await push.setAndroidToken('0'.repeat(64), token, false), false);
  assert.equal(await push.setAndroidToken(key, token, false), true);
  await push.pushLiveActivities([row('a', 'bad'), row('b', 'ok')]);
  assert.equal(android.length, 1);
  assert.equal(android[0].data.liveAction, 'start');
  assert.equal(android[0].data.liveBad, '1');
  assert.equal(android[0].data.liveAsOf, String(now.t));
  assert.deepEqual(Object.keys(android[0].data).sort(), ['liveAction', 'liveAsOf', 'liveBad', 'liveKey', 'liveKind', 'liveToday', 'liveTotal', 'liveVersion', 'liveWarn', 'liveWorking'].sort(), 'no program name or free text');
  await push.pushLiveActivities([row('a', 'bad'), row('b', 'ok')]);
  assert.equal(android.length, 1, 'unchanged state is quiet');
  await push.pushLiveActivities([row('a', 'bad'), row('b', 'bad')]);
  assert.equal(android.at(-1)?.data.liveAction, 'update');
  await push.pushLiveActivities([row('a', 'ok'), row('b', 'ok')]);
  assert.equal(android.at(-1)?.data.liveAction, 'end');
  await push.revokeLiveDevice(key);
  await push.pushLiveActivities([row('a', 'bad')]);
  assert.equal(android.length, 3, 'signed-out device gets no more pushes');
});

test('the first reading is a baseline; later outages are counted on the Kuwait day', () => {
  const t = Date.UTC(2026, 11, 9, 9);
  const first = observeIncident(undefined, ['a'], t);
  assert.deepEqual(first, { incident: { since: t, down: ['a'] }, outages: [] });
  const second = observeIncident(first, ['a', 'b'], t + 60_000);
  assert.equal(second.incident!.since, t);
  assert.equal(outagesToday(second.outages, t + 60_000), 1);
  assert.equal(observeIncident(second, [], t + 120_000).incident, null);
  // 21:00 UTC is already tomorrow in Kuwait.
  assert.equal(outagesToday(second.outages, Date.UTC(2026, 11, 9, 21)), 0);
});

test('a device with a start token gets one card per incident, with an alert, and none once it has one', async () => {
  const { push, sent, now } = service();
  await push.load();
  const key = await push.createLiveDevice();
  assert.equal(await push.setStartToken('0'.repeat(64), START, false, true), false, 'an unknown key registers nothing');
  assert.equal(await push.setStartToken(key, START, false, true), true);
  await push.pushLiveActivities([row('a', 'ok')]);
  assert.equal(sent.length, 0, 'nothing down: nothing starts');

  assert.equal((await push.pushLiveActivities([row('a', 'bad'), row('b', 'ok')])).started, 1);
  const start = sent[0];
  assert.equal(start.token, START);
  assert.equal(start.priority, 10);
  assert.equal(start.aps.event, 'start');
  assert.equal(start.aps['attributes-type'], 'OrbitIncidentAttributes');
  assert.deepEqual(start.aps.attributes, { kind: 'incident' });
  assert.equal(start.aps['input-push-token'], 1);
  assert.equal(start.aps.alert.sound, 'default');
  assert.equal(start.aps.alert.body, 'A متوقف', 'the start alert names the stopped program');
  assert.equal(start.aps['content-state'].name, 'A');
  assert.equal(start.aps['content-state'].today, 1);
  assert.equal((await push.pushLiveActivities([row('a', 'bad')])).started, 0, 'the same incident starts once');

  // The app, woken by the start, hands over the card's update token; another outage updates it with an alert.
  await push.registerLiveActivity(CARD, now.t, false, { key, names: false });
  await push.pushLiveActivities([row('a', 'bad'), row('b', 'ok')]);
  sent.length = 0;
  await push.pushLiveActivities([row('a', 'bad'), row('b', 'bad')], { sounded: false });
  assert.equal(sent[0].priority, 10);
  assert.equal(sent[0].aps.alert.body, 'برنامجان متوقفان', 'a Focus without names: count only');
  assert.equal(sent[0].aps['content-state'].name, undefined, 'a Focus without names, and two down');

  // Recovery: the card ends, says how long, and alerts once.
  now.t += 14 * 60_000;
  sent.length = 0;
  assert.equal((await push.pushLiveActivities([row('a', 'ok'), row('b', 'ok')])).ended, 1);
  assert.equal(sent[0].aps.event, 'end');
  assert.equal(sent[0].aps['content-state'].minutes, 14);
  assert.equal(sent[0].aps.alert.body, 'عادت كل البرامج للعمل');
  assert.equal(push.liveActivityCount(), 0);

  // The next incident starts a card again.
  assert.equal((await push.pushLiveActivities([row('a', 'bad')])).started, 1);
});

test('no remote start where the app already follows a card, and the card alert is silent after an ordinary one', async () => {
  const { push, sent, now } = service();
  await push.load();
  await push.subscribeNative('9'.repeat(64));
  const key = await push.createLiveDevice();
  await push.setStartToken(key, START, true, true);
  await push.registerLiveActivity(CARD, now.t, true, { key });
  assert.equal((await push.pushLiveActivities([row('a', 'bad')])).started, 0);
  await push.forgetLiveActivity(CARD); // hidden: it stays hidden for this incident
  assert.equal((await push.pushLiveActivities([row('a', 'bad')])).started, 0);
  await push.pushLiveActivities([row('a', 'ok')]);
  now.t += 60_000;
  sent.length = 0;
  await push.pushLiveActivities([row('a', 'bad')], { sounded: true });
  assert.equal(sent[0].aps.alert.sound, undefined);
});

test('a steady outage is refreshed at priority 5 by the heartbeat, with no alert', async () => {
  const { push, sent, now } = service();
  await push.load();
  await push.registerLiveActivity(CARD, now.t, false);
  await push.pushLiveActivities([row('a', 'bad')]);
  assert.equal(push.needsHeartbeat(), true);
  sent.length = 0;
  await push.pushLiveActivities([row('a', 'bad')], { heartbeat: true });
  assert.equal(sent.length, 0, 'just sent: not yet');
  for (let i = 0; i < 8; i++) { // two hours
    now.t += HEARTBEAT_EVERY_MS;
    await push.pushLiveActivities([row('a', 'bad')], { heartbeat: true });
  }
  assert.equal(sent.length, 8);
  assert.ok(LIVE_REFRESH_AFTER_MS < HEARTBEAT_EVERY_MS);
  for (const p of sent) { assert.equal(p.priority, 5); assert.equal(p.aps.alert, undefined); assert.equal(p.aps['stale-date'] > p.aps.timestamp, true); }
});

test('sign-out forgets the key, its start token and its cards', async () => {
  const { push, sent } = service();
  await push.load();
  const key = await push.createLiveDevice();
  await push.setStartToken(key, START, false, true);
  await push.registerLiveActivity(NEXT, 0, false, { key });
  await push.revokeLiveDevice(key);
  assert.equal(push.knowsDevice(key), false);
  assert.equal(push.liveActivityCount(), 0);
  await push.pushLiveActivities([row('a', 'bad')]);
  assert.equal(sent.length, 0);
});

test('the native routes refuse an unknown key and answer with counts only', async () => {
  const { push } = service();
  await push.load();
  const key = await push.createLiveDevice();
  const app = express();
  app.use(express.json());
  let checks = 0;
  registerLiveRoutes(app, { push, check: async () => { checks += 1; }, rows: () => [row('a', 'bad')] });
  const server = app.listen(0, '127.0.0.1');
  await new Promise(resolve => server.once('listening', resolve));
  const base = `http://127.0.0.1:${(server.address() as { port: number }).port}`;
  const post = (p: string, body: unknown) => fetch(base + p, { method: 'POST', headers: { 'content-type': 'application/json' }, body: JSON.stringify(body) });
  try {
    for (const p of ['register', 'start-register', 'check', 'status']) assert.equal((await post('/api/live/' + p, { key: 'f'.repeat(64), token: CARD })).status, 401);
    assert.equal((await post('/api/live/register', { key, token: 'nope' })).status, 400);
    assert.equal((await post('/api/live/android-register', { token: 'fcm:' + 'A'.repeat(90) })).status, 401);
    assert.equal((await fetch(base + '/api/live/android-register', { method: 'POST', headers: { 'content-type': 'application/json', authorization: 'Bearer ' + key }, body: JSON.stringify({ token: 'fcm:' + 'A'.repeat(90), english: false }) })).status, 200);
    assert.equal((await post('/api/live/register', { key, activityId: 'A', token: CARD, since: '1', english: 'true', names: 'true' })).status, 200);
    assert.equal(push.liveActivityCount(), 1);
    assert.equal((await post('/api/live/unregister', { activityId: 'A', token: CARD })).status, 200);
    assert.equal(push.liveActivityCount(), 0);
    const answer = await (await post('/api/live/check', { key })).json();
    assert.deepEqual(Object.keys(answer).sort(), ['bad', 'since', 'today', 'total', 'warn', 'working']);
    assert.equal((await post('/api/live/check', { key })).status, 429);
    assert.equal(checks, 1);
  } finally { server.close(); }
});

test('only the trigger account on this service may wake it; one task per quarter hour; off outside production', async () => {
  assert.equal(heartbeatConfig({}), null);
  const config = heartbeatConfig({ DATA_STORE: 'firestore', FIREBASE_PROJECT_ID: 'p', SCHEDULER_AUDIENCE: 'https://orbit.run.app' })!;
  assert.equal(config.serviceAccount, 'orbit-live-trigger@p.iam.gserviceaccount.com');
  assert.equal(config.url, 'https://orbit.run.app/internal/live/heartbeat');
  const claims = { email: config.serviceAccount, email_verified: true, aud: config.audience };
  assert.equal(triggerClaimsAllowed(claims, config.serviceAccount, config.audience), true);
  assert.equal(triggerClaimsAllowed({ ...claims, email: 'x@y' }, config.serviceAccount, config.audience), false);
  assert.equal(triggerClaimsAllowed({ ...claims, aud: 'https://evil.example' }, config.serviceAccount, config.audience), false);
  assert.equal(triggerClaimsAllowed({ ...claims, email_verified: false }, config.serviceAccount, config.audience), false);
  const tasks: any[] = [];
  const clock = { t: HEARTBEAT_EVERY_MS * 100 + 5 };
  const book = createHeartbeatBooker(config, async () => 't', (async (_url: any, init: any) => { tasks.push(JSON.parse(init.body).task); return new Response('{}'); }) as typeof fetch, () => clock.t);
  await book(); await book();
  assert.equal(tasks.length, 1);
  assert.equal(tasks[0].name, `${config.queue}/tasks/hb-101`);
  clock.t += HEARTBEAT_EVERY_MS;
  await book();
  assert.equal(tasks.length, 2);
});

test('a key idle for 90 days stops working; use keeps it alive, written at most hourly', async () => {
  const { push, now } = service();
  await push.load();
  const key = await push.createLiveDevice();
  now.t += 40 * 86_400_000;
  assert.equal(await push.useDevice(key), true);
  now.t += 40 * 86_400_000; // 80 days after creation but 40 after the last use
  assert.equal(await push.useDevice(key), true);
  now.t += 91 * 86_400_000;
  assert.equal(push.knowsDevice(key), false);
  assert.equal(await push.useDevice(key), false);
  assert.equal(await push.setStartToken(key, START, false, true), false);
});

test('the routes are rate limited per key and for the whole service', async () => {
  const { push } = service();
  await push.load();
  const key = await push.createLiveDevice();
  const app = express();
  app.use(express.json());
  registerLiveRoutes(app, { push, check: async () => undefined, rows: () => [row('a', 'ok')] });
  const server = app.listen(0, '127.0.0.1');
  await new Promise(resolve => server.once('listening', resolve));
  const base = `http://127.0.0.1:${(server.address() as { port: number }).port}`;
  const post = (p: string, body: unknown) => fetch(base + p, { method: 'POST', headers: { 'content-type': 'application/json' }, body: JSON.stringify(body) });
  try {
    const codes: number[] = [];
    for (let i = 0; i < 8; i++) codes.push((await post('/api/live/status', { key })).status);
    assert.deepEqual(codes, [200, 200, 200, 200, 200, 200, 429, 429]);
    assert.equal((await post('/api/live/revoke', { key: 'e'.repeat(64) })).status, 200, 'another caller is not slowed by it');
  } finally { server.close(); }
});

test('the heartbeat books the next wake-up even when the re-check fails, and not when no card is followed', async () => {
  const calls: string[] = [];
  const make = (needs: boolean, fail: boolean) => createHeartbeatRun({
    needs: () => needs, down: () => ['a'],
    recheck: async only => { calls.push('recheck:' + only.join()); if (fail) throw new Error('boom'); },
    book: async () => { calls.push('book'); },
  });
  await make(true, true)();
  assert.deepEqual(calls.splice(0), ['recheck:a', 'book']);
  await make(true, false)();
  assert.deepEqual(calls.splice(0), ['recheck:a', 'book']);
  await make(false, false)();
  assert.deepEqual(calls, []);
});

test('an answer to a beacon waits for the push no longer than the limit', async () => {
  const t0 = Date.now();
  await withinMs(new Promise(() => undefined), 50);
  assert.ok(Date.now() - t0 < 1000);
  await withinMs(Promise.reject(new Error('x')), 50);
});

/** The one file both languages read: the server writes it here, the Swift tests decode it into OrbitIncidentState. */
const CONTRACT = new URL('../../apple/NativeTests/Tests/NativeCoreTests/orbit-live-contract.json', import.meta.url);

test('the content-state contract file is what the server sends', () => {
  const now = Date.UTC(2026, 11, 9, 9), since = now - 14 * 60_000;
  const counts = { bad: 1, warn: 1, working: 3, total: 5 };
  const contract = {
    start: JSON.parse(liveActivityPayload('start', incidentContentState({ counts, since, english: false, recovered: false, today: 2, name: 'مثال' }), now / 1000, liveAlert('down', 1, false, true))).aps,
    update: JSON.parse(liveActivityPayload('update', incidentContentState({ counts, since, english: true, recovered: false, checked: now }), now / 1000)).aps,
    end: JSON.parse(liveActivityPayload('end', incidentContentState({ counts: { ...counts, bad: 0, warn: 0, working: 5 }, since, english: false, recovered: true, today: 2, now }), now / 1000)).aps,
  };
  const text = JSON.stringify(contract, null, 2) + '\n';
  if (process.env.UPDATE_CONTRACT) fs.writeFileSync(CONTRACT, text);
  assert.equal(fs.readFileSync(CONTRACT, 'utf8'), text, 'run: UPDATE_CONTRACT=1 npm test');
});

test('a failed save still lets the alerts and the card follow the reading; a good save leaves that to the caller', async () => {
  let calls = 0;
  await notifyWhenUnsaved(false, async () => { calls += 1; });
  assert.equal(calls, 1);
  await notifyWhenUnsaved(true, async () => { calls += 1; });
  assert.equal(calls, 1);
  await notifyWhenUnsaved(false, async () => { throw new Error('push down'); }); // must not throw
});

test('server.ts sends the alerts and the card before it gives up on a failed save (both sync routes)', () => {
  const source = fs.readFileSync(new URL('../../server.ts', import.meta.url), 'utf8');
  const give = (route: string) => {
    const from = source.indexOf(route);
    assert.ok(from > -1, route);
    const body = source.slice(from, source.indexOf('\n  app.', from + 10));
    return { notified: body.indexOf('releaseThenNotify('), gaveUp: Math.min(...['res.status(503)', "throw new Error('Firestore state persistence failed')"].map(t => body.indexOf(t)).filter(n => n > -1)) };
  };
  for (const route of ["app.post('/api/github/sync'", "app.post('/internal/scheduler/github-sync'"]) {
    const { notified, gaveUp } = give(route);
    assert.ok(notified > -1 && notified < gaveUp, `${route}: notify must come before giving up on an unsaved run`);
  }
});

test('the sync lease is released before the unsaved readings are announced, and only once (behavioural)', async () => {
  for (const [saved, healthy, releases, notifies] of [[false, true, 1, 1], [true, false, 1, 0], [false, false, 1, 1], [true, true, 0, 0]] as const) {
    const order: string[] = [];
    const released = await releaseThenNotify({ saved, healthy, release: async () => { order.push('release'); }, notify: async () => { order.push('notify'); } });
    assert.equal(order.filter(x => x === 'release').length, releases, `saved=${saved} healthy=${healthy}`);
    assert.equal(order.filter(x => x === 'notify').length, notifies);
    assert.equal(released, releases === 1, 'the caller learns whether it must release again');
    if (releases && notifies) assert.deepEqual(order, ['release', 'notify'], 'the lease first');
  }
  // A slow or failing push never holds the lease or throws.
  const order: string[] = [];
  await releaseThenNotify({ saved: false, healthy: true, release: async () => { order.push('release'); }, notify: async () => { throw new Error('apns down'); } });
  assert.deepEqual(order, ['release']);
});
