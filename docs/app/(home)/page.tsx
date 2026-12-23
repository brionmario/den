import {
  ArrowRight, Captions, FolderOpen, Heart, History, Lock, MonitorPlay, Palette, Users, type LucideIcon,
} from 'lucide-react';
import type { Metadata } from 'next';
import Image from 'next/image';
import Link from 'next/link';
import { InstallTabs } from '@/components/install-tabs';
import { DenLogo } from '@/components/logo';
import { repo } from '@/lib/shared';
import browser from '@/public/img/browser-movies.webp';
import ipad from '@/public/img/ipad-home.webp';
import phone from '@/public/img/phone-home.webp';
import tv from '@/public/img/tv-home.webp';

export const metadata: Metadata = {
  description:
    'Share a folder on your computer, type a six-digit code, and your films and shows appear with their artwork on your phone, tablet, TV and in a browser. Free and open source.',
};

const FEATURES: { icon: LucideIcon; title: string; body: string }[] = [
  { icon: FolderOpen, title: 'Posters and details, never a guess', body: 'Each file is matched to its title by name and year. One that can’t be matched for certain keeps its own name.' },
  { icon: History, title: 'Picks up where you were', body: 'Progress, watched episodes, a Watchlist, and the next episode when the credits start.' },
  { icon: Users, title: 'A profile each', body: 'Everyone has their own watchlist, history and accent colour, the same on their phone, tablet and browser.' },
  { icon: Captions, title: 'Subtitles from your folder', body: 'A subtitle file beside a video is offered in the player, and comes on by itself in your language.' },
  { icon: Palette, title: 'Your accent colour', body: 'Ink, Violet, Aurora, Velvet or Ember. Each profile picks one, and it colours the whole app.' },
  { icon: Lock, title: 'Yours alone', body: 'No account, no ads, no tracking. Only devices you pair can see the folder, over your home network.' },
];

const SCREENS = [
  { title: 'iPhone and iPad', body: 'A native app with Picture in Picture, AirPlay and lock-screen controls.', href: '/docs/iphone-ipad' },
  { title: 'Android phone', body: 'Its own app in Material 3, with the same profiles and colours.', href: '/docs/android' },
  { title: 'Android TV', body: 'Made for the remote. Pick up a film with one press.', href: '/docs/android' },
  { title: 'Any browser', body: 'Nothing to install. Open the address, type the code and watch.', href: '/docs/browser' },
];

const STEPS = [
  { title: 'Share a folder', body: 'Run one command on the computer that has your videos, and choose the folder.' },
  { title: 'Type the code', body: 'Open Den on another device at home and type the six digits your computer shows.' },
  { title: 'Watch', body: 'Your films and shows are there with their artwork. Stop on one device and go on with another.' },
];

const wrap = 'mx-auto w-full max-w-6xl px-5';
const link = 'inline-flex items-center gap-1.5 font-medium text-fd-primary underline-offset-4 hover:underline';

