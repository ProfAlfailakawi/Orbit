import React, { useEffect, useRef, useState } from 'react';
import type { PlatformRecord } from '../core/types';
import { Icon, Mark } from './Mark';
import { apiFetch } from '../core/api';
import { displayName } from '../core/displayName';
import { plainFailure, plainStatus, type Plain } from '../core/plainError';
import { ErrorDetails } from './ErrorDetails';
import { buildCsv, buildCopyText, lastCheckLabel, type ProgramRow, type RowTone, type Summary } from '../core/fleetStatus';
import { listenForAsks } from '../native/orbitAsk';
import { BOOK_QUERY, ProgramFacts, useKeepPlace } from './DuoBook';
import { REWIND_HOURS, agoLabel, driftMarks, driftStart, momentText, toneAt } from '../core/rewind';

export type Logos = Record<string, { src: string }>;
export interface Explanation { mode: 'rules' | 'gemini'; urgency: string; meaning: string; action: string; text?: string }

interface DashboardProps {
  isDemo?: boolean;
  rows: ProgramRow[];
  logos: Logos;
  summary: Summary;
  platforms: PlatformRecord[];
  tokenMissing: boolean;
  onAdd: (name: string, link: string) => Promise<string>;
  onRemove: (id: string) => Promise<void>;
  onExplain: (id: string) => Promise<Explanation>;
  /** Status banners (demo, offline, stale watch, token, sync). They open the context page: above the orbit on a phone, atop the left page of the book spread. */
  notices?: React.ReactNode;
}

const shortName = displayName;

async function copyToClipboard(text: string): Promise<boolean> {
  try { await navigator.clipboard.writeText(text); return true; } catch { /* fall through to the legacy path */ }
  try {
    const area = document.createElement('textarea');
    area.value = text; area.setAttribute('readonly', '');
    area.style.cssText = 'position:fixed;opacity:0;top:0;left:0';
    document.body.appendChild(area); area.select();
    const ok = document.execCommand('copy');
    area.remove();
    return ok;
  } catch { return false; }
}

/** One plain shape per state, so meaning never depends on colour alone: ! problem, ? not verified, ✓ working, • local. */
function Glyph({ tone, size = 24 }: { tone: RowTone; size?: number }) {
  const paths: Record<RowTone, React.ReactNode> = {
    bad: <><path d="M12 7v6.2" /><circle cx="12" cy="16.9" r=".6" /></>,
    warn: <><path d="M9.6 9.6a2.6 2.6 0 1 1 3.9 2.2c-.9.5-1.5 1-1.5 2" /><circle cx="12" cy="16.9" r=".6" /></>,
    ok: <path d="m7.8 12.4 2.8 2.8 5.6-6" />,
    local: <circle cx="12" cy="12" r="1.2" />,
  };
  return (
    <svg viewBox="0 0 24 24" width={size} height={size} fill="none" stroke="currentColor" strokeWidth="2.6" strokeLinecap="round" strokeLinejoin="round" aria-hidden="true" focusable="false">{paths[tone]}</svg>
  );
}

const hash = (text: string) => [...text].reduce((h, ch) => (h * 31 + ch.charCodeAt(0)) >>> 0, 7);

/** The program's logo; when there is none (or it fails to load) a deterministic monogram, so every satellite looks finished. */
function Avatar({ platform, src }: { platform: PlatformRecord; src?: string }) {
  const [failed, setFailed] = useState(false);
  // ORDER and ADMIN carry the same mark; the panel gets it on a gold ground, so the two never look like one program twice.
  if (src && platform.codeName.toUpperCase() === 'ADMIN') src = '/program-admin.svg';
  useEffect(() => setFailed(false), [src]);
  if (src && !failed) {
    return <span className="avatar"><img src={src} alt="" draggable={false} onError={() => setFailed(true)} /></span>;
  }
  const hue = hash(platform.codeName) % 360;
  const letter = ([...shortName(platform).replace(/^DEMO[-_ ]/i, '')].find(ch => /[\p{L}\p{N}]/u.test(ch)) || '•').toUpperCase();
  return (
    <span className="avatar avatar-mono" style={{ background: `linear-gradient(135deg, hsl(${hue} 62% 36%), hsl(${(hue + 42) % 360} 62% 24%))` }}>{letter}</span>
  );
}

