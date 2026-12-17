/**
 * The Home Screen widgets' routes (apple/GlanceKit). Reading and withdrawing take only the widget's own key and sit before the
 * session gate; getting a key needs the operator's session and sits behind it.
 */
import type express from 'express';
import { createRateGate } from '../core/rateGate.ts';
import { glanceBearer, glanceSha } from '../core/widgetGlance.ts';
import { ORBIT_WIDGET_OWNER, type createOrbitWidget } from '../core/orbitWidget.ts';

type Widget = Pick<ReturnType<typeof createOrbitWidget>, 'enroll' | 'snapshot' | 'revoke' | 'scope'>;
type Answer = { status: number; body?: object };

const answer = (res: express.Response, a: Answer) => (a.body ? res.status(a.status).json(a.body) : res.status(a.status).end());
const gate = (max: number) => createRateGate({ minIntervalMs: 0, windowMs: 60 * 60_000, maxPerWindow: max });

export function registerWidgetKeyRoutes(app: express.Express, widget: Widget) {
  // Far above what the system lets a widget ask for: once per key and once for the whole service.
  const everyone = gate(1200);
  const keys = new Map<string, ReturnType<typeof gate>>();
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
    let own = keys.get(id);
    if (!own) {
      if (keys.size > 500) keys.clear();
      keys.set(id, own = gate(60));
    }
    const now = Date.now();
    if (own.take(now) > 0 || everyone.take(now) > 0) return void res.status(429).end();
    run(res, () => widget.snapshot(key, { known: req.body?.known, push: req.body?.push }));
  });
  app.post('/api/widget/revoke', (req, res) => {
    if (everyone.take(Date.now()) > 0) return void res.status(429).end();
    run(res, () => widget.revoke(glanceBearer(req.headers.authorization)));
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
