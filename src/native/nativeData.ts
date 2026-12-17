/**
 * جسر بيانات الصفحة إلى الشاشات الأصلية في تطبيق Apple (apple/ios/App/App/Screens).
 *
 * أوربت مركز قيادة لتطبيقات المالك: حالة كل برنامج وجملتها وعناوين الملخص ونصوص النسخ كلها تُحسب هنا، في الصفحة،
 * بالدوال نفسها التي يستعملها الموقع (`buildRows` و`summarize` و`buildCopyText`). فلا تُنسخ هذه المنطقية إلى Swift
 * فتتباعد النصوص، ولا يخرج رمز الجلسة (`Authorization: Bearer`) ولا الكوكي ولا ترويسة العرض التجريبي من الصفحة:
 *   · لقطة قراءة (`window.__nativeData` + الحدث `native-data`) تحوي ما يراه المشغّل نفسه فقط؛ لا شيء للمقفل ولا لجلسة منتهية،
 *   · قراءات الخادم الخالصة (الشعارات، تقرير الأسبوع، شرح مشكلة) من `window.__nativeRequest` — fetch داخل الصفحة بترويساتها،
 *   · وكل فعل يغيّر حالة الصفحة (فحص، إضافة، إزالة، تنبيهات، مظهر، خروج) من `window.__nativeDataActions` بقائمة مغلقة.
 * في المتصفح وفي أندرويد لا يقرأ شيئًا من هذا أحد (لا يُسجَّل شيء خارج غلاف Apple). لا أسعار ولا باقات (App Store 3.1.1).
 */
import type { ProgramRow, Summary } from '../core/fleetStatus.ts';
import { displayName } from '../core/displayName.ts';
import { plainStatus } from '../core/plainError.ts';

export type NativeTone = 'bad' | 'warn' | 'ok' | 'local';

export type NativeRowData = {
  id: string;
  /** اسم البرنامج كما يعرضه الموقع (لا يُترجم). */
  name: string;
  tone: NativeTone;
  /** جملة الحالة الواحدة. */
  text: string;
  /** The raw technical line, only when `text` had to be shortened for a person. */
  detail: string | null;
  needsCopy: boolean;
  early: boolean;
  incidents: number;
};

export type NativeData = {
  v: 1;
  /** مفتاح الكاش الأصلي: «operator» للمالك أو «demo» للعرض التجريبي المعزول؛ null = لا أحد. */
  account: string | null;
  authenticated: boolean;
  demo: boolean;
  /** دور الحساب كما تعرفه الصفحة (للعرض فقط؛ الخادم هو الفيصل): المشغّل الوحيد، أو null للتجريبي. */
  role: 'operator' | null;
  locale: string;
  /** أول قراءة ناجحة لـ/api/state وصلت (قبلها لا صفوف ولا خطأ). */
  loaded: boolean;
  /** سبب تعذر آخر قراءة للحالة، إن تعذرت. */
  stateError: 'offline' | 'server' | null;
  stateErrorStatus: number | null;
  rows: NativeRowData[];
  summary: { bad: number; warn: number; tone: 'bad' | 'warn' | 'ok'; headline: string; buttonLabel: string | null; reason: string | null };
  /** أحدث فحص GitHub ناجح (ms)؛ العرض الزمني النسبي يحسبه الأصلي. */
  lastCheckAt: number | null;
  watch: { stale: boolean; minutes: number } | null;
  token: { tone: 'bad' | 'warn'; text: string } | null;
  tokenMissing: boolean;
  online: boolean;
  syncing: boolean;
  banner: string | null;
  /** البرامج التي أضافها المالك (يمكن إزالتها). */
  mine: { id: string; name: string }[];
  /** حالة التنبيهات على هذا الجهاز؛ null في التجريبي (لا تنبيهات هناك). */
  push: { state: string; devices: number } | null;
  themePref: 'auto' | 'light' | 'dark';
  /** البصمة وتقرير الأسبوع لا يراهما التجريبي. */
  canPasskeys: boolean;
  canWeekly: boolean;
};