function Orbit({ rows, logos, working, total, selectedId, onSelect, rewound = null }: {
  rows: ProgramRow[]; logos: Logos; working: number; total: number; selectedId: string | null; onSelect: (id: string | null) => void;
  /** «إعادة المدار»: the label of the moment shown, when it is not now. */
  rewound?: string | null;
}) {
  const [hoverId, setHoverId] = useState<string | null>(null);
  const active = rows.find(r => r.platform.id === (hoverId ?? selectedId));
  // Problems come first, so they sit on the inner ring, nearest the core.
  const inner = rows.length > 4 ? Math.round(rows.length * 0.36) : 0;
  // The inner ring is drawn last, so satellites with problems are never hidden when the rings cross.
  const rings = [
    { key: 'out', items: rows.slice(inner), phase: 0 },
    { key: 'inn', items: rows.slice(0, inner), phase: 24 },
  ].filter(ring => ring.items.length);
  const frac = total ? working / total : 0;
  const arc = 2 * Math.PI * 74;
  return (
    <div className={'orbit' + (selectedId ? ' has-sel' : '') + (total && working === total ? ' is-calm' : '') + (rewound ? ' is-rewound' : '')} role="group" aria-label="برامجك" onClick={event => { if (event.target === event.currentTarget) onSelect(null); }}>
      <svg className="orbit-art" viewBox="0 0 360 360" aria-hidden="true">
        <defs>
          <radialGradient id="orb-glow" cx="50%" cy="50%" r="50%">
            <stop className="orb-glow-a" offset="0" stopColor="#69ffcd" stopOpacity=".26" /><stop offset=".6" stopColor="#33bfa6" stopOpacity=".08" /><stop offset="1" stopColor="#33bfa6" stopOpacity="0" />
          </radialGradient>
          <linearGradient id="orb-core" x1="0" y1="0" x2="1" y2="1">
            <stop className="orb-core-a" offset="0" stopColor="#2b6a69" /><stop className="orb-core-b" offset=".55" stopColor="#133d49" /><stop className="orb-core-c" offset="1" stopColor="#142c40" />
          </linearGradient>
        </defs>
        <circle cx="180" cy="180" r="178" fill="url(#orb-glow)" className="orbit-breathe" />
        <circle cx="180" cy="180" r="106" className="orbit-line orbit-line-fill" />
        <circle cx="180" cy="180" r="62" fill="url(#orb-core)" className="orbit-core-disc" />
        <circle cx="180" cy="180" r="74" className="orbit-arc-track" />
        <circle cx="180" cy="180" r="74" className="orbit-arc" strokeDasharray={`${arc * frac} ${arc}`} transform="rotate(-90 180 180)" />
      </svg>
      <div className={'orbit-core' + (active ? ' is-named' : '')} data-tone={active?.tone} aria-hidden="true">
        {active ? (
          <>
            <strong className={'orbit-name orbit-name-' + active.tone} dir="ltr">{shortName(active.platform)}</strong>
            <small>{plainStatus(active.text).plain}</small>
          </>
        ) : (
          <>
            <i>{rewound ?? 'ORBIT ONE'}</i>
            <b>{total ? working : '—'}</b>
            <small>{total ? (working === total ? 'كلها تعمل، كل شيء بخير' : `تعمل من ${total}`) : 'لا برامج'}</small>
          </>
        )}
      </div>
      {rings.map(({ key, items, phase }) => (
        <div key={key} className={'ring ring-' + key}>
          {items.map((row, k) => {
            const angle = ((-90 + (360 / items.length) * k + phase) * Math.PI) / 180;
            const p = row.platform;
            return (
              <button key={p.id} type="button" className={'sat sat-' + row.tone + (selectedId === p.id ? ' is-selected' : '')}
                style={{ left: `${50 + 50 * Math.cos(angle)}%`, top: `${50 + 50 * Math.sin(angle)}%`, '--k': k } as React.CSSProperties}
                aria-pressed={selectedId === p.id} aria-label={`${shortName(p)}: ${plainStatus(row.text).plain}`}
                onMouseEnter={() => setHoverId(p.id)} onMouseLeave={() => setHoverId(null)}
                onFocus={() => setHoverId(p.id)} onBlur={() => setHoverId(null)}
                onClick={() => onSelect(selectedId === p.id ? null : p.id)}>
                <span className="sat-in">
                  <span className="sat-bob">
                    <span className="sat-dot">
                      <Avatar platform={p} src={logos[p.id]?.src} />
                      <span className="sat-flag"><Glyph tone={row.tone} size={11} /></span>
                    </span>
                  </span>
                </span>
              </button>
            );
          })}
        </div>
      ))}
    </div>
  );
}

