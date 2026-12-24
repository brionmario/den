'use client'
import { linkTo } from '@/lib/link'
import Link from 'next/link'
import { useRef, useState, type ReactNode } from 'react'
import { browse, useLoaded, type Kind, type List, type Title } from '@/lib/catalog'
import { useDen } from '@/lib/den'
import { current, label, partway } from '@/lib/folder'
import { Icon } from './icons'

export { linkTo }

/** A picture that leaves what is under it in place when it can't be loaded. */
export function Picture({ src, className, eager }: { src?: string; className?: string; eager?: boolean }) {
  const [broken, setBroken] = useState<string>()
  if (!src || broken === src) return null
  return <img src={src} className={className} alt="" loading={eager ? undefined : 'lazy'} fetchPriority={eager ? 'high' : undefined} decoding="async" referrerPolicy="no-referrer" onError={() => setBroken(src)} />
}

/** A wide picture behind a title: a small copy at once, then the full one over it. */
export function Backdrop({ src }: { src?: string }) {
  return (
    <div className="backdrop">
      <Picture src={src?.replace('/background/medium/', '/background/small/')} className="soft" eager />
      <Picture src={src} eager />
    </div>
  )
}

export function Poster({ title: t, caption }: { title: Title; caption?: string }) {
  return (
    <Link href={linkTo(t)} className="poster">
      <span className="art"><b>{t.name}</b><Picture src={t.poster} /></span>
      <span className="name">{t.name}</span>
      <small>{caption ?? [t.year, t.score && `${t.tmdb ? 'TMDB' : 'IMDb'} ${t.score}`].filter(Boolean).join(' · ')}</small>
    </Link>
  )
}

/** A row that scrolls sideways, with arrows for a mouse. */
export function Shelf({ title, children, kind = '' }: { title: string; children: ReactNode; kind?: string }) {
  const row = useRef<HTMLDivElement>(null)
  const move = (by: number) => row.current?.scrollBy({ left: by * row.current.clientWidth * 0.85, behavior: 'smooth' })
  return (
    <section className={`shelf ${kind}`}>
      <h2>{title}</h2>
      <div className="rail">
        <button className="arrow back" aria-label={`Back in ${title}`} tabIndex={-1} onClick={() => move(-1)}><Icon name="left" /></button>
        <div className="row" ref={row}>{children}</div>
        <button className="arrow on" aria-label={`More in ${title}`} tabIndex={-1} onClick={() => move(1)}><Icon name="right" /></button>
      </div>
    </section>
  )
}

/** TMDB asks for these words wherever its titles are used. */
export const TmdbCredit = () => <p className="credit">Some titles are from TMDB. This product uses the TMDB API but is not endorsed or certified by TMDB.</p>

export function TitleShelf({ title, items }: { title: string; items: Title[] }) {
  return items.length ? <Shelf title={title}>{items.map((t) => <Poster key={t.id} title={t} />)}</Shelf> : null
}

/** A row from the catalog. `ranked` counts the first ten down; `without` leaves out what another row shows. */
export function CatalogShelf({ title, kind, from = 'top', genre, ranked, without }: { title: string; kind: Kind; from?: List; genre?: string; ranked?: boolean; without?: Set<string> }) {
  const { data, failed, again } = useLoaded(`${kind}|${from}|${genre ?? ''}`, () => browse(kind, from, genre))
  if (failed) return <section className="shelf"><h2>{title}</h2><p className="muted">This couldn&apos;t load. <button className="link" onClick={again}>Try again</button></p></section>
  if (!data) return <Shelf title={title}>{Array.from({ length: 10 }, (_, i) => <span key={i} className="poster waiting"><span className="art" /></span>)}</Shelf>
  const items = data.filter((t) => !without?.has(t.id)).slice(0, ranked ? 10 : 30)
  if (!items.length) return null
  if (!ranked) return <TitleShelf title={title} items={items} />
  return (
    <Shelf title={title} kind="ranked">
      {items.map((t, i) => <div className="rank" key={t.id}><span aria-hidden="true">{i + 1}</span><Poster title={t} /></div>)}
    </Shelf>
  )
}

/** Videos left partway, newest first. A press goes on from there. */
export function ContinueShelf() {
  const { mine, places, hidden, hide, play } = useDen()
  const items = mine
    .filter((t) => !hidden.includes(t.id))
    .map((t) => ({ t, video: current(t, places) }))
    .map((x) => ({ ...x, place: places[x.video.item.id], started: x.t.files.map((f) => places[f.item.id]?.when ?? 0).reduce((a, b) => Math.max(a, b), 0) }))
    // An episode that comes after a finished one counts too.
    .filter(({ t, video, place, started }) => started > 0 && (partway(place) || (!place && video !== t.files[0])))
    .sort((a, b) => b.started - a.started)
  if (!items.length) return null
  return (
    <Shelf title="Continue watching" kind="wide">
      {items.map(({ t, video, place }) => (
        <div key={t.id} className="going">
        <button className="poster" onClick={() => play(t, video.episode === undefined ? undefined : { season: video.season!, episode: video.episode })}>
          <span className="art"><b>{t.name}</b><Picture src={t.background} /><span className="go"><Icon name="play" /></span>
            {partway(place) && <span className="progress"><i style={{ width: `${Math.min(100, (100 * place.at) / place.of)}%` }} /></span>}
          </span>
          <span className="name">{t.name}</span>
          <small>{[label(video), partway(place) ? `${Math.max(1, Math.round((place.of - place.at) / 60))} min left` : 'Next episode'].filter(Boolean).join(' · ')}</small>
        </button>
        {/* Its place stays, and playing it brings it back. */}
        <button className="round off" aria-label={`Remove ${t.name} from Continue watching`} title="Remove from Continue watching" onClick={() => hide(t)}><Icon name="close" /></button>
        </div>
      ))}
    </Shelf>
  )
}
