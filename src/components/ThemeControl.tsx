import React, { useEffect, useRef, useState } from 'react';
import { THEME_OPTIONS, type ThemePref } from '../lib/theme';
import { Icon, type IconName } from './Mark';

const ICONS: Record<ThemePref, IconName> = { auto: 'auto', light: 'sun', dark: 'moon' };

type Props = { pref: ThemePref; onChange: (pref: ThemePref) => void };

/** «المظهر» على شاشة الدخول: ثلاثة خيارات ظاهرة دائمًا (تلقائي، نهاري، ليلي). */
export function ThemeSegmented({ pref, onChange }: Props) {
  return (
    <div className="theme-seg" role="radiogroup" aria-labelledby="orbit-theme-seg-label">
      <span id="orbit-theme-seg-label" className="theme-seg-label">المظهر</span>
      <div className="theme-seg-options">
        {THEME_OPTIONS.map(option => (
          <button
            key={option.value}
            type="button"
            role="radio"
            aria-checked={pref === option.value}
            className={'theme-seg-btn' + (pref === option.value ? ' is-active' : '')}
            onClick={() => onChange(option.value)}
          >
            <Icon name={ICONS[option.value]} size={15} />{option.label}
          </button>
        ))}
      </div>
    </div>
  );
}

/** «المظهر» في شريط اللوحة: زرٌّ يفتح قائمة صغيرة بالخيارات الثلاثة، مثل قائمة التنبيهات. */
export function ThemeMenu({ pref, onChange }: Props) {
  const [open, setOpen] = useState(false);
  const wrapRef = useRef<HTMLDivElement>(null);
  const current = THEME_OPTIONS.find(option => option.value === pref) ?? THEME_OPTIONS[0];

  useEffect(() => {
    if (!open) return;
    const close = (event: Event) => { if (!wrapRef.current?.contains(event.target as Node)) setOpen(false); };
    const onKey = (event: KeyboardEvent) => { if (event.key === 'Escape') setOpen(false); };
    document.addEventListener('pointerdown', close);
    document.addEventListener('keydown', onKey);
    return () => { document.removeEventListener('pointerdown', close); document.removeEventListener('keydown', onKey); };
  }, [open]);

  return (
    <div className="bell-wrap theme-wrap" ref={wrapRef}>
      <button
        type="button"
        className="btn"
        onClick={() => setOpen(value => !value)}
        aria-haspopup="menu"
        aria-expanded={open}
        aria-label={`المظهر: ${current.label}`}
        title={`المظهر: ${current.label}`}
      >
        <Icon name={ICONS[pref]} /><span className="btn-label">المظهر</span>
      </button>
      {open && (
        <div className="bell-menu theme-menu" role="menu" aria-label="المظهر">
          <p className="theme-menu-title" aria-hidden="true">المظهر</p>
          {THEME_OPTIONS.map(option => (
            <button
              key={option.value}
              type="button"
              role="menuitemradio"
              aria-checked={pref === option.value}
              className={pref === option.value ? 'is-active' : undefined}
              onClick={() => { onChange(option.value); setOpen(false); }}
            >
              <span className="theme-menu-row"><Icon name={ICONS[option.value]} size={16} />{option.label}{pref === option.value && <Icon name="check" size={16} />}</span>
              {option.value === 'auto' && <small>يتبع مظهر جهازك</small>}
            </button>
          ))}
        </div>
      )}
    </div>
  );
}
