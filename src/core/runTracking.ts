import { createHash } from 'node:crypto';
import type { Firestore } from 'firebase-admin/firestore';
import { sendApnsLiveActivity, type ApnsEnv, type LiveActivitySender } from './apns.ts';
import { validLiveActivityToken } from './liveActivity.ts';

export const RUN_TTL = 60 * 60_000;
export const RUN_INTERVAL = 60_000;
export const runId = (v: unknown): v is string => typeof v === 'string' && /^[1-9][0-9]{0,19}$/.test(v);
export const digest = (s: string) => createHash('sha256').update(s).digest('hex');
export type RunPhase = 'queued' | 'in_progress' | 'success' | 'failure' | 'cancelled' | 'unknown';
export function runPhase(status: unknown, conclusion: unknown): RunPhase {
  if (status === 'queued' || status === 'requested' || status === 'waiting' || status === 'pending') return 'queued';
  if (status === 'in_progress') return 'in_progress';
  if (status !== 'completed') return 'unknown';
  if (conclusion === 'success') return 'success';
  if (conclusion === 'cancelled' || conclusion === 'skipped' || conclusion === 'neutral') return 'cancelled';
  return conclusion === 'failure' || conclusion === 'timed_out' || conclusion === 'startup_failure' || conclusion === 'action_required' ? 'failure' : 'unknown';
}
export interface RunReading { phase: RunPhase; workflow: string; started: number; done?: boolean }
export async function readRun(owner: string, repo: string, id: string, token: string | undefined, fetcher: typeof fetch = fetch): Promise<RunReading | null> {
  if (!runId(id) || !/^[a-zA-Z0-9][a-zA-Z0-9-]*$/.test(owner) || !/^[a-zA-Z0-9_.-]+$/.test(repo) || repo === '.' || repo === '..') return null;
  try {
    const r = await fetcher(`https://api.github.com/repos/${encodeURIComponent(owner)}/${encodeURIComponent(repo)}/actions/runs/${id}`, {
      headers: { Accept: 'application/vnd.github+json', 'User-Agent': 'ORBIT-Run-ReadOnly', ...(token ? { Authorization: `Bearer ${token}` } : {}) },
      signal: AbortSignal.timeout(5000),
    });
    if (!r.ok) return null;
    const v = await r.json() as { id?: number; status?: string; conclusion?: string; name?: string; run_started_at?: string; created_at?: string };
    if (String(v.id) !== id) return null;
    const started = Date.parse(v.run_started_at || v.created_at || '');
    if (!Number.isFinite(started)) return null;
    return { phase: runPhase(v.status, v.conclusion), done: v.status === 'completed', workflow: (v.name || 'GitHub Actions').replace(/[\x00-\x1f\x7f]/g, '').slice(0, 60), started };
  } catch { return null; }
}
export const terminal = (p: RunPhase) => p === 'success' || p === 'failure' || p === 'cancelled';
export function runPayload(r: RunReading, project: string, end: boolean, now: number, english = true) {
  const seconds = Math.floor(now / 1000);
  return JSON.stringify({ aps: {
    timestamp: seconds, event: end ? 'end' : 'update',
    'content-state': { bad: 0, warn: 0, working: 0, total: 0, since: r.started / 1000 - 978307200,
      english, recovered: false, runProject: project, runWorkflow: r.workflow, runPhase: r.phase },
    ...(end ? { 'dismissal-date': seconds + 120 } : { 'stale-date': seconds + 180 }),
  } });
}
interface Track {
  token: string; device: string; platform: string; run: string; project: string; env: ApnsEnv;
  expires: number; last: string; slot: number; lease: number; english: boolean;
}
export interface RunSource { owner: string; repoName: string; codeName: string; id: string }
/** One bounded document, with transaction leases across Cloud Run instances. The task body contains only a token hash. */
export function createRunTracking(deps: {
  firestore: Firestore | null; source: (id: string) => RunSource | undefined; auth: () => Promise<string | undefined>;
  knownDeviceHash: (hash: string) => boolean; schedule: (id: string, at: number) => Promise<boolean>;
  send?: LiveActivitySender; now?: () => number; read?: typeof readRun;
}) {
  const now = deps.now || Date.now, send = deps.send || sendApnsLiveActivity, read = deps.read || readRun;
  const doc = deps.firestore?.collection('orbit').doc('run-tracking');
  let local: Record<string, Track> = {};
  async function change<T>(fn: (tracks: Record<string, Track>) => T): Promise<T> {
    if (!doc || !deps.firestore) return fn(local);
    return deps.firestore.runTransaction(async tx => {
      const snap = await tx.get(doc);
      const tracks = (snap.data()?.tracks || {}) as Record<string, Track>;
      const result = fn(tracks);
      tx.set(doc, { tracks });
      return result;
    });
  }
  async function register(key: string, token: unknown, platform: string, run: string, env: ApnsEnv, english = true) {
    if (!validLiveActivityToken(token) || !runId(run)) return false;
    const p = deps.source(platform);
    if (!p) return false;
    const device = digest(key), id = digest(token), t = now();
    const reading = await read(p.owner, p.repoName, run, await deps.auth());
    if (!reading || reading.done || terminal(reading.phase) || reading.phase === 'unknown') return false;
    const ok = await change(tracks => {
      for (const [k, v] of Object.entries(tracks)) if (v.expires <= t) delete tracks[k];
      if (tracks[id]) return true;
      if (Object.keys(tracks).length >= 20 || Object.values(tracks).filter(v => v.device === device).length >= 2) return false;
      tracks[id] = { token, device, platform, run, project: p.codeName.slice(0, 50), env, expires: t + RUN_TTL,
        last: reading.phase, slot: 0, lease: 0, english };
      return true;
    });
    if (!ok) return false;
    if (!(await deps.schedule(id, t + RUN_INTERVAL))) { await change(tracks => { delete tracks[id]; }); return false; }
    return true;
  }
  async function tick(id: string) {
    if (!/^[a-f0-9]{64}$/.test(id)) return;
    const t = now();
    const track = await change(tracks => {
      const v = tracks[id];
      if (!v || v.lease > t) return null;
      v.lease = t + 45_000;
      return { ...v };
    });
    if (!track) return;
    const p = deps.source(track.platform);
    const reading = p && deps.knownDeviceHash(track.device) && t < track.expires
      ? await read(p.owner, p.repoName, track.run, await deps.auth()) : null;
    const expired = t >= track.expires || !p || !deps.knownDeviceHash(track.device);
    let remove = false;
    if (expired || (reading && (reading.done || terminal(reading.phase)))) {
      // An unavailable source or expiry is never presented as success.
      const final = reading || { phase: 'unknown' as const, workflow: 'GitHub Actions', started: t };
      const result = await send(track.token, runPayload(final, track.project, true, t, track.english), track.env, 5);
      remove = result.sent || result.dead === true || expired;
    } else if (reading && reading.phase !== 'unknown' && (reading.phase !== track.last || t - track.slot >= 120_000)) {
      const result = await send(track.token, runPayload(reading, track.project, false, t, track.english), track.env, 5);
      remove = result.dead === true;
      if (result.sent) { track.last = reading.phase; track.slot = t; }
    }
    const scheduled = remove || await deps.schedule(id, t + RUN_INTERVAL);
    await change(tracks => {
      if (!tracks[id]) return;
      if (remove) delete tracks[id];
      else { tracks[id].last = track.last; tracks[id].slot = track.slot; tracks[id].lease = 0; }
    });
    if (!scheduled) throw new Error('Run polling could not be scheduled');
  }
  async function stop(key: string, token: unknown) {
    if (!validLiveActivityToken(token)) return;
    await change(tracks => { const id = digest(token); if (tracks[id]?.device === digest(key)) delete tracks[id]; });
  }
  return { register, tick, stop };
}

