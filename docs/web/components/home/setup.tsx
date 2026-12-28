'use client';

import { ArrowRight, House, Laptop, Smartphone, Tablet, Tv, type LucideIcon } from 'lucide-react';
import Link from 'next/link';
import { useState, type ReactNode } from 'react';
import { Cover } from './cover';
import css from './setup.module.css';
import type { TitleKey } from './titles';

const CLONE = 'git clone https://github.com/brionmario/den.git';

/** The commands of the docs' "Get started" page: change the two together. */
const WAYS: { label: string; icon: LucideIcon; commands: string[]; hint: string }[] = [
  { label: 'Everything', icon: House, commands: [CLONE, 'cd den && make'], hint: 'This computer first, then it asks about each phone, tablet and TV in turn.' },
  { label: 'Computer', icon: Laptop, commands: [CLONE, 'cd den && make computer'], hint: 'On the Mac or Linux computer that has your videos, before any other device. Then watch in any browser at home.' },
  { label: 'iPhone or iPad', icon: Tablet, commands: ['make iphone'], hint: 'From a Mac with Xcode, with the device connected.' },
  { label: 'Android phone', icon: Smartphone, commands: ['make android'], hint: 'With the phone connected and USB debugging on.' },
  { label: 'Android TV', icon: Tv, commands: ['make tv'], hint: 'Over your home network.' },
];

const WALL: TitleKey[][] = [
  ['jaws', 'charade', 'dune', 'friends', 'goldrush', 'thrones', 'haunted', 'matrix', 'kid', 'sinners'],
  ['severance', 'general', 'xfiles', 'friday', 'breaking', 'topgun', 'sherlock', 'interstellar', 'tlou', 'charade'],
  ['avatar', 'kid', 'jurassic', 'haunted', 'office', 'gladiator', 'goldrush', 'stranger', 'friday', 'pitt'],
  ['matrix', 'sherlock', 'barbie', 'charade', 'odyssey', 'titanic', 'general', 'lost', 'oppenheimer', 'thrones'],
  ['stranger', 'jaws', 'severance', 'goldrush', 'interstellar', 'friends', 'kid', 'dune', 'sherlock', 'barbie'],
];

/** The commands to set Den up, in front of a wall of covers. The wall goes on behind the page's footer, given as `children`. */
export function Setup({ children }: { children: ReactNode }) {
  const [picked, setPicked] = useState(0);
  const [copied, setCopied] = useState('');
  const way = WAYS[picked];

  const copy = async (command: string) => {
    try {
      await navigator.clipboard.writeText(command);
      setCopied(command);
      setTimeout(() => setCopied((now) => (now === command ? '' : now)), 2000);
    } catch {
      // No clipboard here: the command can still be selected.
    }
  };

  return (
    <div className={css.end}>
      <div className={css.wall} aria-hidden>
        {WALL.map((names, i) => <div key={i}>{names.map((name) => <Cover key={name} name={name} className={css.cover} lazy />)}</div>)}
      </div>
      <section id="get-started" className={css.setup}>
        <h2>Ready before the popcorn.</h2>
        <p>There is nothing to download yet: one command builds Den from its source, and asks before it installs anything.</p>
        <div role="group" aria-label="Where to put Den" className={css.ways}>
          {WAYS.map(({ label, icon: Icon }, i) => (
            <button key={label} type="button" aria-pressed={i === picked} onClick={() => setPicked(i)}><Icon size={18} aria-hidden />{label}</button>
          ))}
        </div>
        <div className={css.window}>
          <div className={css.dots} aria-hidden><i /><i /><i /></div>
          {way.commands.map((command) => (
            <div key={command} className={css.command}>
              <code>{command}</code>
              <button type="button" onClick={() => copy(command)} aria-label={copied === command ? 'Copied' : `Copy ${command}`}>{copied === command ? 'Copied' : 'Copy'}</button>
            </div>
          ))}
        </div>
        <p className={css.hint}>{way.hint}</p>
        <Link href="/docs/getting-started">Read the full steps <ArrowRight size={17} aria-hidden /></Link>
      </section>
      {children}
    </div>
  );
}
