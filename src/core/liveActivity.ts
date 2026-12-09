/**
 * The iPhone's «برنامج متوقف» Live Activity, updated and ended from the server (APNs push type `liveactivity`).
 *
 * The app starts the card itself, from a reading it already holds, and hands the server the activity's own push token.
 * After that, each watch run (a request the scheduler or the dashboard already makes: no timer, no polling here) brings the
 * card up to date, and ends it once nothing is down. Counts only, as on the card today: no program name, no link, no account.
 * The content state is encoded exactly as the app's `OrbitIncidentState` (Codable, `since` in seconds since 2001).
 */
import type { ProgramRow } from './fleetStatus.ts';

/** One running card on one device. since: when the app first saw this incident (ms since 1970). */
export interface LiveActivityToken { token: string; since: number; english: boolean; addedAt: number; env?: 'production' | 'sandbox'; last?: string }
export interface IncidentCounts { bad: number; warn: number; working: number; total: number }

/** Seconds between 1970 and 2001 (Swift's default `Date` encoding is seconds since 2001). */
const APPLE_EPOCH = 978_307_200;
/** Same as the app (OrbitLive.staleAfter / recoveredStays). */
export const LIVE_STALE_SECONDS = 30 * 60;
export const LIVE_RECOVERED_STAYS_SECONDS = 5 * 60;
/** Apple ends a Live Activity after at most 12 hours on the Lock Screen: an older token can only be a dead one. */
export const LIVE_TOKEN_MAX_AGE_MS = 12 * 3600 * 1000;
export const MAX_LIVE_TOKENS = 10;

export const validLiveActivityToken = (value: unknown): value is string => typeof value === 'string' && /^[0-9a-f]{32,400}$/i.test(value);

/** The same counts the app shows: down, slow, working out of the programs that can be verified (local ones are not). */
export function incidentCounts(rows: Pick<ProgramRow, 'tone'>[]): IncidentCounts {
  const verifiable = rows.filter(r => r.tone !== 'local');
  return {
    bad: rows.filter(r => r.tone === 'bad').length,
    warn: rows.filter(r => r.tone === 'warn').length,
    working: verifiable.filter(r => r.tone === 'ok').length,
    total: verifiable.length,
  };
}

export function incidentContentState(counts: IncidentCounts, since: number, english: boolean, recovered: boolean) {
  return {
    bad: recovered ? 0 : counts.bad,
    warn: counts.warn,
    working: counts.working,
    total: counts.total,
    since: since / 1000 - APPLE_EPOCH,
    english,
    recovered,
  };
}

export type LiveActivityEvent = 'update' | 'end';

/** While anything is down the card is updated; once nothing is, it shows «عادت كل البرامج للعمل» and ends. */
export const liveActivityEvent = (counts: IncidentCounts): LiveActivityEvent => (counts.bad > 0 ? 'update' : 'end');

/** ActivityKit payload: no alert and no sound, so nothing is ever announced; the card on the Lock Screen just changes. */
export function liveActivityPayload(event: LiveActivityEvent, contentState: Record<string, unknown>, nowSeconds: number): string {
  const aps: Record<string, unknown> = { timestamp: nowSeconds, event, 'content-state': contentState };
  if (event === 'update') aps['stale-date'] = nowSeconds + LIVE_STALE_SECONDS;
  else aps['dismissal-date'] = nowSeconds + LIVE_RECOVERED_STAYS_SECONDS;
  return JSON.stringify({ aps });
}