export async function listRuns(owner: string, repo: string, token: string | undefined, fetcher: typeof fetch = fetch) {
  if (!/^[a-zA-Z0-9][a-zA-Z0-9-]*$/.test(owner) || !/^[a-zA-Z0-9_.-]+$/.test(repo) || repo === '.' || repo === '..') return null;
  try {
    const r = await fetcher(`https://api.github.com/repos/${encodeURIComponent(owner)}/${encodeURIComponent(repo)}/actions/runs?per_page=10`, {
      headers: { Accept: 'application/vnd.github+json', 'User-Agent': 'ORBIT-Run-ReadOnly', ...(token ? { Authorization: `Bearer ${token}` } : {}) },
      signal: AbortSignal.timeout(5000),
    });
    if (!r.ok) return null;
    const data = await r.json() as { workflow_runs?: Array<{ id: number; name?: string; status?: string; conclusion?: string; run_started_at?: string; created_at?: string }> };
    return (data.workflow_runs || []).flatMap(v => {
      const id = String(v.id), phase = runPhase(v.status, v.conclusion), started = Date.parse(v.run_started_at || v.created_at || '');
      if (!runId(id) || terminal(phase) || phase === 'unknown' || !Number.isFinite(started)) return [];
      return [{ id, phase, started, workflow: (v.name || 'GitHub Actions').replace(/[\x00-\x1f\x7f]/g, '').slice(0, 60) }];
    });
  } catch { return null; }
}
