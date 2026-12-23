'use client';

import { Clapperboard, House, Play, Plus, Search, Sofa, Tv } from 'lucide-react';
import { useState, type CSSProperties } from 'react';
import { DenLogo } from '@/components/logo';
import { art } from './cover';
import css from './demos.module.css';

/** The five of AppTheme.swift, AppTheme.kt and themes.ts: change them together. */
const ACCENTS = [
  { name: 'Ink', background: '#08080a', wall: '#4a4a52', mid: '#8c8c95', accent: '#ffffff', text: '#f7f7f8' },
  { name: 'Violet', background: '#08080b', wall: '#3b3480', mid: '#8175e8', accent: '#c5bdfb', text: '#f2f0f8' },
  { name: 'Aurora', background: '#060d17', wall: '#14506a', mid: '#2fa59a', accent: '#b9f5b0', text: '#effaf6' },
  { name: 'Velvet', background: '#10040a', wall: '#5e1230', mid: '#b8224f', accent: '#ffb3b4', text: '#fff0ef' },
  { name: 'Ember', background: '#0d0908', wall: '#54231c', mid: '#d5482b', accent: '#ff9e6b', text: '#fff1e8' },
];
const WATCHING = [{ name: 'dune', seen: 62 }, { name: 'stranger', seen: 28 }, { name: 'matrix', seen: 80 }] as const;
const TABS = [{ icon: House, name: 'Home' }, { icon: Clapperboard, name: 'Movies' }, { icon: Tv, name: 'Shows' }, { icon: Sofa, name: 'My Den' }, { icon: Search, name: 'Search' }];

/** Pick a colour, and the phone beside it takes it. */
export function Accents() {
  const [picked, setPicked] = useState(1);
  const { background, wall, mid, accent, text } = ACCENTS[picked];

  return (
    <div className={css.accents}>
      <div className={css.phone} style={{ '--bg': background, '--wall': wall, '--accent': accent, '--text': text } as CSSProperties} aria-hidden>
        <DenLogo height={24} style={{ '--den-bar': wall } as CSSProperties} />
        <div className={css.card}>
          <img src={art('odyssey')} alt="" />
          <strong>The Odyssey</strong>
          <div><span className={css.play}><Play fill="currentColor" />Play</span><span className={css.add}><Plus />Watchlist</span></div>
        </div>
        <b>Continue watching</b>
        <div className={css.row}>
          {WATCHING.map(({ name, seen }) => (
            <span key={name}><img src={art(name)} alt="" /><i style={{ width: `${seen * 0.84}%` }} /></span>
          ))}
        </div>
        <div className={css.tabs}>{TABS.map(({ icon: Icon, name }) => <span key={name}><Icon />{name}</span>)}</div>
        <span className={css.glow} style={{ background: mid }} />
      </div>
      <div>
        <h2>Make it yours</h2>
        <p>Everyone at home gets a profile, with their own watchlist, their own place in every film, and a colour. Pick one.</p>
        <div className={css.colours} role="group" aria-label="Accent colour">
          {ACCENTS.map((a, i) => (
            <button key={a.name} type="button" aria-pressed={i === picked} onClick={() => setPicked(i)}>
              <i style={{ background: `linear-gradient(135deg, ${a.accent} 50%, ${a.mid} 50%)` }} />{a.name}
            </button>
          ))}
        </div>
      </div>
    </div>
  );
}
