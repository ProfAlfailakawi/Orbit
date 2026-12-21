/**
 * المظهر: «تلقائي» (يتبع الجهاز) أو «نهاري» أو «ليلي». يُحفظ الاختيار في هذا المتصفح،
 * ويُطبَّق قبل أول رسم بسكربت صغير في index.html يقرأ المفتاح نفسه (THEME_KEY)،
 * فلا يومض المظهر الخطأ. هنا: القراءة والتغيير ومتابعة تغيّر مظهر الجهاز.
 */
export type ThemePref = 'auto' | 'light' | 'dark';
export type ResolvedTheme = 'light' | 'dark';

export const THEME_KEY = 'orbit.theme';
export const THEME_EVENT = 'orbit-theme';
/** لون شريط المتصفح/النظام لكل مظهر (يطابق لون شريط أوربت العلوي). */
export const THEME_COLORS: Record<ResolvedTheme, string> = { light: '#ffffff', dark: '#131a33' };
export const THEME_OPTIONS: ReadonlyArray<{ value: ThemePref; label: string }> = [
  { value: 'auto', label: 'تلقائي' },
  { value: 'light', label: 'نهاري' },
  { value: 'dark', label: 'ليلي' },
];

export function normalizeThemePref(value: unknown): ThemePref {
  return value === 'light' || value === 'dark' ? value : 'auto';
}

export function resolveTheme(pref: ThemePref, systemDark: boolean): ResolvedTheme {
  return pref === 'auto' ? (systemDark ? 'dark' : 'light') : pref;
}

const DARK_QUERY = '(prefers-color-scheme: dark)';
const systemDark = () => typeof window !== 'undefined' && typeof window.matchMedia === 'function' && window.matchMedia(DARK_QUERY).matches;

export function readThemePref(): ThemePref {
  try { return normalizeThemePref(window.localStorage.getItem(THEME_KEY)); } catch { return 'auto'; }
}

/** Puts the preference on <html> (data-theme, data-theme-pref, color-scheme) and on <meta name="theme-color">. */
export function applyThemePref(pref: ThemePref) {
  if (typeof document === 'undefined') return;
  const theme = resolveTheme(pref, systemDark());
  const root = document.documentElement;
  root.setAttribute('data-theme', theme);
  root.setAttribute('data-theme-pref', pref);
  // «only»: بلا هذه الكلمة يعيد Safari (Adaptive Dark Mode) تلوين النهاري على جهاز ليلي.
  root.style.colorScheme = theme === 'dark' ? 'dark' : 'only light';
  document.querySelectorAll('meta[name="theme-color"]').forEach(meta => meta.setAttribute('content', THEME_COLORS[theme]));
}

export function setThemePref(pref: ThemePref) {
  try {
    if (pref === 'auto') window.localStorage.removeItem(THEME_KEY);
    else window.localStorage.setItem(THEME_KEY, pref);
  } catch { /* private mode: applies to this visit only */ }
  applyThemePref(pref);
  try { window.dispatchEvent(new CustomEvent(THEME_EVENT, { detail: pref })); } catch { /* old engines */ }
}

/** Follows the device while the choice is «تلقائي», and other tabs of Orbit. Returns the unsubscribe. */
export function watchTheme(onChange: (pref: ThemePref) => void) {
  if (typeof window === 'undefined') return () => {};
  const media = typeof window.matchMedia === 'function' ? window.matchMedia(DARK_QUERY) : null;
  const onSystem = () => { const pref = readThemePref(); if (pref === 'auto') applyThemePref(pref); };
  const onStorage = (event: StorageEvent) => {
    if (event.key !== THEME_KEY && event.key !== null) return;
    const pref = readThemePref();
    applyThemePref(pref);
    onChange(pref);
  };
  const onLocal = (event: Event) => onChange(normalizeThemePref((event as CustomEvent).detail));
  media?.addEventListener?.('change', onSystem);
  window.addEventListener('storage', onStorage);
  window.addEventListener(THEME_EVENT, onLocal);
  return () => {
    media?.removeEventListener?.('change', onSystem);
    window.removeEventListener('storage', onStorage);
    window.removeEventListener(THEME_EVENT, onLocal);
  };
}
