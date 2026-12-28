import { Heart } from 'lucide-react';
import type { Metadata } from 'next';
import Link from 'next/link';
import { Accents } from '@/components/home/accents';
import { Pairing } from '@/components/home/pairing';
import { Setup } from '@/components/home/setup';
import css from '@/components/home/setup.module.css';
import { Sources } from '@/components/home/sources';
import { Stage } from '@/components/home/stage';
import { DenLogo } from '@/components/logo';
import { repo } from '@/lib/shared';

export const metadata: Metadata = {
  description:
    'Share a folder on your computer, type a six-digit code, and your films and shows appear with their artwork on your phone, tablet, TV and in a browser. Free and open source.',
};

const wrap = 'mx-auto w-full max-w-7xl px-5 sm:px-8';
const section = `${wrap} py-[clamp(4.5rem,8vw,7rem)]`;
const heading = 'max-w-3xl text-[clamp(2.2rem,5vw,3.75rem)] font-semibold leading-[1.04] tracking-[-0.03em]';

export default function Home() {
  return (
    <div className="flex flex-1 flex-col">
      <Stage />

      <section className="bg-fd-card">
        <div className={section}>
          <h2 className={heading}>Your videos, from wherever you keep them.</h2>
          <Sources />
        </div>
      </section>

      <section>
        <div className={section}>
          <h2 className={heading}>Six digits, and your folder is a cinema.</h2>
          <Pairing />
        </div>
      </section>

      <section className="bg-fd-card">
        <div className={section}>
          <Accents />
        </div>
      </section>

      <Setup>
        <footer className={`dark ${css.footer} text-sm text-fd-muted-foreground`}>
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
      </Setup>
    </div>
  );
}
