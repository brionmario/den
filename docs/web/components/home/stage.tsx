'use client';

import { AppWindow, ArrowRight, Smartphone, Tablet, Tv, type LucideIcon } from 'lucide-react';
import Link from 'next/link';
import { useEffect, useRef } from 'react';
import { basePath, repo } from '@/lib/shared';
import { AndroidIcon } from './android-icon';
import { appAt, DEVICES, LAST, transformAt, within, wordsAt, type Device } from './scenes';
import { SCREENS } from './screens';
import css from './stage.module.css';

const ABOUT: Record<Device, { name: string; icon: LucideIcon | typeof AndroidIcon; title: string; body: string; href: string; more: string; points: [string, string, string] }> = {
  tv: {
    name: 'TV', icon: Tv, title: 'The big screen first', href: '/docs/android#android-tv', more: 'Put Den on a TV',
    body: 'Films from your own computer, on the wall. Made for the remote: OK to play, Back when you’re done.',
    points: ['Your newest film, up front', 'Starts where you stopped', 'Shows, with their seasons'],
  },
  browser: {
    name: 'Browser', icon: AppWindow, title: 'Any browser will do', href: '/docs/browser', more: 'Watch in a browser',
    body: 'Nothing to install. Open the address, type the code and watch. What a browser can’t play is converted on the way.',
    points: ['Artwork is added for you', 'Added while you were asleep', 'New films and old favourites'],
  },
  ipad: {
    name: 'iPad', icon: Tablet, title: 'Curl up with it', href: '/docs/iphone-ipad', more: 'Put Den on an iPad',
    body: 'A native app with Picture in Picture and AirPlay, for the big screen on your lap.',
    points: ['Save it for later', 'Starts where you stopped', 'Shows, with their seasons'],
  },
  iphone: {
    name: 'iPhone', icon: Smartphone, title: 'Finish it in bed', href: '/docs/iphone-ipad', more: 'Put Den on an iPhone',
    body: 'Your place, your watchlist and your colour come along, because your computer keeps them.',
    points: ['Play it, or save it for later', 'Everyone keeps their own place', 'Your own picture and colour'],
  },
  android: {
    name: 'Android', icon: AndroidIcon, title: 'Android, too', href: '/docs/android', more: 'Put Den on an Android phone',
    body: 'Its own app, made for touch, with the same profiles as the iPhone and the browser.',
    points: ['The same watchlist as your iPhone', 'Starts where you stopped', 'Find any film or show'],
  },
};
const BROWSERS = ['Safari', 'Chrome', 'Brave'];

function Frame({ device }: { device: Device }) {
  const screen = <div className={css.screen}>{SCREENS[device]}</div>;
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
      points: [...el.querySelectorAll<HTMLElement>(`[data-points=${box.dataset.device}] li`)],
    }));
    const words = all('words');
    const marks = all('mark');
    let shown = -1; // What is drawn now; it follows the scroll with a little delay.
    let frame = 0;
    let last = 0;

    const draw = (now: number) => {
      // The same pace at any frame rate. After a rest there is no last frame to count from.
      const follow = 1 - Math.exp(-Math.min(50, last ? now - last : 16) / 110);
      last = now;
      frame = 0;
      if (still.matches) return;
      const { top, height } = el.getBoundingClientRect();
      const target = Math.min(LAST, Math.max(0, (-top / (height - innerHeight)) * LAST));
      shown = shown < 0 || Math.abs(target - shown) < 0.0004 ? target : shown + (target - shown) * follow;
      // Each part is set on its own, not through a variable on the device, which would style everything in it again.
      for (const { box, device, page, shade, points } of devices) {
        const app = appAt(device, shown);
        Object.assign(box.style, transformAt(device, shown, wide.matches));
        page.style.transform = `translate3d(0, ${-app.y.toFixed(3)}cqw, 0)`;
        shade.style.opacity = String(Math.min(1, app.y / 12));
        points.forEach((point, i) => point.toggleAttribute('data-on', i === app.point));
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
      else last = 0;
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
          const { title, body, points, href, more } = ABOUT[device];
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
              <ul className={css.points} data-points={device}>{points.map((point) => <li key={point}>{point}</li>)}</ul>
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
