'use client';

import { AppWindow, ArrowRight, Smartphone, Tablet, Tv, type LucideIcon } from 'lucide-react';
import Link from 'next/link';
import { useEffect, useRef } from 'react';
import { basePath, repo } from '@/lib/shared';
import { AndroidIcon } from './android-icon';
import { appAt, DEVICES, LAST, transformAt, within, wordsAt, type Device } from './scenes';
import { SCREENS } from './screens';
import css from './stage.module.css';

/** A place on the screen in percent, the side its words are on, and the words. */
type Note = [x: number, y: number, side: 'left' | 'right', words: string];

const ABOUT: Record<Device, { name: string; icon: LucideIcon | typeof AndroidIcon; title: string; body: string; href: string; more: string; notes: Note[] }> = {
  tv: {
    name: 'TV', icon: Tv, title: 'The big screen first', href: '/docs/android#android-tv', more: 'Put Den on a TV',
    body: 'Films from your own computer, on the wall. Made for the remote: OK to play, Back when you’re done.',
    notes: [[9, 70.5, 'right', 'OK on the remote plays it'], [18, 86, 'right', 'Starts where you stopped'], [36, 62, 'right', 'Shows, with their seasons']],
  },
  browser: {
    name: 'Browser', icon: AppWindow, title: 'Any browser will do', href: '/docs/browser', more: 'Watch in a browser',
    body: 'Nothing to install. Open the address, type the code and watch. What a browser can’t play is converted on the way.',
    notes: [[53, 42, 'right', 'Artwork is added for you'], [15, 54, 'right', 'Added while you were asleep'], [66, 68, 'left', 'New films and old favourites']],
  },
  ipad: {
    name: 'iPad', icon: Tablet, title: 'Curl up with it', href: '/docs/iphone-ipad', more: 'Put Den on an iPad',
    body: 'A native app with Picture in Picture and AirPlay. Continue watching starts where you stopped.',
    notes: [[17, 60.5, 'right', 'Save it for later'], [17, 52.5, 'right', 'Starts where you stopped'], [42, 68, 'right', 'Shows, with their seasons']],
  },
  iphone: {
    name: 'iPhone', icon: Smartphone, title: 'Finish it in bed', href: '/docs/iphone-ipad', more: 'Put Den on an iPhone',
    body: 'Your place, your watchlist and your colour come along, because your computer keeps them.',
    notes: [[76, 60.5, 'right', 'Play it, or save it for later'], [22, 57, 'left', 'Everyone keeps their own place'], [89, 8, 'right', 'Your own picture and colour']],
  },
  android: {
    name: 'Android', icon: AndroidIcon, title: 'Android, too', href: '/docs/android', more: 'Put Den on an Android phone',
    body: 'Its own app, made for touch, with the same profiles as the iPhone and the browser.',
    notes: [[44, 54, 'right', 'The same watchlist as your iPhone'], [42, 51.5, 'right', 'Starts where you stopped'], [90, 94, 'right', 'Find any film or show']],
  },
};
const BROWSERS = ['Safari', 'Chrome', 'Brave'];

function Frame({ device }: { device: Device }) {
  const screen = (
    <div className={css.screen}>
      {SCREENS[device]}
      {ABOUT[device].notes.map(([x, y, side, words]) => (
        <div key={words} className={css.note} data-note data-side={side} style={{ left: `${x}%`, top: `${y}%` }}><i /><span>{words}</span></div>
      ))}
    </div>
  );
  if (device === 'tv') return <><div className={css.tv}>{screen}</div><div className={css.feet} /></>;
  if (device === 'browser')
    return <div className={css.browser}><div className={css.bar}><i /><i /><i /><span>my-mac.local:8642</span></div>{screen}</div>;
  return <div className={css[device]}>{screen}{device === 'ipad' ? null : <b className={css.camera} />}</div>;
}

