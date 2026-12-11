/*
 * «كتاب مفتوح» (iPhone Duo open, landscape): the list on one page, the chosen program's page on the other.
 * The layout is CSS (src/app.css); this is what the detail page says, and keeping the reader's place across a fold.
 */
import React, { useEffect } from 'react';
import type { ProgramRow } from '../core/fleetStatus';
import { minutesPhrase } from '../core/fleetStatus';

/** The shared BOOK condition (tests/duo-widget-guard.mjs). */
export const BOOK_QUERY = 'screen and (min-width: 721px) and (max-width: 1000px) and (min-height: 520px) and (max-height: 960px) and (orientation: landscape)';

const since = (iso: string | undefined, now = Date.now()) => {
  const at = Date.parse(iso || '');
  if (!Number.isFinite(at)) return null;
  const minutes = Math.max(0, Math.round((now - at) / 60_000));
  return minutes < 1 ? 'الآن' : 'قبل ' + minutesPhrase(minutes);
};
const httpsOnly = (url: string | null | undefined) => (url && url.startsWith('https://') ? url : null);

/** Shown on the book's detail page only (hidden elsewhere): what the watch already knows about this program. */
export function ProgramFacts({ row }: { row: ProgramRow }) {
  const p = row.platform;
  const checked = since(p.siteCheckedAt || p.lastVerifiedTimestamp);
  const lastOk = row.tone === 'bad' ? since(p.siteLastOkAt) : null;
  const site = httpsOnly(p.productionUrl);
  const repo = httpsOnly(p.repoUrl);
  return (
    <div className="program-facts">
      <dl>
        <div><dt>آخر فحص</dt><dd>{checked ?? 'لم يُفحص بعد'}</dd></div>
        {lastOk && <div><dt>آخر مرة كان سليماً</dt><dd>{lastOk}</dd></div>}
      </dl>
      {(site || repo) && (
        <p className="program-links">
          {site && <a className="btn" href={site} target="_blank" rel="noopener noreferrer">افتح الموقع</a>}
          {repo && <a className="btn" href={repo} target="_blank" rel="noopener noreferrer">المستودع</a>}
        </p>
      )}
    </div>
  );
}

/**
 * Folding and unfolding changes the layout under the reader: remember the card at the top of the screen and bring it
 * back. Selection, typed text and the open form are React state on elements that never remount.
 */
export function useKeepPlace(): void {
  useEffect(() => {
    const book = window.matchMedia(BOOK_QUERY);
    let anchor: Element | null = null;
    let width = window.innerWidth;
    const remember = () => {
      if (document.documentElement.dataset.device !== 'duo' || window.innerWidth !== width) return;
      anchor = window.scrollY < 40 ? null
        : [...document.querySelectorAll('.hero, .roster-grid li, .add')].find(el => el.getBoundingClientRect().bottom > 120) ?? null;
    };
    const restore = () => {
      width = window.innerWidth;
      const target = document.querySelector('.add input:focus')?.closest('.add') ?? anchor;
      if (target) requestAnimationFrame(() => target.scrollIntoView({ block: 'start' }));
    };
    window.addEventListener('scroll', remember, { passive: true });
    book.addEventListener?.('change', restore);
    return () => { window.removeEventListener('scroll', remember); book.removeEventListener?.('change', restore); };
  }, []);
}