/**
 * «إعادة المدار»: one track, 24 hours wide. Drag it back and every planet takes the state it had then; the marks on the
 * track are the moments a planet drifted. Nothing animates by itself, so Reduce Motion needs no special case.
 */
function Rewind({ hoursBack, onChange, marks, names, working, total }: {
  hoursBack: number; onChange: (h: number) => void; marks: ReturnType<typeof driftMarks>; names: Record<string, string>; working: number; total: number;
}) {
  const last = useRef(hoursBack);
  const move = (next: number) => {
    // A light tick when the thumb crosses a drift, where the device can (Android, the iOS app's web view ignores it).
    if (marks.some(m => (m.hoursAgo - last.current) * (m.hoursAgo - next) <= 0 && last.current !== next)) navigator.vibrate?.(8);
    last.current = next;
    onChange(next);
  };
  const live = hoursBack === 0;
  const status = live
    ? (marks.length ? `انحرف ${marks.length === 1 ? 'برنامج واحد' : marks.length === 2 ? 'برنامجان' : `${marks.length} برامج`} خلال 24 ساعة` : 'لم ينحرف شيء خلال 24 ساعة')
    : `${agoLabel(hoursBack)}: ${total ? `${working} من ${total} تعمل` : 'لا برامج'}`;
  return (
    <div className={'rewind' + (live ? '' : ' is-back')}>
      <div className="rewind-head">
        <span className="rewind-title"><Icon name="history" size={16} />أعد المدار</span>
        <span className="rewind-status" aria-live="polite">{status}</span>
        {!live && <button type="button" className="rewind-now" onClick={() => move(0)}>الآن</button>}
      </div>
      <div className="rewind-track">
        <input type="range" min={0} max={REWIND_HOURS} step={0.25} value={hoursBack} dir="rtl"
          aria-label="اسحب للخلف لترى حال البرامج قبل ساعات" aria-valuetext={live ? 'الآن' : agoLabel(hoursBack)}
          style={{ '--p': `${(hoursBack / REWIND_HOURS) * 100}%` } as React.CSSProperties}
          onChange={event => move(Number(event.target.value))} />
        <ol className="rewind-marks" aria-label="لحظات الانحراف">
          {marks.map(m => (
            <li key={m.id} className={'rewind-mark rewind-mark-' + m.tone} style={{ insetInlineStart: `${(m.hoursAgo / REWIND_HOURS) * 100}%` }}>
              <button type="button" aria-label={`${names[m.id] ?? m.id} انحرف ${agoLabel(m.hoursAgo)}`} title={`${names[m.id] ?? m.id} · ${agoLabel(m.hoursAgo)}`}
                onClick={() => move(Math.min(REWIND_HOURS, Math.ceil(m.hoursAgo * 4) / 4))} />
            </li>
          ))}
        </ol>
      </div>
      <div className="rewind-scale" aria-hidden="true"><span>الآن</span><span>قبل 12 ساعة</span><span>قبل 24 ساعة</span></div>
    </div>
  );
}

