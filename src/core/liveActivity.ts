/**
 * The iPhone's «برنامج متوقف» Live Activity: what it says, and the APNs payload (push type `liveactivity`) that starts,
 * updates or ends it from the server. Pure; the sending and the stored records are in pushService.ts.
 *
 * What travels to the Lock Screen: counts, times and, only when exactly one program is down and the device allows names,
 * that program's own name (the app shows it in the unlocked Dynamic Island only). No account, no link, no person, no amount.
 * The content state is encoded exactly as the app's `OrbitIncidentState` (Codable, dates in seconds since 2001);
 * apple/NativeTests/Tests/NativeCoreTests/orbit-live-contract.json is generated from this file and decoded by the Swift tests.
 */
import { displayName } from './displayName.ts';
import type { ProgramRow } from './fleetStatus.ts';
import type { ApnsEnv } from './apns.ts';

/** The part of a program row the card needs. */
export type LiveRow = Pick<ProgramRow, 'tone'> & { platform?: ProgramRow['platform'] };

/** One running card on one device. since: when this incident was first seen (ms since 1970). */
export interface LiveActivityToken {
  token: string; since: number; english: boolean; addedAt: number; env?: ApnsEnv;
  /** Signature of what was last sent, the count of programs down in it, and when. */
  last?: string; lastBad?: number; sentAt?: number;
  /** Hash of the device key that registered it (absent: an older build, which registers through the page). */
  device?: string;
  /** false: a Focus on this device asked for no program names. */
  names?: boolean;
}
/**
 * What the person chose on the phone about sound (the calm charter's quiet hours and alert switch). Only a time window and a
 * switch: no name, no place. Absent = nothing chosen = the sound is allowed, as before this existed.
 */
export interface LiveCalm {
  /** Quiet hours as minutes since local midnight (the window may wrap past midnight), and the phone's UTC offset in minutes. */
  quiet?: { start: number; end: number; offset: number };
  /** false: the person turned this card's alert off. */
  alerts?: boolean;
}

/** An iPhone allowed to talk about its own card without the page: the key's hash, and its push-to-start token. */
export interface LiveDevice {
  hash: string; addedAt: number; usedAt: number;
  startToken?: string; env?: ApnsEnv; english?: boolean; names?: boolean;
  /** Android FCM registration on this same authenticated device key. */
  androidToken?: string; androidSince?: number; androidLast?: string; androidSentAt?: number;
  /** Sound choices of this phone (quiet hours, alert switch). */
  calm?: LiveCalm;
  /** `since` of the incident this device already has (or had) a card for: one start per device per incident. */
  startedFor?: number;
}
/** What the server remembers between runs: the open incident, and when programs went down (for «أعطال اليوم»). */
export interface LiveMemory { incident: { since: number; down: string[] } | null; outages: number[] }
export interface IncidentCounts { bad: number; warn: number; working: number; total: number }
/** names: up to three stopped programs' names for the card's alert text only (never part of the content-state). */
export interface LiveReading extends IncidentCounts { down: string[]; name?: string; names?: string[] }

/** Seconds between 1970 and 2001 (Swift's default `Date` encoding is seconds since 2001). */
export const APPLE_EPOCH = 978_307_200;
/** Same as the app (OrbitLive.staleAfter / recoveredStays). */
export const LIVE_STALE_SECONDS = 30 * 60;
export const LIVE_RECOVERED_STAYS_SECONDS = 5 * 60;
/** An unchanged card is sent again (priority 5) once the last push is this old, so a steady outage never reads as old. */
export const LIVE_REFRESH_AFTER_MS = 10 * 60_000;
/** Apple ends a Live Activity after at most 12 hours on the Lock Screen: an older token can only be a dead one. */
export const LIVE_TOKEN_MAX_AGE_MS = 12 * 3600 * 1000;
export const LIVE_DEVICE_MAX_IDLE_MS = 90 * 24 * 3600 * 1000;
export const MAX_LIVE_TOKENS = 10;
export const MAX_LIVE_DEVICES = 5;

/**
 * The body fields the app sends (`quiet` «start-end» in minutes, `tz` in minutes, `alerts` «1»/«0»). Anything that does not fit
 * is ignored, which means «no choice»: never a crash, never a silenced alert by accident. `quiet` empty or «off» clears it.
 */
export function parseLiveCalm(body: Record<string, unknown>): LiveCalm {
  const out: LiveCalm = {};
  const quiet = typeof body.quiet === 'string' ? /^(\d{1,4})-(\d{1,4})$/.exec(body.quiet) : null;
  // null, '' and a missing value are no offset (Number() would turn them into 0, which is a real zone).
  const offset = (typeof body.tz === 'string' && body.tz.trim() !== '') || typeof body.tz === 'number' ? Number(body.tz) : NaN;
  if (quiet && Number(quiet[1]) < 1440 && Number(quiet[2]) < 1440 && Number(quiet[1]) !== Number(quiet[2])
    && Number.isInteger(offset) && Math.abs(offset) <= 14 * 60) out.quiet = { start: Number(quiet[1]), end: Number(quiet[2]), offset };
  if (body.alerts === '0' || body.alerts === false) out.alerts = false;
  return out;
}

/** True inside the person's quiet hours (their local clock, from the offset they sent). */
export function inQuietHours(calm: LiveCalm | undefined, now: number): boolean {
  const q = calm?.quiet;
  if (!q) return false;
  const minute = (((Math.floor(now / 60_000) + q.offset) % 1440) + 1440) % 1440;
  return q.start < q.end ? minute >= q.start && minute < q.end : minute >= q.start || minute < q.end;
}

