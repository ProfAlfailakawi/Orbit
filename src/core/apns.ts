/**
 * Direct APNs delivery for the native iOS app. The device token from the native shell is an APNs token (hex),
 * not a Web Push subscription, so it is sent over HTTP/2 with the .p8 key.
 * Env: APNS_KEY_P8 (accepts \n), APNS_KEY_ID, APNS_TEAM_ID, APNS_BUNDLE_ID (default com.dralfailakawi.orbit),
 * APNS_ENV = production | sandbox (default production = TestFlight / App Store).
 *
 * A build installed from Xcode registers a sandbox token, TestFlight and the App Store a production one, and both talk to the
 * same server. So each token remembers its environment: a token the default host rejects as BadDeviceToken is tried once on the
 * other host, and is dropped only when both reject it, or when APNs answers 410 (the app was removed or the token expired).
 */
import { sign as signBytes } from 'node:crypto';
import http2 from 'node:http2';
import { glanceApns } from './widgetGlance.ts';

const b64url = (input: Buffer | string) => Buffer.from(input).toString('base64').replace(/=/g, '').replace(/\+/g, '-').replace(/\//g, '_');
let jwtCache: { jwt: string; issuedAt: number } | null = null;

export const validApnsToken = (value: unknown): value is string => typeof value === 'string' && /^[0-9a-f]{64,200}$/i.test(value);
export const apnsConfigured = () => Boolean(process.env.APNS_KEY_P8 && process.env.APNS_KEY_ID && process.env.APNS_TEAM_ID);

function apnsJwt(): string | null {
  const key = String(process.env.APNS_KEY_P8 || '').replace(/\\n/g, '\n').trim();
  const keyId = String(process.env.APNS_KEY_ID || '').trim();
  const teamId = String(process.env.APNS_TEAM_ID || '').trim();
  if (!key || !keyId || !teamId) return null;
  const nowSec = Math.floor(Date.now() / 1000);
  if (jwtCache && nowSec - jwtCache.issuedAt < 40 * 60) return jwtCache.jwt;
  const header = b64url(JSON.stringify({ alg: 'ES256', kid: keyId }));
  const claims = b64url(JSON.stringify({ iss: teamId, iat: nowSec }));
  const signature = signBytes('sha256', Buffer.from(`${header}.${claims}`), { key, dsaEncoding: 'ieee-p1363' });
  const jwt = `${header}.${claims}.${b64url(signature)}`;
  jwtCache = { jwt, issuedAt: nowSec };
  return jwt;
}

export type ApnsEnv = 'production' | 'sandbox';
/** status: the HTTP status from APNs (0 when no answer came back). wrongEnv: the token may belong to the other environment. */
export interface ApnsResult { sent: boolean; dead?: boolean; wrongEnv?: boolean; status?: number; reason?: string }
/** sound false: the banner is delivered without the alert sound (quiet hours, or the person's alerts switch off). */
export type ApnsSender = (deviceToken: string, title: string, body: string, data: Record<string, string>, env: ApnsEnv, sound?: boolean) => Promise<ApnsResult>;

export const defaultApnsEnv = (): ApnsEnv => (process.env.APNS_ENV === 'sandbox' ? 'sandbox' : 'production');
const otherEnv = (env: ApnsEnv): ApnsEnv => (env === 'sandbox' ? 'production' : 'sandbox');
const apnsHost = (env: ApnsEnv) => (env === 'sandbox' ? 'https://api.sandbox.push.apple.com' : 'https://api.push.apple.com');
/** A token that is not valid on this host (but may be on the other one). */
const WRONG_ENV_REASON = /BadDeviceToken|DeviceTokenNotForTopic/i;

/**
 * Classifies one APNs answer. 410 Unregistered is final on its own; BadDeviceToken / DeviceTokenNotForTopic only say
 * "not on this host", so they ask for the other environment instead of dropping the token.
 */
export function classifyApnsAnswer(status: number, reason: string): ApnsResult {
  if (status === 200) return { sent: true, status };
  if (status === 410 || /^Unregistered$/i.test(reason)) return { sent: false, dead: true, status, reason: `APNS_${status} ${reason}` };
  if (status === 400 && WRONG_ENV_REASON.test(reason)) return { sent: false, wrongEnv: true, status, reason: `APNS_${status} ${reason}` };
  return { sent: false, status, reason: `APNS_${status} ${reason}` };
}

/**
 * Sends on the token's remembered environment and, when that host says the token is not its own, once on the other.
 * env: the environment that accepted the token (to remember), dead: forget the token.
 */
export async function sendApnsWithFallback(sender: ApnsSender, deviceToken: string, env: ApnsEnv, title: string, body: string, data: Record<string, string> = {}, sound = true): Promise<ApnsResult & { env: ApnsEnv }> {
  const first = await sender(deviceToken, title, body, data, env, sound);
  if (first.sent || first.dead || !first.wrongEnv) return { ...first, env };
  const alternate = otherEnv(env);
  const second = await sender(deviceToken, title, body, data, alternate, sound);
  if (second.sent) return { ...second, env: alternate };
  // Both hosts refused the token as not theirs (or the second says it is gone): it will never work.
  if (second.dead || second.wrongEnv) return { ...second, dead: true, env };
  // The second host failed for another reason (timeout, 5xx): keep the token and try again next time.
  return { ...second, env };
}

/** أزرار الإشعار في تطبيق Apple (افتح المدار / برامجك / افحص الآن) تُسجَّل بهذا المعرّف؛ النسخ الأقدم من التطبيق تتجاهله. */
export const APNS_CATEGORY = 'ORBIT_ALERT';

/** The ordinary notification's payload. sound false: the banner, no alert sound. */
export function ordinaryApnsPayload(title: string, body: string, data: Record<string, string>, sound: boolean): string {
  return JSON.stringify({ aps: { alert: { title, body }, ...(sound ? { sound: 'default' } : {}), 'thread-id': data.kind || 'orbit', category: APNS_CATEGORY }, ...data });
}

export function sendApns(deviceToken: string, title: string, body: string, data: Record<string, string> = {}, env: ApnsEnv = defaultApnsEnv(), sound = true): Promise<ApnsResult> {
  const topic = process.env.APNS_BUNDLE_ID || 'com.dralfailakawi.orbit';
  const payload = ordinaryApnsPayload(title, body, data, sound);
  return postApns(deviceToken, {
    'apns-topic': topic,
    'apns-push-type': 'alert',
    'apns-priority': '10',
    'apns-expiration': String(Math.floor(Date.now() / 1000) + 6 * 3600),
  }, payload, env);
}

/**
 * A Live Activity start (to the push-to-start token), update or end (to the activity's own token). Priority 10 for the
 * moments that matter (start, end, a change in what is down), 5 for the rest: only 10 counts against Apple's hourly budget,
 * which is why the app does not declare NSSupportsLiveActivitiesFrequentUpdates.
 */
export type LiveActivitySender = (activityToken: string, payload: string, env: ApnsEnv, priority: 5 | 10) => Promise<ApnsResult>;

export const sendApnsLiveActivity: LiveActivitySender = (activityToken, payload, env, priority) => {
  const topic = process.env.APNS_BUNDLE_ID || 'com.dralfailakawi.orbit';
  return postApns(activityToken, {
    'apns-topic': `${topic}.push-type.liveactivity`,
    'apns-push-type': 'liveactivity',
    'apns-priority': String(priority),
    // A start or an end is worth delivering a little late; an update that missed its moment is not.
    'apns-expiration': /"event":"(start|end)"/.test(payload) ? String(Math.floor(Date.now() / 1000) + 3600) : '0',
  }, payload, env);
};

/** «Ask again» to a widget (iOS 26) or to the app (iOS 17 to 25). It carries no data. The token's environment is not known,
 * so the other one is tried when the first does not own it. */
export async function sendApnsGlance(kind: 'widgets' | 'background', token: string, post = postApns): Promise<ApnsResult> {
  const { headers, body } = glanceApns(kind, process.env.APNS_BUNDLE_ID || 'com.dralfailakawi.orbit');
  const all = { ...headers, 'apns-expiration': String(Math.floor(Date.now() / 1000) + 3600) };
  const env = defaultApnsEnv();
  const first = await post(token, all, body, env);
  if (!first.wrongEnv) return first;
  const second = await post(token, all, body, otherEnv(env));
  return second.wrongEnv ? { ...second, dead: true } : second;
}

/** One HTTP/2 POST to APNs with the provider token; `headers` holds the push-type specific ones. */
function postApns(deviceToken: string, headers: Record<string, string>, payload: string, env: ApnsEnv): Promise<ApnsResult> {
  const jwt = apnsJwt();
  if (!jwt || !deviceToken) return Promise.resolve({ sent: false, reason: 'APNS_NOT_CONFIGURED' });
  const host = apnsHost(env);
  return new Promise(resolve => {
    let settled = false;
    const finish = (result: ApnsResult) => {
      if (settled) return;
      settled = true;
      try { client.close(); } catch { /* already closed */ }
      resolve(result);
    };
    const client = http2.connect(host);
    client.on('error', error => finish({ sent: false, reason: `APNS_CONN ${error.message}` }));
    const timer = setTimeout(() => finish({ sent: false, reason: 'APNS_TIMEOUT' }), 15_000);
    const request = client.request({
      ':method': 'POST',
      ':path': `/3/device/${deviceToken}`,
      authorization: `bearer ${jwt}`,
      ...headers,
      'content-type': 'application/json',
    });
    let status = 0;
    let text = '';
    request.on('response', headers => { status = Number(headers[':status'] || 0); });
    request.setEncoding('utf8');
    request.on('data', chunk => { text += chunk; });
    request.on('end', () => {
      clearTimeout(timer);
      if (status === 200) return finish({ sent: true, status });
      let reason = '';
      try { reason = String(JSON.parse(text).reason || ''); } catch { reason = text.slice(0, 120); }
      finish(classifyApnsAnswer(status, reason));
    });
    request.on('error', error => finish({ sent: false, reason: `APNS_REQ ${error.message}` }));
    request.end(payload);
  });
}