/** Every program as a card: the orbit is the picture, this is the list, so the wide canvas is never empty and each state can be read at a glance. */
function Roster({ rows, logos, selectedId, onPick }: { rows: ProgramRow[]; logos: Logos; selectedId: string | null; onPick: (id: string) => void }) {
  return (
    <section className="roster" aria-labelledby="roster-title">
      <div className="roster-head">
        <h2 id="roster-title">برامجك</h2>
        <span className="roster-count">{rows.length}</span>
      </div>
      <ul className="roster-grid">
        {rows.map((row, k) => {
          const p = row.platform;
          return (
            <li key={p.id} style={{ '--k': k } as React.CSSProperties}>
              <button type="button" className={'rs rs-' + row.tone + (selectedId === p.id ? ' is-selected' : '')} aria-pressed={selectedId === p.id} onClick={() => onPick(p.id)}>
                <span className="rs-badge" aria-hidden="true">
                  <Avatar platform={p} src={logos[p.id]?.src} />
                  <span className="rs-flag"><Glyph tone={row.tone} size={11} /></span>
                </span>
                <span className="rs-info">
                  <strong dir="ltr">{shortName(p)}</strong>
                  <span>{plainStatus(row.text).plain}</span>
                </span>
              </button>
            </li>
          );
        })}
      </ul>
    </section>
  );
}