/** Sound at a decisive moment: not in quiet hours, and not switched off. (Words still light the card; only the sound goes.) */
export const soundAllowed = (calm: LiveCalm | undefined, now: number) => calm?.alerts !== false && !inQuietHours(calm, now);

export const validLiveActivityToken = (value: unknown): value is string => typeof value === 'string' && /^[0-9a-f]{32,400}$/i.test(value);
export const validDeviceKey = (value: unknown): value is string => typeof value === 'string' && /^[0-9a-f]{64}$/.test(value);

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

export function liveReading(rows: LiveRow[]): LiveReading {
  const down = rows.map((r, i) => ({ r, id: r.platform?.id ?? String(i) })).filter(x => x.r.tone === 'bad');
  const only = down.length === 1 ? down[0].r.platform : undefined;
  const names = down.map(x => x.r.platform ? displayName(x.r.platform).slice(0, 60) : '').filter(Boolean).slice(0, 3);
  return { ...incidentCounts(rows), down: down.map(x => x.id), ...(only ? { name: displayName(only).slice(0, 60) } : {}), ...(names.length ? { names } : {}) };
}

/**
 * Folds one reading into the memory. The very first reading is the baseline: programs already down are the open incident,
 * but they are not counted as outages of today.
 */
export function observeIncident(memory: LiveMemory | undefined, down: string[], now: number): LiveMemory {
  const outages = (memory?.outages || []).filter(at => now - at < 2 * 24 * 3600_000);
  if (memory) for (const id of down) if (!memory.incident?.down.includes(id)) outages.push(now);
  return {
    incident: down.length ? { since: memory?.incident?.since ?? now, down: [...down].sort() } : null,
    outages: outages.slice(-200),
  };
}

const kuwaitDay = (at: number) => new Date(at + 3 * 3600_000).toISOString().slice(0, 10);
export const outagesToday = (outages: number[], now: number) => outages.filter(at => kuwaitDay(at) === kuwaitDay(now)).length;

export interface ContentInput {
  counts: IncidentCounts; since: number; english: boolean; recovered: boolean;
  today?: number; name?: string; checked?: number; now?: number;
}

export function incidentContentState({ counts, since, english, recovered, today, name, checked, now }: ContentInput) {
  return {
    bad: recovered ? 0 : counts.bad,
    warn: counts.warn,
    working: counts.working,
    total: counts.total,
    since: since / 1000 - APPLE_EPOCH,
    english,
    recovered,
    ...(today ? { today } : {}),
    ...(recovered && now !== undefined ? { minutes: Math.max(1, Math.round((now - since) / 60_000)) } : {}),
    // The real moment this run saw everything back (never a fallback): the app's one-time «رجع يعمل» moment needs it.
    ...(recovered && counts.warn === 0 && now !== undefined ? { recoveredAt: now / 1000 - APPLE_EPOCH } : {}),
    ...(!recovered && name ? { name } : {}),
    ...(checked !== undefined ? { checked: checked / 1000 - APPLE_EPOCH } : {}),
  };
}

export type LiveActivityEvent = 'start' | 'update' | 'end';

/** While anything is down the card is updated; once nothing is, it shows «عادت كل البرامج للعمل» and ends. */
export const liveActivityEvent = (counts: IncidentCounts): 'update' | 'end' => (counts.bad > 0 ? 'update' : 'end');

export interface LiveAlert { title: string; body: string; sound?: 'default' }

/**
 * The two moments that may light the screen: programs going down, and everything coming back.
 * When names are allowed (the Focus switch «names» is on) a stop names the program: «NAHJ متوقف». Otherwise only the count.
 */
export function liveAlert(kind: 'down' | 'recovered', bad: number, english: boolean, sound: boolean, warn = 0, names?: string[]): LiveAlert {
  const named = kind === 'down' && names && names.length > 0 ? names : undefined;
  const list = named ? named.join(english ? ', ' : '، ') : '';
  const more = named && bad > named.length ? ` +${bad - named.length}` : '';
  const body = kind === 'recovered'
    ? (warn > 0
      ? (english ? `No programs down; ${warn} slow` : `لا برامج متوقفة؛ بطيئة: ${warn}`)
      : (english ? 'All programs are back' : 'عادت كل البرامج للعمل'))
    : named && bad === 1 ? (english ? `${list} is down` : `${list} متوقف`)
      : english ? (bad === 1 ? '1 program is down' : `${bad} programs are down`) + (named ? `: ${list}${more}` : '')
        : (bad === 1 ? 'برنامج واحد متوقف' : bad === 2 ? 'برنامجان متوقفان' : bad <= 10 ? `${bad} برامج متوقفة` : `${bad} برنامجاً متوقفاً`) + (named ? `: ${list}${more}` : '');
  return { title: english ? 'Orbit' : 'أوربت', body: body.slice(0, 140), ...(sound ? { sound: 'default' as const } : {}) };
}

export function liveActivityPayload(event: LiveActivityEvent, contentState: Record<string, unknown>, nowSeconds: number, alert?: LiveAlert): string {
  const aps: Record<string, unknown> = { timestamp: nowSeconds, event, 'content-state': contentState };
  if (event === 'end') aps['dismissal-date'] = nowSeconds + LIVE_RECOVERED_STAYS_SECONDS;
  else {
    aps['stale-date'] = nowSeconds + LIVE_STALE_SECONDS;
    aps['relevance-score'] = 100;
  }
  if (event === 'start') {
    aps['attributes-type'] = 'OrbitIncidentAttributes';
    aps.attributes = { kind: 'incident' };
    aps['input-push-token'] = 1; // iOS 18: hand back an update token for the card just started
  }
  if (alert) aps.alert = alert;
  return JSON.stringify({ aps });
}
