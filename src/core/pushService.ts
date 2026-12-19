/**
 * Web Push to the owner's devices. Keys and subscriptions live in one Firestore document (or a local file in development);
 * the VAPID key pair is generated on first use, so nothing has to be configured by hand.
 */
import { createHash, randomBytes } from 'node:crypto';
import fs from 'node:fs';
import webpush from 'web-push';
import type { Firestore } from 'firebase-admin/firestore';
import type { AlertMemory, PushMessage } from './alerts.ts';
import { defaultApnsEnv, sendApns, sendApnsLiveActivity, sendApnsWithFallback, type ApnsEnv, type ApnsSender, type LiveActivitySender } from './apns.ts';
import type { ProgramRow } from './fleetStatus.ts';
import {
  incidentContentState, liveActivityEvent, liveActivityPayload, liveAlert, liveReading, observeIncident, outagesToday, soundAllowed, validDeviceKey,
  LIVE_DEVICE_MAX_IDLE_MS, LIVE_REFRESH_AFTER_MS, LIVE_TOKEN_MAX_AGE_MS, MAX_LIVE_DEVICES, MAX_LIVE_TOKENS,
  type LiveActivityToken, type LiveCalm, type LiveDevice, type LiveMemory, type LiveRow,
} from './liveActivity.ts';

export interface PushSubscriptionJson { endpoint: string; keys: { p256dh: string; auth: string } }
/** env: the APNs environment that last accepted this token (absent = the server default). */
interface NativeDevice { token: string; addedAt: number; env?: ApnsEnv; /** Sound choices of this phone (quiet hours, alert switch), the same ones its card follows. */ calm?: LiveCalm }
export interface SendResult { sent: number; removed: number }
/** Limit a send to one device (the welcome message goes only to the device that was just added). */
export interface SendTarget { nativeToken?: string; endpoint?: string }
interface Stored { vapid?: { publicKey: string; privateKey: string }; subscriptions: Array<PushSubscriptionJson & { addedAt: number }>; nativeTokens?: Array<NativeDevice>; alerts?: AlertMemory; liveActivities?: Array<LiveActivityToken>; liveDevices?: Array<LiveDevice>; liveMemory?: LiveMemory }

const MAX_SUBSCRIPTIONS = 10;
const SUBJECT = 'https://orbitq8.web.app';

export function validSubscription(value: unknown): value is PushSubscriptionJson {
  const sub = value as PushSubscriptionJson | null;
  return Boolean(sub && typeof sub.endpoint === 'string' && /^https:\/\/[^\s]{10,1000}$/.test(sub.endpoint) &&
    typeof sub.keys?.p256dh === 'string' && sub.keys.p256dh.length < 200 && typeof sub.keys?.auth === 'string' && sub.keys.auth.length < 100);
}

type WebPushSender = (sub: PushSubscriptionJson, payload: string, options: { TTL: number; urgency: 'high' | 'normal'; timeout: number }) => Promise<unknown>;