export function Dashboard({ isDemo = false, rows, logos, summary, platforms, tokenMissing, onAdd, onRemove, onExplain, notices }: DashboardProps) {
  const [copied, setCopied] = useState<string | null>(null);
  const [manualText, setManualText] = useState<string | null>(null);
  const [selectedId, setSelectedId] = useState<string | null>(null);
  const [addOpen, setAddOpen] = useState(false);
  const [name, setName] = useState('');
  const [link, setLink] = useState('');
  const [feedback, setFeedback] = useState<Plain | null>(null);
  const [busy, setBusy] = useState(false);
  const [removing, setRemoving] = useState<string | null>(null);
  const [explained, setExplained] = useState<{ id: string; state: 'loading' | 'failed' | Explanation } | null>(null);
  const timer = useRef<number | undefined>(undefined);
  const addRef = useRef<HTMLFormElement>(null);
  const nameRef = useRef<HTMLInputElement>(null);
  useEffect(() => {
    if (!addOpen) return;
    addRef.current?.scrollIntoView({ behavior: window.matchMedia('(prefers-reduced-motion: reduce)').matches ? 'auto' : 'smooth', block: 'center' });
    nameRef.current?.focus({ preventScroll: true });
  }, [addOpen]);
  useEffect(() => () => window.clearTimeout(timer.current), []);
  useKeepPlace();
  // A new selection starts the book's detail page from its top.
  useEffect(() => { document.querySelector('.hero')?.scrollTo?.(0, 0); }, [selectedId]);
  // The iOS app is web-first: Siri, Spotlight and widgets ask the page itself to open a program or the add form.
  // The asks wait in a mailbox until this page is mounted and acknowledges them (src/native/orbitAsk.ts).
  useEffect(() => listenForAsks(ask => {
    if (ask.program) { setSelectedId(ask.program); document.querySelector('.hero')?.scrollIntoView({ block: 'start' }); }
    if (ask.add) setAddOpen(true);
  }), []);

  const copy = async (scope: 'all' | string) => {
    const text = buildCopyText(rows, scope);
    if (await copyToClipboard(text)) {
      setManualText(null);
      setCopied(scope);
      window.clearTimeout(timer.current);
      timer.current = window.setTimeout(() => setCopied(null), 2500);
    } else setManualText(text);
  };

  const [csvCopied, setCsvCopied] = useState(false);
  const copyCsv = async () => {
    const text = buildCsv(rows);
    if (await copyToClipboard(text)) { setManualText(null); setCsvCopied(true); window.setTimeout(() => setCsvCopied(false), 2500); }
    else setManualText(text);
  };

  const [weekly, setWeekly] = useState<'idle' | 'loading' | 'copied' | 'failed'>('idle');
  const copyWeekly = async () => {
    setWeekly('loading');
    try {
      // apiFetch adds the session's Bearer token: in production Firebase Hosting drops every cookie but `__session`
      // on the way to Cloud Run, so the HTTP-only session cookie alone never reaches the API.
      const response = await apiFetch('/api/weekly-report');
      const { text } = await response.json() as { text?: string };
      if (!response.ok || !text) throw new Error('empty');
      if (await copyToClipboard(text)) { setManualText(null); setWeekly('copied'); window.setTimeout(() => setWeekly('idle'), 2500); }
      else { setManualText(text); setWeekly('idle'); }
    } catch { setWeekly('failed'); window.setTimeout(() => setWeekly('idle'), 2500); }
  };

  const explain = async (id: string) => {
    setExplained({ id, state: 'loading' });
    try { setExplained({ id, state: await onExplain(id) }); } catch { setExplained({ id, state: 'failed' }); }
  };

  const submit = async (event: React.FormEvent) => {
    event.preventDefault();
    setBusy(true); setFeedback(null);
    try { setFeedback({ plain: await onAdd(name, link), detail: null }); setName(''); setLink(''); }
    catch (error) { setFeedback(plainFailure(error, 'تعذر إضافة البرنامج.')); }
    finally { setBusy(false); }
  };

  const mine = platforms.filter(p => p.isCustomAdded && p.lifecycleState !== 'unlinked' && p.lifecycleState !== 'archived');
  const verifiable = rows.filter(r => r.tone !== 'local');
  const working = verifiable.filter(r => r.tone === 'ok').length;
  const selected = rows.find(r => r.platform.id === selectedId);

  // «إعادة المدار»: the rows as they were `hoursBack` hours ago (now = 0). The clock is read once per render, never in a loop.
  const [hoursBack, setHoursBack] = useState(0);
  const now = Date.now();
  const marks = driftMarks(rows, now);
  const shown = hoursBack === 0 ? rows : rows.map(row => {
    const tone = toneAt(row, now - hoursBack * 3_600_000, driftStart(row, now));
    return tone === row.tone ? row : { ...row, tone, text: 'كان يعمل حينها' };
  });
  const shownWorking = shown.filter(r => r.tone === 'ok').length;
  // The sky follows the moment shown: rewind to before the first drift and the red aura fades to calm.
  const heroTone = hoursBack === 0 ? summary.tone : shown.some(r => r.tone === 'bad') ? 'bad' : shown.some(r => r.tone === 'warn') ? 'warn' : 'ok';
  const names = Object.fromEntries(rows.map(r => [r.platform.id, shortName(r.platform)]));
  const moment = momentText(shown, hoursBack, summary);

  return (
    <main className="page">
      <section className={'summary hero hero-' + heroTone}>
        <div className="hero-stars" aria-hidden="true" />
        <div className="hero-aura" aria-hidden="true" />
        <div className="hero-text">
          {selected ? (
            <div className={'detail detail-' + selected.tone} role="status" key={selected.platform.id}>
              <span className="detail-badge" aria-hidden="true">
                <Avatar platform={selected.platform} src={logos[selected.platform.id]?.src} />
                <span className="sat-flag"><Glyph tone={selected.tone} size={11} /></span>
              </span>
              <div className="detail-info">
                <strong dir="ltr">{shortName(selected.platform)}</strong>
                <span>{plainStatus(selected.text).plain}</span>
              </div>
              {selected.needsCopy && (
                <span className="detail-actions">
                  <button type="button" className="btn btn-explain" aria-label={'اشرح مشكلة: ' + shortName(selected.platform)} disabled={explained?.id === selected.platform.id && explained.state === 'loading'} onClick={() => void explain(selected.platform.id)}><Icon name="spark" size={16} />اشرح</button>
                  <button type="button" className={'btn btn-copy' + (copied === selected.platform.id ? ' is-copied' : '')} aria-label={'انسخ مشكلة: ' + shortName(selected.platform)} onClick={() => void copy(selected.platform.id)}>
                    {copied !== selected.platform.id && <Icon name="copy" size={16} />}{copied === selected.platform.id ? 'نُسخ' : 'انسخ'}
                  </button>
                </span>
              )}
              <button type="button" className="detail-close" aria-label="إغلاق" onClick={() => setSelectedId(null)}><Icon name="close" size={16} /></button>
            </div>
          ) : (
            <p className="hero-hint"><Icon name="tap" size={18} /><span>اضغط أي قمر لترى اسمه ومشكلته<span className="duo-book-only">، أو اختر برنامجاً من الصفحة المقابلة</span></span></p>
          )}
          {selected && <ErrorDetails key={"raw-" + selected.platform.id} detail={plainStatus(selected.text).detail} />}
          {selected && explained?.id === selected.platform.id && (
            <div className="explain" role="status" aria-live="polite">
              {explained.state === 'loading' && <p className="explain-wait">جارٍ الشرح…</p>}
              {explained.state === 'failed' && <p>تعذر الشرح الآن، حاول بعد قليل.</p>}
              {typeof explained.state === 'object' && (
                <>
                  <span className={'explain-chip explain-' + (explained.state.urgency === 'عاجلة' ? 'hot' : explained.state.urgency === 'مهمة' ? 'mid' : 'low')}>{explained.state.urgency}</span>
                  {explained.state.text
                    ? <p className="explain-text">{explained.state.text}</p>
                    : <><p>{explained.state.meaning}</p><p className="explain-act">الخطوة: {explained.state.action}</p></>}
                </>
              )}
            </div>
          )}
          {selected && <ProgramFacts key={'facts-' + selected.platform.id} row={selected} />}
          {moment.when && <p className="hero-when"><Icon name="history" size={14} />{moment.when}</p>}
          <h1>{moment.headline}</h1>
          {summary.reason && <p className="reason">{moment.reasonLabel + plainStatus(summary.reason).plain}</p>}
          {summary.reason && <ErrorDetails detail={plainStatus(summary.reason).detail} />}
          <p className="hero-muted" aria-live="polite"><span className="pulse" aria-hidden="true" />{lastCheckLabel(platforms)}</p>
          {rows.length > 0 && <Rewind hoursBack={hoursBack} onChange={setHoursBack} marks={marks} names={names} working={shownWorking} total={verifiable.length} />}
          {rows.length > 0 && (
            <ul className="tally" aria-label="ملخص الحالة">
              {([['ok', 'تعمل'], ['bad', 'مشاكل'], ['warn', 'تنبيهات'], ['local', 'محلية']] as const).map(([tone, label]) => {
                const n = shown.filter(r => r.tone === tone).length;
                return n > 0 ? <li key={tone} className={'tally-' + tone}><b>{n}</b><span>{label}</span></li> : null;
              })}
            </ul>
          )}
          {summary.buttonLabel && (
            <button type="button" className={'btn btn-primary' + (copied === 'all' ? ' is-copied' : summary.tone === 'bad' ? ' btn-attn' : '')} onClick={() => void copy('all')}>
              {copied !== 'all' && <Icon name="copy" />}{copied === 'all' ? 'نُسخ — الصقه في كلود' : summary.buttonLabel}
            </button>
          )}
          {tokenMissing && <p className="notice">لم يُضبط توكن GitHub على الخادم، لذلك لا تُقرأ المستودعات الخاصة.</p>}
        </div>
        <Orbit rows={shown} logos={logos} working={hoursBack === 0 ? working : shownWorking} total={verifiable.length} selectedId={selectedId} onSelect={setSelectedId} rewound={hoursBack === 0 ? null : agoLabel(hoursBack)} />
      </section>

      {/* The context page: always rendered, so nothing remounts when the window crosses into or out of the book spread. */}
      <div className="page-aside">
        <div className="page-notices">{notices}</div>

        {rows.length > 0 && (
          <Roster rows={rows} logos={logos} selectedId={selectedId} onPick={id => {
            setSelectedId(selectedId === id ? null : id);
            // In the Duo book the detail page is already beside the list: the list stays where it was.
            if (selectedId !== id && !(document.documentElement.dataset.device === 'duo' && window.matchMedia(BOOK_QUERY).matches)) document.querySelector('.hero')?.scrollIntoView({ behavior: window.matchMedia('(prefers-reduced-motion: reduce)').matches ? 'auto' : 'smooth', block: 'start' });
          }} />
        )}

        {manualText !== null && (
          <section className="manual" role="status">
            <p>تعذر النسخ تلقائيًا. حدّد النص التالي وانسخه:</p>
            <textarea readOnly value={manualText} rows={8} onFocus={event => event.currentTarget.select()} dir="auto" aria-label="نص التقرير"/>
            <button type="button" className="btn" onClick={() => setManualText(null)}>إغلاق</button>
          </section>
        )}

        {addOpen ? (
          <form className="card add" ref={addRef} onSubmit={submit} aria-label="إضافة برنامج جديد">
            <div className="add-head"><span className="add-ico" aria-hidden="true"><Icon name="plus" size={22} /></span><div><h2>إضافة برنامج</h2><p className="muted">اسم ورابط واحد يكفيان، وأوربت يبدأ المراقبة.</p></div></div>
            <label>اسم البرنامج
              <input type="text" ref={nameRef} value={name} maxLength={100} required onChange={event => setName(event.target.value)} placeholder="مثال: برنامجي الجديد"/>
            </label>
            <label>رابط GitHub أو الموقع
              <input type="url" value={link} required dir="ltr" onChange={event => setLink(event.target.value)} placeholder="https://github.com/owner/project"/>
            </label>
            <div className="actions">
              <button className="btn btn-primary" type="submit" disabled={busy}>{busy ? 'جارٍ الإضافة…' : 'إضافة'}</button>
              <button className="btn" type="button" onClick={() => { setAddOpen(false); setFeedback(null); }}>إغلاق</button>
            </div>
            {feedback && <div role="status"><p className="muted">{feedback.plain}</p><ErrorDetails key={feedback.detail} detail={feedback.detail} /></div>}
            {mine.length > 0 && (
              <div className="mine">
                <p className="muted">برامج أضفتها</p>
                {mine.map(p => (
                  <div className="mine-row" key={p.id}>
                    <bdi dir="ltr">{shortName(p)}</bdi>
                    {removing === p.id
                      ? <button type="button" className="btn btn-danger" onClick={() => { setRemoving(null); setFeedback(null); onRemove(p.id).catch(error => setFeedback(plainFailure(error, 'تعذرت الإزالة الآن، حاول بعد قليل.'))); }}>تأكيد الإزالة</button>
                      : <button type="button" className="btn" onClick={() => setRemoving(p.id)}>إزالة</button>}
                  </div>
                ))}
              </div>
            )}
          </form>
        ) : (
          <div className="row-center">
            <button type="button" className="btn btn-add btn-add-program" onClick={() => setAddOpen(true)}><Icon name="plus" />إضافة برنامج</button>
            {!isDemo && <button type="button" className={'btn btn-add' + (weekly === 'copied' ? ' is-copied' : weekly === 'failed' ? ' is-failed' : '')} disabled={weekly === 'loading'} aria-busy={weekly === 'loading'} onClick={() => void copyWeekly()}>
                {weekly !== 'copied' && <Icon name="calendar" />}{weekly === 'copied' ? 'نُسخ تقرير الأسبوع' : weekly === 'failed' ? 'تعذر جلب التقرير' : 'تقرير الأسبوع'}
              </button>}
            {rows.length > 0 && <button type="button" className={'btn btn-add' + (csvCopied ? ' is-copied' : '')} onClick={() => void copyCsv()}>
                {!csvCopied && <Icon name="copy" />}{csvCopied ? 'نُسخ الجدول' : 'جدول CSV'}
              </button>}
          </div>
        )}

        <footer className="foot"><Mark size={18} /><span>أوربت يراقب ويقترح فقط، ولا يعدّل برامجك.</span></footer>
      </div>
    </main>
  );
}
