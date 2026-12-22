/**
 * Browser sensor reports: tiny error notes sent by a program's own pages (public/orbit-sensor.js).
 * Reports come from the open internet, so nothing is trusted: parsed defensively, tied to a known program by Origin,
 * rate-limited, and raised as a problem only when several different visitors hit the same error and ORBIT's own check
 * (sensorCheck.ts) saw the failure too. Anything else is kept as an unconfirmed report: readable, never an alert.
 */
import { sanitizeTelemetryPayload } from './engine.ts';
import type { PlatformRecord } from './types.ts';

export interface SensorReport {
  kind: 'error' | 'rejection' | 'resource' | 'request';
  message: string; page: string; session: string;
  /** Where it threw (first frames, no query strings) and what the visitor did just before. Only for errors. */
  stack: string[]; steps: string[];
  /** An uncaught error thrown by the program's own code, as opposed to a failing network or third-party script. */
  own: boolean;
}

// «console» was dropped on purpose: console.error often prints whole objects (user ids, emails). Old copies that still send it are ignored.
const KINDS = new Set(['error', 'rejection', 'resource', 'request']);
export const SENSOR_MAX_BODY = 16_000;
const MAX_BODY = SENSOR_MAX_BODY;
/** Noise every site has: not worth a phone alert. */
const BENIGN = /ResizeObserver loop|^script error\.?$|(?:chrome|moz|safari)-extension:|Non-Error promise rejection/i;

