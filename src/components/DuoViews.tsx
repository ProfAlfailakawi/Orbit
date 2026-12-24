/*
 * iPhone Duo (rules v1.0 + the signature layer). Everything here is drawn on Duo only:
 *   · DuoAccountSheet: when the Apple shell shows its own bar (side rail, or split view) the page drops its top
 *     bar, so what lived there (alerts, theme, passkeys, sign-out) opens from the native «الحساب».
 *   · DuoStandBoard («وضع الوقفة»): half open with a horizontal fold, read above, touch below.
 */
import React, { useEffect, useRef, useState } from 'react';
import { createPortal } from 'react-dom';
import type { ProgramRow, Summary } from '../core/fleetStatus';
import { buildCopyText } from '../core/fleetStatus';
import { displayName } from '../core/displayName';
import { plainStatus } from '../core/plainError';
import type { ThemePref } from '../lib/theme';
import { ThemeSegmented } from './ThemeControl';
import { Icon } from './Mark';

/** True when the native shell explicitly says it is showing the page's everyday actions. */
export function pageBarIsReplaced(root: HTMLElement = document.documentElement): boolean {
  const shell = root.dataset.nativeShell;
  // On a Duo the tabs shell always has its rail (rules v1.1), whether or not it marked the page.
  return (shell === 'tabs' && (root.hasAttribute('data-duo-rail') || root.dataset.device === 'duo')) || (shell === 'split' && root.hasAttribute('data-duo-tools'));
}

interface AccountProps {
  isDemo: boolean;
  pushOn: boolean;
  /** Alerts can be switched on this device. */
  canPush: boolean;
  devices: number;
  testing: boolean;
  message: string | null;
  theme: ThemePref;
  onTheme: (pref: ThemePref) => void;
  onPush: () => void;
  onTest: () => void;
  onPasskeys: () => void;
  onLogout: () => void;
  onClose: () => void;
}

export function DuoAccountSheet(p: AccountProps) {
  const ref = useRef<HTMLDialogElement>(null);
  useEffect(() => {
    const dialog = ref.current;
    if (dialog && !dialog.open) { try { dialog.showModal(); } catch { dialog.setAttribute('open', ''); } }
  }, []);
  return (
    <dialog ref={ref} className="card passkey-panel duo-account" aria-labelledby="duo-account-title" onClose={p.onClose} onCancel={p.onClose} dir="rtl">
      <h2 id="duo-account-title">الحساب</h2>
      {p.message && <p className="banner" role="status">{p.message}</p>}
      {!p.isDemo && p.canPush && (
        <button type="button" className={'btn' + (p.pushOn ? ' is-on' : '')} aria-pressed={p.pushOn} onClick={p.onPush}>
          <Icon name="bell" />{p.pushOn ? 'إيقاف التنبيهات على هذا الجهاز' : 'تفعيل التنبيهات على هذا الجهاز'}
        </button>
      )}
      {!p.isDemo && p.devices > 0 && (
        <button type="button" className="btn" onClick={p.onTest} disabled={p.testing} aria-busy={p.testing}>إرسال تنبيه تجريبي ({p.devices})</button>
      )}
      <ThemeSegmented pref={p.theme} onChange={p.onTheme} />
      {!p.isDemo && <button type="button" className="btn" onClick={p.onPasskeys}><Icon name="key" />البصمة</button>}
      <button type="button" className="btn" onClick={p.onLogout}><Icon name="logout" />خروج</button>
      <button type="button" className="btn passkey-close" onClick={p.onClose}>إغلاق</button>
    </dialog>
  );
}

function useDuoStand(): boolean {
  const read = () => document.documentElement.hasAttribute('data-duo-stand');
  const [on, setOn] = useState(read);
  useEffect(() => {
    const update = () => setOn(read());
    window.addEventListener('duo-stand', update);
    update();
    return () => window.removeEventListener('duo-stand', update);
  }, []);
  return on;
}

interface StandProps {
  rows: ProgramRow[];
  summary: Summary;
  lastCheck: string;
  syncing: boolean;
  onRefresh: () => void;
}

/** A layer over the page, never instead of it: leaving the posture removes it and the page is exactly as it was. */
export function DuoStandBoard({ rows, summary, lastCheck, syncing, onRefresh }: StandProps) {
  const standing = useDuoStand();
  const [picked, setPicked] = useState<string | null>(null);
  const [copied, setCopied] = useState<'ok' | 'failed' | null>(null);
  if (!standing) return null;
  const row = rows.find(r => r.platform.id === picked);
  const copy = async () => {
    try { await navigator.clipboard.writeText(buildCopyText(rows, row?.needsCopy ? row.platform.id : 'all')); setCopied('ok'); }
    catch { setCopied('failed'); }
    window.setTimeout(() => setCopied(null), 2500);
  };
  const count = (tone: ProgramRow['tone']) => rows.filter(r => r.tone === tone).length;
  return createPortal(
    <div className="duo-stand" dir="rtl">
      <section className={'duo-stand-show duo-stand-' + (row ? row.tone : summary.tone)} aria-live="polite">
        {row ? (
          <>
            <h2><bdi dir="ltr">{displayName(row.platform)}</bdi></h2>
            <p className="duo-stand-line">{plainStatus(row.text).plain}</p>
          </>
        ) : (
          <>
            <h2>{summary.headline}</h2>
            <p className="duo-stand-counts">
              {([['ok', 'تعمل'], ['bad', 'مشاكل'], ['warn', 'تنبيهات']] as const).filter(([tone]) => count(tone) > 0)
                .map(([tone, label]) => <span key={tone} className={'duo-stand-' + tone}><b>{count(tone)}</b> {label}</span>)}
            </p>
          </>
        )}
        <p className="duo-stand-when">{lastCheck}</p>
      </section>
      <section className="duo-stand-touch">
        <div className="duo-stand-actions">
          <button type="button" className="btn btn-primary" onClick={onRefresh} disabled={syncing} aria-busy={syncing}>
            <Icon name="refresh" />{syncing ? 'جارٍ الفحص…' : 'افحص الآن'}
          </button>
          {(row?.needsCopy || (!row && summary.buttonLabel)) && (
            <button type="button" className="btn" onClick={() => void copy()}>
              <Icon name="copy" />{copied === 'ok' ? 'نُسخ' : copied === 'failed' ? 'تعذر النسخ' : row ? 'انسخ' : summary.buttonLabel}
            </button>
          )}
        </div>
        <ul>
          {rows.map(r => (
            <li key={r.platform.id}>
              <button type="button" className={'duo-stand-row duo-stand-' + r.tone} aria-pressed={r.platform.id === picked}
                onClick={() => setPicked(r.platform.id === picked ? null : r.platform.id)}>
                <i aria-hidden="true" /><bdi dir="ltr">{displayName(r.platform)}</bdi><span>{plainStatus(r.text).plain}</span>
              </button>
            </li>
          ))}
        </ul>
      </section>
    </div>,
    document.body,
  );
}
