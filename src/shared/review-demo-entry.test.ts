import test from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { isReviewDemoAccessCode, normalizeReviewDemoCandidate, looksLikeReviewDemoCode, configuredReviewDemoCode } from './review-demo-entry.ts';

// Test-only fixture: the real code is a Secret Manager value, never in the repository.
const CODE = 'fixturecode0001';

test('matches exactly the configured code (case and spaces tolerated), nothing else', () => {
  assert.equal(isReviewDemoAccessCode(CODE, CODE), true);
  assert.equal(isReviewDemoAccessCode(' ' + CODE.toUpperCase() + ' ', CODE), true);
  for (const bad of ['', 'Test', 'demo', '9999999999', CODE.slice(0, -1), CODE + '1', null, undefined, 0, {}, []]) {
    assert.equal(isReviewDemoAccessCode(bad, CODE), false, String(bad));
  }
  assert.equal(normalizeReviewDemoCandidate(' A b '), 'ab');
});

test('with no configured code the demo can never be entered', () => {
  assert.equal(configuredReviewDemoCode({}), '');
  assert.equal(isReviewDemoAccessCode('', ''), false);
  assert.equal(isReviewDemoAccessCode(CODE, ''), false);
  assert.equal(isReviewDemoAccessCode(CODE, configuredReviewDemoCode({ ORBIT_REVIEW_DEMO_CODE: 'short' })), false);
});

test('the login form only asks the server when the input has the shape of a code', () => {
  assert.equal(looksLikeReviewDemoCode(CODE), true);
  assert.equal(looksLikeReviewDemoCode('abc'), false);
  assert.equal(looksLikeReviewDemoCode('with-dash-and-long-enough'), false);
  assert.equal(looksLikeReviewDemoCode(null), false);
});

test('no visible demo button remains in the app UI', () => {
  const app = readFileSync(new URL('../App.tsx', import.meta.url), 'utf8');
  assert.ok(!app.includes('btn-demo'));
  assert.ok(!app.includes('تجربة بدون حساب'));
  assert.ok(!app.includes('/api/demo/config'));
  assert.ok(app.includes('looksLikeReviewDemoCode(passkeyInput)'));
});

test('the reviewer code is not committed anywhere in tracked sources', () => {
  for (const f of ['./review-demo-entry.ts', '../../apple-release/review/review-notes.md', '../../firestore.rules']) {
    assert.doesNotMatch(readFileSync(new URL(f, import.meta.url), 'utf8'), /volcanokw@|['"][a-z0-9]{14}['"]/);
  }
});