export default function Home() {
  return (
    <main className="flex flex-1 flex-col">
      <section className="overflow-hidden">
        <div className={`${wrap} grid gap-14 pb-20 pt-14 lg:grid-cols-[minmax(0,1fr)_minmax(0,1.15fr)] lg:items-center lg:pb-28 lg:pt-20`}>
          <div className="flex flex-col items-start gap-6">
            <h1 className="text-5xl font-semibold leading-[1.04] tracking-tight sm:text-6xl">
              Your films, in every room of the house.
            </h1>
            <p className="max-w-xl text-lg text-fd-muted-foreground">
              Den plays the videos in a folder on your own computer. Type a six-digit code, and your films and shows appear
              with their artwork on your phone, tablet, TV and in a browser.
            </p>
            <InstallTabs />
            <div className="flex flex-wrap items-center gap-x-6 gap-y-3">
              <Link
                href="/docs/getting-started"
                className="inline-flex min-h-11 items-center gap-2 rounded-full bg-fd-primary px-6 font-semibold text-fd-primary-foreground transition-opacity hover:opacity-90"
              >
                Get started <ArrowRight className="size-4" aria-hidden />
              </Link>
              <a href={repo} className={link}>View on GitHub</a>
            </div>
          </div>

          <div className="relative pb-10 pr-6 sm:pr-10">
            <div className="rounded-2xl bg-[#08040f] p-2 shadow-2xl shadow-[#1b1238]/30 sm:p-3 lg:w-[118%]">
              <Image src={tv} alt="Den on a TV: Cosmos Laundromat with its story and a Play button, and a row of films in your folder" className="rounded-lg" priority />
            </div>
            <div className="absolute bottom-0 right-0 w-[27%] rounded-[1.4rem] bg-[#08040f] p-1.5 shadow-xl shadow-[#1b1238]/40 lg:-right-4">
              <Image src={phone} alt="Den on an iPhone: a tall card for Tears of Steel with Play and Watchlist, and Continue watching below" className="rounded-[1.1rem]" priority />
            </div>
          </div>
        </div>
      </section>

      <section className="bg-[#1b1238] text-[#fbf0ff]">
        <div className={`${wrap} py-20`}>
          <h2 className="max-w-2xl text-4xl font-semibold tracking-tight">One folder. Whichever screen is nearest.</h2>
          <div className="mt-10 grid gap-6 md:grid-cols-2">
            <Image src={ipad} alt="Den on an iPad: a wide picture of Cosmos Laundromat above a Continue watching row" className="h-full rounded-2xl object-cover object-top" />
            <Image src={browser} alt="Den in a browser: the Movies page with Sintel and seven other films" className="h-full rounded-2xl object-cover object-top" />
          </div>
          <div className="mt-10 grid gap-x-8 gap-y-8 sm:grid-cols-2 lg:grid-cols-4">
            {SCREENS.map(({ title, body, href }) => (
              <div key={title}>
                <h3 className="text-xl font-semibold">
                  <Link href={href} className="underline-offset-4 hover:underline">{title}</Link>
                </h3>
                <p className="mt-2 text-[#d5c3e3]">{body}</p>
              </div>
            ))}
          </div>
        </div>
      </section>

      <section>
        <div className={`${wrap} py-20`}>
          <h2 className="text-4xl font-semibold tracking-tight">A home theatre, not a file list</h2>
          <div className="mt-10 grid gap-x-10 gap-y-10 sm:grid-cols-2 lg:grid-cols-3">
            {FEATURES.map(({ icon: Icon, title, body }) => (
              <div key={title}>
                <Icon className="size-7 text-fd-primary" strokeWidth={1.75} aria-hidden />
                <h3 className="mt-4 text-xl font-semibold">{title}</h3>
                <p className="mt-2 text-fd-muted-foreground">{body}</p>
              </div>
            ))}
          </div>
        </div>
      </section>

      <section className="bg-fd-secondary">
        <div className={`${wrap} grid gap-12 py-20 lg:grid-cols-[minmax(0,1fr)_minmax(0,1.3fr)] lg:items-start`}>
          <div>
            <h2 className="text-4xl font-semibold tracking-tight">From folder to film in three steps</h2>
            <p className="mt-4 max-w-md text-fd-muted-foreground">
              There is nothing to download yet: you build Den from its source, and the script does it for you. It asks before
              it installs anything.
            </p>
            <Link href="/docs/getting-started" className={`${link} mt-6`}>
              Read the full steps <ArrowRight className="size-4" aria-hidden />
            </Link>
          </div>
          <ol className="divide-y divide-fd-border">
            {STEPS.map(({ title, body }, i) => (
              <li key={title} className="flex gap-6 py-6 first:pt-0 last:pb-0">
                <span className="font-title text-4xl font-semibold leading-none text-fd-primary">{i + 1}</span>
                <div>
                  <h3 className="text-xl font-semibold">{title}</h3>
                  <p className="mt-1 text-fd-muted-foreground">{body}</p>
                </div>
              </li>
            ))}
          </ol>
        </div>
      </section>

      <section>
        <div className={`${wrap} flex flex-col items-start gap-5 py-20`}>
          <MonitorPlay className="size-9 text-fd-primary" strokeWidth={1.5} aria-hidden />
          <h2 className="max-w-2xl text-4xl font-semibold tracking-tight">Free, and open source</h2>
          <p className="max-w-2xl text-lg text-fd-muted-foreground">
            Every line is on GitHub under the Apache 2.0 licence. Read how it works, build it yourself, or help make it better.
          </p>
          <a href={`${repo}/issues`} className={link}>Report a problem or suggest something</a>
        </div>
      </section>

      <footer className="border-t border-fd-border text-sm text-fd-muted-foreground">
        <div className={`${wrap} flex flex-wrap items-center justify-between gap-x-8 gap-y-5 py-10`}>
          <DenLogo height={30} className="text-fd-foreground" />
          <nav aria-label="Footer" className="flex flex-wrap gap-x-6 gap-y-3">
            <Link href="/docs" className="hover:text-fd-foreground">Documentation</Link>
            <Link href="/docs/roadmap" className="hover:text-fd-foreground">Roadmap</Link>
            <a href={repo} className="hover:text-fd-foreground">GitHub</a>
            <a href={`${repo}/blob/main/LICENSE`} className="hover:text-fd-foreground">Apache 2.0 License</a>
          </nav>
          <span className="inline-flex items-center gap-1.5">
            Made with
            <Heart className="size-4 fill-fd-primary text-fd-primary" aria-label="love" />
            by
            <a href="https://github.com/brionmario" className="text-fd-foreground hover:text-fd-primary">Brion Mario</a>
          </span>
        </div>
      </footer>
    </main>
  );
}
