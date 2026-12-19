import test from 'node:test';
import assert from 'node:assert/strict';
import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import express from 'express';
import { createPushService } from '../core/pushService.ts';
import { classifyApnsAnswer, ordinaryApnsPayload } from '../core/apns.ts';
import { inQuietHours, parseLiveCalm, soundAllowed, type LiveRow } from '../core/liveActivity.ts';
import { registerLiveRoutes } from './liveRoutes.ts';

// Phase 9 (Orbit): the person's quiet hours and alert switch reach the server, and only the sound goes (charter rules 3 and 9).

const CARD = 'ab'.repeat(40), START = 'cd'.repeat(40);
const row = (id: string, tone: LiveRow['tone']) => ({ tone, platform: { id, codeName: id.toUpperCase(), nameAr: id } }) as LiveRow;
/** 20:00 UTC is 23:00 in Kuwait (UTC+3). */
const NIGHT = Date.UTC(2026, 11, 9, 20), NOON = Date.UTC(2026, 11, 9, 9);

function service(at: number) {
  const now = { t: at };
  const sent: Array<{ token: string; aps: any; priority: number }> = [];
  const ordinary: Array<{ token: string; sound?: boolean }> = [];
  const dir = fs.mkdtempSync(path.join(os.tmpdir(), 'orbit-calm-'));
  const push = createPushService({
    firestore: null, snapshotPath: path.join(dir, 'push.json'), now: () => now.t,
    apns: async (token, _t, _b, _d, _env, sound) => { ordinary.push({ token, sound }); return { sent: true }; }, webPush: async () => undefined,
    liveActivity: async (token, payload, _env, priority) => { sent.push({ token, aps: JSON.parse(payload).aps, priority }); return classifyApnsAnswer(200, ''); },
  });
  return { push, sent, now, ordinary };
}

test('quiet hours: a window that wraps midnight, the phone\'s own clock, and nothing when none was chosen', () => {
  const calm = parseLiveCalm({ quiet: '1320-420', tz: '180' });
  assert.deepEqual(calm, { quiet: { start: 1320, end: 420, offset: 180 } });
  assert.equal(inQuietHours(calm, NIGHT), true, '23:00 in Kuwait');
  assert.equal(inQuietHours(calm, NOON), false, '12:00 in Kuwait');
  assert.equal(inQuietHours(calm, Date.UTC(2026, 11, 9, 3, 59)), true, '06:59 in Kuwait');
  assert.equal(inQuietHours(calm, Date.UTC(2026, 11, 9, 4, 0)), false, '07:00 in Kuwait');
  assert.equal(inQuietHours(parseLiveCalm({ quiet: '600-840', tz: '0' }), Date.UTC(2026, 11, 9, 11)), true, 'a daytime window');
  assert.equal(inQuietHours(undefined, NIGHT), false);
  assert.equal(soundAllowed(undefined, NIGHT), true);
  assert.equal(soundAllowed({ alerts: false }, NOON), false);
});

test('anything that does not fit means no choice, never a silenced alert by accident', () => {
  for (const bad of [{}, { quiet: '' }, { quiet: 'off', tz: '180' }, { quiet: '1320-420' }, { quiet: '1320-420', tz: '99999' }, { quiet: '1500-420', tz: '180' },
    { quiet: '600-600', tz: '180' }, { quiet: '-5-3', tz: '180' }, { quiet: 7, tz: '180' }, { quiet: '1320-420', tz: 'x' }]) {
    assert.deepEqual(parseLiveCalm(bad as Record<string, unknown>), {}, JSON.stringify(bad));
  }
  assert.deepEqual(parseLiveCalm({ alerts: '0' }), { alerts: false });
  assert.deepEqual(parseLiveCalm({ alerts: '1' }), {});
});

test('a remote start in quiet hours keeps its alert object but makes no sound; outside them it sounds as before', async () => {
  for (const [at, sound] of [[NIGHT, undefined], [NOON, 'default']] as const) {
    const { push, sent } = service(at);
    await push.load();
    const key = await push.createLiveDevice();
    await push.setStartToken(key, START, false, true, parseLiveCalm({ quiet: '1320-420', tz: '180', alerts: '1' }));
    assert.equal((await push.pushLiveActivities([row('a', 'bad')])).started, 1);
    assert.equal(sent[0].priority, 10);
    assert.ok(sent[0].aps.alert, 'the start keeps an alert object');
    assert.equal(sent[0].aps.alert.sound, sound);
  }
});

