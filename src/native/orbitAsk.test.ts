import test from 'node:test';
import assert from 'node:assert/strict';
import { drainAsks, readAsk, type OrbitAsk } from './orbitAsk.ts';

test('only a program id or add:true is read from an ask', () => {
  assert.deepEqual(readAsk({ program: 'nahj' }), { program: 'nahj' });
  assert.deepEqual(readAsk({ add: true }), { add: true });
  assert.equal(readAsk({ program: '<script>' }), null);
  assert.equal(readAsk({ add: 'yes' }), null);
  assert.equal(readAsk(null), null);
});

test('asks wait in the mailbox until the page drains them, each handled once and acknowledged', () => {
  const posted: unknown[] = [];
  const win: { __orbitAsks?: { n: number; detail: unknown }[]; webkit: unknown } = { __orbitAsks: [{ n: 1, detail: { program: 'a' } }, { n: 2, detail: { add: true } }], webkit: { messageHandlers: { nativeShell: { postMessage: (m: unknown) => posted.push(m) } } } };
  const seen = new Set<number>();
  const got: OrbitAsk[] = [];
  assert.deepEqual(drainAsks(win as Parameters<typeof drainAsks>[0], seen, a => got.push(a)), [1, 2]);
  assert.deepEqual([...got], [{ program: 'a' }, { add: true }]);
  assert.deepEqual(posted, [{ kind: 'orbit-ack', n: [1, 2] }]);
  assert.deepEqual(win.__orbitAsks, []);
  // The app re-delivers until it hears the ack: a repeat is acknowledged again but not handled twice.
  win.__orbitAsks = [{ n: 2, detail: { add: true } }];
  assert.deepEqual(drainAsks(win as Parameters<typeof drainAsks>[0], seen, a => got.push(a)), [2]);
  assert.equal(got.length, 2);
  // Outside the app there is no handler and nothing throws.
  assert.deepEqual(drainAsks({ __orbitAsks: [{ n: 9, detail: { add: true } }] }, new Set(), () => {}), [9]);
});
