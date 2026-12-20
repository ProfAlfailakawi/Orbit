// The CSP in firebase.json allows inline scripts only by hash. If one of the three inline scripts changes, its hash
// here must be updated in firebase.json too (this test prints the new value).
import test from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { createHash } from 'node:crypto';

const csp = (() => {
  const cfg = JSON.parse(readFileSync(new URL('../firebase.json', import.meta.url), 'utf8'));
  for (const rule of cfg.hosting.headers) for (const h of rule.headers) if (h.key === 'Content-Security-Policy') return h.value;
  return '';
})();
const inlineScripts = (file) => [...readFileSync(new URL(file, import.meta.url), 'utf8').matchAll(/<script>([\s\S]*?)<\/script>/g)].map(m => m[1]);
const hash = (body) => `'sha256-${createHash('sha256').update(body).digest('base64')}'`;

test('every inline script is allowed by hash, and script-src has no unsafe-inline / unsafe-eval', () => {
  const scriptSrc = /script-src([^;]*)/.exec(csp)?.[1] || '';
  assert.ok(scriptSrc.includes("'self'"));
  assert.ok(!/unsafe-inline|unsafe-eval|\*/.test(scriptSrc), scriptSrc);
  for (const f of ['../index.html', '../public/updating.html']) for (const body of inlineScripts(f)) assert.ok(scriptSrc.includes(hash(body)), `${f}: add ${hash(body)}`);
});

test('the policy blocks framing, plugins and base-tag injection', () => {
  for (const d of ["frame-ancestors 'none'", "object-src 'none'", "base-uri 'self'", "form-action 'self'"]) assert.ok(csp.includes(d), d);
});