export type NativeDataInput = {
  demo: boolean;
  locale?: string | null;
  loaded: boolean;
  stateError?: 'offline' | 'server' | null;
  stateErrorStatus?: number | null;
  rows: ProgramRow[];
  summary: Summary;
  lastCheckAt: number | null;
  watch: { stale: boolean; minutes: number } | null;
  token: { tone: 'bad' | 'warn'; text: string } | null;
  tokenMissing: boolean;
  online: boolean;
  syncing: boolean;
  banner: string | null;
  mine: { id: string; name: string }[];
  push: { state: string; devices: number } | null;
  themePref: string;
};

const cut = (s: unknown, n: number) => String(s ?? '').slice(0, n);

export function buildNativeData(input: NativeDataInput): NativeData {
  const pref = input.themePref === 'light' || input.themePref === 'dark' ? input.themePref : 'auto';
  return {
    v: 1,
    account: input.demo ? 'demo' : 'operator',
    authenticated: true,
    demo: input.demo,
    role: input.demo ? null : 'operator',
    locale: cut(input.locale || 'ar', 8),
    loaded: input.loaded,
    stateError: input.stateError ?? null,
    stateErrorStatus: input.stateErrorStatus ?? null,
    rows: input.rows.map(r => ({
      id: cut(r.platform.id, 80),
      name: cut(displayName(r.platform), 120),
      tone: r.tone,
      text: cut(plainStatus(r.text).plain, 400),
      detail: plainStatus(r.text).detail ? cut(r.text, 1200) : null,
      needsCopy: r.needsCopy,
      early: !!r.early,
      incidents: r.incidents.length,
    })),
    summary: {
      bad: input.summary.bad, warn: input.summary.warn, tone: input.summary.tone,
      headline: cut(input.summary.headline, 200), buttonLabel: input.summary.buttonLabel, reason: input.summary.reason ? cut(plainStatus(input.summary.reason).plain, 400) : null,
    },
    lastCheckAt: input.lastCheckAt,
    watch: input.watch,
    token: input.token ? { tone: input.token.tone, text: cut(input.token.text, 400) } : null,
    tokenMissing: input.tokenMissing,
    online: input.online,
    syncing: input.syncing,
    banner: input.banner ? cut(input.banner, 300) : null,
    mine: input.mine.map(m => ({ id: cut(m.id, 80), name: cut(m.name, 120) })).slice(0, 50),
    push: input.demo ? null : input.push,
    themePref: pref,
    canPasskeys: !input.demo,
    canWeekly: !input.demo,
  };
}

/** لا حساب مفتوح (دخول، انتهاء جلسة): لا يبقى شيء من صاحبه عند الغلاف. */
export const SIGNED_OUT_GATE = { v: 1, gate: 'out' } as const;

export type NativeGate = typeof SIGNED_OUT_GATE & { checked?: boolean };

export function publishNativeData(data: NativeData | NativeGate | null) {
  if (typeof window === 'undefined') return;
  (window as unknown as { __nativeData: unknown }).__nativeData = data;
  try { window.dispatchEvent(new Event('native-data')); } catch { /* */ }
  // The Mac shell validates the frame origin before accepting this snapshot.
  try {
    const w = window as unknown as { webkit?: { messageHandlers?: { orbitDesktop?: { postMessage: (value: unknown) => void } } } };
    w.webkit?.messageHandlers?.orbitDesktop?.postMessage(data);
  } catch { /* The page also runs without a native shell. */ }
}

/** مغادرة الصفحة أو الخروج: لا يبقى شيء منها عند الغلاف. */
/**
 * `checked: false` = الصفحة لم تسأل الخادم بعد عن الجلسة (`/api/auth/session`)، فلا يُعرض «سجّل الدخول» لمن هو داخل فعلًا.
 * من لا يعرف الحقل (iOS) يقرأ البوابة كما كانت.
 */
export function buildNativeGate(checked = true): NativeGate { return { ...SIGNED_OUT_GATE, checked }; }

export function clearNativeData(checked = true) { publishNativeData(buildNativeGate(checked)); }

// ───────────── القراءات الخالصة: قائمة مغلقة ─────────────