/** One stage that stays put while the page scrolls. The devices take turns on it, and the app on each one scrolls too. */
export function Stage() {
  const root = useRef<HTMLElement>(null);

  useEffect(() => {
    const el = root.current!;
    const wide = matchMedia('(min-width: 900px)');
    const still = matchMedia('(prefers-reduced-motion: reduce)');
    const all = (name: string) => [...el.querySelectorAll<HTMLElement>(`[data-${name}]`)];
    const devices = all('device').map((box) => ({
      box,
      device: box.dataset.device as Device,
      page: box.querySelector<HTMLElement>('[data-page]')!,
      shade: box.querySelector<HTMLElement>('[data-shade]')!,
      notes: [...box.querySelectorAll<HTMLElement>('[data-note]')],
    }));
    const words = all('words');
    const marks = all('mark');
    let shown = -1; // What is drawn now; it follows the scroll with a little delay.
    let frame = 0;
    let last = 0;

    const draw = (now: number) => {
      const follow = 1 - Math.exp(-Math.min(100, now - last) / 85); // The same pace at any frame rate.
      last = now;
      frame = 0;
      if (still.matches) return;
      const { top, height } = el.getBoundingClientRect();
      const target = Math.min(LAST, Math.max(0, (-top / (height - innerHeight)) * LAST));
      shown = shown < 0 || Math.abs(target - shown) < 0.002 ? target : shown + (target - shown) * follow;
      // Each part is set on its own, not through a variable on the device, which would style everything in it again.
      for (const { box, device, page, shade, notes } of devices) {
        const app = appAt(device, shown);
        Object.assign(box.style, transformAt(device, shown, wide.matches));
        page.style.transform = `translate3d(0, ${-app.y.toFixed(3)}cqw, 0)`;
        shade.style.opacity = String(Math.min(1, app.y / 12));
        notes.forEach((note, i) => note.toggleAttribute('data-on', app.notes[i]));
      }
      words.forEach((w, i) => {
        const opacity = wordsAt(i, shown);
        w.style.opacity = String(opacity);
        w.style.visibility = opacity ? 'visible' : 'hidden';
      });
      marks.forEach((m, i) => {
        m.style.setProperty('--seen', String(within(DEVICES[i], shown)));
        if (Math.round(shown) === i + 1) m.setAttribute('aria-current', 'step');
        else m.removeAttribute('aria-current');
      });
      el.style.setProperty('--marks', String(Math.min(1, Math.max(0, shown * 5 - 1.9))));
      el.style.setProperty('--marks-shown', shown < 0.39 ? 'hidden' : 'visible');
      if (shown !== target) frame = requestAnimationFrame(draw);
    };
    const ask = () => { frame ||= requestAnimationFrame(draw); };

    ask();
    addEventListener('scroll', ask, { passive: true });
    addEventListener('resize', ask);
    still.addEventListener('change', ask);
    return () => {
      cancelAnimationFrame(frame);
      removeEventListener('scroll', ask);
      removeEventListener('resize', ask);
      still.removeEventListener('change', ask);
    };
  }, []);

  const go = (scene: number) => {
    const el = root.current!;
    const top = el.getBoundingClientRect().top + scrollY;
    scrollTo({ top: top + ((el.offsetHeight - innerHeight) * scene) / LAST, behavior: 'smooth' });
  };

  return (
    <section ref={root} className={css.stage} aria-label="Den on every screen">
      <div className={css.view}>
        <div className={css.hero} data-words>
          <h1>Your films, in every room of the house.</h1>
          <p>Den plays the videos in a folder on your own computer, with their artwork, on every screen at home.</p>
          <div className={css.actions}>
            <a href="#get-started" className={css.main}>Get started <ArrowRight aria-hidden /></a>
            <a href={repo} className={css.second}>View on GitHub</a>
          </div>
        </div>

        {DEVICES.map((device, i) => {
          const { title, body, href, more } = ABOUT[device];
          return (
            <div key={device} className={css.words} data-words style={{ order: i * 2 + 1 }}>
              <h2 className={device === 'android' ? css.withRobot : undefined}>{device === 'android' ? <AndroidIcon size="0.8em" className={css.robot} /> : null}{title}</h2>
              <p>{body}</p>
              {device === 'browser' ? (
                <div className={css.browsers}>
                  {BROWSERS.map((name) => <img key={name} src={`${basePath}/img/browsers/${name.toLowerCase()}.png`} alt={name} width={40} height={40} />)}
                  <span>and any other new one</span>
                </div>
              ) : null}
              <Link href={href}>{more} <ArrowRight aria-hidden /></Link>
            </div>
          );
        })}

        <div className={css.together} data-words>
          <h2>One folder. Every screen.</h2>
          <p>No account, no ads, no tracking. It all stays at home.</p>
        </div>

        <div className={css.devices} aria-hidden>
          {DEVICES.map((device, i) => (
            <div key={device} data-device={device} className={`${css.device} ${css[`${device}Size`]}`} style={{ ...transformAt(device, 0, true), order: i * 2 + 2 }}>
              <Frame device={device} />
            </div>
          ))}
        </div>

        <nav className={css.marks} aria-label="Screens">
          {DEVICES.map((device, i) => {
            const { icon: Icon, name } = ABOUT[device];
            return <button key={device} type="button" data-mark aria-label={name} title={name} onClick={() => go(i + 1)}><Icon size={19} strokeWidth={device === 'android' ? undefined : 1.6} /><i /></button>;
          })}
        </nav>
      </div>
    </section>
  );
}
