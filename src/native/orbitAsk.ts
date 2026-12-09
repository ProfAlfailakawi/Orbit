/*
 * Siri, Spotlight and the widgets ask the page to open a program or the add form. The page may not be mounted yet
 * (cold launch, sign-in, a reload), so the app does not fire and forget: it pushes each ask into a mailbox on the
 * window (`window.__orbitAsks`) and keeps re-delivering it until the page acknowledges it by number. The page drains
 * the mailbox when it mounts and on every `orbit:ask` event, handles each number once, and acknowledges it.
 */

export type OrbitAsk = { program?: string; add?: boolean };
type Entry = { n: number; detail: unknown };
type AskWindow = { __orbitAsks?: Entry[]; webkit?: { messageHandlers?: { nativeShell?: { postMessage: (m: unknown) => void } } } };

/** A detail from the app, read defensively: only a program id string or `add: true` gets through. */
export function readAsk(detail: unknown): OrbitAsk | null {
  if (!detail || typeof detail !== 'object') return null;
  const d = detail as { program?: unknown; add?: unknown };
  if (typeof d.program === 'string' && /^[\w.:-]{1,128}$/.test(d.program)) return { program: d.program };
  if (d.add === true) return { add: true };
  return null;
}

/** Takes every waiting ask out of the mailbox; each number is handled once (`seen`) and acknowledged even if unreadable. */
export function drainAsks(win: AskWindow, seen: Set<number>, handle: (ask: OrbitAsk) => void): number[] {
  const queue = Array.isArray(win.__orbitAsks) ? win.__orbitAsks : [];
  win.__orbitAsks = [];
  const acked: number[] = [];
  for (const entry of queue) {
    if (!entry || typeof entry.n !== 'number') continue;
    acked.push(entry.n);
    if (seen.has(entry.n)) continue;
    seen.add(entry.n);
    const ask = readAsk(entry.detail);
    if (ask) handle(ask);
  }
  if (acked.length) {
    try { win.webkit?.messageHandlers?.nativeShell?.postMessage({ kind: 'orbit-ack', n: acked }); } catch { /* outside the app: nothing to tell */ }
  }
  return acked;
}

/** Wires the mailbox for the page's lifetime; returns the cleanup. */
export function listenForAsks(handle: (ask: OrbitAsk) => void): () => void {
  const seen = new Set<number>();
  const win = window as unknown as AskWindow;
  const drain = () => { drainAsks(win, seen, handle); };
  window.addEventListener('orbit:ask', drain);
  drain();
  return () => window.removeEventListener('orbit:ask', drain);
}
