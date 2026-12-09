import test from 'node:test';
import assert from 'node:assert/strict';
import { driftStart, toneAt, driftMarks, agoLabel, momentText } from './rewind.ts';
import { summarize } from './fleetStatus.ts';
import fs from 'node:fs';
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

test('the hero words follow the moment shown; the reason is labelled as now', () => {
  const nowRows = [row('a', 'bad'), row('b', 'ok')];
  const nowSummary = summarize(nowRows, 'فشل البناء');
  const live = momentText(nowRows, 0, nowSummary);
  assert.equal(live.when, null);
  assert.equal(live.headline, nowSummary.headline);
  assert.equal(live.reasonLabel, 'السبب: ');
  // Three hours back, before the drift: everything was working then.
  const back = momentText([row('a', 'ok'), row('b', 'ok')], 3, nowSummary);
  assert.equal(back.when, 'قبل 3 ساعات');
  assert.equal(back.headline, 'كل البرامج تعمل');
  assert.equal(back.reasonLabel, 'السبب الآن: ');
  // A row that was fine then loses its early-warning flag then.
  const early = momentText([{ ...row('a', 'ok'), early: true }, { ...row('b', 'warn'), early: true }], 2, nowSummary);
  assert.match(early.headline, /تحذير مبكر/);
});

test('the drift dots never block dragging the thumb, and the light rail and thumb reach 3:1', () => {
  const css = fs.readFileSync(new URL('../app.css', import.meta.url), 'utf8');
  const btn = css.match(/\.rewind-mark button \{([^}]*)\}/)?.[1] ?? '';
  assert.match(btn, /pointer-events: none/);
  assert.doesNotMatch(btn, /pointer-events: auto/);
  const lum = (hex: string) => { const c = [1, 3, 5].map(i => parseInt(hex.slice(i, i + 2), 16) / 255).map(v => (v <= 0.03928 ? v / 12.92 : ((v + 0.055) / 1.055) ** 2.4)); return 0.2126 * c[0] + 0.7152 * c[1] + 0.0722 * c[2]; };
  const ratio = (a: string, b: string) => { const [x, y] = [lum(a), lum(b)].sort((p, q) => q - p); return (x + 0.05) / (y + 0.05); };
  const tok = css.match(/\.rewind \{\s*\/\*[^*]*\*\/\s*--rw-rail: (#[0-9a-f]{6}); --rw-thumb: (#[0-9a-f]{6});/i);
  assert.ok(tok, 'light rewind tokens');
  for (const sky of ['#f3f8fd', '#e2f1f1']) {
    assert.ok(ratio(tok![1], sky) >= 3, `rail on ${sky}`);
    assert.ok(ratio(tok![2], sky) >= 3, `thumb on ${sky}`);
  }
});
