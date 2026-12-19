/** When to tell the owner. Pure: compares what is wrong now with what was wrong last time. */
import type { ProgramRow } from './fleetStatus.ts';
import { VISITOR_COUNT_SUFFIX, scrubText, redactPathIds } from './sensor.ts';
import { displayName } from './displayName.ts';

export interface AlertMemory { initialized: boolean; signatures: Record<string, string> }
export interface PushMessage { kind: 'problem' | 'early' | 'recovered' | 'summary'; title: string; body: string; tag: string; url: string }

const MAX_SEPARATE = 3;

/**
 * The generic text, kept as the fallback when a program's name or problem text is missing.
 * Otherwise a push says what happened in one short line: «🔴 NAHJ | الموقع لا يستجيب». The owner is the only recipient;
 * free text is scrubbed of links, ids and emails and clipped, and tags, urls and thread ids are unchanged.
 */
const OPEN_FOR_DETAILS = 'افتح أوربت للتفاصيل.';
const MAX_TITLE = 60;
const MAX_BODY = 140;

const clip = (text: string, max: number) => (text.length > max ? text.slice(0, max - 1).trimEnd() + '…' : text);
/** Free text for the lock screen: no links, ids or emails, one line, clipped. */
export const pushLine = (text: string, max = MAX_BODY) => clip(redactPathIds(scrubText(text || '')).replace(/\s+/g, ' ').trim(), max);

/**
 * What identifies a problem for alerting: its text without visitor counts («(3 زوار)») and with its parts in a fixed order, so one
 * more visitor hitting the same error, or two errors swapping places as their counts change, is not a new problem.
 * Memories saved with the raw text (older format) normalise to the same value, so the first run after an update sends nothing.
 */
export const alertSignature = (text: string) => (text ? text.replace(VISITOR_COUNT_SUFFIX, '').split(' · ').map(x => x.trim()).sort().join(' · ') : '');

/**
 * A program's signature is its problem text while it is in trouble (or about to be), and empty otherwise.
 * A message goes out when a program gets a new or different problem, and when it recovers.
 * The very first run only records the baseline, so enabling alerts never floods the phone.
 */
export function computeAlertChanges(rows: ProgramRow[], memory: AlertMemory | undefined): { messages: PushMessage[]; next: AlertMemory } {
  const signatures: Record<string, string> = {};
  for (const row of rows) signatures[row.platform.id] = row.tone === 'bad' || row.early ? alertSignature(row.text) : '';
  const next: AlertMemory = { initialized: true, signatures };
  if (!memory?.initialized) return { messages: [], next };

  const problems: PushMessage[] = [];
  const problemNames: string[] = [];
  const recovered: PushMessage[] = [];
  for (const row of rows) {
    const before = alertSignature(memory.signatures[row.platform.id] ?? '');
    const now = signatures[row.platform.id];
    const name = pushLine(displayName(row.platform), MAX_TITLE - 3);
    const tag = 'orbit-' + row.platform.id;
    if (now && now !== before) {
      const early = row.tone !== 'bad' && !!row.early;
      problemNames.push(name);
      problems.push({ kind: early ? 'early' : 'problem', title: name ? `${early ? '🟡' : '🔴'} ${name}` : 'مشكلة جديدة في أحد برامجك', body: pushLine(row.text.replace(VISITOR_COUNT_SUFFIX, '')) || OPEN_FOR_DETAILS, tag, url: '/' });
    } else if (!now && before && row.tone !== 'bad' && !row.early) {
      recovered.push({ kind: 'recovered', title: name ? `🟢 عاد ${name}` : 'عاد أحد برامجك للعمل', body: before ? 'كانت: ' + pushLine(before, MAX_BODY - 6) : OPEN_FOR_DETAILS, tag, url: '/' });
    }
  }
  const shown = problemNames.slice(0, 3).join('، ');
  const messages = problems.length > MAX_SEPARATE
    ? [{ kind: 'summary' as const, title: `🔴 ${problems.length} برامج فيها مشاكل`, body: clip(shown + (problems.length > 3 ? ` +${problems.length - 3}` : ''), MAX_BODY), tag: 'orbit-summary', url: '/' }]
    : problems;
  return { messages: [...messages, ...recovered.slice(0, MAX_SEPARATE)], next };
}
