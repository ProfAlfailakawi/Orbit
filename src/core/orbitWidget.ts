/**
 * What Orbit's Home Screen widgets show (apple/ios/App/Shared/OrbitGlance.swift mirrors it): counts, each program's name and
 * tone, when its site was last looked at, and the last day hour by hour. No address, no incident sentence, no account.
 *
 * The history holds only hours in which a site check really ran or a program was seen down: an hour nobody looked at stays
 * unknown, never healthy. A push goes out only when the set of programs down or slow changes, never for a new check time.
 */
import { displayName } from './displayName.ts';
import type { ProgramRow } from './fleetStatus.ts';
import { createGlance, glanceApns, type GlancePushResult, type GlanceStore, glanceSha, validGlanceKey } from './widgetGlance.ts';

export const ORBIT_WIDGET_OWNER = 'operator';
export const MAX_WIDGET_PROGRAMS = 30;
export const WIDGET_HOURS = 24;

export type OrbitWidgetTone = 'ok' | 'warn' | 'bad' | 'local';
export interface OrbitWidgetProgram { id: string; name: string; tone: OrbitWidgetTone; checked?: number }
export interface OrbitWidgetReading {
  english: boolean; bad: number; warn: number; working: number; total: number;
  /** Seconds: when the open incident was first seen. */
  since?: number;
  /** Seconds: the newest real site check. */
  checked?: number;
  programs: OrbitWidgetProgram[];
  /** The hour (since 1970) of the last character of `hours`. */
  hour: number;
  /** Oldest first: «.» nobody looked, «o» looked and nothing down, «x» a program was seen down. */
  hours: string;
}
/** `hours`: [hour since 1970, 1 when something was down]. `mark`: what the widgets were last told about. */
export interface OrbitWidgetMemory { hours: Array<[number, 0 | 1]>; checked?: number; mark?: string }

const HOUR = 3_600_000;
const seconds = (iso: string | undefined) => { const t = Date.parse(iso || ''); return Number.isFinite(t) ? Math.floor(t / 1000) : undefined; };
const newestCheck = (rows: ProgramRow[]) => rows.reduce((max, r) => Math.max(max, seconds(r.platform.siteCheckedAt) || 0), 0) || undefined;

/** Folds one look at the fleet into the day. Returns the same object when nothing changed. */
export function observeHours(memory: OrbitWidgetMemory, rows: ProgramRow[], now: number): OrbitWidgetMemory {
  const checked = newestCheck(rows);
  const down = rows.some(r => r.tone === 'bad');
  const fresh = checked !== undefined && checked > (memory.checked || 0);
  if (!fresh && !down) return memory;
  // A new check belongs to the hour it ran in; an outage seen without one belongs to now.
  const at = fresh ? Math.min(Math.floor((checked! * 1000) / HOUR), Math.floor(now / HOUR)) : Math.floor(now / HOUR);
  const floor = Math.floor(now / HOUR) - (WIDGET_HOURS - 1);
  const map = new Map(memory.hours.filter(([h]) => h >= floor));
  if (at >= floor) map.set(at, map.get(at) === 1 || down ? 1 : 0);
  const hours = [...map].sort((a, b) => a[0] - b[0]) as Array<[number, 0 | 1]>;
  const next = { ...memory, hours, ...(fresh ? { checked } : {}) };
  return JSON.stringify(next) === JSON.stringify(memory) ? memory : next;
}

export function hoursText(memory: OrbitWidgetMemory): { hour: number; hours: string } {
  if (!memory.hours.length) return { hour: 0, hours: '' };
  const hour = memory.hours[memory.hours.length - 1][0];
  const map = new Map(memory.hours);
  const hours = Array.from({ length: WIDGET_HOURS }, (_, i) => {
    const seen = map.get(hour - (WIDGET_HOURS - 1) + i);
    return seen === undefined ? '.' : seen ? 'x' : 'o';
  }).join('');
  return { hour, hours };
}

