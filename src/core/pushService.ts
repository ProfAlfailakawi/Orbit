/**
 * Web Push to the owner's devices. Keys and subscriptions live in one Firestore document (or a local file in development);
 * the VAPID key pair is generated on first use, so nothing has to be configured by hand.
 */
import fs from 'node:fs';
import webpush from 'web-push';
import type { Firestore } from 'firebase-admin/firestore';
import type { AlertMemory, PushMessage } from './alerts.ts';
import { defaultApnsEnv, sendApns, sendApnsLiveActivity, sendApnsWithFallback, type ApnsEnv, type ApnsSender, type LiveActivitySender } from './apns.ts';
import type { ProgramRow } from './fleetStatus.ts';
import { incidentContentState, incidentCounts, liveActivityEvent, liveActivityPayload, LIVE_TOKEN_MAX_AGE_MS, MAX_LIVE_TOKENS, type LiveActivityToken } from './liveActivity.ts';

export interface PushSubscriptionJson { endpoint: string; keys: { p256dh: string; auth: string } }
/** env: the APNs environment that last accepted this token (absent = the server default). */
interface NativeDevice { token: string; addedAt: number; env?: ApnsEnv }
export interface SendResult { sent: number; removed: number }
/** Limit a send to one device (the welcome message goes only to the device that was just added). */
export interface SendTarget { nativeToken?: string; endpoint?: string }
interface Stored { vapid?: { publicKey: string; privateKey: string }; subscriptions: Array<PushSubscriptionJson & { addedAt: number }>; nativeTokens?: Array<NativeDevice>; alerts?: AlertMemory; liveActivities?: Array<LiveActivityToken> }

const MAX_SUBSCRIPTIONS = 10;
const SUBJECT = 'https://orbitq8.web.app';

export function validSubscription(value: unknown): value is PushSubscriptionJson {
  const sub = value as PushSubscriptionJson | null;
  return Boolean(sub && typeof sub.endpoint === 'string' && /^https:\/\/[^\s]{10,1000}$/.test(sub.endpoint) &&
    typeof sub.keys?.p256dh === 'string' && sub.keys.p256dh.length < 200 && typeof sub.keys?.auth === 'string' && sub.keys.auth.length < 100);
}

type WebPushSender = (sub: PushSubscriptionJson, payload: string, options: { TTL: number; urgency: 'high' | 'normal'; timeout: number }) => Promise<unknown>;

