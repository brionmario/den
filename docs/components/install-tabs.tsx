'use client';

import { Check, Copy, House, Laptop, Smartphone, Tablet, Tv, type LucideIcon } from 'lucide-react';
import { useState } from 'react';

interface Way {
  label: string;
  icon: LucideIcon;
  commands: string[];
  hint: string;
}

/** The commands of the docs' "Get started" page: change the two together. */
const WAYS: Way[] = [
  {
    label: 'Computer',
    icon: Laptop,
    commands: ['git clone https://github.com/brionmario/den.git', 'cd den && make computer'],
    hint: 'Do this first, on the Mac or Linux computer that has your videos. Then watch in any browser at home.',
  },
  { label: 'iPhone or iPad', icon: Tablet, commands: ['make iphone'], hint: 'From a Mac with Xcode, with the device connected.' },
  { label: 'Android phone', icon: Smartphone, commands: ['make android'], hint: 'With the phone connected and USB debugging on.' },
  { label: 'Android TV', icon: Tv, commands: ['make tv'], hint: 'Over your home network.' },
  { label: 'Everything', icon: House, commands: ['git clone https://github.com/brionmario/den.git', 'cd den && make'], hint: 'This computer first, then it asks about each phone, tablet and TV in turn.' },
];

export function InstallTabs() {
  const [active, setActive] = useState(0);
  const [copied, setCopied] = useState('');
  const way = WAYS[active];

  const copy = async (command: string) => {
    try {
      await navigator.clipboard.writeText(command);
      setCopied(command);
      setTimeout(() => setCopied(''), 2000);
    } catch {
      // No clipboard here: the command can still be selected.
    }
  };

  return (
    <div className="w-full max-w-xl">
      <div role="group" aria-label="Where to put Den" className="flex flex-wrap gap-2">
        {WAYS.map(({ icon: Icon, label }, i) => (
          <button
            key={label}
            type="button"
            aria-pressed={i === active}
            onClick={() => setActive(i)}
            className="inline-flex min-h-10 items-center gap-2 rounded-full border border-fd-border bg-fd-card px-4 text-sm text-fd-muted-foreground transition-colors hover:text-fd-foreground aria-pressed:border-fd-primary aria-pressed:text-fd-foreground"
          >
            <Icon className="size-4" aria-hidden />
            {label}
          </button>
        ))}
      </div>
      <div className="mt-3 divide-y divide-fd-border rounded-xl border border-fd-border bg-fd-card">
        {way.commands.map((command) => (
          <div key={command} className="flex items-center gap-3 py-2 pl-4 pr-2">
            <code className="min-w-0 flex-1 font-mono text-sm leading-6 wrap-anywhere text-fd-foreground">{command}</code>
            <button
              type="button"
              onClick={() => copy(command)}
              aria-label={copied === command ? 'Copied' : `Copy ${command}`}
              className="inline-flex size-10 shrink-0 items-center justify-center rounded-lg text-fd-muted-foreground transition-colors hover:bg-fd-accent hover:text-fd-foreground"
            >
              {copied === command ? <Check className="size-4 text-fd-primary" /> : <Copy className="size-4" />}
            </button>
          </div>
        ))}
      </div>
      <p className="mt-2 min-h-10 text-sm text-fd-muted-foreground">{way.hint}</p>
    </div>
  );
}
