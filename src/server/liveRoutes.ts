/**
 * What the native apps call without a page: a Live Activity's life goes on while the app is closed, with no WebView and no
 * session. These routes sit before the session gate and accept a device key (issued to a signed-in app by
 * POST /api/push/live-device) or, for «forget this», the push token itself. They return counts at most.
 */
import type express from 'express';
import { createRateGate } from '../core/rateGate.ts';
import { validApnsToken } from '../core/apns.ts';
import { parseLiveCalm, validLiveActivityToken } from '../core/liveActivity.ts';
import type { createPushService } from '../core/pushService.ts';

type Push = Pick<ReturnType<typeof createPushService>, 'useDevice' | 'setLiveCalm' | 'setNativeCalm' | 'registerLiveActivity' | 'forgetLiveActivity' | 'setStartToken' | 'setAndroidToken' | 'removeStartToken' | 'revokeLiveDevice' | 'liveStatus'>;

export function registerLiveRoutes(app: express.Express, deps: {
  push: Push;
  /** Visit the sites now and bring the cards up to date. */
  check: () => Promise<void>;
  rows: () => Parameters<Push['liveStatus']>[0];
}) {
  const checkGate = createRateGate({ minIntervalMs: 60_000, windowMs: 60 * 60_000, maxPerWindow: 20 });
  // Every call is gated twice: once per key (or per push token) and once for the whole service.
  const globalGate = createRateGate({ minIntervalMs: 0, windowMs: 60_000, maxPerWindow: 240 });
  const gates = new Map<string, ReturnType<typeof createRateGate>>();
  const limited = (id: string, max: number): number => {
    const now = Date.now();
    let gate = gates.get(id);
    if (!gate) {
      if (gates.size > 500) gates.clear();
      gate = createRateGate({ minIntervalMs: 0, windowMs: 60_000, maxPerWindow: max });
      gates.set(id, gate);
    }
    return Math.max(gate.take(now), globalGate.take(now));
  };
  const idOf = (body: Record<string, unknown>) => String(body.key || body.token || '').slice(0, 80);
  const post = (path: string, handler: (body: Record<string, unknown>, res: express.Response, req: express.Request) => Promise<unknown>) =>
    app.post(path, (req, res, next) => {
      res.setHeader('Cache-Control', 'no-store');
      const body: Record<string, unknown> = req.body || {};
      const wait = limited(`${path}:${idOf(body) || req.ip}`, path === '/api/live/status' ? 6 : 20);
      if (wait > 0) return void res.status(429).set('Retry-After', String(Math.max(1, Math.ceil(wait / 1000)))).json({ error: 'WAIT' });
      void handler(body, res, req).catch(next);
    });
  /** The sound choices ride along only when the app sent them: an older app sends none and changes nothing. */
  const hasCalm = (body: Record<string, unknown>) => 'quiet' in body || 'alerts' in body;
  /** The same choices for this phone's ordinary notification (found by its APNs token, which the app sends along). */
  const nativeToo = async (body: Record<string, unknown>) => {
    if (validApnsToken(body.apns) && hasCalm(body)) await deps.push.setNativeCalm(body.apns, parseLiveCalm(body));
  };
  const yes = (value: unknown) => value === true || value === 'true';
  const bad = (res: express.Response) => res.status(400).json({ error: 'INVALID' });
  const unknown = (res: express.Response) => res.status(401).json({ error: 'UNKNOWN_DEVICE' });

  post('/api/live/register', async (body, res) => {
    if (!(await deps.push.useDevice(body.key))) return unknown(res);
    if (!validLiveActivityToken(body.token)) return bad(res);
    await deps.push.registerLiveActivity(body.token, Number(body.since) * 1000, yes(body.english), { key: body.key, names: yes(body.names), ...(hasCalm(body) ? { calm: parseLiveCalm(body) } : {}) });
    await nativeToo(body);
    return res.json({ registered: true });
  });
  // Knowing the token is the proof: it only ever stops pushes to it.
  post('/api/live/unregister', async (body, res) => {
    if (validLiveActivityToken(body.token)) await deps.push.forgetLiveActivity(body.token);
    return res.json({ registered: false });
  });
  post('/api/live/start-register', async (body, res) => {
    if (!(await deps.push.useDevice(body.key))) return unknown(res);
    if (!validLiveActivityToken(body.token)) return bad(res);
    await deps.push.setStartToken(body.key, body.token, yes(body.english), yes(body.names), hasCalm(body) ? parseLiveCalm(body) : undefined);
    await nativeToo(body);
    return res.json({ registered: true });
  });
  // The Android FCM token is sent only by a phone holding its existing 64-character device key.
  post('/api/live/android-register', async (body, res, req) => {
    const match = /^Bearer ([0-9a-f]{64})$/.exec(String(req.headers.authorization || ''));
    if (!match || !(await deps.push.useDevice(match[1]))) return unknown(res);
    if (!(await deps.push.setAndroidToken(match[1], body.token, yes(body.english)))) return bad(res);
    return res.json({ registered: true });
  });
  post('/api/live/start-remove', async (body, res) => {
    if (validLiveActivityToken(body.token)) await deps.push.removeStartToken(body.token);
    return res.json({ registered: false });
  });
  // Quiet hours and the alert switch changed on the phone (nothing else travels).
  post('/api/live/settings', async (body, res) => {
    if (!(await deps.push.setLiveCalm(body.key, parseLiveCalm(body)))) return unknown(res);
    await nativeToo(body);
    return res.json({ saved: true });
  });
  post('/api/live/revoke', async (body, res) => {
    await deps.push.revokeLiveDevice(body.key);
    return res.json({ revoked: true });
  });
  // «افحص الآن» on the card: a read of the sites, at most once a minute.
  post('/api/live/check', async (body, res) => {
    if (!(await deps.push.useDevice(body.key))) return unknown(res);
    const wait = checkGate.take(Date.now());
    if (wait > 0) return res.status(429).set('Retry-After', String(Math.ceil(wait / 1000))).json({ error: 'WAIT' });
    await deps.check();
    return res.json(deps.push.liveStatus(deps.rows()));
  });
  post('/api/live/status', async (body, res) => {
    if (!(await deps.push.useDevice(body.key))) return unknown(res);
    return res.json(deps.push.liveStatus(deps.rows()));
  });
}
