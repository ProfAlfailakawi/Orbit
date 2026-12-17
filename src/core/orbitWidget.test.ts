import { test } from 'node:test';
import assert from 'node:assert/strict';
import type { AddressInfo } from 'node:net';
import express from 'express';
import type { ProgramRow, RowTone } from './fleetStatus.ts';
import type { GlanceRecord, GlanceStore } from './widgetGlance.ts';
import { glanceSha } from './widgetGlance.ts';
import { createOrbitWidget, hoursText, observeHours, orbitWidgetReading, type OrbitWidgetMemory } from './orbitWidget.ts';
import { registerWidgetEnrollRoute, registerWidgetKeyRoutes } from '../server/widgetRoutes.ts';
import { sendApnsGlance } from './apns.ts';

const HOUR = 3_600_000;
const NOW = Date.parse('2026-12-17T12:30:00Z');
const at = (hoursAgo: number) => new Date(NOW - hoursAgo * HOUR).toISOString();
const row = (id: string, tone: RowTone, checked = at(0)): ProgramRow => ({
  platform: { id, codeName: id.toUpperCase(), nameAr: id, siteCheckedAt: checked, productionUrl: 'https://secret.example/path' } as never,
  tone, text: 'رسالة خطأ سرية', needsCopy: false, incidents: [],
});

function memoryStore() {
  const map = new Map<string, GlanceRecord>();
  const store: GlanceStore = {
    get: async id => map.get(id) ?? null,
    set: async (id, v) => { map.set(id, v); },
    patch: async (id, v) => { const k = map.get(id); if (k) map.set(id, { ...k, ...v }); },
    remove: async id => { map.delete(id); },
    byOwner: async owner => [...map].filter(([, r]) => r.owner === owner).map(([id, record]) => ({ id, record })),
  };
  return { map, store };
}

function setup() {
  const { map, store } = memoryStore();
  const state = { rows: [row('miras', 'ok'), row('nahj', 'ok')], code: 'one', sent: [] as string[], saved: undefined as OrbitWidgetMemory | undefined, fail: false, now: NOW };
  const widget = createOrbitWidget({
    store, rows: () => state.rows, since: () => NOW - HOUR, now: () => state.now,
    send: async (kind, token) => { if (state.fail) return { sent: false, reason: 'APNS_500' }; state.sent.push(`${kind}:${token}`); return { sent: true }; },
    memory: { load: async () => state.saved, save: async v => { state.saved = v; } },
    scope: () => state.code,
  });
  return { widget, state, map };
}

test('an hour nobody looked at stays unknown, a seen outage is kept', () => {
  let memory: OrbitWidgetMemory = { hours: [] };
  memory = observeHours(memory, [row('a', 'ok', at(5))], NOW);
  memory = observeHours(memory, [row('a', 'bad', at(2))], NOW);
  memory = observeHours(memory, [row('a', 'ok', at(0))], NOW);
  const { hour, hours } = hoursText(memory);
  assert.equal(hour, Math.floor(NOW / HOUR));
  assert.equal(hours.length, 24);
  assert.equal(hours.slice(-6), 'o..x.o');
  assert.equal(hours.slice(0, -6), '.'.repeat(18));
  // The same check again changes nothing.
  assert.equal(observeHours(memory, [row('a', 'ok', at(0))], NOW), memory);
});

test('a check older than a day leaves no dot', () => {
  const memory = observeHours({ hours: [] }, [row('a', 'ok', at(40))], NOW);
  assert.equal(hoursText(memory).hours, '');
});

test('the reading carries names and counts only, the down ones first', () => {
  const reading = orbitWidgetReading([row('a', 'ok'), row('b', 'bad'), row('c', 'local')], { hours: [] }, NOW - HOUR, false)!;
  assert.deepEqual(reading.programs.map(p => p.id), ['b', 'a', 'c']);
  assert.equal(reading.total, 2);
  assert.equal(reading.since, Math.floor((NOW - HOUR) / 1000));
  const text = JSON.stringify(reading);
  for (const forbidden of ['secret', 'http', 'رسالة']) assert.ok(!text.includes(forbidden), forbidden);
  assert.equal(orbitWidgetReading([row('a', 'ok')], { hours: [] }, NOW, false)!.since, undefined);
});

