'use client'
import { useSearchParams } from 'next/navigation'
import { useEffect, useState } from 'react'
import Link from 'next/link'
import { GENRES, search, useLoaded, type Title } from '@/lib/catalog'
import { useDen } from '@/lib/den'
import { same } from '@/lib/folder'
import * as tmdb from '@/lib/tmdb'
import { key } from '@/lib/names'
import { Poster, TmdbCredit } from './Posters'

export function Search() {
  const { mine, tmdb: pass, rules, searches, searched, clearSearches } = useDen()
  const [words, setWords] = useState(useSearchParams().get('q') ?? '')
  const [settled, setSettled] = useState(words.trim())
  useEffect(() => {
    const timer = setTimeout(() => {
      const q = words.trim()
      setSettled(q)
      // Back from a title comes back to these results.
      history.replaceState(history.state, '', q ? `/search?q=${encodeURIComponent(q)}` : '/search')
    }, 350)
    return () => clearTimeout(timer)
  }, [words])
  const asking = settled.length > 1
  const { data, failed, again } = useLoaded(asking && pass !== null ? `${settled.toLowerCase()}|${pass}` : null, async () => {
    const [movies, shows] = await Promise.all([search('movie', settled), search('series', settled)])
    // The best of each in turn, exact names first.
    const mixed = Array.from({ length: Math.max(movies.length, shows.length) }, (_, i) => [movies[i], shows[i]]).flat().filter((t): t is Title => !!t)
    const exact = (t: Title) => (key(t.name) === key(settled) ? 0 : 1)
    return mixed.sort((a, b) => exact(a) - exact(b)).slice(0, 60)
  })
  // What the catalog hasn't got, on its own, so neither waits for the other.
  const more = useLoaded(asking && pass ? `${settled.toLowerCase()}|${pass}` : null, () => tmdb.search(pass!, settled))
  const typed = key(words)
  const own = typed ? mine.filter((t) => key(t.name).includes(typed)) : []
  const others = (data ?? []).filter((t) => !mine.some((m) => same(m, t)))
  const extra = (more.data ?? []).filter((t) => ![...mine, ...(data ?? [])].some((m) => same(m, t)))
  const about = (t: Title) => [t.year, t.kind === 'movie' ? 'Movie' : 'Show'].filter(Boolean).join(' · ')
  return (
    <main className="page">
      <h1 className="unseen">Search</h1>
      <input className="search" type="search" aria-label="Search movies and shows" placeholder="Movies and shows" autoComplete="off" autoFocus value={words} onChange={(e) => setWords(e.target.value)} />
      {/* A search is kept once it led somewhere. */}
      <div className="shelves" onClickCapture={(e) => { if (typed && (e.target as Element).closest('.poster')) searched(words) }}>
        {!typed && rules.searches && searches.length > 0 && (
          <section><div className="heading"><h2>Recent searches</h2><button className="link" onClick={clearSearches}>Clear</button></div>
            <div className="chips wrap">{searches.map((q) => <button key={q} onClick={() => setWords(q)}>{q}</button>)}</div>
          </section>
        )}
        {own.length > 0 && <section><h2>In your folder</h2><div className="grid">{own.map((t) => <Poster key={t.id} title={t} caption={about(t)} />)}</div></section>}
        {typed && extra.length > 0 && <section><h2>More from TMDB</h2><div className="grid">{extra.map((t) => <Poster key={t.id} title={t} caption={about(t)} />)}</div><TmdbCredit /></section>}
        {asking && more.failed && <p className="muted">TMDB couldn&apos;t be searched. <button className="link" onClick={more.again}>Try again</button></p>}
        {typed && others.length > 0 && <section><h2>Not in your folder</h2><div className="grid">{others.map((t) => <Poster key={t.id} title={t} caption={about(t)} />)}</div></section>}
        {asking && failed && <p className="muted">The catalog couldn&apos;t be searched. <button className="link" onClick={again}>Try again</button></p>}
        {asking && !failed && !data && <div className="end"><span className="spinner" role="status" aria-label="Searching" /></div>}
        {asking && data && (!pass || more.data) && !own.length && !others.length && !extra.length && <div className="empty"><p>Nothing matches &ldquo;{settled}&rdquo;. Check the spelling, or try fewer words.</p></div>}
        {!typed && (['movie', 'series'] as const).map((k) => (
          <section key={k}><h2>{k === 'movie' ? 'Movies by genre' : 'Shows by genre'}</h2>
            <div className="chips wrap">{GENRES[k].map((g) => <Link key={g} href={`${k === 'movie' ? '/movies' : '/shows'}?genre=${g}`}>{g}</Link>)}</div>
          </section>
        ))}
      </div>
    </main>
  )
}
