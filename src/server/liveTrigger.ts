/**
 * The Live Activity's heartbeat: while a card is up for an open incident, one Cloud Tasks wake-up is booked a quarter of an
 * hour ahead, so the card is re-read and refreshed before its 30-minute stale date. Nothing runs between wake-ups (no timer,
 * no always-on CPU), and the chain ends by itself once no card is followed. Cloud Tasks' first million operations a month
 * are free. Set up once with scripts/setup-live-activity-events.sh; without it the booking simply fails and is logged.
 */
export const HEARTBEAT_EVERY_MS = 15 * 60_000;

export type TriggerClaims = { email?: string; email_verified?: boolean; aud?: string | string[] };

/** Only the one trigger account, with a token whose audience is a URL on this service. */
export function triggerClaimsAllowed(claims: TriggerClaims | undefined, serviceAccount: string, audienceUrl: string): boolean {
  if (!claims || !serviceAccount || !audienceUrl || claims.email_verified !== true || claims.email !== serviceAccount) return false;
  return [claims.aud ?? []].flat().includes(audienceUrl);
}

export interface HeartbeatConfig { queue: string; url: string; serviceAccount: string; audience: string }

/** Derived from what the deploy already sets, so a redeploy cannot drop it. Null outside production. */
export function heartbeatConfig(env: Record<string, string | undefined>): HeartbeatConfig | null {
  const project = env.FIREBASE_PROJECT_ID;
  const audience = env.SCHEDULER_AUDIENCE;
  if (!project || !audience || env.DATA_STORE !== 'firestore') return null;
  const location = env.LIVE_HEARTBEAT_LOCATION || 'me-central1';
  return {
    queue: `projects/${project}/locations/${location}/queues/orbit-live-heartbeat`,
    url: `${audience.replace(/\/$/, '')}/internal/live/heartbeat`,
    serviceAccount: `orbit-live-trigger@${project}.iam.gserviceaccount.com`,
    audience,
  };
}

/** Books the wake-up for the next quarter-hour slot. The slot names the task, so any number of runs book it once. */
export function createHeartbeatBooker(config: HeartbeatConfig | null, accessToken: () => Promise<string | null | undefined>,
  send: typeof fetch = fetch, now: () => number = Date.now) {
  let booked = 0;
  return async function book(): Promise<void> {
    if (!config) return;
    const slot = Math.floor(now() / HEARTBEAT_EVERY_MS) + 1;
    if (slot <= booked) return;
    try {
      const response = await send(`https://cloudtasks.googleapis.com/v2/${config.queue}/tasks`, {
        method: 'POST',
        headers: { authorization: `Bearer ${await accessToken()}`, 'content-type': 'application/json' },
        body: JSON.stringify({ task: {
          name: `${config.queue}/tasks/hb-${slot}`,
          scheduleTime: new Date(slot * HEARTBEAT_EVERY_MS).toISOString(),
          httpRequest: { url: config.url, httpMethod: 'POST', oidcToken: { serviceAccountEmail: config.serviceAccount, audience: config.audience } },
        } }),
        signal: AbortSignal.timeout(8000),
      });
      if (response.ok || response.status === 409) booked = slot;
      else console.warn('ORBIT live heartbeat not booked:', response.status);
    } catch (error) {
      console.warn('ORBIT live heartbeat not booked:', error instanceof Error ? error.message : 'unknown');
    }
  };
}

/**
 * The body of POST /internal/live/heartbeat after the caller is verified. A failed re-check must not end the chain: the next
 * wake-up is booked either way while a card is still followed.
 */
export function createHeartbeatRun(deps: { needs: () => boolean; down: () => string[]; recheck: (only: string[]) => Promise<void>; book: () => Promise<void> }) {
  return async function run(): Promise<void> {
    if (!deps.needs()) return;
    try {
      await deps.recheck(deps.down());
    } catch (error) {
      console.warn('ORBIT live heartbeat re-check failed:', error instanceof Error ? error.message : 'unknown');
    }
    try { if (deps.needs()) await deps.book(); } catch { /* the booker logs its own failures */ }
  };
}

/** Wait for a promise, but never longer than ms: the answer to a beacon must not hang on a slow push. */
export async function withinMs<T>(work: Promise<T>, ms: number): Promise<void> {
  let timer: ReturnType<typeof setTimeout> | undefined;
  try { await Promise.race([work.then(() => undefined, () => undefined), new Promise<void>(r => { timer = setTimeout(r, ms); })]); }
  finally { if (timer) clearTimeout(timer); }
}

/**
 * After a sync whose save failed: the readings are still in memory, so the alerts and the Live Activity must still follow them
 * (a failed save used to end the run before they were sent). Never throws; the caller goes on to report the failed save.
 */
/**
 * The end of a sync run: when the save failed or a repository was unreadable, the lease goes first (a slow push must not hold the
 * next sync back), then the unsaved readings are announced. Returns whether the lease was released here, so the caller never releases twice.
 */
export async function releaseThenNotify(run: { saved: boolean; healthy: boolean; release: () => Promise<void>; notify: () => Promise<void> }): Promise<boolean> {
  let released = false;
  if (!run.saved || !run.healthy) { released = true; await run.release(); }
  await notifyWhenUnsaved(run.saved, run.notify);
  return released;
}

export async function notifyWhenUnsaved(saved: boolean, notify: () => Promise<void>): Promise<void> {
  if (saved) return;
  try { await notify(); } catch { /* notifyChanges logs its own failures */ }
}
