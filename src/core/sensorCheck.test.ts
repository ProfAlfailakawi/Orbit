import test from 'node:test';
import assert from 'node:assert/strict';
import { confirmReports, reportedPath } from './sensorCheck.ts';

const REQUEST = 'طلب من الموقع يفشل عند الزوّار: ';
const site = 'https://a.app/home?x=1';
const answers = (map: Record<string, number | null>, asked: string[] = []) => ({ status: async (url: string) => { asked.push(url); return url in map ? map[url] : 200; } });

test('only failed requests and files name a path ORBIT can look at', () => {
  assert.equal(reportedPath(REQUEST + 'HTTP 503 /api/pay'), '/api/pay');
  assert.equal(reportedPath(REQUEST + 'فشل الاتصال /api/pay'), '/api/pay');
  assert.equal(reportedPath('ملف لا يُحمَّل عند الزوّار: تعذر تحميل /assets/a.js'), '/assets/a.js');
  assert.equal(reportedPath(REQUEST + 'HTTP 404 /nothing-here'), null, 'any made-up address answers 404');
  assert.equal(reportedPath('خطأ برمجي ظهر لزوّار الموقع: x is null @/app.js:10'), null);
});

test('a report is confirmed when ORBIT gets a server error from the same path of the same site', async () => {
  const asked: string[] = [];
  const down = REQUEST + 'HTTP 500 /api/pay';
  const fine = REQUEST + 'HTTP 500 /api/save';
  assert.deepEqual([...await confirmReports(site, [down, fine], answers({ 'https://a.app/api/pay': 503 }, asked))], [down]);
  assert.deepEqual(asked.sort(), ['https://a.app/api/pay', 'https://a.app/api/save']);
});

test('no answer, a missing page and a script error confirm nothing', async () => {
  const texts = [REQUEST + 'فشل الاتصال /api/x', REQUEST + 'HTTP 500 /gone', 'خطأ برمجي ظهر لزوّار الموقع: anything at all'];
  assert.equal((await confirmReports(site, texts, answers({ 'https://a.app/api/x': null, 'https://a.app/gone': 404 }))).size, 0);
  assert.equal((await confirmReports(site, texts, { status: async () => { throw new Error('offline'); } })).size, 0);
});

test('the program\'s own server log confirms a failure that cannot be asked again', async () => {
  const text = REQUEST + 'HTTP 500 /api/orders/:id/confirm';
  const asked: string[] = [];
  const log = (requestUrl: string, status: number) => ({ ...answers({}, asked), serverLog: async () => [{ httpRequest: { status, requestUrl } }] });
  assert.equal((await confirmReports(site, [text], log('https://a.run.app/api/orders/48213/confirm?t=1', 500))).size, 1);
  assert.equal((await confirmReports(site, [text], log('https://a.run.app/api/orders/48213/confirm', 404))).size, 0, 'not a server failure');
  assert.equal((await confirmReports(site, [text], log('https://a.run.app/api/other', 500))).size, 0, 'another path');
  assert.deepEqual(asked, [], 'a masked path is never requested');
  assert.equal((await confirmReports(site, [text], { ...answers({}), serverLog: async () => { throw new Error('no permission'); } })).size, 0);
});
