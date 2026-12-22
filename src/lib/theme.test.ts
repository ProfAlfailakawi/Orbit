import test from 'node:test';
import assert from 'node:assert/strict';
import fs from 'node:fs';
import { THEME_COLORS, THEME_KEY, THEME_OPTIONS, normalizeThemePref, resolveTheme } from './theme.ts';

const read = (path: string) => fs.readFileSync(new URL(`../../${path}`, import.meta.url), 'utf8');

test('appearance: «تلقائي» follows the device, «نهاري» and «ليلي» are fixed', () => {
  assert.equal(resolveTheme('auto', true), 'dark');
  assert.equal(resolveTheme('auto', false), 'light');
  assert.equal(resolveTheme('light', true), 'light');
  assert.equal(resolveTheme('dark', false), 'dark');
});

test('appearance: anything unknown in storage falls back to «تلقائي»', () => {
  for (const value of [null, undefined, '', 'system', 'DARK', 1]) assert.equal(normalizeThemePref(value), 'auto');
  assert.equal(normalizeThemePref('light'), 'light');
  assert.equal(normalizeThemePref('dark'), 'dark');
});

test('appearance: the three choices, in Arabic, «تلقائي» first (the default)', () => {
  assert.deepEqual(THEME_OPTIONS.map(o => [o.value, o.label]), [['auto', 'تلقائي'], ['light', 'نهاري'], ['dark', 'ليلي']]);
});

test('appearance is applied before the first paint, with the same key and colours as src/lib/theme.ts', () => {
  const html = read('index.html');
  const boot = html.indexOf(`localStorage.getItem('${THEME_KEY}')`);
  assert.ok(boot > 0, 'index.html must read the saved appearance before the app loads');
  assert.ok(boot < html.indexOf('rel="stylesheet"'), 'the boot script runs before the stylesheets');
  assert.ok(boot < html.indexOf('/src/main.tsx'));
  assert.match(html, /data-theme/);
  for (const colour of Object.values(THEME_COLORS)) assert.ok(html.includes(colour), `theme-color ${colour} missing`);
  assert.match(html, /<meta name="color-scheme" content="light dark"/);
  // Without "only", Safari's Adaptive Dark Mode recolours «نهاري» on a dark device.
  assert.match(html, /colorScheme = dark \? 'dark' : 'only light'/);
  assert.match(read('src/lib/theme.ts'), /'only light'/);
  assert.ok(!/color-scheme:\s*light\s*[;}]/.test(read('src/app.css')), 'light must be declared as "only light"');
});

test('appearance: the stylesheet themes by data-theme, never by the media query alone (a choice must win over the device)', () => {
  const css = read('src/app.css');
  assert.ok(!/prefers-color-scheme/.test(css), 'use html[data-theme="dark"], set from the choice or the device');
  assert.match(css, /html\[data-theme="dark"\] \{/);
  assert.match(css, /html\[data-theme="light"\] \.hero/);
  assert.match(css, /html\[data-theme="light"\] \.login-space/);
});

test('appearance: the choice is visible on sign-in and in the dashboard, and reaches the Apple shell', () => {
  const app = read('src/App.tsx');
  assert.match(app, /<ThemeSegmented /);
  assert.match(app, /<ThemeMenu /);
  assert.equal((app.match(/publishNativeNav\(\{[^)]*themePref/g) || []).length, 4, 'every publish carries themePref');
  assert.ok(!/publishNativeNav\(null\)/.test(app));
  const control = read('src/components/ThemeControl.tsx');
  assert.ok(control.includes('المظهر'));
});