const ID = '[A-Za-z0-9_.:-]{1,80}';
const ALLOWED: Record<string, RegExp[]> = {
  GET: [/^\/api\/logos$/, /^\/api\/weekly-report$/],
  POST: [/^\/api\/explain$/, /^\/api\/push\/live-activity$/, /^\/api\/push\/live-activity-end$/, /^\/api\/push\/live-device$/, /^\/api\/widget\/enroll$/],
};

/** هل يحقّ لشاشة أصلية أن تطلب هذا؟ (مسار نسبي إلى /api فقط، بلا مضيف ولا مسارات التفافية، والاستعلام لا يغيّر المسار.) */
export function isNativeApiRequest(method: string, path: string): boolean {
  if (typeof path !== 'string' || !path.startsWith('/api/')) return false;
  const bare = path.split('?')[0];
  if (bare.includes('..') || bare.includes('//') || bare.includes('\\')) return false;
  const rules = ALLOWED[String(method || '').toUpperCase()];
  return !!rules && rules.some(r => r.test(bare));
}

export type NativeRequestInput = { method: string; path: string; body?: string | null; headers?: Record<string, string>; timeoutMs?: number };
export type NativeRequestResult = { status: number; type: string; text: string };

const jsonResult = (status: number, value: unknown): NativeRequestResult => ({ status, type: 'application/json', text: JSON.stringify(value) });

/** يسجّل منفّذ القراءات الأصلية؛ `perform` تضيف ترويسات الجلسة والعرض التجريبي كما يفعل الموقع. */
export function registerNativeRequest(perform: (input: NativeRequestInput) => Promise<NativeRequestResult>) {
  if (typeof window === 'undefined') return () => {};
  const fn = async (input: NativeRequestInput): Promise<NativeRequestResult> => {
    if (!input || !isNativeApiRequest(input.method, input.path)) return jsonResult(403, { error: 'NATIVE_REQUEST_NOT_ALLOWED', code: 'NATIVE_REQUEST_NOT_ALLOWED' });
    try { return await perform(input); }
    catch (e) { return jsonResult(500, { error: cut((e as Error)?.message || 'NATIVE_REQUEST_FAILED', 200), code: 'NATIVE_REQUEST_FAILED' }); }
  };
  (window as unknown as { __nativeRequest?: unknown }).__nativeRequest = fn;
  return () => { if ((window as unknown as { __nativeRequest?: unknown }).__nativeRequest === fn) delete (window as unknown as { __nativeRequest?: unknown }).__nativeRequest; };
}

// ───────────── الأفعال: قائمة مغلقة ─────────────

export const NATIVE_ACTIONS = ['refresh', 'add', 'remove', 'copy', 'push', 'pushTest', 'logout', 'theme', 'passkeys'] as const;
export type NativeAction = (typeof NATIVE_ACTIONS)[number];
export type NativeActionResult = { ok: boolean; code?: string; message?: string; text?: string };

export const isNativeAction = (name: unknown): name is NativeAction => typeof name === 'string' && (NATIVE_ACTIONS as readonly string[]).includes(name);

/** معرّف برنامج صالح للنسخ/الإزالة، أو 'all' للنسخ. */
export const isNativeProgramId = (value: unknown): value is string => typeof value === 'string' && new RegExp(`^${ID}$`).test(value);

export function registerNativeActions(perform: (name: NativeAction, arg: unknown) => Promise<NativeActionResult>) {
  if (typeof window === 'undefined') return () => {};
  const fn = async (name: unknown, arg: unknown): Promise<NativeActionResult> => {
    if (!isNativeAction(name)) return { ok: false, code: 'not-allowed' };
    try { return await perform(name, arg); }
    catch (e) { return { ok: false, code: 'failed', message: /[؀-ۿ]/.test(String((e as Error)?.message)) ? cut((e as Error).message, 200) : undefined }; }
  };
  (window as unknown as { __nativeDataActions?: unknown }).__nativeDataActions = fn;
  return () => { if ((window as unknown as { __nativeDataActions?: unknown }).__nativeDataActions === fn) delete (window as unknown as { __nativeDataActions?: unknown }).__nativeDataActions; };
}