test('a card update or recovery in quiet hours is silent; a switched-off alert sends no alert at all but still updates', async () => {
  const { push, sent, now } = service(NIGHT);
  await push.load();
  const key = await push.createLiveDevice();
  await push.registerLiveActivity(CARD, now.t, false, { key, calm: parseLiveCalm({ quiet: '1320-420', tz: '180' }) });
  await push.pushLiveActivities([row('a', 'bad'), row('b', 'ok')]);
  sent.length = 0;
  await push.pushLiveActivities([row('a', 'bad'), row('b', 'bad')]);
  assert.equal(sent[0].aps.alert.body, 'برنامجان متوقفان: A، B', 'names are allowed here (no Focus switch)');
  assert.equal(sent[0].aps.alert.sound, undefined, 'quiet hours: words, no sound');
  assert.equal(sent[0].priority, 10, 'the count changed: still a decisive update');

  // The person turns the alert off from the settings page: the next one carries no alert.
  assert.equal(await push.setLiveCalm(key, { alerts: false }), true);
  sent.length = 0;
  await push.pushLiveActivities([row('a', 'bad'), row('b', 'bad'), row('c', 'bad')]);
  assert.equal(sent[0].aps.event, 'update');
  assert.equal(sent[0].aps.alert, undefined);
  assert.equal(sent[0].aps['content-state'].bad, 3, 'the card itself stays true');
  sent.length = 0;
  await push.pushLiveActivities([row('a', 'ok'), row('b', 'ok'), row('c', 'ok')]);
  assert.equal(sent[0].aps.event, 'end');
  assert.equal(sent[0].aps.alert, undefined);
});

test('an app that sends no choices (older, or nothing chosen) keeps today\'s sound, and clearing a choice brings it back', async () => {
  const { push, sent, now } = service(NIGHT);
  await push.load();
  const key = await push.createLiveDevice();
  await push.registerLiveActivity(CARD, now.t, false, { key });
  await push.pushLiveActivities([row('a', 'bad'), row('b', 'ok')]);
  sent.length = 0;
  await push.pushLiveActivities([row('a', 'bad'), row('b', 'bad')]);
  assert.equal(sent[0].aps.alert.sound, 'default');
  await push.setLiveCalm(key, parseLiveCalm({ quiet: '1320-420', tz: '180' }));
  await push.setLiveCalm(key, parseLiveCalm({ quiet: 'off' }));
  sent.length = 0;
  await push.pushLiveActivities([row('a', 'bad'), row('b', 'bad'), row('c', 'bad')]);
  assert.equal(sent[0].aps.alert.sound, 'default');
});

test('the settings route needs a known key, takes only the two choices, and registration bodies may carry them', async () => {
  const { push } = service(NOON);
  await push.load();
  const key = await push.createLiveDevice();
  const app = express();
  app.use(express.json());
  registerLiveRoutes(app, { push, check: async () => undefined, rows: () => [row('a', 'bad')] });
  const server = app.listen(0, '127.0.0.1');
  await new Promise(resolve => server.once('listening', resolve));
  const base = `http://127.0.0.1:${(server.address() as { port: number }).port}`;
  const post = (p: string, body: unknown) => fetch(base + p, { method: 'POST', headers: { 'content-type': 'application/json' }, body: JSON.stringify(body) });
  try {
    assert.equal((await post('/api/live/settings', { key: 'f'.repeat(64), quiet: '1320-420', tz: '180' })).status, 401);
    assert.equal((await post('/api/live/settings', { key, quiet: '1320-420', tz: '180', alerts: '0' })).status, 200);
    assert.equal((await post('/api/live/start-register', { key, token: START, english: 'false', names: 'true', quiet: '600-700', tz: '0' })).status, 200);
    assert.equal((await post('/api/live/register', { key, activityId: 'A', token: CARD, since: '1', english: 'false', names: 'true', alerts: '0' })).status, 200);
  } finally { server.close(); }
});

// The ordinary notification (what rings when a program goes down) follows the same choices, for the same phone.
const PHONE = 'ef'.repeat(32);
const problem = { kind: 'problem' as const, title: 'أوربت', body: 'برنامج توقف', tag: 't', url: '/' };

test('ordinary notification: quiet hours (wrapping midnight, the phone\'s own clock) send the banner without sound; outside them it sounds', async () => {
  for (const [at, sound, label] of [[NIGHT, false, '23:00 Kuwait'], [Date.UTC(2026, 11, 9, 3, 30), false, '06:30 Kuwait'], [NOON, true, '12:00 Kuwait']] as const) {
    const { push, ordinary } = service(at);
    await push.load();
    await push.subscribeNative(PHONE);
    assert.equal(await push.setNativeCalm(PHONE, parseLiveCalm({ quiet: '1320-420', tz: '180' })), true);
    const result = await push.send([problem]);
    assert.equal(result.sent, 1, `${label}: still delivered`);
    assert.equal(ordinary[0].sound, sound, label);
  }
  // A different offset moves the window: the same UTC instant is 20:00 in UTC+0, outside a 22:00-07:00 window.
  const { push, ordinary } = service(NIGHT);
  await push.load();
  await push.subscribeNative(PHONE);
  await push.setNativeCalm(PHONE, parseLiveCalm({ quiet: '1320-420', tz: '0' }));
  await push.send([problem]);
  assert.equal(ordinary[0].sound, true);
});