export function createPushService(options: { firestore: Firestore | null; snapshotPath: string; apns?: ApnsSender; webPush?: WebPushSender; liveActivity?: LiveActivitySender; androidLive?: (token: string, data: Record<string, string>) => Promise<{ sent: boolean; dead?: boolean }>; now?: () => number }) {
  const apnsSender: ApnsSender = options.apns || ((token, title, body, data, env, sound) => sendApns(token, title, body, data, env, sound));
  const liveSender: LiveActivitySender = options.liveActivity || sendApnsLiveActivity;
  const androidLiveSender = options.androidLive;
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
    // A new token for the same phone keeps that phone's sound choices.
    const inherited = devices.find(t => t.token === replaces)?.calm;
    state.nativeTokens = [current || { token, addedAt: Date.now(), ...(inherited ? { calm: inherited } : {}) }, ...others].slice(0, MAX_SUBSCRIPTIONS);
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
          // Quiet hours and the alert switch take only the sound: the banner still arrives.
          const result = await sendApnsWithFallback(apnsSender, device.token, env, message.title, message.body, { kind: String(message.kind || ''), url: String(message.url || '/'), tag: String(message.tag || '') }, soundAllowed(device.calm, clock()));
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

  // ── Live Activity («برنامج متوقف» on the iPhone Lock Screen): card tokens, and the devices that may start one remotely ──

  const keyHash = (key: string) => createHash('sha256').update(key).digest('hex');
  /** A key unused for 90 days is no key. */
  const findDevice = (key: unknown) => (validDeviceKey(key)
    ? (state.liveDevices || []).find(d => d.hash === keyHash(key) && clock() - d.usedAt < LIVE_DEVICE_MAX_IDLE_MS) : undefined);

  /** A signed-in iPhone gets a key of its own: it covers its Live Activity only (register, start, check, forget), never the data. */
  async function createLiveDevice(): Promise<string> {
    const key = randomBytes(32).toString('hex');
    const now = clock();
    const kept = (state.liveDevices || []).filter(d => now - d.usedAt < LIVE_DEVICE_MAX_IDLE_MS).sort((a, b) => b.usedAt - a.usedAt);
    state.liveDevices = [{ hash: keyHash(key), addedAt: now, usedAt: now }, ...kept].slice(0, MAX_LIVE_DEVICES);
    await save();
    return key;
  }
  const knowsDevice = (key: unknown) => Boolean(findDevice(key));
  const knowsDeviceHash = (hash: string) => (state.liveDevices || []).some(d => d.hash === hash && clock() - d.usedAt < LIVE_DEVICE_MAX_IDLE_MS);
  /** An authenticated live call: the key stays alive while it is used (written at most once an hour). */
  async function useDevice(key: unknown): Promise<boolean> {
    const device = findDevice(key);
    if (!device) return false;
    if (clock() - device.usedAt >= 60 * 60_000) { device.usedAt = clock(); await save(); }
    return true;
  }

  /** Sign-out on the phone: its key, its start token and its cards are forgotten. */
  async function revokeLiveDevice(key: unknown): Promise<void> {
    const device = findDevice(key);
    if (!device) return;
    state.liveDevices = state.liveDevices!.filter(d => d.hash !== device.hash);
    state.liveActivities = (state.liveActivities || []).filter(t => t.device !== device.hash);
    await save();
  }

  /** The push-to-start token (iOS 17.2+), so a card can appear while the app is closed. False: the key is unknown. */
  async function setStartToken(key: unknown, token: string, english: boolean, names: boolean, calm?: LiveCalm): Promise<boolean> {
    const device = findDevice(key);
    if (!device) return false;
    // A token belongs to one record: an older key of the same phone gives it up.
    for (const d of state.liveDevices!) if (d !== device && d.startToken === token) delete d.startToken;
    if (device.startToken !== token) delete device.env;
    Object.assign(device, { startToken: token, english, names, usedAt: clock() });
    if (calm) device.calm = calmOrNone(calm);
    await save();
    return true;
  }

  /** A Firebase registration is bound to the already authenticated device key, never to an arbitrary account id. */
  async function setAndroidToken(key: unknown, token: unknown, english: boolean): Promise<boolean> {
    const device = findDevice(key);
    if (!device || typeof token !== 'string' || !/^[A-Za-z0-9_:\-]{30,400}$/.test(token)) return false;
    for (const other of state.liveDevices || []) if (other !== device && other.androidToken === token) delete other.androidToken;
    if (device.androidToken !== token) {
      delete device.androidLast;
      delete device.androidSince;
      delete device.androidSentAt;
    }
    device.androidToken = token;
    device.english = english;
    device.usedAt = clock();
    await save();
    return true;
  }

  /** An empty choice is no choice (the field is dropped, so the sound is allowed again). */
  /** The same choices for the ordinary notification of the same phone, found by its APNs token. False: the token is not known. */
  async function setNativeCalm(token: unknown, calm: LiveCalm): Promise<boolean> {
    const device = (state.nativeTokens || []).find(t => t.token === token);
    if (!device) return false;
    const next = calmOrNone(calm);
    if (JSON.stringify(next) !== JSON.stringify(device.calm)) {
      if (next) device.calm = next; else delete device.calm;
      await save();
    }
    return true;
  }

  const calmOrNone = (calm: LiveCalm): LiveCalm | undefined => (calm.quiet || calm.alerts === false ? calm : undefined);

  /** The person changed quiet hours or the alert switch on the phone: the next push honours it. False: the key is unknown. */
  async function setLiveCalm(key: unknown, calm: LiveCalm): Promise<boolean> {
    const device = findDevice(key);
    if (!device) return false;
    const next = calmOrNone(calm);
    if (JSON.stringify(next) !== JSON.stringify(device.calm)) {
      if (next) device.calm = next; else delete device.calm;
      await save();
    }
    return true;
  }
  async function removeStartToken(token: string): Promise<void> {
    let changed = false;
    for (const d of state.liveDevices || []) if (d.startToken === token) { delete d.startToken; changed = true; }
    if (changed) await save();
  }

  /** The app started a card (or iOS rotated its token). since: when the incident was first seen (ms). Idempotent. */
  async function registerLiveActivity(token: string, since: number, english: boolean, from: { key?: unknown; names?: boolean; calm?: LiveCalm } = {}): Promise<void> {
    const now = clock();
    const device = findDevice(from.key);
    const known = (state.liveActivities || []).find(t => t.token === token);
    // One card per device: a new one replaces the one before it.
    const list = (state.liveActivities || []).filter(t => t.token !== token && now - t.addedAt < LIVE_TOKEN_MAX_AGE_MS && !(device && t.device === device.hash));
    const safeSince = Number.isFinite(since) && since > 0 && since <= now + 60_000 ? since : now;
    state.liveActivities = [{ ...known, token, since: known?.since ?? safeSince, english, addedAt: known?.addedAt ?? now,
      ...(device ? { device: device.hash, names: from.names !== false } : {}) }, ...list].slice(0, MAX_LIVE_TOKENS);
    if (device) {
      device.usedAt = now;
      if (from.calm) device.calm = calmOrNone(from.calm);
      if (state.liveMemory?.incident) device.startedFor = state.liveMemory.incident.since;
    }
    await save();
  }

  /** The app ended its card itself (recovered, hidden, a quiet Focus, sign-out): nothing more is sent to it. */
  async function forgetLiveActivity(token: string): Promise<void> {
    const before = state.liveActivities?.length || 0;
    state.liveActivities = (state.liveActivities || []).filter(t => t.token !== token);
    if (state.liveActivities.length !== before) await save();
  }

  const liveActivityCount = () => state.liveActivities?.length || 0;
  /** A card is up for an open incident: worth a wake-up before it goes stale. */
  const needsHeartbeat = () => Boolean(state.liveMemory?.incident) && (liveActivityCount() > 0 || (Boolean(androidLiveSender) && (state.liveDevices || []).some(d => Boolean(d.androidToken))));
  const downNow = () => state.liveMemory?.incident?.down || [];

  /** One send, trying the other APNs environment when this one does not know the token. */
  async function liveSend(token: string, env: ApnsEnv, payload: string, priority: 5 | 10) {
    let result = await liveSender(token, payload, env, priority).catch(() => ({ sent: false } as const));
    let used = env;
    if (!result.sent && 'wrongEnv' in result && result.wrongEnv) {
      used = env === 'sandbox' ? 'production' : 'sandbox';
      result = await liveSender(token, payload, used, priority).catch(() => ({ sent: false } as const));
    }
    const dead = !result.sent && (('dead' in result && Boolean(result.dead)) || ('wrongEnv' in result && Boolean(result.wrongEnv)));
    return { sent: result.sent, dead, env: used };
  }

  /** sounded: this run already sent an ordinary alert, so the card's own alert stays silent. checked: the sites were just visited. */
  interface LivePushOptions { sounded?: boolean; heartbeat?: boolean; checked?: boolean }

  async function pushLive(rows: LiveRow[], options: LivePushOptions): Promise<{ updated: number; ended: number; started: number }> {
    const now = clock();
    const reading = liveReading(rows);
    const memory = observeIncident(state.liveMemory, reading.down, now);
    const memoryChanged = JSON.stringify(memory) !== JSON.stringify(state.liveMemory);
    state.liveMemory = memory;
    const event = liveActivityEvent(reading);
    const today = outagesToday(memory.outages, now);
    const sound = !(options.sounded && nativeCount() > 0);
    const seconds = Math.floor(now / 1000);
    const checked = options.checked ? now : undefined;
    // Outcomes per token; applied at the end to the CURRENT list, so a token registered or forgotten while the sends
    // were awaited is neither lost nor brought back.
    const drop = new Set<string>();
    const patch = new Map<string, Partial<LiveActivityToken>>();
    let updated = 0, ended = 0, started = 0, devicesChanged = false;
    for (const card of state.liveActivities || []) {
      if (now - card.addedAt >= LIVE_TOKEN_MAX_AGE_MS) { drop.add(card.token); continue; }
      const device = card.device ? (state.liveDevices || []).find(d => d.hash === card.device) : undefined;
      if (device && memory.incident && device.startedFor !== memory.incident.since) { device.startedFor = memory.incident.since; devicesChanged = true; }
      const name = card.names === false ? undefined : reading.name;
      const signature = `${event}:${reading.bad}/${reading.warn}/${reading.working}/${reading.total}/${today}/${name || ''}`;
      const changed = card.last !== signature;
      const refresh = options.heartbeat && now - (card.sentAt || card.addedAt) >= LIVE_REFRESH_AFTER_MS;
      if (event === 'update' && !changed && !refresh && !options.checked) continue;
      const newlyDown = card.lastBad !== undefined && reading.bad > card.lastBad;
      const important = event === 'end' || options.checked === true || (card.lastBad !== undefined && reading.bad !== card.lastBad);
      // The person's own choices: quiet hours take the sound away (the words still light the card); a switched-off alert
      // sends no alert at all (the card still updates).
      const calm = device?.calm;
      const cardSound = sound && soundAllowed(calm, now);
      const alert = calm?.alerts === false ? undefined
        : event === 'end' ? liveAlert('recovered', 0, card.english, cardSound, reading.warn)
          : newlyDown ? liveAlert('down', reading.bad, card.english, cardSound, 0, card.names === false ? undefined : reading.names) : undefined;
      const contentState = incidentContentState({ counts: reading, since: card.since, english: card.english, recovered: event === 'end', today, name, checked, now });
      const result = await liveSend(card.token, card.env || defaultApnsEnv(), liveActivityPayload(event, contentState, seconds, alert), important ? 10 : 5);
      if (result.sent) {
        if (event === 'end') { ended += 1; drop.add(card.token); continue; }
        updated += 1;
        patch.set(card.token, { env: result.env, last: signature, lastBad: reading.bad, sentAt: now });
      } else if (result.dead) drop.add(card.token);
      // else a timeout or 5xx: try again on the next run
    }
    if (drop.size || patch.size) {
      state.liveActivities = (state.liveActivities || [])
        .filter(t => !drop.has(t.token))
        .map(t => (patch.has(t.token) ? { ...t, ...patch.get(t.token) } : t));
    }
    // Push-to-start: once per device and incident, only where no card of this device is already followed.
    const incident = memory.incident;
    if (incident) {
      for (const device of [...(state.liveDevices || [])]) {
        const token = device.startToken;
        if (!token || device.startedFor === incident.since) continue;
        if ((state.liveActivities || []).some(t => t.device === device.hash)) continue;
        const before = device.startedFor;
        device.startedFor = incident.since; // claimed before the send, so a run that overlaps cannot start a second card
        devicesChanged = true;
        const english = device.english === true;
        const name = device.names === false ? undefined : reading.name;
        const contentState = incidentContentState({ counts: reading, since: incident.since, english, recovered: false, today, name, checked, now });
        const result = await liveSend(token, device.env || defaultApnsEnv(), liveActivityPayload('start', contentState, seconds, liveAlert('down', reading.bad, english, sound && soundAllowed(device.calm, now), 0, device.names === false ? undefined : reading.names)), 10);
        if (result.sent) { started += 1; device.env = result.env; }
        else {
          device.startedFor = before;
          if (result.dead) delete device.startToken;
        }
      }
    }
    // Data-only Android wake-up. The phone renders the real counts immediately, then can re-read the signed state.
    // No title, program name, route, person or arbitrary text travels in the payload.
    if (androidLiveSender) for (const device of state.liveDevices || []) {
      if (!device.androidToken) continue;
      const since = incident?.since ?? device.androidSince;
      if (!since) continue;
      const signature = incident ? `${since}:${reading.bad}/${reading.warn}/${reading.working}/${reading.total}/${today}` : '';
      const refresh = options.heartbeat && now - (device.androidSentAt || 0) >= LIVE_REFRESH_AFTER_MS;
      if (incident && signature === device.androidLast && !refresh && !options.checked) continue;
      const action = !incident ? 'end' : device.androidSince === since ? 'update' : 'start';
      const data: Record<string, string> = {
        liveVersion: '1', liveAction: action, liveKind: 'incident', liveKey: String(since),
        liveAsOf: String(now), liveBad: String(reading.bad), liveWarn: String(reading.warn),
        liveWorking: String(reading.working), liveTotal: String(reading.total), liveToday: String(today),
      };
      try {
        const result = await androidLiveSender(device.androidToken, data);
        if (result.dead) { delete device.androidToken; delete device.androidLast; delete device.androidSince; devicesChanged = true; }
        else if (result.sent) {
          device.androidLast = signature;
          device.androidSince = incident?.since;
          device.androidSentAt = now;
          devicesChanged = true;
        }
      } catch { /* Retried on the next watch or heartbeat. */ }
    }
    if (drop.size || patch.size || devicesChanged || memoryChanged) await save();
    return { updated, ended, started };
  }

  /**
   * After a watch run (or a heartbeat): bring every running card up to date, end it once nothing is down, and start one on the
   * devices that have none. Runs inside the request that asked for it. One run at a time.
   */
  let liveQueue: Promise<unknown> = Promise.resolve();
  function pushLiveActivities(rows: LiveRow[], options: LivePushOptions = {}) {
    const run = liveQueue.catch(() => undefined).then(() => pushLive(rows, options));
    liveQueue = run;
    return run;
  }

  /** The counts as of the last run, for Android's ongoing notification. */
  function liveStatus(rows: LiveRow[]) {
    const now = clock();
    const { down: _down, name: _name, names: _names, ...counts } = liveReading(rows);
    return { ...counts, since: state.liveMemory?.incident?.since ?? null, today: outagesToday(state.liveMemory?.outages || [], now) };
  }

  return { load, publicKey, count, nativeCount, subscribe, unsubscribe, subscribeNative, unsubscribeNative, alerts, setAlerts, send, sendTest,
    registerLiveActivity, forgetLiveActivity, liveActivityCount, pushLiveActivities,
    createLiveDevice, knowsDevice, knowsDeviceHash, useDevice, revokeLiveDevice, setStartToken, setAndroidToken, setLiveCalm, setNativeCalm, removeStartToken, needsHeartbeat, downNow, liveStatus };
}
