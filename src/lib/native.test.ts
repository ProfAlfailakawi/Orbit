import test from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { isNativeShell, isNativeIOS, publishesNativeData, pushBlockedMessage, pushInstallMessage } from './native.ts';
import { REVIEW_DEMO_ACCESS_CODE } from '../shared/review-demo-entry.ts';

const g = globalThis as any;
test('browser: no Capacitor keeps the web wording', () => {
  delete g.Capacitor;
  assert.equal(isNativeShell(), false);
  assert.match(pushBlockedMessage(), /إعدادات المتصفح/);
  assert.match(pushInstallMessage(), /Safari/);
});
test('in-app: native wording, no browser or Safari mention', () => {
  g.Capacitor = { isNativePlatform: () => true, getPlatform: () => 'ios' };
  assert.equal(isNativeShell(), true);
  assert.equal(isNativeIOS(), true);
  assert.equal(pushBlockedMessage(), 'التنبيهات محجوبة. فعّلها من «الإعدادات ‹ الإشعارات ‹ Orbit».');
  assert.doesNotMatch(pushInstallMessage() + pushBlockedMessage(), /Safari|المتصفح/);
  delete g.Capacitor;
});
test('Capacitor present but not native counts as browser', () => {
  g.Capacitor = { isNativePlatform: () => false, getPlatform: () => 'web' };
  assert.equal(isNativeShell(), false);
  delete g.Capacitor;
});

test('native snapshots require an approved native shell', () => {
  delete g.Capacitor; delete g.__orbitMacShell;
  assert.equal(publishesNativeData(), false);
  // The retired Mac shell marker no longer turns anything on.
  g.__orbitMacShell = true;
  assert.equal(publishesNativeData(), false);
  delete g.__orbitMacShell;
  g.webkit = { messageHandlers: { orbitDesktop: { postMessage() {} } } };
  assert.equal(publishesNativeData(), true);
  delete g.webkit;
  g.__orbitWindowsShell = true;
  assert.equal(publishesNativeData(), true);
  delete g.__orbitWindowsShell;
  g.Capacitor = { isNativePlatform: () => true, getPlatform: () => 'ios' };
  assert.equal(publishesNativeData(), true);
  delete g.Capacitor;
});
test('the page never opens the demo by itself and never carries the reviewer code as a literal', () => {
  const app = readFileSync(new URL('../App.tsx', import.meta.url), 'utf8');
  // No shell-specific branch in sign-in.
  assert.doesNotMatch(app, /__orbitMacShell|isMacShell/);
  assert.equal(app.includes(REVIEW_DEMO_ACCESS_CODE), false);
  // The demo opens from one place only: the login form, when the typed code is the reserved one.
  const calls = app.match(/handleDemoEnter\(/g) || [];
  assert.equal(calls.length, 1);
  assert.match(app, /if \(isReviewDemoAccessCode\(passkeyInput\)\) \{ await handleDemoEnter\(passkeyInput\)/);
  assert.match(app, /apiFetch\('\/api\/auth\/session'\)/);
});
