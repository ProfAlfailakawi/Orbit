/**
 * @license
 * SPDX-License-Identifier: Apache-2.0
 */

import React, { useEffect, useMemo, useRef, useState } from 'react';
import { apiFetch, clearOrbitSessionToken, setOrbitSessionToken } from './core/api';
import { forgetDemoId, readDemoId, rememberDemoId } from './core/demoTransport';
import { looksLikeReviewDemoCode } from './shared/review-demo-entry';
import { SERVER_BACK_EVENT } from './core/updatingNotice';
import type { IncidentCaseFile, PlatformLifecycleState, PlatformRecord, RadarEvent } from './core/types';
import { buildCopyText, buildRows, lastCheckLabel, lastVerifiedAt, minutesPhrase, sharedLinkReason, summarize, watchHealth } from './core/fleetStatus';
import { tokenNotice } from './core/expiry';
import { Dashboard, type Explanation, type Logos } from './components/Dashboard';
import { Icon, Mark } from './components/Mark';
import { pushBlockedMessage, pushInstallMessage } from './lib/native';
import PasskeyEntry, { rearmPasskeyAuto } from './components/PasskeyEntry';
import PasskeyPanel from './components/PasskeyPanel';
import { publishNativeNav } from './native/nativeNav';
import { buildNativeData, clearNativeData, isNativeProgramId, publishNativeData, registerNativeActions, registerNativeRequest, type NativeAction, type NativeActionResult } from './native/nativeData';
import { publishesNativeData } from './lib/native';
import { autoRegisterNativePush, disablePush, enablePush, readPushDevices, readPushState, sendTestPush, type PushState } from './core/pushClient';
import { devicesPhrase } from './lib/devicesPhrase';
import { displayName } from './core/displayName';
import { plainFailure, type Plain } from './core/plainError';
import { ErrorDetails } from './components/ErrorDetails';
import { readThemePref, setThemePref, watchTheme, type ThemePref } from './lib/theme';
import { ThemeMenu, ThemeSegmented } from './components/ThemeControl';
import { withHaptics } from './lib/nativeHaptics';
import { DuoAccountSheet, DuoStandBoard, pageBarIsReplaced } from './components/DuoViews';

const ORBIT_BUILD_ID = import.meta.env.VITE_ORBIT_BUILD_ID || 'development';

function useOnline() {
  const [online, setOnline] = useState(() => typeof navigator === 'undefined' || navigator.onLine);
  useEffect(() => {
    const update = () => setOnline(navigator.onLine);
    window.addEventListener('online', update);
    window.addEventListener('offline', update);
    return () => { window.removeEventListener('online', update); window.removeEventListener('offline', update); };
  }, []);
  return online;
}

/** Decorative planets for the sign-in scene: kinds of checks Orbit runs, not anyone's programs or results. */
const LOGIN_PLANETS = [
  { r: 50, a: -90, label: 'الموقع · يستجيب' }, { r: 34, a: 200, label: 'سرعة الظهور', warn: true }, { r: 20, a: -20, label: 'GitHub' },
  { r: 34, a: -130, label: 'Actions' }, { r: 50, a: 40, label: 'شهادة HTTPS', warn: true }, { r: 20, a: 130, label: 'الحساس' },
  { r: 50, a: 15, label: 'النطاق' }, { r: 50, a: 150, label: 'سجلات الخادم' },
];

const ORBIT_NATIVE_ITEMS = [
  { id: 'orbit', label: 'المدار', symbol: 'circle.circle', tab: true },
  { id: 'roster', label: 'برامجك', symbol: 'square.stack.3d.up', tab: true },
  { id: 'account', label: 'الحساب', symbol: 'person.crop.circle', tab: true },
];

