'use client'
import Link from 'next/link'
import { useEffect, useState } from 'react'
import type { Title } from '@/lib/catalog'
import { useDen } from '@/lib/den'
import { same } from '@/lib/folder'
import { Icon } from './icons'
import { Backdrop, linkTo } from './Posters'

export function Watchlist({ title }: { title: Title }) {
  const { watchlist, toggle } = useDen()
  const on = watchlist.some((w) => same(w, title))
  return <button className="quiet" aria-pressed={on} onClick={() => toggle(title)}><Icon name={on ? 'check' : 'plus'} />{on ? 'In watchlist' : 'Watchlist'}</button>
}

/** The title's own lettering when the catalog has it, else its name. */
export function Name({ title, level: H = 'h2' }: { title: Title; level?: 'h1' | 'h2' }) {
  const [broken, setBroken] = useState(false)
  return <H>{title.logo && !broken ? <img className="lettering" src={title.logo} alt={title.name} referrerPolicy="no-referrer" onError={() => setBroken(true)} /> : title.name}</H>
}

/** A few titles large, one at a time. */
export function Hero({ items }: { items: Title[] }) {
  const { play, find, playing, notice } = useDen()
  const [at, setAt] = useState(0)
  const [held, setHeld] = useState(false)
  const still = held || !!playing || !!notice || items.length < 2
  useEffect(() => {
    if (still || matchMedia('(prefers-reduced-motion: reduce)').matches) return
    const timer = setInterval(() => { if (!document.hidden) setAt((n) => (n + 1) % items.length) }, 9000)
    return () => clearInterval(timer)
  }, [still, items.length])
  const t = items[at % Math.max(1, items.length)]
  if (!t) return <div className="hero waiting" />
  return (
    <section className="hero" aria-label="Featured" onPointerEnter={() => setHeld(true)} onPointerLeave={() => setHeld(false)} onFocus={() => setHeld(true)} onBlur={() => setHeld(false)}>
      <Backdrop key={t.id} src={t.background} />
      <div className="words">
        <Name key={t.id} title={t} />
        <p className="facts">{[find(t) && 'In your folder', t.kind === 'movie' ? 'Movie' : 'Show', t.year, t.genres?.[0], t.score && `IMDb ${t.score}`].filter(Boolean).join(' · ')}</p>
        {t.about && <p className="about">{t.about}</p>}
        <div className="actions">
          <button onClick={() => play(t)}><Icon name="play" />Play</button>
          <Watchlist title={t} />
          <Link className="button quiet more" href={linkTo(t)}>Details</Link>
        </div>
      </div>
      {items.length > 1 && (
        <div className="dots">{items.map((i, n) => <button key={i.id} aria-label={i.name} aria-current={n === at} onClick={() => setAt(n)} />)}</div>
      )}
    </section>
  )
}
