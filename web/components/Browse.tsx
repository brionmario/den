'use client'
import Link from 'next/link'
import { useSearchParams } from 'next/navigation'
import { useEffect, useRef, useState } from 'react'
import { browse, GENRES, useLoaded, type Kind, type Title } from '@/lib/catalog'
import { useDen } from '@/lib/den'
import { CatalogShelf, Poster, TitleShelf } from './Posters'

export function Browse({ kind }: { kind: Kind }) {
  const { mine } = useDen()
  const wanted = useSearchParams().get('genre')
  const genre = GENRES[kind].find((g) => g === wanted)
  const base = kind === 'movie' ? '/movies' : '/shows'
  const noun = kind === 'movie' ? 'movies' : 'shows'
  const { data: popular } = useLoaded(kind, () => browse(kind))
  const shown = new Set(popular?.slice(0, 30).map((t) => t.id))
  return (
    <main className="page">
      <h1>{kind === 'movie' ? 'Movies' : 'Shows'}</h1>
      <div className="chips" role="group" aria-label="Genre">
        <Link href={base} replace scroll={false} aria-current={!genre || undefined}>All</Link>
        {GENRES[kind].map((g) => <Link key={g} href={`${base}?genre=${g}`} replace scroll={false} aria-current={g === genre || undefined}>{g}</Link>)}
      </div>
      {genre ? <GenreGrid key={genre} kind={kind} genre={genre} /> : (
        <div className="shelves">
          <TitleShelf title="In your folder" items={mine.filter((t) => t.kind === kind)} />
          <CatalogShelf title={`Popular ${noun}`} kind={kind} />
          <CatalogShelf title={`Featured ${noun}`} kind={kind} from="imdbRating" />
          {GENRES[kind].map((g) => <CatalogShelf key={g} title={g} kind={kind} genre={g} without={shown} />)}
        </div>
      )}
    </main>
  )
}

/** One genre, loading more as the end comes near. */
function GenreGrid({ kind, genre }: { kind: Kind; genre: string }) {
  const [items, setItems] = useState<Title[]>([])
  const [state, setState] = useState<'more' | 'loading' | 'failed' | 'end'>('more')
  const pages = useRef(0)
  const end = useRef<HTMLDivElement>(null)
  useEffect(() => {
    if (state !== 'more' || !end.current) return
    const watch = new IntersectionObserver(([e]) => {
      if (!e.isIntersecting) return
      watch.disconnect()
      setState('loading')
      browse(kind, 'top', genre, pages.current * 50).then((next) => {
        pages.current += 1
        setItems((old) => [...old, ...next.filter((t) => !old.some((o) => o.id === t.id))])
        setState(next.length && pages.current < 20 ? 'more' : 'end')
      }, () => setState('failed'))
    }, { rootMargin: '800px' })
    watch.observe(end.current)
    return () => watch.disconnect()
  }, [state, kind, genre])
  return (
    <>
      <div className="grid">{items.map((t) => <Poster key={t.id} title={t} />)}</div>
      <div ref={end} className="end">
        {state === 'failed' ? <p>This couldn&apos;t load. <button className="link" onClick={() => setState('more')}>Try again</button></p> : state !== 'end' && <span className="spinner" role="status" aria-label="Loading" />}
      </div>
    </>
  )
}
