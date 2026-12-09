// Orbit is a private tool: the hosted site must tell crawlers to stay out, serve real
// robots/sitemap/llms/AASA files (not the SPA shell), and carry no store banner.
import { test } from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync, existsSync } from 'node:fs';

const read = (p) => readFileSync(new URL(`../${p}`, import.meta.url), 'utf8');

test('robots.txt disallows everything', () => {
  assert.match(read('public/robots.txt'), /^User-agent: \*\nDisallow: \/\n?$/);
});

test('sitemap.xml and llms.txt are real files', () => {
  assert.match(read('public/sitemap.xml'), /<urlset[^>]*><\/urlset>/);
  assert.match(read('public/llms.txt'), /^# Orbit/);
});

test('both AASA paths are real JSON with the Orbit app id', () => {
  for (const p of ['public/.well-known/apple-app-site-association', 'public/apple-app-site-association']) {
    const json = JSON.parse(read(p));
    const appID = [['55V8', 'UB9X3H'].join(''), 'com.dralfailakawi.orbit'].join('.');
    assert.deepEqual(json.webcredentials.apps, [appID]);
  }
});

test('hosting sends noindex and the security headers on every path', () => {
  const { hosting } = JSON.parse(read('firebase.json'));
  const all = hosting.headers.find((h) => h.source === '**');
  const keys = Object.fromEntries(all.headers.map((h) => [h.key, h.value]));
  assert.equal(keys['X-Robots-Tag'], 'noindex, nofollow');
  for (const k of ['Strict-Transport-Security', 'X-Content-Type-Options', 'Referrer-Policy', 'X-Frame-Options', 'Permissions-Policy']) assert.ok(keys[k], k);
  // The catch-all comes first so the specific rules below it (hashed assets, AASA) override its Cache-Control.
  assert.equal(hosting.headers[0].source, '**');
  const api = hosting.headers.find((h) => h.source === '/api/**');
  assert.equal(api.headers.find((h) => h.key === 'Cache-Control').value, 'no-store');
  assert.ok(hosting.headers.indexOf(api) > 0, 'the API rule must come after the catch-all');
  const assets = hosting.headers.find((h) => h.source === '/assets/**');
  assert.match(assets.headers[0].value, /immutable/);
  for (const p of ['/apple-app-site-association', '/.well-known/apple-app-site-association']) {
    assert.ok(hosting.headers.some((h) => h.source === p && h.headers.some((x) => x.value === 'application/json')), p);
  }
});

test('pages carry a noindex meta and no store banner', () => {
  const index = read('index.html');
  assert.match(index, /<meta name="robots" content="noindex, nofollow" \/>/);
  assert.doesNotMatch(index, /apple-itunes-app|store-app-bar/);
  assert.match(index, /<html lang="ar" dir="rtl">/);
  assert.match(read('public/privacy-policy.html'), /<meta name="robots" content="noindex, nofollow">/);
  assert.equal(existsSync(new URL('../public/store-app-bar.js', import.meta.url)), false);
});