function OrbitApp() {
  const online = useOnline();
  const [isLocked, setIsLocked] = useState(true);
  // Until the first session answer arrives we do not know whether to show the sign-in form, so a signed-in operator never sees it flash.
  const [sessionChecked, setSessionChecked] = useState(false);
  // The server never answered about the session (offline, 5xx): the shell must not treat that as signing out.
  const sessionFailed = useRef(false);
  const [passkeyInput, setPasskeyInput] = useState('');
  const [authError, setAuthError] = useState<Plain | null>(null);
  const [platforms, setPlatforms] = useState<PlatformRecord[]>([]);
  const [events, setEvents] = useState<RadarEvent[]>([]);
  const [incidents, setIncidents] = useState<IncidentCaseFile[]>([]);
  const [githubTokenConfigured, setGithubTokenConfigured] = useState<boolean | undefined>(undefined);
  const [tokenExpiresAt, setTokenExpiresAt] = useState<string | null>(null);
  const [syncBanner, setSyncBanner] = useState<string | null>(null);
  const [isSyncing, setIsSyncing] = useState(false);
  // What the last read of /api/state said, so the native screens never guess the reason (no connection ≠ the server refused).
  const [stateLoaded, setStateLoaded] = useState(false);
  const [stateError, setStateError] = useState<{ kind: 'offline' | 'server'; status: number | null } | null>(null);
  const [logos, setLogos] = useState<Logos>({});
  const [isDemo, setIsDemo] = useState(() => Boolean(readDemoId()));
  const [pushState, setPushState] = useState<PushState>('unsupported');
  const [passkeyPanelOpen, setPasskeyPanelOpen] = useState(false);
  const [pushDevices, setPushDevices] = useState(0);
  const [bellOpen, setBellOpen] = useState(false);
  const [testingPush, setTestingPush] = useState(false);
  const [themePref, setThemePrefState] = useState<ThemePref>(() => (typeof window === 'undefined' ? 'auto' : readThemePref()));
  const chooseTheme = (pref: ThemePref) => { setThemePref(pref); setThemePrefState(pref); };
  useEffect(() => watchTheme(setThemePrefState), []);
  const bellRef = useRef<HTMLDivElement>(null);
  // iPhone Duo inside the Apple shell: «الحساب» is a sheet, and closing it gives the tab back to where the person was.
  const [accountOpen, setAccountOpen] = useState(false);
  const beforeAccountRef = useRef('orbit');
  const activeNavRef = useRef('orbit');
  const autoSyncedRef = useRef(false);
  const logosAskedRef = useRef(false);
  const bannerTimer = useRef<number | undefined>(undefined);

  const showBanner = (message: string) => {
    setSyncBanner(message);
    window.clearTimeout(bannerTimer.current);
    bannerTimer.current = window.setTimeout(() => setSyncBanner(null), 8000);
  };

  // Keep already-open tabs current after a production deployment. Compare the page's
  // baked build id with a no-cache server beacon; defer navigation while a dialog,
  // form field, or busy task is in progress.
  useEffect(() => {
    if (!import.meta.env.PROD || !ORBIT_BUILD_ID || ORBIT_BUILD_ID === 'development') return;

    let stopped = false;
    const retryKey = 'orbit.release.reload-attempt';
    const isBusy = () => {
      if (document.querySelector('dialog[open],[role="dialog"],[aria-busy="true"]')) return true;
      const active = document.activeElement;
      return active instanceof HTMLElement && active.matches(
        'input:not([type="button"]):not([type="submit"]):not([type="checkbox"]):not([type="radio"]),textarea,select,[contenteditable="true"]',
      );
    };

    const checkRelease = async () => {
      if (stopped || document.visibilityState === 'hidden') return;
      try {
        const response = await fetch('/api/version', { cache: 'no-store', credentials: 'same-origin' });
        if (!response.ok) return;
        const release = await response.json() as { build?: string };
        if (!release.build || release.build === ORBIT_BUILD_ID) {
          window.sessionStorage.removeItem(retryKey);
          return;
        }
        if (isBusy()) return;

        // Backend and Hosting deploy separately. A short cooldown prevents a
        // reload loop if a tab sees the new API just before the new UI lands.
        const previous = window.sessionStorage.getItem(retryKey) || '';
        const [previousBuild, previousAt] = previous.split('|');
        if (previousBuild === release.build && Date.now() - Number(previousAt) < 60_000) return;
        window.sessionStorage.setItem(retryKey, `${release.build}|${Date.now()}`);
        window.location.reload();
      } catch {
        // Offline or temporarily unavailable: the next visibility/interval check retries.
      }
    };

    const onVisible = () => { if (document.visibilityState === 'visible') void checkRelease(); };
    // The server came back from a deploy: this tab may now be the old build.
    const onServerBack = () => { void checkRelease(); };
    const interval = window.setInterval(() => { void checkRelease(); }, 120_000);
    window.addEventListener(SERVER_BACK_EVENT, onServerBack);
    window.addEventListener('pageshow', onVisible);
    document.addEventListener('visibilitychange', onVisible);
    void checkRelease();
    return () => {
      stopped = true;
      window.clearInterval(interval);
      window.removeEventListener(SERVER_BACK_EVENT, onServerBack);
      window.removeEventListener('pageshow', onVisible);
      document.removeEventListener('visibilitychange', onVisible);
    };
  }, []);

  const fetchServerState = async () => {
    let res: Response;
    try {
      res = await apiFetch('/api/state');
    } catch {
      // Offline: keep the last state on screen.
      setStateError({ kind: 'offline', status: null });
      return;
    }
    if (!res.ok) { setStateError({ kind: 'server', status: res.status }); return; }
    try {
      const data = await res.json();
      setPlatforms(data.platforms);
      setEvents(data.events);
      setIncidents(data.incidents);
      if (typeof data.hasGithubTokenConfigured === 'boolean') setGithubTokenConfigured(data.hasGithubTokenConfigured);
      setTokenExpiresAt(typeof data.githubTokenExpiresAt === 'string' ? data.githubTokenExpiresAt : null);
      setStateLoaded(true);
      setStateError(null);
      return data as { platforms: PlatformRecord[] };
    } catch {
      setStateError({ kind: 'server', status: res.status });
    }
  };

  const loadLogos = async () => {
    try {
      const res = await apiFetch('/api/logos');
      if (res.ok) setLogos((await res.json()).logos || {});
    } catch { /* monograms stand in */ }
  };

  // Asks the server to find logos for programs that have none (or an old one), then shows whatever it has.
  const refreshLogos = async (id?: string) => {
    try {
      // The server handles a few programs per request; ask again until none are waiting.
      for (let round = 0; round < 5; round += 1) {
        const res = await apiFetch('/api/logos/refresh', {
          method: 'POST',
          headers: { 'Content-Type': 'application/json' },
          body: JSON.stringify(id ? { id, force: true } : {}),
        });
        if (!res.ok) return;
        const data = await res.json();
        setLogos(data.logos || {});
        if (id || !data.remaining) return;
      }
    } catch { /* monograms stand in */ }
  };

  // Real website of each program, found from its repository (the server does a few per request).
  const refreshSites = async (id?: string) => {
    try {
      for (let round = 0; round < 5; round += 1) {
        const res = await apiFetch('/api/sites/refresh', {
          method: 'POST',
          headers: { 'Content-Type': 'application/json' },
          body: JSON.stringify(id ? { id, force: true } : {}),
        });
        if (!res.ok) return;
        const data = await res.json();
        if (id || !data.remaining) return;
      }
    } catch { /* the next visit retries */ }
  };

  // Visit every site now (page + app files) and show the result.
  const runWatch = async () => {
    try {
      const res = await apiFetch('/api/watch/run', { method: 'POST' });
      if (res.ok) await fetchServerState();
    } catch { /* the scheduled watch covers it */ }
  };

  /** «تحديث»: read GitHub, then visit every site, so one press refreshes everything the schedule would. */
  const handleSync = async ({ visitSites = true }: { visitSites?: boolean } = {}) => {
    if (isSyncing) return;
    setIsSyncing(true);
    try {
      const res = await apiFetch('/api/github/sync', {
        method: 'POST',
        headers: { 'Content-Type': 'application/json' },
        body: JSON.stringify({}),
      });
      const data = await res.json();
      if (!res.ok) throw new Error(data.error || 'تعذر الفحص الآن.');
      if (data.platforms) setPlatforms(data.platforms);
      const checked = Array.isArray(data.syncedResults) ? data.syncedResults.length : 0;
      const linked = Array.isArray(data.syncedResults)
        ? data.syncedResults.filter((item: { integrity: string }) => item.integrity === 'Live').length : 0;
      showBanner(checked > 0 && linked === 0
        ? 'تعذر الربط بـGitHub. سبب كل برنامج مكتوب تحته.'
        : `تم الفحص: ${linked} من ${checked} مربوطة.`);
      if (visitSites) await runWatch();
      else void fetchServerState();
    } catch (error) {
      // Browser network errors are English ("Failed to fetch"); show only Arabic messages.
      showBanner(error instanceof Error && /[؀-ۿ]/.test(error.message) ? error.message : 'تعذر الوصول إلى الخادم.');
    } finally {
      setIsSyncing(false);
    }
  };

  useEffect(() => {
    if (isLocked) return;
    void (async () => {
      const data = await fetchServerState();
      if (data && !logosAskedRef.current) {
        logosAskedRef.current = true;
        void loadLogos().then(() => refreshLogos());
      }
      if (!data || autoSyncedRef.current) return;
      autoSyncedRef.current = true;
      await refreshSites();
      await runWatch();
      // Link on open: refresh once if any GitHub-backed program was never verified or its evidence is over 6 hours old.
      const sixHours = 6 * 60 * 60_000;
      const needsLink = data.platforms.some(p =>
        p.lifecycleState === 'active' && p.runtimeMode === 'github-web' &&
        (!p.connectionVerified || !(Date.now() - Date.parse(p.lastVerifiedTimestamp || '') < sixHours)));
      if (needsLink) void handleSync({ visitSites: false }); // the sites were just visited above
    })();
    const timer = setInterval(fetchServerState, 12000);
    return () => clearInterval(timer);
  }, [isLocked]);

  useEffect(() => {
    apiFetch('/api/auth/session').then(r => { if (!r.ok && r.status !== 401) throw new Error('SESSION_UNKNOWN'); return r.json(); }).then(data => {
      if (data.authenticated) setIsLocked(false);
      else {
        clearOrbitSessionToken();
        if (readDemoId()) { forgetDemoId(); setIsDemo(false); } // demo expired or switched off
      }
    }).catch(() => { sessionFailed.current = true; }).finally(() => setSessionChecked(true));
  }, []);

  // No visible demo button: the isolated demo opens only when the reserved reviewer code is typed in the login field.
  // Returns true when the demo opened (or showed its own error); false when the server did not recognise the code,
  // so the normal sign-in continues.
  const handleDemoEnter = async (code: string): Promise<boolean> => {
    setAuthError(null);
    try {
      const res = await fetch('/api/demo/enter', { method: 'POST', headers: { 'Content-Type': 'application/json', Accept: 'application/json' }, body: JSON.stringify({ code }) });
      const data = await res.json().catch(() => null);
      if (res.status === 403 || res.status === 404) return false;
      if (!res.ok || !data || !rememberDemoId(data.sessionId)) { setAuthError(plainFailure(data?.error || 'تعذر فتح العرض التجريبي الآن.', 'تعذر فتح العرض التجريبي الآن.')); return true; }
      clearOrbitSessionToken();
      setIsDemo(true);
      setIsLocked(false);
      return true;
    } catch { return false; }
  };

  /** Both sign-ins (the code, or «الدخول بالبصمة») end here with the same session answer. */
  const completeLogin = async (data: { sessionToken?: string }) => {
    setAuthError(null);
    if (data.sessionToken) setOrbitSessionToken(data.sessionToken);
    setIsLocked(false);
    setPasskeyInput('');
    await fetchServerState();
  };

  const handleLogin = async (event: React.FormEvent) => {
    event.preventDefault();
    setAuthError(null);
    if (looksLikeReviewDemoCode(passkeyInput) && await handleDemoEnter(passkeyInput)) { setPasskeyInput(''); return; }
    try {
      const res = await apiFetch('/api/auth/verify', {
        method: 'POST',
        credentials: 'same-origin',
        headers: { 'Content-Type': 'application/json', Accept: 'application/json' },
        body: JSON.stringify({ passkey: passkeyInput }),
      });
      let data: { authenticated?: boolean; error?: string; sessionToken?: string } | null = null;
      try { data = JSON.parse(await res.text()); } catch { data = null; }
      if (!data) { setAuthError({ plain: 'تعذر الاتصال بالخادم.', detail: `HTTP ${res.status}` }); return; }
      if (res.ok && data.authenticated) await completeLogin(data);
      else setAuthError(plainFailure(data.error || 'رمز الدخول غير صحيح.', 'تعذر الدخول الآن.'));
    } catch (error) {
      setAuthError(plainFailure(error, 'تعذر الاتصال بالخادم.'));
    }
  };

  // After a login, and on every start while logged in: the iPhone app registers for alerts by itself
  // (silently when already allowed, asking once when not decided), then the bell shows the real state.
  useEffect(() => {
    if (isLocked || isDemo) return;
    let alive = true;
    void (async () => {
      await autoRegisterNativePush();
      const [state, devices] = await Promise.all([readPushState(), readPushDevices()]);
      if (alive) { setPushState(state); setPushDevices(devices); }
    })();
    return () => { alive = false; };
  }, [isLocked, isDemo]);

  useEffect(() => {
    if (!bellOpen) return;
    const close = (event: Event) => { if (!bellRef.current?.contains(event.target as Node)) setBellOpen(false); };
    const onKey = (event: KeyboardEvent) => { if (event.key === 'Escape') setBellOpen(false); };
    document.addEventListener('pointerdown', close);
    document.addEventListener('keydown', onKey);
    return () => { document.removeEventListener('pointerdown', close); document.removeEventListener('keydown', onKey); };
  }, [bellOpen]);

  const handlePush = async () => {
    setBellOpen(false);
    if (pushState === 'ios-install') return showBanner(pushInstallMessage());
    if (pushState === 'blocked') return showBanner(pushBlockedMessage());
    try {
      const next = pushState === 'on' ? await disablePush() : await enablePush();
      setPushState(next);
      setPushDevices(await readPushDevices());
      if (next === 'on') showBanner('تم تفعيل التنبيهات. سيصلك إشعار عند أي مشكلة جديدة.');
      if (next === 'blocked') showBanner(pushBlockedMessage());
    } catch { showBanner('تعذر تفعيل التنبيهات الآن.'); }
  };

  const handleTestPush = async () => {
    setBellOpen(false);
    if (testingPush) return;
    setTestingPush(true);
    try {
      const result = await sendTestPush();
      if (!result.ok) return showBanner(result.error || 'تعذر إرسال التنبيه التجريبي الآن.');
      setPushDevices(result.devices);
      if (!result.sent) return showBanner('لم يصل التنبيه التجريبي إلى أي جهاز. فعّل التنبيهات من جديد على جهازك.');
      showBanner(result.sent < result.devices
        ? `أُرسل التنبيه التجريبي إلى ${devicesPhrase(result.sent)} من أصل ${devicesPhrase(result.devices)}.`
        : `أُرسل التنبيه التجريبي إلى ${devicesPhrase(result.sent)}.`);
    } finally { setTestingPush(false); }
  };

  const handleLogout = () => {
    void apiFetch('/api/auth/logout', { method: 'POST' }).finally(() => {
      try { localStorage.setItem('orbit.live.explicit-signout', '1'); } catch { /* native notification bridge may be unavailable */ }
      clearOrbitSessionToken();
      rearmPasskeyAuto();
      setPasskeyPanelOpen(false);
      forgetDemoId();
      setIsDemo(false);
      autoSyncedRef.current = false;
      logosAskedRef.current = false;
      setLogos({});
      setIsLocked(true);
    });
  };

  // Adding a program needs only a name and one link. Registration never claims monitoring is connected.
  const handleAdd = async (nameAr: string, link: string): Promise<string> => {
    const title = nameAr.trim();
    if (title.length < 2) throw new Error('اكتب اسم البرنامج أولاً.');
    let parsed: URL;
    try { parsed = new URL(link.trim()); } catch { throw new Error('اكتب رابطاً صحيحاً يبدأ بـ https://'); }
    if (parsed.protocol !== 'https:' || !parsed.hostname || parsed.username || parsed.password) {
      throw new Error('الرابط لازم يكون آمناً ويبدأ بـ https://');
    }
    const github = parsed.hostname.toLowerCase() === 'github.com';
    const parts = parsed.pathname.split('/').filter(Boolean);
    if (github && parts.length !== 2) throw new Error('انسخ رابط المستودع مثل github.com/owner/project');
    const owner = github ? parts[0] : 'ProfAlfailakawi';
    const repoName = github ? parts[1].replace(/\.git$/i, '') : parsed.hostname.toLowerCase();
    const codeName = (github ? repoName : parsed.hostname.replace(/\W+/g, '-'))
      .replace(/[^a-zA-Z0-9_-]/g, '-').toUpperCase().slice(0, 48);
    const response = await apiFetch('/api/fleet/add', {
      method: 'POST',
      headers: { 'Content-Type': 'application/json' },
      body: JSON.stringify({
        owner, repoName, codeName, nameAr: title,
        description: 'برنامج مضاف من أوربت، بانتظار تفعيل المراقبة الحقيقية.',
        runtimeMode: github ? 'github-web' : 'non-github-web',
        productionUrl: github ? '' : parsed.origin,
        techStack: '', defaultBranch: 'main',
      }),
    });
    const data = await response.json();
    if (!response.ok) throw new Error(data.error || 'تعذر إضافة البرنامج.');
    if (data.platforms) setPlatforms(data.platforms);
    // The new program gets its own logo right away, from its site or repository.
    if (data.platform?.id) {
      void refreshLogos(data.platform.id);
      void refreshSites(data.platform.id).then(runWatch);
    }
    return 'تمت الإضافة. اضغط «تحديث» لربطه.';
  };

  const handleRemove = async (id: string) => {
    const next: PlatformLifecycleState = 'unlinked';
    const res = await apiFetch(`/api/fleet/${encodeURIComponent(id)}/lifecycle`, {
      method: 'POST',
      headers: { 'Content-Type': 'application/json' },
      body: JSON.stringify({ nextLifecycle: next }),
    });
    const data = await res.json().catch(() => ({}));
    if (!res.ok) throw new Error(data.error || 'تعذرت الإزالة الآن، حاول بعد قليل.');
    if (data.platforms) setPlatforms(data.platforms);
  };

  const rows = useMemo(() => buildRows(platforms, incidents, events), [platforms, incidents, events]);
  const summary = useMemo(() => summarize(rows, sharedLinkReason(platforms)), [rows, platforms]);
  const lastCheckAt = lastVerifiedAt(platforms);
  const watch = useMemo(() => watchHealth(platforms), [platforms]);
  const tokenWarning = useMemo(() => tokenNotice(tokenExpiresAt), [tokenExpiresAt]);

  const handleExplain = async (id: string): Promise<Explanation> => {
    const response = await apiFetch('/api/explain', { method: 'POST', headers: { 'Content-Type': 'application/json' }, body: JSON.stringify({ id }) });
    if (!response.ok) throw new Error('تعذر الشرح الآن');
    return response.json();
  };

  // غلاف تطبيق Apple: «المدار» و«برامجك» في شريط تبويب أصلي بعد الدخول. الصفحة واحدة، فكل تبويب ينقل إلى قسمه.
  useEffect(() => {
    if (isLocked) {
      // Signed out: no destinations, but the shell still follows the chosen appearance.
      activeNavRef.current = 'orbit';
      publishNativeNav({ items: [], themePref, lang: document.documentElement.lang || 'ar' });
      return;
    }
    const jump = (id: string) => {
      const duoSheet = id === 'account' && pageBarIsReplaced();
      if (duoSheet && activeNavRef.current !== 'account') beforeAccountRef.current = activeNavRef.current;
      if (!duoSheet) setAccountOpen(false);
      activeNavRef.current = id;
      const target = id === 'roster' ? document.querySelector('.roster') : null;
      if (duoSheet) setAccountOpen(true);
      else if (target) target.scrollIntoView({ behavior: 'smooth', block: 'start' });
      else window.scrollTo({ top: 0, behavior: 'smooth' });
      publishNativeNav({ items: ORBIT_NATIVE_ITEMS, active: id, themePref, lang: document.documentElement.lang || 'ar' }, { open: jump, account: isDemo ? () => window.scrollTo({ top: 0, behavior: 'smooth' }) : () => setPasskeyPanelOpen(true) });
    };
    publishNativeNav({ items: ORBIT_NATIVE_ITEMS, active: activeNavRef.current, themePref, lang: document.documentElement.lang || 'ar' }, { open: jump, account: isDemo ? () => window.scrollTo({ top: 0, behavior: 'smooth' }) : () => setPasskeyPanelOpen(true) });
  }, [isLocked, isDemo, themePref]);

  const closeAccount = () => {
    setAccountOpen(false);
    if (activeNavRef.current !== 'account') return;
    activeNavRef.current = beforeAccountRef.current;
    publishNativeNav({ items: ORBIT_NATIVE_ITEMS, active: activeNavRef.current, themePref, lang: document.documentElement.lang || 'ar' });
  };
  useEffect(() => { if (isLocked) setAccountOpen(false); }, [isLocked]);

  // الشاشات الأصلية (apple/ios/App/App/Screens): لقطة قراءة تُحسب هنا بدوال الموقع نفسها، وأفعال بقائمة مغلقة. أندرويد والمتصفح لا يقرآن شيئًا.
  const mine = useMemo(() => platforms.filter(p => p.isCustomAdded && p.lifecycleState !== 'unlinked' && p.lifecycleState !== 'archived').map(p => ({ id: p.id, name: displayName(p) })), [platforms]);
  useEffect(() => {
    if (!publishesNativeData()) return;
    if (isLocked) { clearNativeData(sessionChecked && !sessionFailed.current); return; }
    sessionFailed.current = false;
    publishNativeData(buildNativeData({
      demo: isDemo, locale: document.documentElement.lang || 'ar', loaded: stateLoaded,
      stateError: stateError?.kind ?? null, stateErrorStatus: stateError?.status ?? null,
      rows, summary, lastCheckAt: lastVerifiedAt(platforms), watch, token: tokenWarning, tokenMissing: githubTokenConfigured === false,
      online, syncing: isSyncing, banner: syncBanner, mine, push: { state: pushState, devices: pushDevices }, themePref,
    }));
  }, [isLocked, sessionChecked, isDemo, stateLoaded, stateError, rows, summary, platforms, watch, tokenWarning, githubTokenConfigured, online, isSyncing, syncBanner, mine, pushState, pushDevices, themePref]);

  const nativeRef = useRef<{ locked: boolean; demo: boolean; run: (name: NativeAction, arg: unknown) => Promise<NativeActionResult> }>({ locked: true, demo: false, run: async () => ({ ok: false }) });
  nativeRef.current = {
    locked: isLocked,
    demo: isDemo,
    run: async (name, arg) => {
      switch (name) {
        case 'refresh': if (isSyncing) return { ok: false, code: 'busy' }; await handleSync(); return { ok: true };
        case 'add': {
          const a = (arg ?? {}) as { name?: unknown; link?: unknown };
          try { return { ok: true, message: await handleAdd(String(a.name ?? ''), String(a.link ?? '')) }; }
          catch (error) { return { ok: false, code: 'failed', message: error instanceof Error && /[؀-ۿ]/.test(error.message) ? error.message : 'تعذر إضافة البرنامج.' }; }
        }
        case 'remove': {
          if (!isNativeProgramId(arg) || !mine.some(m => m.id === arg)) return { ok: false, code: 'not-allowed' };
          try { await handleRemove(arg); return { ok: true }; }
          catch (error) { return { ok: false, code: 'failed', message: error instanceof Error && /[؀-ۿ]/.test(error.message) ? error.message : 'تعذرت الإزالة الآن، حاول بعد قليل.' }; }
        }
        case 'copy': {
          if (arg !== 'all' && !rows.some(r => r.platform.id === arg)) return { ok: false, code: 'not-allowed' };
          return { ok: true, text: buildCopyText(rows, arg as string) };
        }
        case 'push': if (isDemo) return { ok: false, code: 'not-allowed' }; await handlePush(); return { ok: true };
        case 'pushTest': if (isDemo) return { ok: false, code: 'not-allowed' }; if (testingPush) return { ok: false, code: 'busy' }; await handleTestPush(); return { ok: true };
        case 'logout': handleLogout(); return { ok: true };
        case 'theme': if (arg !== 'auto' && arg !== 'light' && arg !== 'dark') return { ok: false, code: 'not-allowed' }; chooseTheme(arg); return { ok: true };
        case 'passkeys': if (isDemo) return { ok: false, code: 'not-allowed' }; setPasskeyPanelOpen(true); return { ok: true };
      }
    },
  };
  useEffect(() => {
    if (!publishesNativeData()) return;
    const offActions = registerNativeActions(async (name, arg) => (nativeRef.current.locked ? { ok: false, code: 'signed-out' } : nativeRef.current.run(name, arg)));
    // Pure server reads (logos, the weekly report, «اشرح») travel through the page's own apiFetch: its Bearer token or demo header, never Swift's.
    const offRequest = registerNativeRequest(async ({ method, path, body }) => {
      if (nativeRef.current.locked) return { status: 401, type: 'application/json', text: JSON.stringify({ error: 'signed-out' }) };
      if (nativeRef.current.demo && path.startsWith('/api/weekly-report')) return { status: 403, type: 'application/json', text: JSON.stringify({ error: 'NATIVE_REQUEST_NOT_ALLOWED' }) };
      const res = await apiFetch(path, { method, headers: body ? { 'Content-Type': 'application/json' } : undefined, body: body || undefined });
      return { status: res.status, type: res.headers.get('content-type') || 'application/json', text: await res.text() };
    });
    return () => { offActions(); offRequest(); };
  }, []);

  if (isLocked && !sessionChecked) {
    return <div className="login-wrap boot-wait" dir="rtl" data-splash-hold role="status" aria-live="polite">جارٍ التحميل…</div>;
  }

  if (isLocked) {
    return (
      <div className="login-wrap login-space" dir="rtl">
        <div className="space-scene" aria-hidden="true">
          <div className="space-stars" />
          <div className="space-orbit">
            <span className="space-ring r1" /><span className="space-ring r2" /><span className="space-ring r3" />
            <span className="space-core" />
            {LOGIN_PLANETS.map(p => (
              <span key={p.label} className={'space-planet' + (p.warn ? ' is-warn' : '')} style={{ '--x': `${50 + p.r * Math.cos((p.a * Math.PI) / 180)}%`, '--y': `${50 + p.r * Math.sin((p.a * Math.PI) / 180)}%` } as React.CSSProperties}>
                <i /><span className={p.a > 90 && p.a < 270 ? 'to-left' : 'to-right'}>{p.label}</span>
              </span>
            ))}
          </div>
        </div>
        <div className="login-stage">
        <section className="login-intro" aria-label="عن أوربت">
          <div className="login-logo"><img src="/icon.svg" alt="" width={48} height={48} /><span>أوربت</span></div>
          <h1>كل برامجك في مدارٍ واحد.</h1>
          <p className="login-lead">يفحصها باستمرار، وينبّهك عند أي مشكلة، ويجهّز لك نصًّا جاهزًا لتلصقه في كلود.</p>
          <div className="login-kpis" aria-hidden="true">
            <div><b>14</b><small>تعمل بسلام</small></div>
            <div><b className="is-warn">2</b><small>تحتاج انتباهك</small></div>
            <div><b>92<em>%</em></b><small>صحة المنظومة</small></div>
          </div>
          <p className="login-kpi-note">أرقام توضيحية لشكل اللوحة، وليست بيانات حقيقية.</p>
        </section>
        <form className="card login" onSubmit={handleLogin}>
          <label htmlFor="orbit-passkey-input" className="login-label"><Icon name="key" size={16} />رمز الدخول</label>
          <input id="orbit-passkey-input" type="password" autoComplete="current-password" autoCapitalize="none" autoCorrect="off" spellCheck={false} value={passkeyInput} onChange={event => setPasskeyInput(event.target.value)} />
          {authError && <div role="alert" className="error">{authError.plain}<ErrorDetails detail={authError.detail} /></div>}
          <button type="submit" className="btn btn-primary">دخول</button>
          <PasskeyEntry onSuccess={data => { void completeLogin(data); }} holdAuto={passkeyInput.length > 0} />
          <ThemeSegmented pref={themePref} onChange={chooseTheme} />
        </form>
        </div>
      </div>
    );
  }

  return (
    <div dir="rtl" className="shell">
      <header className="bar">
        <span className="brand"><Mark />أوربت</span>
        <div className="bar-actions">
          {!isDemo && stateLoaded && (
            <details className="fleet-status">
              <summary aria-label="ملخص حالة البرامج">
                <span className={"fleet-dot " + (stateError || !online || watch?.stale ? "unknown" : summary.tone)} aria-hidden="true" />
                <span>{stateError || !online || watch?.stale ? "الرصد قديم" : summary.bad ? summary.bad + " مشاكل" : summary.warn ? summary.warn + " تنبيهات" : "المدار"}</span>
              </summary>
              <div className="fleet-status-panel">
                <strong>حالة البرامج</strong>
                <span>{stateError || !online || watch?.stale ? "آخر قراءة قديمة، تحقق من الاتصال والرصد." : summary.headline}</span>
                <span>{lastCheckAt ? "آخر تحقق " + new Date(lastCheckAt).toLocaleString("ar-KW") : "لم يكتمل التحقق بعد"}</span>
              </div>
            </details>
          )}
          <button type="button" className="btn" onClick={() => void handleSync()} disabled={isSyncing} aria-busy={isSyncing}>
            <Icon name="refresh" /><span className="btn-label">{isSyncing ? 'جارٍ الفحص…' : 'تحديث'}</span>
          </button>
          {!isDemo && (pushState !== 'unsupported' || pushDevices > 0) && (
            // With no registered device the bell switches alerts on directly; once a device is registered it opens a small
            // menu that also offers «إرسال تنبيه تجريبي».
            <div className="bell-wrap" ref={bellRef}>
              <button
                type="button"
                className={'btn' + (pushState === 'on' ? ' is-on' : '')}
                onClick={() => (pushDevices > 0 ? setBellOpen(open => !open) : void handlePush())}
                aria-pressed={pushDevices > 0 ? undefined : pushState === 'on'}
                aria-haspopup={pushDevices > 0 ? 'menu' : undefined}
                aria-expanded={pushDevices > 0 ? bellOpen : undefined}
                aria-busy={testingPush}
              >
                <Icon name="bell" /><span className="btn-label">{pushState === 'on' ? 'التنبيهات ✓' : 'التنبيهات'}</span>
              </button>
              {bellOpen && (
                <div className="bell-menu" role="menu" aria-label="التنبيهات">
                  {pushState !== 'unsupported' && (
                    <button type="button" role="menuitem" onClick={() => void handlePush()}>
                      {pushState === 'on' ? 'إيقاف التنبيهات على هذا الجهاز' : 'تفعيل التنبيهات على هذا الجهاز'}
                    </button>
                  )}
                  <button type="button" role="menuitem" onClick={() => void handleTestPush()} disabled={testingPush}>
                    إرسال تنبيه تجريبي
                    <small>الأجهزة المسجّلة: {pushDevices}</small>
                  </button>
                </div>
              )}
            </div>
          )}
          <ThemeMenu pref={themePref} onChange={chooseTheme} />
          {!isDemo && (
            <button type="button" className="btn" onClick={() => setPasskeyPanelOpen(true)} aria-haspopup="dialog">
              <Icon name="key" /><span className="btn-label">البصمة</span>
            </button>
          )}
          <button type="button" className="btn" onClick={handleLogout}><Icon name="logout" /><span className="btn-label">خروج</span></button>
        </div>
      </header>
      {passkeyPanelOpen && !isDemo && <PasskeyPanel onClose={() => setPasskeyPanelOpen(false)} />}
      {accountOpen && (
        <DuoAccountSheet
          isDemo={isDemo} pushOn={pushState === 'on'} canPush={pushState !== 'unsupported'} devices={pushDevices} testing={testingPush}
          message={syncBanner} theme={themePref} onTheme={chooseTheme} onPush={() => void handlePush()} onTest={() => void handleTestPush()}
          onPasskeys={() => { closeAccount(); setPasskeyPanelOpen(true); }} onLogout={() => { closeAccount(); handleLogout(); }} onClose={closeAccount}
        />
      )}
      <DuoStandBoard rows={rows} summary={summary} lastCheck={lastCheckLabel(platforms)} syncing={isSyncing} onRefresh={() => void handleSync()} />
      <Dashboard
        isDemo={isDemo}
        rows={rows}
        logos={logos}
        summary={summary}
        platforms={platforms}
        tokenMissing={githubTokenConfigured === false}
        onAdd={(nameAr, link) => withHaptics(() => handleAdd(nameAr, link))}
        onRemove={(id) => withHaptics(() => handleRemove(id))}
        onExplain={handleExplain}
        notices={(
          <>
            {isDemo && <p className="banner banner-warn banner-demo" role="status"><strong>وضع تجريبي</strong> بيانات وهمية معزولة تمامًا؛ لا اتصال بأي موقع أو مستودع أو سجل حقيقي، وتُمحى تلقائيًا.</p>}
            {!online && <p className="banner banner-warn" role="status">لا يوجد اتصال بالإنترنت. المعروض آخر ما وصل.</p>}
            {watch?.stale && <p className="banner banner-warn" role="status">المراقبة التلقائية متوقفة منذ {minutesPhrase(watch.minutes)}، فقد تتأخر التنبيهات حتى يعود الفحص المجدول.</p>}
            {tokenWarning && <p className="banner banner-warn" role="status">{tokenWarning.text}</p>}
            {syncBanner && <p className="banner" role="status">{syncBanner}</p>}
          </>
        )}
      />
    </div>
  );
}

/** Any address other than the single page itself says so plainly (the host rewrites every path to this page). */
function isKnownPath(pathname: string) { return pathname === '/' || pathname === '/index.html'; }

export default function App() {
  if (typeof window !== 'undefined' && !isKnownPath(window.location.pathname)) {
    return (
      <div className="login-wrap login-space" dir="rtl">
        <div className="space-scene" aria-hidden="true"><div className="space-stars" /></div>
        <div className="login-stage">
          <section className="login-intro is-lost" aria-label="الصفحة غير موجودة">
            <div className="login-logo"><img src="/icon.svg" alt="" width={48} height={48} /><span>أوربت</span></div>
            <h1>غير موجود</h1>
            <p className="login-lead">هذا الرابط لا يقود إلى صفحة في أوربت.</p>
            <a className="btn btn-primary" href="/" style={{ textDecoration: "none" }}>العودة إلى أوربت</a>
          </section>
        </div>
      </div>
    );
  }
  return <OrbitApp />;
}
