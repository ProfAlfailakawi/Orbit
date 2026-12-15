import { visitSite } from '../src/core/visitor.ts';
import { pool } from '../src/core/watch.ts';
import { safeGet } from '../src/core/safeFetch.ts';

const serviceUrl = process.env.ORBIT_URL?.replace(/\/$/, '');
const token = process.env.ORBIT_TOKEN;
if (!serviceUrl || !token) throw new Error('ORBIT_URL and ORBIT_TOKEN are required');

async function call(path, body) {
  const response = await fetch(`${serviceUrl}${path}`, {
    method: 'POST',
    headers: { authorization: `Bearer ${token}`, 'content-type': 'application/json' },
    body: JSON.stringify(body ?? {}),
    signal: AbortSignal.timeout(20_000),
  });
  const text = await response.text();
  if (!response.ok) throw new Error(`ORBIT ${path} returned HTTP ${response.status}: ${text.slice(0, 500)}`);
  try { return JSON.parse(text); } catch { throw new Error(`ORBIT ${path} returned invalid JSON`); }
}

const { targets } = await call('/internal/scheduler/watch-targets');
if (!Array.isArray(targets) || targets.length > 100) throw new Error('ORBIT returned an invalid target list');
const unique = new Set();
for (const target of targets) {
  if (!target || typeof target.id !== 'string' || typeof target.url !== 'string' || unique.has(target.id)) throw new Error('ORBIT returned an invalid or duplicate target');
  unique.add(target.id);
}

const visits = await pool(targets, 6, 240_000, async target => ({
  id: target.id,
  url: target.url,
  visit: await visitSite(target.url, { get: (url, options) => safeGet(url, { ...options, acceptStatus: () => true }) }),
}));
if (visits.length !== targets.length) throw new Error(`Only checked ${visits.length} of ${targets.length} sites`);

const result = await call('/internal/scheduler/watch-results', { results: visits });
console.log(JSON.stringify({ ...result, targets: targets.length }));