const strip = (value: string) => sanitizeTelemetryPayload(value.replace(/[\u0000-\u001f\u007f]/g, ' ').replace(/https?:\/\/[^\s)'"]+/g, u => u.split(/[?#]/)[0])).sanitized.trim();

/** A path segment that looks like an identifier: digits, uuid, long token, letters mixed with digits, an email or an encoded value. */
const isIdSegment = (segment: string) =>
  /^\d{2,}$/.test(segment) || /^[0-9a-f]{8}-[0-9a-f]{4}-/i.test(segment) || /^[A-Za-z0-9_-]{20,}$/.test(segment) || (/^[A-Za-z0-9_-]{12,}$/.test(segment) && !/^[a-z-]+$/.test(segment)) ||
  (/\d/.test(segment) && /[A-Za-z]/.test(segment) && segment.length >= 6) || segment.includes('@') || segment.includes('%');

/**
 * Error messages can quote what a visitor typed or uploaded: emails, long numbers and long tokens are masked, and a quoted value is kept
 * only when it is a plain identifier («reading 'total'»). The browser script does this too; repeating it here covers older copies.
 */
export function scrubText(text: string): string {
  return text
    .replace(/[^\s@]+@[^\s@]+\.[^\s@]+/g, '[email]')
    .replace(/\+?\d[\d\s().-]{6,}\d/g, '[num]')
    .replace(/\b[A-Za-z0-9_-]{24,}\b/g, '[token]')
    .replace(/(["'`])((?:(?!\1).){1,200}?)\1/g, (m, q: string, v: string) => (/^[A-Za-z_$][\w$]{0,30}$/.test(v) ? m : `${q}...${q}`));
}

const FILE_NAME = /\.(m?js|css|html?|map|tsx?|jsx|json|svg|png|webp|woff2?)$/i;
export function redactPathIds(text: string): string {
  return text.replace(/\/[^\s/\u2190?#]+/g, seg => {
    const name = seg.slice(1);
    const core = name.split(/[:)]/)[0]; // «index-abc123.js:10:5)» → the file name, keeping the position after it
    const suffix = name.slice(core.length);
    return isIdSegment(core) && !(FILE_NAME.test(core) && !/[@%]/.test(core)) ? '/:id' + suffix : seg;
  });
}

const lines = (value: unknown, count: number, width: number): string[] =>
  Array.isArray(value) ? value.filter((x): x is string => typeof x === 'string').slice(0, count).map(x => strip(x).slice(0, width)).filter(Boolean) : [];

/** Parse the beacon body (text/plain JSON). Returns up to 5 clean reports; garbage returns []. */
export function parseSensorBody(raw: unknown): SensorReport[] {
  if (typeof raw !== 'string' || raw.length > MAX_BODY) return [];
  let data: unknown;
  try { data = JSON.parse(raw); } catch { return []; }
  const list = (data as { r?: unknown })?.r;
  const session = (data as { s?: unknown })?.s;
  if (!Array.isArray(list) || typeof session !== 'string' || !/^[A-Za-z0-9_-]{6,40}$/.test(session)) return [];
  const out: SensorReport[] = [];
  for (const item of list.slice(0, 5)) {
    const r = item as { k?: unknown; m?: unknown; p?: unknown; t?: unknown; b?: unknown; o?: unknown } | null;
    if (!r || typeof r.k !== 'string' || !KINDS.has(r.k) || typeof r.m !== 'string') continue;
    const cleaned = strip(r.m).slice(0, 160);
    const message = scrubText(redactPathIds(cleaned));
    if (!message || BENIGN.test(message) || (r.k === 'request' && STREAM_CHANNEL_DROP.test(message))) continue;
    let page = '/';
    if (typeof r.p === 'string') { try { page = redactPathIds(new URL(r.p, 'https://x.invalid').pathname).slice(0, 80); } catch { /* keep "/" */ } }
    const isError = r.k === 'error' || r.k === 'rejection';
    out.push({
      kind: r.k as SensorReport['kind'], message, page, session,
      stack: isError ? lines(r.t, 4, 110).map(x => scrubText(redactPathIds(x))) : [], steps: isError ? lines(r.b, 12, 70).map(x => scrubText(redactPathIds(x))) : [],
      own: isError && r.o === 1,
    });
  }
  return out;
}

export function originOf(url: string | null | undefined): string | null {
  if (!url) return null;
  try { const u = new URL(url); return u.protocol === 'https:' ? u.origin : null; } catch { return null; }
}

const KIND_LABEL: Record<SensorReport['kind'], string> = {
  error: 'خطأ برمجي ظهر لزوّار الموقع', rejection: 'عملية داخل الموقع فشلت عند الزوّار', resource: 'ملف لا يُحمَّل عند الزوّار', request: 'طلب من الموقع يفشل عند الزوّار',
};
/**
 * Firebase Cloud Messaging registers a browser for push at fcmregistrations.googleapis.com/v1/projects/{id}/registrations.
 * The sensor drops the host, but this path is Google's push service, not the program's own server.
 */
const PUSH_REGISTRATION = /\/v1\/projects\/[^/\s]+\/registrations(?:\/|\b)/;
const EXTERNAL_PUSH_LABEL = 'خدمة إشعارات Google الخارجية (FCM، لا خادم البرنامج) لم تستجب عند الزوّار';
export function sensorLabel(kind: SensorReport['kind'], message: string): string {
  return kind === 'request' && PUSH_REGISTRATION.test(message) ? EXTERNAL_PUSH_LABEL : KIND_LABEL[kind];
}
/** `note`: seen, but too thin to call the program broken (one visitor's own-code error, a few scattered connection failures). `lastAt`: when it was last seen. */
export interface SensorFinding { text: string; page: string; visitors: number; stack: string[]; steps: string[]; lastAt?: string; note?: boolean }
export const SENSOR_WINDOW_MS = 24 * 3_600_000;
export const SENSOR_CORROBORATION = 2;
/** A connection failure on one endpoint is only an outage signal when several visitors hit it close together; scattered ones are tabs closed, phones locked, weak signal. */
export const NETWORK_BURST_VISITORS = 3;
export const NETWORK_BURST_MS = 3_600_000;
const NETWORK_FAILURE = /^\u0641\u0634\u0644 \u0627\u0644\u0627\u062a\u0635\u0627\u0644/;
/**
 * Firestore keeps …/Listen/channel and …/Write/channel open and the Firebase SDK closes and reopens them on its own (an idle tab,
 * a locked phone, a network change), so a dropped one is not a failure. Older sensor copies still send them; they are dropped here.
 */
const STREAM_CHANNEL_DROP = /^\u0641\u0634\u0644 \u0627\u0644\u0627\u062a\u0635\u0627\u0644 \S*\/(?:Listen|Write)\/channel\b/;

/**
 * The client address used only to tell visitors apart: the left-most X-Forwarded-For entry, else the socket address.
 * Behind Firebase Hosting → Cloud Run the number of proxy hops is not documented, so the trusted hop cannot be picked with
 * certainty; the left-most entry is what the visitor's browser connected from unless the sender forged the header. Forging it
 * is possible, so this only raises the bar for faking many visitors; it is never used for rate limits or logins (those use req.ip).
 */
export function sensorClientAddress(forwardedFor: string | string[] | undefined, fallback: string | undefined): string {
  const header = Array.isArray(forwardedFor) ? forwardedFor[0] : forwardedFor;
  const first = header?.split(',')[0]?.trim();
  return first || fallback || 'unknown';
}

/** In-memory hub: counts distinct visitors per error and exposes the corroborated ones. */
export function createSensorHub(now: () => number = Date.now) {
  // A visitor is distinct only when both its session id and its address key are new: one sender cannot fake a crowd by changing either alone.
  type Entry = { sessions: Map<string, number>; addresses: Map<string, number>; text: string; page: string; stack: string[]; steps: string[]; own: boolean; network: boolean };
  const seen = new Map<string, Map<string, Entry>>(); // program -> signature -> evidence
  const hits = new Map<string, number[]>(); // rate limit key -> timestamps

  function allow(key: string, limit: number, windowMs: number): boolean {
    const t = now();
    const recent = (hits.get(key) || []).filter(x => t - x < windowMs);
    if (recent.length >= limit) { hits.set(key, recent); return false; }
    recent.push(t); hits.set(key, recent);
    if (hits.size > 5000) for (const [k, v] of hits) if (!v.some(x => t - x < windowMs)) hits.delete(k);
    return true;
  }

  /**
   * `addressKey`: a salted hash of the sender's client address (see sensorClientAddress); the hub never sees the raw address.
   * Without one, each session stands for its own address.
   */
  function add(programId: string, reports: SensorReport[], addressKey?: string) {
    const t = now();
    const bucket = seen.get(programId) || new Map<string, Entry>();
    seen.set(programId, bucket);
    for (const r of reports) {
      const signature = `${r.kind}|${r.message}`;
      const entry = bucket.get(signature) || { sessions: new Map<string, number>(), addresses: new Map<string, number>(), text: `${sensorLabel(r.kind, r.message)}: ${r.message}`, page: r.page, stack: [], steps: [], own: false, network: r.kind === 'request' && NETWORK_FAILURE.test(r.message) };
      entry.sessions.set(r.session, t);
      entry.addresses.set(addressKey === undefined ? 's:' + r.session : 'a:' + addressKey, t);
      entry.own = entry.own || r.own;
      if (r.stack.length || r.steps.length) { entry.stack = r.stack; entry.steps = r.steps; entry.page = r.page; } // the latest trail wins
      bucket.set(signature, entry);
    }
    if (bucket.size > 60) { // bound memory: drop the oldest evidence
      const oldest = [...bucket.entries()].sort((a, b) => Math.max(...a[1].sessions.values()) - Math.max(...b[1].sessions.values()))[0];
      if (oldest) bucket.delete(oldest[0]);
    }
  }

  /**
   * What visitors reported for a program. A finding is a *problem* when it is corroborated: an error needs two different visitors
   * (an uncaught error from the program's own code needs two as well; one visitor is only a note, because an extension or a stale cache
   * can cause one), and a connection failure needs a burst of several visitors within an hour. Thinner evidence is returned as a *note*:
   * worth showing in the report, never a reason to call the program broken. At most 4 problems and 3 notes, most visitors first.
   */
  function findings(programId: string): SensorFinding[] {
    const t = now();
    const problems: SensorFinding[] = [];
    const notes: SensorFinding[] = [];
    for (const entry of seen.get(programId)?.values() || []) {
      for (const [s, at] of entry.sessions) if (t - at > SENSOR_WINDOW_MS) entry.sessions.delete(s);
      for (const [a, at] of entry.addresses) if (t - at > SENSOR_WINDOW_MS) entry.addresses.delete(a);
      const visitors = Math.min(entry.sessions.size, entry.addresses.size);
      if (!visitors) continue;
      const lastAt = new Date(Math.max(...entry.sessions.values())).toISOString();
      const finding = { text: entry.text, page: entry.page, visitors, stack: entry.stack, steps: entry.steps, lastAt };
      const recent = (m: Map<string, number>) => [...m.values()].filter(at => t - at <= NETWORK_BURST_MS).length;
      const burst = Math.min(recent(entry.sessions), recent(entry.addresses));
      if (entry.network) {
        if (burst >= NETWORK_BURST_VISITORS) problems.push(finding);
        else if (visitors >= SENSOR_CORROBORATION) notes.push({ ...finding, note: true });
      } else if (visitors >= SENSOR_CORROBORATION) problems.push(finding);
      else if (entry.own) notes.push({ ...finding, note: true });
    }
    const byVisitors = (a: SensorFinding, b: SensorFinding) => b.visitors - a.visitors;
    return [...problems.sort(byVisitors).slice(0, 4), ...notes.sort(byVisitors).slice(0, 3)];
  }

  const problems = (programId: string) => findings(programId).filter(f => !f.note).map(describeFinding);
  return { allow, add, findings, problems };
}

/** Arabic count agreement: زائر واحد، زائران، 3–10 زوار، 11 زائرًا فأكثر. */
export const visitorsLabel = (n: number) => (n === 1 ? 'زائر واحد' : n === 2 ? 'زائران' : n >= 3 && n <= 10 ? `${n} زوار` : `${n} زائرًا`);
export const describeFinding = (f: SensorFinding) => `${f.text} (${visitorsLabel(f.visitors)})`;
/** The visitor-count suffix describeFinding adds, in today's wording and the older «(N زائر)» one. */
export const VISITOR_COUNT_SUFFIX = / \((?:زائر واحد|زائران|\d+ (?:زائر|زوار|زوّار|زائرًا|زائراً))\)/g;

const SENSOR_FRESH_MS = 6 * 3_600_000;

/** A stored finding is a connection failure only when it is a request finding (its label) whose message starts with the failure phrase. */
const isStoredConnectionFailure = (text: string) => text.startsWith(`${KIND_LABEL.request}: \u0641\u0634\u0644 \u0627\u0644\u0627\u062a\u0635\u0627\u0644 `);
type Stored = NonNullable<PlatformRecord['sensorEvidence']>[number];
/** A stored Firestore channel drop, saved before such drops were ignored: judged by the current rules, it is not a finding at all. */
const isStoredChannelDrop = (text: string) => text.startsWith(`${KIND_LABEL.request}: `) && STREAM_CHANNEL_DROP.test(text.slice(KIND_LABEL.request.length + 2));
const evidenceOf = (p: PlatformRecord) => (p.sensorEvidence || []).filter(e => !isStoredChannelDrop(e.text));
/**
 * Whether a stored finding is only a note. Findings saved before notes existed carry no `lastAt`: they are judged by the current rules,
 * and a connection failure is a note because a burst cannot be proven after the fact.
 */
const isNote = (e: Stored) => (e.lastAt ? Boolean(e.note) : (e.note ?? (isStoredConnectionFailure(e.text) || e.visitors < SENSOR_CORROBORATION)));

/**
 * Record the hub's findings on the program record. The hub lives in memory and is empty after a restart, so findings seen in the
 * last few hours that the hub no longer holds are kept rather than erased by the first quiet report. Freshness is per finding
 * (when it was last seen), so one visitor's unrelated report never keeps an old incident alive; an older record without a time
 * is stamped with when the sensor last reported, so it ages from then on instead of being renewed by every later report.
 */
export function applySensor(p: PlatformRecord, found: SensorFinding[], nowIso: string): PlatformRecord {
  const nowMs = Date.parse(nowIso);
  const kept = evidenceOf(p)
    .filter(old => !found.some(f => f.text === old.text) && nowMs - lastSeen(old, p) < SENSOR_FRESH_MS)
    .map(old => (old.lastAt ? old : { ...old, lastAt: p.sensorCheckedAt, note: isNote(old) }));
  // A finding ORBIT already confirmed keeps that mark when it is reported again.
  const confirmed = new Map((p.sensorEvidence || []).filter(e => e.confirmedAt).map(e => [e.text, e.confirmedAt] as const));
  const current = found.map(f => (confirmed.has(f.text) ? { ...f, confirmedAt: confirmed.get(f.text) } : f));
  const all = [...current, ...kept].slice(0, 7);
  if (!all.length && !p.sensorEvidence?.length && !p.sensorProblems?.length) return p;
  return { ...p, sensorEvidence: all, sensorProblems: all.filter(f => !isNote(f)).map(describeFinding), sensorCheckedAt: nowIso };
}

const lastSeen = (e: { lastAt?: string }, p: PlatformRecord) => Date.parse(e.lastAt || p.sensorCheckedAt || '');
const isFresh = (e: { lastAt?: string }, p: PlatformRecord, nowMs: number) => nowMs - lastSeen(e, p) < SENSOR_FRESH_MS;

/** ORBIT's own check saw this failure, and not too long ago. */
const isConfirmed = (e: Stored, nowMs: number) => Boolean(e.confirmedAt) && nowMs - Date.parse(e.confirmedAt!) < SENSOR_FRESH_MS;
/** A confirmed finding that is still being reported is looked at again after this long, so its mark never lapses during a long outage. */
const RECHECK_MS = 3_600_000;

/** Recent findings that several visitors reported and ORBIT's own check confirmed. Only these count as the program's problems. */
export function freshSensorProblems(p: PlatformRecord, nowMs = Date.now()): string[] {
  return evidenceOf(p).filter(e => !isNote(e) && isConfirmed(e, nowMs) && isFresh(e, p, nowMs)).map(describeFinding);
}

/** Recent findings that several visitors reported but ORBIT has not seen itself: shown and copied, never an alert. */
export function unconfirmedReports(p: PlatformRecord, nowMs = Date.now()): Stored[] {
  return evidenceOf(p).filter(e => !isNote(e) && !isConfirmed(e, nowMs) && isFresh(e, p, nowMs));
}

/** The findings (their texts) ORBIT should look at itself now: the unconfirmed ones, and confirmed ones last seen by ORBIT a while ago. */
export function reportsToCheck(p: PlatformRecord, nowMs = Date.now()): string[] {
  return evidenceOf(p).filter(e => !isNote(e) && isFresh(e, p, nowMs) && !(e.confirmedAt && nowMs - Date.parse(e.confirmedAt) < RECHECK_MS)).map(e => e.text);
}

/** Mark the findings ORBIT's own check has just reproduced. */
export function confirmFindings(p: PlatformRecord, confirmed: Set<string>, nowIso: string): PlatformRecord {
  if (!confirmed.size || !p.sensorEvidence?.length) return p;
  return { ...p, sensorEvidence: p.sensorEvidence.map(e => (confirmed.has(e.text) ? { ...e, confirmedAt: nowIso } : e)) };
}

const trailOf = (e: { text: string; page: string; stack: string[]; steps: string[] }) => {
  const out = [`  - ${e.text} — الصفحة ${e.page}`];
  if (e.steps.length) out.push(`    ما فعله الزائر قبل الخطأ: ${e.steps.join(' ← ')}`);
  if (e.stack.length) out.push(`    موضع الخطأ: ${e.stack.join(' | ')}`);
  return out;
};

/** The trail behind the program's fresh sensor problems, as lines for the report pasted to Claude. */
export function sensorTrailLines(p: PlatformRecord, nowMs = Date.now()): string[] {
  if (!freshSensorProblems(p, nowMs).length) return [];
  return evidenceOf(p).filter(e => !isNote(e) && isConfirmed(e, nowMs) && (e.stack.length || e.steps.length)).flatMap(trailOf);
}

/** The unconfirmed reports with their trail, as lines for the report pasted to Claude. */
export function unconfirmedReportLines(p: PlatformRecord, nowMs = Date.now()): string[] {
  return unconfirmedReports(p, nowMs).flatMap(e => [`  - ${describeFinding(e)} — الصفحة ${e.page}`, ...trailOf(e).slice(1)]);
}

/** Thin evidence (one visitor, scattered connection failures): shown in the report, never in the program's status. */
export function sensorNoteLines(p: PlatformRecord, nowMs = Date.now()): string[] {
  return evidenceOf(p).filter(e => isNote(e) && isFresh(e, p, nowMs)).flatMap(e => [`  - ${e.text} (${visitorsLabel(e.visitors)})`, ...trailOf(e).slice(1)]);
}

/** The notes and the unconfirmed reports as plain texts, for the weekly log. */
export function sensorNoteTexts(p: PlatformRecord, nowMs = Date.now()): string[] {
  return evidenceOf(p).filter(e => (isNote(e) || !isConfirmed(e, nowMs)) && isFresh(e, p, nowMs)).map(e => `ملاحظة من زوّار: ${e.text}`);
}
