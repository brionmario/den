'use client';

import { AppWindow, Folder, MonitorPlay, Smartphone, Tablet, Tv } from 'lucide-react';
import { useState } from 'react';
import { DenLogo } from '@/components/logo';
import { basePath } from '@/lib/shared';
import { AndroidIcon } from './android-icon';
import css from './sources.module.css';

const SCREENS = [
  { name: 'TV', icon: Tv }, { name: 'Browser', icon: AppWindow }, { name: 'iPad', icon: Tablet }, { name: 'iPhone', icon: Smartphone }, { name: 'Android', icon: AndroidIcon },
];

interface Source { name: string; tag: string; logo?: string; small?: boolean; title: string; body: string; browser: boolean; note: string }

/** An account whose key is added on the computer. The apps play from it; a browser doesn't. */
const account = (name: string, logo: string, small = false): Source => ({
  name, logo, small, tag: 'Your account', title: `Play from ${name}`, browser: false,
  body: `Add your key once on the computer, and every app plays from your ${name} account.`,
  note: 'You need your own account, and what you watch with it is up to you. A browser plays from your folder only.',
});

const SOURCES: Source[] = [
  {
    name: 'Local folder', tag: 'How Den starts', title: 'The videos you already have', browser: true,
    body: 'Choose a folder on your computer, and it is on every screen at home. Nothing in it is ever changed, and nothing leaves the house.',
    note: 'On a Mac, Linux or Windows computer.',
  },
  account('TorBox', 'torbox'),
  account('Real-Debrid', 'realdebrid'),
  account('AllDebrid', 'alldebrid', true),
];

const Mark = ({ source: { logo, small } }: { source: Source }) => (
  <span className={css.mark} data-logo={logo ? true : undefined} data-small={small || undefined}>
    {logo ? <img src={`${basePath}/img/sources/${logo}.png`} alt="" /> : <Folder strokeWidth={1.6} aria-hidden />}
  </span>
);

/** Where the videos can be: pick one to see what it does and which screens play from it. */
export function Sources() {
  const [picked, setPicked] = useState(0);
  const source = SOURCES[picked];

  return (
    <div className={css.sources}>
      <div role="group" aria-label="Where your videos are" className={css.list}>
        {SOURCES.map((s, i) => (
          <button key={s.name} type="button" aria-pressed={i === picked} onClick={() => setPicked(i)}><Mark source={s} />{s.name}<small>{s.tag}</small></button>
        ))}
      </div>
      <div className={css.panel} aria-live="polite">
        <div className={css.way} aria-hidden><Mark source={source} /><i /><DenLogo height={34} /><i /><MonitorPlay size={34} strokeWidth={1.5} /></div>
        <h3>{source.title}</h3>
        <p>{source.body}</p>
        <ul>
          {SCREENS.map(({ name, icon: Icon }) => {
            const plays = name !== 'Browser' || source.browser;
            return <li key={name} data-off={!plays || undefined}><Icon size={16} aria-hidden />{name}{plays ? null : <span className="sr-only"> doesn’t play from it</span>}</li>;
          })}
        </ul>
        <small>{source.note}</small>
      </div>
    </div>
  );
}
