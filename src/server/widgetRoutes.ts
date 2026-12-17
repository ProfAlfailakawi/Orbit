/**
 * The Home Screen widgets' routes (apple/GlanceKit). Reading and withdrawing take only the widget's own key and sit before the
 * session gate; getting a key needs the operator's session and sits behind it.
 */
import type express from 'express';
import { createRateGate } from '../core/rateGate.ts';
import { glanceBearer, glanceSha } from '../core/widgetGlance.ts';
import { ORBIT_WIDGET_OWNER, type createOrbitWidget } from '../core/orbitWidget.ts';

type Widget = Pick<ReturnType<typeof createOrbitWidget>, 'enroll' | 'snapshot' | 'revoke' | 'scope' | 'ids'>;
type Answer = { status: number; body?: object };

const answer = (res: express.Response, a: Answer) => (a.body ? res.status(a.status).json(a.body) : res.status(a.status).end());
const gate = (max: number) => createRateGate({ minIntervalMs: 0, windowMs: 60 * 60_000, maxPerWindow: max });

export function registerWidgetKeyRoutes(app: express.Express, widget: Widget) {
  // Real keys and unknown ones are counted apart, so random keys cannot starve a real widget. Far above what the system asks.
  const everyone = gate(1200);
  const strangers = gate(60);
  const revokes = gate(60);
  const strangerRevokes = gate(30);
  const keys = new Map<string, ReturnType<typeof gate>>();
  let known = new Set<string>();
  let loadedAt = 0;
  /** Whether a key is in use. A miss reloads the list at most once a minute (another instance may have just enrolled it). */
  const isKnown = async (id: string) => {
    if (!known.has(id) && Date.now() - loadedAt > 60_000) {
      loadedAt = Date.now();
      try { known = new Set(await widget.ids()); } catch (error) { loadedAt = 0; throw error; }
    }
    return known.has(id);
  };
  const run = (res: express.Response, work: () => Promise<Answer>) => {
    res.setHeader('Cache-Control', 'no-store');
    void work().then(a => answer(res, a)).catch(error => {
      console.warn('ORBIT widget request failed:', error instanceof Error ? error.message : 'unknown');
      res.status(503).end();
    });
  };
  app.post('/api/widget/snapshot', (req, res) => {
    const key = glanceBearer(req.headers.authorization);
    if (!key) return void res.status(401).end();
    const id = glanceSha(key);
    run(res, async () => {
      const now = Date.now();
      if (await isKnown(id)) {
        let own = keys.get(id);
        if (!own) {
          if (keys.size > 500) keys.clear();
          keys.set(id, own = gate(60));
        }
        if (own.take(now) > 0 || everyone.take(now) > 0) return { status: 429 };
      } else if (strangers.take(now) > 0) return { status: 429 };
      return widget.snapshot(key, { known: req.body?.known, push: req.body?.push });
    });
  });
  app.post('/api/widget/revoke', (req, res) => {
    const key = glanceBearer(req.headers.authorization);
    run(res, async () => {
      const own = key && await isKnown(glanceSha(key)) ? revokes : strangerRevokes;
      if (own.take(Date.now()) > 0) return { status: 429 };
      return widget.revoke(key);
    });
  });
}

export function registerWidgetEnrollRoute(app: express.Express, widget: Widget) {
  app.post('/api/widget/enroll', (req, res, next) => {
    res.setHeader('Cache-Control', 'no-store');
    void widget.enroll({
      key: req.body?.key, owner: ORBIT_WIDGET_OWNER, scope: widget.scope(),
      language: req.body?.language, deviceId: req.body?.deviceId, device: req.body?.device,
    }).then(a => answer(res, a)).catch(next);
  });
}
