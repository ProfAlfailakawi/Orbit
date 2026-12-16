import test from 'node:test';
import assert from 'node:assert/strict';
import { createRunTracking, digest, listRuns, readRun, runId, runPayload, runPhase, RUN_INTERVAL, RUN_TTL, type RunReading } from './runTracking.ts';

test('only real run states are described and identifiers cannot change the URL', async () => {
  assert.equal(runId('1/../../x'), false);
  assert.equal(runPhase('in_progress', null), 'in_progress');
  assert.equal(runPhase('completed', 'timed_out'), 'failure');
  assert.equal(runPhase('completed', 'neutral'), 'cancelled');
  assert.equal(runPhase('completed', null), 'unknown');
  let url = '';
  const fetcher = (async (u: string | URL | Request) => {
    url = String(u);
    return new Response(JSON.stringify({ id: 123, name: 'Deploy', status: 'in_progress', created_at: '2026-12-16T00:00:00Z' }));
  }) as typeof fetch;
  assert.equal(await readRun('../bad', 'repo', '123', undefined, fetcher), null);
  assert.equal((await readRun('owner', 'repo', '123', undefined, fetcher))?.phase, 'in_progress');
  assert.equal(url, 'https://api.github.com/repos/owner/repo/actions/runs/123');
});

test('list only active runs and omit commit messages and links', async () => {
  const fetcher = (async () => new Response(JSON.stringify({ workflow_runs: [
    { id: 1, name: 'Deploy', status: 'queued', created_at: '2026-12-16T00:00:00Z', display_title: 'private' },
    { id: 2, name: 'Done', status: 'completed', conclusion: 'success', created_at: '2026-12-16T00:00:00Z' },
  ] }))) as typeof fetch;
  const runs = await listRuns('owner', 'repo', undefined, fetcher);
  assert.ok(runs);
  assert.equal(runs.length, 1);
  assert.deepEqual(Object.keys(runs[0]).sort(), ['id', 'phase', 'started', 'workflow']);
});

test('tracking is opt-in, bounded, deduplicated, and ends on confirmed completion', async () => {
  let now = Date.UTC(2026, 11, 16), phase: RunReading['phase'] = 'queued';
  const sent: string[] = [], scheduled: string[] = [];
  const token = 'ab'.repeat(40), key = 'cd'.repeat(32);
  const tracker = createRunTracking({
    firestore: null, now: () => now,
    source: id => id === 'p' ? { id, owner: 'owner', repoName: 'repo', codeName: 'Project' } : undefined,
    auth: async () => undefined, knownDeviceHash: hash => hash === digest(key),
    read: async () => ({ phase, workflow: 'Deploy', started: now }),
    send: async (_token, payload) => { sent.push(payload); return { sent: true }; },
    schedule: async id => { scheduled.push(id); return true; },
  });
  assert.equal(await tracker.register(key, token, 'missing', '123', 'production'), false);
  assert.equal(await tracker.register(key, token, 'p', '123', 'production', false), true);
  assert.equal(await tracker.register(key, token, 'p', '123', 'production', false), true);
  now += RUN_INTERVAL; phase = 'in_progress';
  await tracker.tick(digest(token));
  assert.equal(JSON.parse(sent[0]).aps['content-state'].runPhase, 'in_progress');
  assert.equal(JSON.parse(sent[0]).aps['content-state'].english, false);
  now += RUN_INTERVAL; phase = 'success';
  await tracker.tick(digest(token));
  assert.equal(JSON.parse(sent[1]).aps.event, 'end');
  await tracker.tick(digest(token));
  assert.equal(sent.length, 2);
  assert.ok(scheduled.length >= 2);
});

test('expiry and sign-out end without claiming success; another device cannot stop a track', async () => {
  let now = 1000000;
  const sent: string[] = [], key = 'ab'.repeat(32), token = 'cd'.repeat(40);
  const tracker = createRunTracking({
    firestore: null, now: () => now, source: id => ({ id, owner: 'o', repoName: 'r', codeName: 'P' }),
    auth: async () => undefined, knownDeviceHash: () => true,
    read: async () => ({ phase: 'in_progress', workflow: 'Build', started: now }),
    send: async (_token, payload) => { sent.push(payload); return { sent: true }; }, schedule: async () => true,
  });
  await tracker.register(key, token, 'p', '123', 'production');
  await tracker.stop('wrong', token);
  now += RUN_TTL;
  await tracker.tick(digest(token));
  assert.equal(JSON.parse(sent[0]).aps['content-state'].runPhase, 'unknown');
  assert.equal(JSON.parse(sent[0]).aps.event, 'end');
  assert.equal(JSON.parse(runPayload({ phase: 'failure', workflow: 'Build', started: now }, 'P', true, now)).aps.event, 'end');
});
