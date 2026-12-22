/**
 * ORBIT's own look at what visitors reported. A visitor report is a hint that decides *when* to look, never a verdict: a finding
 * reaches the program's status, and the owner's phone, only after ORBIT saw the same failure itself, either by asking the site or
 * in the program's own server log. Runs the moment a report arrives, so a real outage is still told within seconds.
 */
import { redactPathIds, scrubText } from './sensor.ts';
import type { LogEntry } from './cloudLogs.ts';

/** How far back a matching line in the server log still explains a report that just arrived. */
export const REPORT_LOG_MS = 60 * 60_000;
/** The browser script cuts a reported path at 60 characters; a longer one is only a prefix. */
const CUT_AT = 60;
const FAILED_REQUEST = /: (?:HTTP 5\d\d|فشل الاتصال|تعذر تحميل) (\/\S*)$/;

/** The path of a reported failed request or file; null for script errors and for «not found», which any address can answer. */
export function reportedPath(text: string): string | null {
  return FAILED_REQUEST.exec(text)?.[1] ?? null;
}

const isServerError = (status: unknown) => typeof status === 'number' && status >= 500 && status <= 599;

/** Did the program's own server log a 5xx for this very path? */
function loggedFailure(path: string, entries: LogEntry[]): boolean {
  return entries.some(e => {
    if (!isServerError(e.httpRequest?.status) || !e.httpRequest?.requestUrl) return false;
    try {
      const logged = scrubText(redactPathIds(new URL(e.httpRequest.requestUrl).pathname));
      return logged === path || (path.length >= CUT_AT && logged.startsWith(path));
    } catch { return false; }
  });
}

export interface ReportCheckDeps {
  /** The status ORBIT itself gets from the address, or null when it got no answer. */
  status(url: string): Promise<number | null>;
  /** The program's recent server log, when ORBIT may read it. */
  serverLog?(): Promise<LogEntry[]>;
}

/** Of the reported findings (their texts), the ones ORBIT reproduced: its own request gets a 5xx, or the server log shows one. */
export async function confirmReports(siteUrl: string, texts: string[], deps: ReportCheckDeps): Promise<Set<string>> {
  const items = texts.map(text => ({ text, path: reportedPath(text) })).filter((x): x is { text: string; path: string } => x.path !== null);
  if (!items.length) return new Set();
  const log = deps.serverLog ? deps.serverLog().catch(() => [] as LogEntry[]) : Promise.resolve([] as LogEntry[]);
  const origin = new URL(siteUrl).origin;
  const seen = await Promise.all(items.map(async ({ text, path }) => {
    // A path with a masked identifier, or one that was cut, is not an address that can be asked again; the log can still match it.
    if (!path.includes(':id') && path.length < CUT_AT && isServerError(await deps.status(origin + path).catch(() => null))) return text;
    return loggedFailure(path, await log) ? text : null;
  }));
  return new Set(seen.filter((x): x is string => x !== null));
}