test('a push goes out when what is down changes, never for a new check time, and is retried after a failure', async () => {
  const { widget, state, map } = setup();
  const key = 'a'.repeat(64);
  assert.equal((await widget.enroll({ key, owner: 'operator', scope: 'one', language: 'ar', deviceId: 'phone', device: undefined })).status, 200);
  await widget.observe();
  await widget.snapshot(key, { push: 'b'.repeat(64) });
  state.sent.length = 0;
  state.now += 6 * 60_000;
  state.rows = [row('miras', 'ok', new Date(state.now).toISOString()), row('nahj', 'ok')];
  await widget.observe();
  assert.deepEqual(state.sent, []);
  state.rows = [row('miras', 'bad'), row('nahj', 'ok')];
  state.fail = true;
  await widget.observe();
  assert.deepEqual(state.sent, []);
  state.fail = false;
  await widget.observe();
  assert.deepEqual(state.sent, [`widgets:${'b'.repeat(64)}`]);
  await widget.observe();
  assert.equal(state.sent.length, 1);
  // A changed access code closes every key given under the old one.
  state.code = 'two';
  assert.equal((await widget.snapshot(key, {})).status, 401);
  assert.equal(map.has(glanceSha(key)), false);
});

test('the routes: only a key reads, a withdrawn key is refused', async () => {
  const { widget } = setup();
  const app = express();
  app.use(express.json());
  registerWidgetKeyRoutes(app, widget);
  // The real server puts its session gate between the two.
  app.use('/api', (req, res, next) => (req.get('authorization') === 'Bearer session' ? next() : res.status(401).end()));
  registerWidgetEnrollRoute(app, widget);
  const server = app.listen(0);
  const base = `http://127.0.0.1:${(server.address() as AddressInfo).port}/api/widget/`;
  const post = (path: string, body: object, auth?: string) => fetch(base + path, { method: 'POST', headers: { 'content-type': 'application/json', ...(auth ? { authorization: auth } : {}) }, body: JSON.stringify(body) });
  try {
    const key = 'c'.repeat(64);
    assert.equal((await post('enroll', { key, deviceId: 'phone' })).status, 401);
    assert.equal((await post('enroll', { key, deviceId: 'phone', language: 'en' }, 'Bearer session')).status, 200);
    assert.equal((await post('snapshot', {})).status, 401);
    assert.equal((await post('snapshot', {}, `Bearer ${'d'.repeat(64)}`)).status, 401);
    const first = await post('snapshot', {}, `Bearer ${key}`);
    const body = await first.json() as { reading: { english: boolean; total: number }; hash: string };
    assert.equal(body.reading.english, true);
    assert.equal(body.reading.total, 2);
    assert.deepEqual(await (await post('snapshot', { known: body.hash }, `Bearer ${key}`)).json(), { same: true });
    assert.equal((await post('revoke', {}, `Bearer ${key}`)).status, 200);
    assert.equal((await post('snapshot', {}, `Bearer ${key}`)).status, 401);
  } finally { server.close(); }
});

test('unknown keys cannot starve a real widget, and revoking one writes nothing', async () => {
  const { store } = memoryStore();
  let removes = 0;
  const remove = store.remove;
  store.remove = async id => { removes += 1; await remove(id); };
  const widget = createOrbitWidget({
    store, rows: () => [row('a', 'ok')], since: () => null, send: async () => ({ sent: true }),
    memory: { load: async () => undefined, save: async () => {} }, scope: () => 's', now: () => NOW,
  });
  const key = 'c'.repeat(64);
  await widget.enroll({ key, owner: 'operator', scope: 's', language: 'ar', deviceId: 'phone' });
  const app = express();
  app.use(express.json());
  registerWidgetKeyRoutes(app, widget);
  const server = app.listen(0);
  const base = `http://127.0.0.1:${(server.address() as AddressInfo).port}/api/widget/`;
  const post = async (path: string, k: string) => (await fetch(base + path, { method: 'POST', headers: { authorization: `Bearer ${k}` } })).status;
  const noise = (i: number) => i.toString(16).padStart(64, '0');
  try {
    let last = 0;
    for (let i = 1; i <= 70; i += 1) last = await post('snapshot', noise(i));
    assert.equal(last, 429);
    assert.equal(await post('snapshot', key), 200);
    for (let i = 1; i <= 40; i += 1) last = await post('revoke', noise(i));
    assert.equal(last, 429);
    assert.equal(removes, 0);
    assert.equal(await post('revoke', key), 200);
    assert.equal(removes, 1);
  } finally { server.close(); }
});

test('the APNs refresh carries no data and tries the other environment once', async () => {
  const calls: Array<{ env: string; headers: Record<string, string>; body: string }> = [];
  const result = await sendApnsGlance('widgets', 'e'.repeat(64), async (_t, headers, body, env) => {
    calls.push({ env, headers, body });
    return calls.length === 1 ? { sent: false, wrongEnv: true } : { sent: true };
  });
  assert.equal(result.sent, true);
  assert.deepEqual(calls.map(c => c.env), ['production', 'sandbox']);
  assert.equal(calls[0].headers['apns-topic'], 'com.dralfailakawi.orbit.push-type.widgets');
  assert.equal(calls[0].body, '{"aps":{"content-changed":true}}');
});