export function createPushService(options: { firestore: Firestore | null; snapshotPath: string; apns?: ApnsSender; webPush?: WebPushSender; liveActivity?: LiveActivitySender; now?: () => number }) {
  const apnsSender: ApnsSender = options.apns || ((token, title, body, data, env) => sendApns(token, title, body, data, env));
  const liveSender: LiveActivitySender = options.liveActivity || sendApnsLiveActivity;
  const clock = options.now || Date.now;
  const webPushSender: WebPushSender = options.webPush || ((sub, payload, opts) => webpush.sendNotification({ endpoint: sub.endpoint, keys: sub.keys }, payload, opts));
  let state: Stored = { subscriptions: [] };
  const doc = options.firestore?.collection('orbit').doc('push');

  async function load() {
    try {
      if (doc) state = { subscriptions: [], ...((await doc.get()).data() as Partial<Stored> | undefined) };
      else if (fs.existsSync(options.snapshotPath)) state = { subscriptions: [], ...JSON.parse(fs.readFileSync(options.snapshotPath, 'utf8')) };
    } catch (error) {
      console.warn('ORBIT push store unavailable:', error instanceof Error ? error.message : 'unknown');
    }
    if (!state.vapid) { state.vapid = webpush.generateVAPIDKeys(); await save(); }
  }

  async function save() {
    try {
      if (doc) await doc.set(state);
      else fs.writeFileSync(options.snapshotPath, JSON.stringify(state), { encoding: 'utf8', mode: 0o600 });
    } catch (error) {
      console.warn('ORBIT push persistence failed:', error instanceof Error ? error.message : 'unknown');
    }
  }

  const publicKey = () => state.vapid!.publicKey;
  const count = () => state.subscriptions.length + (state.nativeTokens?.length || 0);
  const nativeCount = () => state.nativeTokens?.length || 0;

  async function subscribe(sub: PushSubscriptionJson): Promise<{ added: boolean }> {
    const added = !state.subscriptions.some(s => s.endpoint === sub.endpoint);
    state.subscriptions = [{ endpoint: sub.endpoint, keys: sub.keys, addedAt: Date.now() }, ...state.subscriptions.filter(s => s.endpoint !== sub.endpoint)].slice(0, MAX_SUBSCRIPTIONS);
    await save();
    return { added };
  }

  async function unsubscribe(endpoint: string) {
    state.subscriptions = state.subscriptions.filter(s => s.endpoint !== endpoint);
    await save();
  }

  /**
   * The owner's iPhone app: an APNs device token instead of a Web Push subscription.
   * Idempotent: the app calls this on every start, so a known token changes nothing (and keeps its environment).
   * replaces: the token this device used before, when iOS handed it a new one. added: the token was not known.
   */
  async function subscribeNative(token: string, replaces?: string): Promise<{ added: boolean }> {
    const devices = state.nativeTokens || [];
    const known = devices.some(t => t.token === token);
    const stale = Boolean(replaces && replaces !== token && devices.some(t => t.token === replaces));
    if (known && !stale) return { added: false };
    const others = devices.filter(t => t.token !== token && t.token !== replaces);
    const current = devices.find(t => t.token === token);
    state.nativeTokens = [current || { token, addedAt: Date.now() }, ...others].slice(0, MAX_SUBSCRIPTIONS);
    await save();
    return { added: !known };
  }

  async function unsubscribeNative(token: string) {
    state.nativeTokens = (state.nativeTokens || []).filter(t => t.token !== token);
    await save();
  }

  const alerts = () => state.alerts;
  async function setAlerts(memory: AlertMemory) {
    const changed = JSON.stringify(memory) !== JSON.stringify(state.alerts);
    state.alerts = memory;
    if (changed) await save();
  }

  /**
   * Send to every device (or only `target`); web subscriptions that report 404/410 are forgotten, and APNs tokens are forgotten
   * only when APNs says the app is gone (410) or both its environments reject the token (see sendApnsWithFallback).
   */
  async function send(messages: PushMessage[], target?: SendTarget): Promise<SendResult> {
    const webTargets = target ? state.subscriptions.filter(s => s.endpoint === target.endpoint) : state.subscriptions;
    const nativeTargets = target ? (state.nativeTokens || []).filter(t => t.token === target.nativeToken) : (state.nativeTokens || []);
    if (!messages.length || (!webTargets.length && !nativeTargets.length)) return { sent: 0, removed: 0 };
    if (webTargets.length && !options.webPush) webpush.setVapidDetails(SUBJECT, state.vapid!.publicKey, state.vapid!.privateKey);
    let sent = 0;
    const gone = new Set<string>();
    await Promise.all(webTargets.flatMap(sub => messages.map(async message => {
      try {
        await webPushSender(sub, JSON.stringify(message), { TTL: 6 * 3600, urgency: message.kind === 'problem' ? 'high' : 'normal', timeout: 8000 });
        sent += 1;
      } catch (error) {
        const status = (error as { statusCode?: number }).statusCode;
        if (status === 404 || status === 410) gone.add(sub.endpoint);
      }
    })));
    // Native iPhone app: straight to APNs. A failure here never affects the Web Push sends above.
    // Messages go one after another per device, so a token's environment is learned from the first and reused by the rest.
    const deadNative = new Set<string>();
    let envChanged = false;
    await Promise.all(nativeTargets.map(async device => {
      for (const message of messages) {
        try {
          const env = device.env || defaultApnsEnv();
          const result = await sendApnsWithFallback(apnsSender, device.token, env, message.title, message.body, { kind: String(message.kind || ''), url: String(message.url || '/'), tag: String(message.tag || '') });
          if (result.sent) {
            sent += 1;
            if (result.env !== env || !device.env) { device.env = result.env; envChanged = true; }
          } else if (result.dead) { deadNative.add(device.token); return; }
        } catch { /* one device failing must not stop the rest */ }
      }
    }));
    if (deadNative.size) state.nativeTokens = (state.nativeTokens || []).filter(t => !deadNative.has(t.token));
    if (gone.size) state.subscriptions = state.subscriptions.filter(s => !gone.has(s.endpoint));
    if (gone.size || deadNative.size || envChanged) await save();
    return { sent, removed: gone.size + deadNative.size };
  }

  /** «إرسال تنبيه تجريبي»: one message to every registered device, and how many it reached. */
  async function sendTest(): Promise<SendResult & { devices: number }> {
    const devices = count();
    const result = await send([{ kind: 'recovered', title: 'أوربت', body: 'تنبيه تجريبي: التنبيهات تصل إلى هذا الجهاز.', tag: 'orbit-test', url: '/' }]);
    return { ...result, devices };
  }

  // ── Live Activity («برنامج متوقف» on the iPhone Lock Screen): the app registers the card's own push token ──

  /** The app started a card (or iOS rotated its token). since: when the app first saw the incident (ms). Idempotent. */
  async function registerLiveActivity(token: string, since: number, english: boolean): Promise<void> {
    const now = clock();
    const list = (state.liveActivities || []).filter(t => t.token !== token && now - t.addedAt < LIVE_TOKEN_MAX_AGE_MS);
    const known = (state.liveActivities || []).find(t => t.token === token);
    const safeSince = Number.isFinite(since) && since > 0 && since <= now + 60_000 ? since : now;
    state.liveActivities = [{ ...known, token, since: known?.since ?? safeSince, english, addedAt: known?.addedAt ?? now }, ...list].slice(0, MAX_LIVE_TOKENS);
    await save();
  }

  /** The app ended its card itself (recovered, a quiet Focus, sign-out): nothing more is sent to it. */
  async function forgetLiveActivity(token: string): Promise<void> {
    const before = state.liveActivities?.length || 0;
    state.liveActivities = (state.liveActivities || []).filter(t => t.token !== token);
    if (state.liveActivities.length !== before) await save();
  }

  const liveActivityCount = () => state.liveActivities?.length || 0;

  /**
   * After a watch run: bring every running card up to date, or end it once nothing is down. Called inside the request that
   * ran the watch, so it costs nothing between requests. A card whose counts did not change gets nothing (no wasted push).
   * Ended, expired and dead tokens are forgotten.
   */
  async function pushLiveActivities(rows: Pick<ProgramRow, 'tone'>[]): Promise<{ updated: number; ended: number }> {
    const list = state.liveActivities || [];
    if (!list.length) return { updated: 0, ended: 0 };
    const now = clock();
    const counts = incidentCounts(rows);
    const event = liveActivityEvent(counts);
    // Outcomes per token; applied at the end to the CURRENT list, so a token registered or forgotten while the sends
    // were awaited is neither lost nor brought back.
    const drop = new Set<string>();
    const patch = new Map<string, Partial<LiveActivityToken>>();
    let updated = 0, ended = 0;
    for (const device of list) {
      if (now - device.addedAt >= LIVE_TOKEN_MAX_AGE_MS) { drop.add(device.token); continue; }
      const contentState = incidentContentState(counts, device.since, device.english, event === 'end');
      const signature = `${event}:${counts.bad}/${counts.warn}/${counts.working}/${counts.total}`;
      if (event === 'update' && device.last === signature) continue;
      const payload = liveActivityPayload(event, contentState, Math.floor(now / 1000));
      const env = device.env || defaultApnsEnv();
      let result = await liveSender(device.token, payload, env).catch(() => ({ sent: false } as const));
      let usedEnv = env;
      if (!result.sent && 'wrongEnv' in result && result.wrongEnv) {
        usedEnv = env === 'sandbox' ? 'production' : 'sandbox';
        result = await liveSender(device.token, payload, usedEnv).catch(() => ({ sent: false } as const));
      }
      if (result.sent) {
        if (event === 'end') { ended += 1; drop.add(device.token); continue; }
        updated += 1;
        patch.set(device.token, { env: usedEnv, last: signature });
      } else if (('dead' in result && result.dead) || ('wrongEnv' in result && result.wrongEnv)) {
        drop.add(device.token); // dead, or neither environment knows this token
      } // else a timeout or 5xx: try again on the next run
    }
    if (drop.size || patch.size) {
      state.liveActivities = (state.liveActivities || [])
        .filter(t => !drop.has(t.token))
        .map(t => (patch.has(t.token) ? { ...t, ...patch.get(t.token) } : t));
      await save();
    }
    return { updated, ended };
  }

  return { load, publicKey, count, nativeCount, subscribe, unsubscribe, subscribeNative, unsubscribeNative, alerts, setAlerts, send, sendTest,
    registerLiveActivity, forgetLiveActivity, liveActivityCount, pushLiveActivities };
}
