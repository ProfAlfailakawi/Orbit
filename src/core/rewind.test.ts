import test from 'node:test';
import assert from 'node:assert/strict';
import { driftStart, toneAt, driftMarks, agoLabel } from './rewind.ts';
import type { ProgramRow } from './fleetStatus.ts';

const now = Date.parse('2026-12-09T12:00:00Z');
const H = 3_600_000;
const row = (id: string, tone: ProgramRow['tone'], extra: Partial<{ incidents: unknown[]; recentRuns: unknown[]; siteCheckedAt: string; siteProblems: string[] }> = {}): ProgramRow => ({
  platform: { id, recentRuns: extra.recentRuns ?? [], siteCheckedAt: extra.siteCheckedAt, siteProblems: extra.siteProblems } as unknown as ProgramRow['platform'],
  tone, text: '', needsCopy: tone !== 'ok', incidents: (extra.incidents ?? []) as ProgramRow['incidents'],
});

test('healthy and local rows never drift', () => {
  assert.equal(driftStart(row('a', 'ok'), now), null);
  assert.equal(driftStart(row('b', 'local'), now), null);
  assert.equal(toneAt(row('a', 'ok'), now - 5 * H, null), 'ok');
});

test('drift begins at the oldest open incident', () => {
  const r = row('a', 'bad', { incidents: [{ firstSeen: new Date(now - 3 * H).toISOString() }, { firstSeen: new Date(now - 5 * H).toISOString() }] });
  const start = driftStart(r, now);
  assert.equal(start, now - 5 * H);
  assert.equal(toneAt(r, now - 6 * H, start), 'ok');
  assert.equal(toneAt(r, now - 4 * H, start), 'bad');
});

test('without incidents a bad row uses its latest failing run streak', () => {
  const runs = [
    { timestamp: new Date(now - 1 * H).toISOString(), status: 'failure' },
    { timestamp: new Date(now - 2 * H).toISOString(), status: 'failure' },
    { timestamp: new Date(now - 3 * H).toISOString(), status: 'success' },
    { timestamp: new Date(now - 9 * H).toISOString(), status: 'failure' },
  ];
  assert.equal(driftStart(row('a', 'bad', { recentRuns: runs }), now), now - 2 * H);
});

test('an unknown start keeps the row drifted through the whole window', () => {
  const r = row('a', 'warn');
  assert.equal(driftStart(r, now), null);
  assert.equal(toneAt(r, now - 20 * H, null), 'warn');
  assert.deepEqual(driftMarks([r], now), []);
});

test('marks only cover drifts inside the window, oldest first', () => {
  const a = row('a', 'bad', { incidents: [{ firstSeen: new Date(now - 2 * H).toISOString() }] });
  const b = row('b', 'bad', { incidents: [{ firstSeen: new Date(now - 10 * H).toISOString() }] });
  const c = row('c', 'bad', { incidents: [{ firstSeen: new Date(now - 40 * H).toISOString() }] });
  assert.deepEqual(driftMarks([a, b, c], now).map(m => m.id), ['b', 'a']);
});

test('Arabic ago labels with Latin digits', () => {
  assert.equal(agoLabel(0), 'الآن');
  assert.equal(agoLabel(0.5), 'قبل 30 دقيقة');
  assert.equal(agoLabel(1), 'قبل ساعة');
  assert.equal(agoLabel(2), 'قبل ساعتين');
  assert.equal(agoLabel(5), 'قبل 5 ساعات');
  assert.equal(agoLabel(24), 'قبل 24 ساعة');
});