export function orbitWidgetReading(rows: ProgramRow[], memory: OrbitWidgetMemory, since: number | null, english: boolean): OrbitWidgetReading | null {
  if (!rows.length) return null;
  const rank = { bad: 0, warn: 1, ok: 2, local: 3 } as const;
  const sorted = [...rows].sort((a, b) => rank[a.tone] - rank[b.tone] || a.platform.id.localeCompare(b.platform.id));
  const verifiable = rows.filter(r => r.tone !== 'local');
  const bad = rows.filter(r => r.tone === 'bad').length;
  const checked = newestCheck(rows);
  return {
    english, bad,
    warn: rows.filter(r => r.tone === 'warn').length,
    working: verifiable.filter(r => r.tone === 'ok').length,
    total: verifiable.length,
    ...(bad && since ? { since: Math.floor(since / 1000) } : {}),
    ...(checked ? { checked } : {}),
    programs: sorted.slice(0, MAX_WIDGET_PROGRAMS).map(r => {
      const at = seconds(r.platform.siteCheckedAt);
      return { id: String(r.platform.id).slice(0, 80), name: displayName(r.platform).slice(0, 40), tone: r.tone, ...(at ? { checked: at } : {}) };
    }),
    ...hoursText(memory),
  };
}

/** Which programs are down and which are slow: the only change worth waking a widget for. */
export const orbitWidgetMark = (rows: ProgramRow[]) =>
  rows.filter(r => r.tone === 'bad' || r.tone === 'warn').map(r => `${r.tone}:${r.platform.id}`).sort().join(',');

export function createOrbitWidget(options: {
  store: GlanceStore;
  rows(): ProgramRow[];
  since(): number | null;
  send(kind: 'widgets' | 'background', token: string): Promise<GlancePushResult>;
  memory: { load(): Promise<OrbitWidgetMemory | undefined>; save(value: OrbitWidgetMemory): Promise<void> };
  /** Changes with the access code, so a key given under an old code stops opening anything. */
  scope(): string;
  readingOn?: () => boolean;
  pushOn?: () => boolean;
  now?: () => number;
}) {
  const now = options.now ?? Date.now;
  let memory: OrbitWidgetMemory | null = null;
  const load = async () => (memory ??= (await options.memory.load()) ?? { hours: [] });
  const glance = createGlance({
    store: options.store,
    read: async (record) => record.scope !== options.scope()
      ? 'refused'
      : orbitWidgetReading(options.rows(), await load(), options.since(), record.language === 'en'),
    send: options.send,
    now,
    readingOn: options.readingOn,
    pushOn: options.pushOn,
    perOwner: 5,
  });

  let queue: Promise<unknown> = Promise.resolve();
  /** After every look at the fleet. One at a time; a push that failed is tried again on the next look. */
  function observe(): Promise<void> {
    const run = queue.catch(() => undefined).then(async () => {
      const rows = options.rows();
      const before = await load();
      let next = observeHours(before, rows, now());
      memory = next;
      const mark = orbitWidgetMark(rows);
      if (mark !== next.mark && (options.readingOn?.() ?? true) && (options.pushOn?.() ?? true)) {
        try {
          await glance.changed(ORBIT_WIDGET_OWNER, { urgent: true });
          next = memory = { ...next, mark };
        } catch (error) {
          console.warn('ORBIT widget push not delivered:', error instanceof Error ? error.message : 'unknown');
        }
      }
      if (next !== before) await options.memory.save(next);
    });
    queue = run;
    return run;
  }

  /** A key nobody holds costs one read and never a write. */
  async function revoke(key: string) {
    if (validGlanceKey(key) && await options.store.get(glanceSha(key))) return glance.revoke(key);
    return { status: 200, body: { ok: true } };
  }
  /** The ids of the keys in use (never the keys), so the routes can tell a real widget from noise. */
  const ids = async () => (await options.store.byOwner(ORBIT_WIDGET_OWNER)).map(entry => entry.id);

  return { ...glance, revoke, ids, observe, scope: options.scope };
}

export { glanceApns };
