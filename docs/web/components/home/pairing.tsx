'use client';

import { useEffect, useRef, useState } from 'react';
import { Cover } from './cover';
import css from './demos.module.css';
import { TITLES, type TitleKey } from './titles';

const CODE = '482913'; // Only for this page: a real server makes a new one every 10 minutes.
const FILMS: { name: TitleKey; file: string }[] = [
  { name: 'odyssey', file: 'The Odyssey (2026).mkv' },
  { name: 'stranger', file: 'Stranger Things S01E01.mkv' },
  { name: 'matrix', file: 'The Matrix (1999).mp4' },
  { name: 'friends', file: 'Friends S01E01.avi' },
  { name: 'dune', file: 'Dune Part Two (2024).mkv' },
  { name: 'jaws', file: 'Jaws (1975).avi' },
];

/** Type the code, and a folder of file names turns into films. It types itself the first time it is scrolled to. */
export function Pairing() {
  const [typed, setTyped] = useState('');
  const typing = useRef(0);
  const box = useRef<HTMLDivElement>(null);
  const arrival = useRef<IntersectionObserver>(null);
  const open = typed === CODE;
  const wrong = typed.length === CODE.length && !open;

  const type = (value: string) => {
    arrival.current?.disconnect(); // Once only, and never over what someone typed.
    clearInterval(typing.current);
    setTyped(value.replace(/\D/g, '').slice(0, CODE.length));
  };
  const typeForMe = () => {
    const still = matchMedia('(prefers-reduced-motion: reduce)').matches;
    type(still ? CODE : '');
    if (still) return;
    let n = 0;
    typing.current = window.setInterval(() => {
      setTyped(CODE.slice(0, ++n));
      if (n === CODE.length) clearInterval(typing.current);
    }, 130);
  };

  useEffect(() => {
    // Not at the very edge of the window, where it would be over before anyone looks.
    arrival.current = new IntersectionObserver(([entry]) => { if (entry.isIntersecting) typeForMe(); }, { rootMargin: '0px 0px -25% 0px' });
    arrival.current.observe(box.current!);
    return () => {
      arrival.current?.disconnect();
      clearInterval(typing.current);
    };
  }, []);

  return (
    <div className={css.pairing}>
      <div className={css.typing}>
        <p className={css.shown}>Your computer shows <b>{CODE.slice(0, 3)} {CODE.slice(3)}</b></p>
        <label htmlFor="pair-code">Type it here, as you would on your phone</label>
        <div ref={box} className={css.code} data-wrong={wrong || undefined}>
          <input id="pair-code" inputMode="numeric" autoComplete="off" value={typed} onChange={(e) => type(e.target.value)} aria-describedby="pair-says" />
          {[...CODE].map((_, i) => (
            <span key={i} aria-hidden data-next={i === typed.length || undefined}>{typed[i]}</span>
          ))}
        </div>
        <p id="pair-says" className={css.says} aria-live="polite">
          {open ? 'Paired. Six files, ready to watch.' : wrong ? 'That isn’t the code. Try 482 913.' : 'Until then, nobody sees what is in the folder.'}
        </p>
        <button type="button" className={css.pill} onClick={open ? () => type('') : typeForMe}>{open ? 'Start again' : 'Type it for me'}</button>
      </div>
      <ul className={css.films} data-open={open || undefined}>
        {FILMS.map(({ name, file }, i) => (
          <li key={name} aria-label={open ? TITLES[name].title : file}>
            <span className={css.file}>{file}</span>
            <Cover name={name} className={css.film} style={{ transitionDelay: open ? `${i * 70}ms` : '0ms' }} lazy />
          </li>
        ))}
      </ul>
    </div>
  );
}