test('ordinary notification: alerts off means no sound but the banner still arrives; nothing chosen is the sound as today', async () => {
  const { push, ordinary } = service(NOON);
  await push.load();
  await push.subscribeNative(PHONE);
  await push.send([problem]);
  assert.equal(ordinary.at(-1)!.sound, true, 'nothing chosen');
  await push.setNativeCalm(PHONE, parseLiveCalm({ alerts: '0' }));
  assert.equal((await push.send([problem])).sent, 1);
  assert.equal(ordinary.at(-1)!.sound, false, 'alerts off');
  await push.setNativeCalm(PHONE, parseLiveCalm({ alerts: '1' }));
  await push.send([problem]);
  assert.equal(ordinary.at(-1)!.sound, true, 'a cleared choice brings the sound back');
  assert.equal(await push.setNativeCalm('aa'.repeat(32), { alerts: false }), false, 'an unknown token is ignored');
});

test('ordinary notification: one phone\'s choices do not silence another phone, and a replaced token keeps its phone\'s choices', async () => {
  const OTHER = '12'.repeat(32), NEW = '34'.repeat(32);
  const { push, ordinary } = service(NIGHT);
  await push.load();
  await push.subscribeNative(PHONE);
  await push.subscribeNative(OTHER);
  await push.setNativeCalm(PHONE, parseLiveCalm({ quiet: '1320-420', tz: '180' }));
  await push.send([problem]);
  assert.equal(ordinary.find(o => o.token === PHONE)!.sound, false);
  assert.equal(ordinary.find(o => o.token === OTHER)!.sound, true);
  ordinary.length = 0;
  await push.subscribeNative(NEW, PHONE);
  await push.send([problem], { nativeToken: NEW });
  assert.equal(ordinary[0].sound, false, 'iOS gave the phone a new token');
});

test('the APNs payload carries no sound key when silenced, and "default" otherwise', () => {
  const loud = JSON.parse(ordinaryApnsPayload('t', 'b', { kind: 'problem' }, true)), quiet = JSON.parse(ordinaryApnsPayload('t', 'b', { kind: 'problem' }, false));
  assert.equal(loud.aps.sound, 'default');
  assert.equal('sound' in quiet.aps, false);
  assert.deepEqual(quiet.aps.alert, { title: 't', body: 'b' }, 'the banner is the same');
  assert.equal(quiet.aps.category, loud.aps.category);
});

test('the settings route also reaches the phone\'s ordinary notification when the app sends its APNs token', async () => {
  const { push, ordinary } = service(NIGHT);
  await push.load();
  await push.subscribeNative(PHONE);
  const key = await push.createLiveDevice();
  const app = express();
  app.use(express.json());
  registerLiveRoutes(app, { push, check: async () => undefined, rows: () => [row('a', 'bad')] });
  const server = app.listen(0, '127.0.0.1');
  await new Promise(resolve => server.once('listening', resolve));
  const base = `http://127.0.0.1:${(server.address() as { port: number }).port}`;
  try {
    const res = await fetch(base + '/api/live/settings', { method: 'POST', headers: { 'content-type': 'application/json' }, body: JSON.stringify({ key, quiet: '1320-420', tz: '180', alerts: '1', apns: PHONE }) });
    assert.equal(res.status, 200);
    await push.send([problem]);
    assert.equal(ordinary.at(-1)!.sound, false, 'quiet hours reached the ordinary push');
    // An app that sends no token (older) changes nothing for the ordinary push.
    await fetch(base + '/api/live/settings', { method: 'POST', headers: { 'content-type': 'application/json' }, body: JSON.stringify({ key, alerts: '0' }) });
    await push.send([problem]);
    assert.equal(ordinary.at(-1)!.sound, false);
  } finally { server.close(); }
});

test('tz null or empty is no choice, never offset 0', () => {
  for (const tz of [null, '', ' ', undefined]) assert.deepEqual(parseLiveCalm({ quiet: '1320-420', tz }), {}, String(tz));
  assert.deepEqual(parseLiveCalm({ quiet: '1320-420', tz: 0 }), { quiet: { start: 1320, end: 420, offset: 0 } });
  assert.deepEqual(parseLiveCalm({ quiet: '1320-420', tz: '0' }), { quiet: { start: 1320, end: 420, offset: 0 } });
});
