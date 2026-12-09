/**
 * «إعادة المدار»: اسحب الزمن للخلف 24 ساعة لترى متى انحرف كل كوكب.
 *
 * لا يخترع تاريخًا: لحظة الانحراف هي أقدم ما شهده أوربت نفسه لهذا البرنامج — أول ظهور لحادثة مفتوحة،
 * أو أول فشل في آخر سلسلة فشل لـ GitHub Actions، أو لحظة الفحص الذي رأى المشكلة. إن لم يُعرف شيء
 * فالبرنامج منحرف طوال النافذة (لا نرسمه سليمًا في ماضٍ لا نعرفه).
 */
import type { ProgramRow, RowTone } from './fleetStatus.ts';

export const REWIND_HOURS = 24;
const HOUR = 3_600_000;

const ms = (value: unknown): number | null => {
  if (typeof value !== 'string' && typeof value !== 'number') return null;
  const t = typeof value === 'number' ? value : Date.parse(value);
  return Number.isFinite(t) && t > 0 ? t : null;
};

/** When this row's current drift began (ms), or null when Orbit never saw it begin. Healthy and local rows have none. */
export function driftStart(row: ProgramRow, now: number = Date.now()): number | null {
  if (row.tone === 'ok' || row.tone === 'local') return null;
  const seen: number[] = [];
  for (const i of row.incidents) { const t = ms(i.firstSeen); if (t !== null) seen.push(t); }
  if (!seen.length && row.tone === 'bad') {
    // The oldest failure of the latest unbroken failing streak (runs newest first or in any order).
    const runs = [...(row.platform.recentRuns || [])]
      .map(r => ({ t: ms(r.timestamp), bad: r.status === 'failure' }))
      .filter((r): r is { t: number; bad: boolean } => r.t !== null)
      .sort((a, b) => b.t - a.t);
    let streak: number | null = null;
    for (const r of runs) { if (!r.bad) break; streak = r.t; }
    if (streak !== null) seen.push(streak);
    else {
      const checked = ms(row.platform.siteCheckedAt) ?? ms(row.platform.sensorCheckedAt);
      if (checked !== null && row.platform.siteProblems?.length) seen.push(checked);
    }
  }
  const start = seen.length ? Math.min(...seen) : null;
  return start !== null && start <= now ? start : null;
}

/** The tone this row had at `at` (ms): healthy before its drift began, as it is now after. */
export function toneAt(row: ProgramRow, at: number, start: number | null): RowTone {
  if (row.tone === 'ok' || row.tone === 'local') return row.tone;
  return start !== null && at < start ? 'ok' : row.tone;
}

export type DriftMark = { id: string; at: number; tone: RowTone; hoursAgo: number };

/** The drifts that began inside the window, oldest first: the marks on the rewind track. */
export function driftMarks(rows: ProgramRow[], now: number = Date.now(), hours = REWIND_HOURS): DriftMark[] {
  const from = now - hours * HOUR;
  return rows
    .map(row => ({ row, start: driftStart(row, now) }))
    .filter((x): x is { row: ProgramRow; start: number } => x.start !== null && x.start >= from)
    .map(({ row, start }) => ({ id: row.platform.id, at: start, tone: row.tone, hoursAgo: (now - start) / HOUR }))
    .sort((a, b) => a.at - b.at);
}

/** «قبل 3 ساعات» / «قبل 40 دقيقة» / «الآن», Arabic with Latin digits. */
export function agoLabel(hoursAgo: number): string {
  if (hoursAgo < 1 / 60) return 'الآن';
  if (hoursAgo < 1) { const m = Math.max(1, Math.round(hoursAgo * 60)); return m === 1 ? 'قبل دقيقة' : m === 2 ? 'قبل دقيقتين' : m <= 10 ? `قبل ${m} دقائق` : `قبل ${m} دقيقة`; }
  const h = Math.round(hoursAgo);
  return h === 1 ? 'قبل ساعة' : h === 2 ? 'قبل ساعتين' : h <= 10 ? `قبل ${h} ساعات` : `قبل ${h} ساعة`;
}
