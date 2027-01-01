'use client'
import Link from 'next/link'
import { useSearchParams } from 'next/navigation'
import { useEffect, useState } from 'react'
import { browse, detail, known, useLoaded, type Detail, type Episode, type Title } from '@/lib/catalog'
import { stage, useDen } from '@/lib/den'
import { asKind, current, label, partway, same, type Mine } from '@/lib/folder'
import * as tmdb from '@/lib/tmdb'
import { askedFor, wantKey, wantName } from '@/lib/wanted'
import { Name, Watchlist } from './Hero'
import { Icon, ImdbLogo } from './icons'
import { Backdrop, Picture, TitleShelf, TmdbCredit } from './Posters'

export function TitlePage() {
  const params = useSearchParams()
  const id = params.get('id') ?? ''
  const kind = asKind(params.get('kind'))
  const { mine, find, places, play, asked, queue, status, placeOf, mark, tmdb: pass } = useDen()
  const onTmdb = tmdb.numberOf(kind, id) !== null
  const listed = onTmdb || /^tt\d+$/.test(id)
  // One of TMDB's shows only while the account may ask there. One of IMDb's is asked of TMDB when the catalog hasn't got it.
  const { data, failed, again } = useLoaded(listed && pass !== null ? `${kind}|${id}|${pass}` : null, async () => {
    if (onTmdb) return pass ? tmdb.detail(pass, kind, id) : null
    const own = detail(kind, id)
    return pass ? (await own.catch(() => null)) ?? tmdb.detail(pass, kind, id) : own
  })
  const seen: Title | undefined = data ?? mine.find((m) => m.id === id) ?? known(id)
  const { data: like } = useLoaded(data?.tmdb || data?.genres?.[0] ? `like|${id}|${data.tmdb ? pass : ''}` : null,
    () => (data!.tmdb ? tmdb.like(pass!, kind, data!.tmdb) : browse(kind, 'top', data!.genres![0])))
  useEffect(() => { document.title = seen ? `${seen.name} · Den` : 'Den' }, [seen])  // Not a name that was hidden since.

  if (!seen) {
    if (listed && !failed && data === undefined) return <main><div className="hero waiting" /></main>
    if (!listed && status === 'loading') return <main><div className="hero waiting" /></main>
    return (
      <main className="message">
        <h1>{listed ? "This title couldn't load" : "This isn't in your folder any more"}</h1>
        <p>{listed ? 'The catalog has no page for it, or there is no internet connection.' : 'Put it back in the folder on your computer to see it here.'}</p>
        {listed ? <button onClick={again}>Try again</button> : <Link className="button" href="/">Go to Home</Link>}
      </main>
    )
  }
  const own = find(seen)
  const next = own && current(own, places)
  const place = next && partway(places[next.item.id])
  const watched = placeOf(seen)?.done
  const wanted = /^tt\d+$/.test(seen.id) || !seen.tmdb  // Else it can't go on the request list.
  const waiting = asked.filter((a) => same(a, seen))
  // The one being worked on, else the first.
  const requested = waiting.find((a) => queue?.some((q) => q.id === wantKey(a.id, a) && q.state === 'working')) ?? waiting[0]
  const coming = requested && stage(queue, wantKey(requested.id, requested))
  const progress = requested && `${requested.season === undefined ? '' : `${wantName('', requested)}: `}${coming!.words}${coming!.percent ? `, ${coming!.percent}%` : ''}`
  const onImdb = /^tt\d+$/.test(seen.id)
  const imdb = seen.score && !seen.tmdb ? `IMDb ${seen.score}` : 'IMDb'  // A title from TMDB has TMDB's score.
  const facts = [seen.year, seen.runtime, seen.genres?.slice(0, 3).join(', '), seen.score && (seen.tmdb ? `TMDB ${seen.score}` : !onImdb && imdb)].filter(Boolean).join(' · ')
  const cast = (data?.cast ?? []).join(', ')
  return (
    <main>
      <section className="hero title">
        <Backdrop src={seen.background} />
        <div className="words">
          <Name title={seen} level="h1" />
          <p className="facts">
            {facts}{facts && onImdb && ' · '}
            {onImdb && <a className="imdb" href={`https://www.imdb.com/title/${seen.id}/`} target="_blank" rel="noreferrer" aria-label={`${imdb}, open on IMDb`}><ImdbLogo />{imdb}<Icon name="outward" /></a>}
          </p>
          <div className="actions">
            {(own || wanted) && <button onClick={() => play(seen)}><Icon name="play" />{place ? 'Resume' : 'Play'}{next && label(next) ? ` ${label(next)}` : ''}</button>}
            {place && next && <button className="quiet" onClick={() => play(seen, next.episode === undefined ? undefined : { season: next.season!, episode: next.episode }, true)}>Start over</button>}
            <Watchlist title={seen} />
            {kind === 'movie' && mark && <button className="quiet" aria-pressed={!!watched} onClick={() => mark(seen, !watched)}>{watched && <Icon name="check" />}{watched ? 'Watched' : 'Mark watched'}</button>}
            {data?.trailer && <a className="button quiet" href={`https://www.youtube.com/watch?v=${data.trailer}`} target="_blank" rel="noreferrer">Trailer</a>}
          </div>
          {status === 'ready' && <p className="where">{own ? <><Icon name="check" />In your folder{progress && ` · ${progress}`}</> : progress ? progress : wanted ? 'Not in your folder. Press Play to ask for it.' : 'Not in your folder'}</p>}
          {seen.about && <p className="about">{seen.about}</p>}
          {cast && <p className="cast"><span>With</span> {cast}</p>}
        </div>
      </section>
      <div className="shelves">
        {kind === 'series' && <Episodes key={own ? 'own' : 'all'} title={seen} data={data ?? undefined} own={own} />}
        <TitleShelf title="More like this" items={(like ?? []).filter((t) => t.id !== id).slice(0, 20)} />
        {data?.tmdb && <TmdbCredit />}
      </div>
    </main>
  )
}

/** The folder's episodes, and every other one that is out, to ask for. */
function Episodes({ title, data, own }: { title: Title; data?: Detail; own?: Mine }) {
  const { places, play, placeOf, mark, asked, queue } = useDen()
  const waiting = asked.filter((a) => same(a, title))
  const all = data?.episodes ?? []
  const known = (s: number, e: number) => all.find((x) => x.season === s && x.episode === e)
  const here = new Map((own?.files ?? []).filter((f) => f.episode !== undefined).map((f) => [label(f), known(f.season!, f.episode!) ?? { season: f.season!, episode: f.episode!, name: `Episode ${f.episode}` }]))
  const canAsk = /^tt\d+$/.test(title.id)  // Else it can't go on the request list.
  const others = own && !canAsk ? [] : all.filter((e) => !here.has(label(e)) && (!e.released || Date.parse(e.released) <= Date.now()))
  const list: Episode[] = [...here.values(), ...others].sort((a, b) => a.episode - b.episode)
  const seasons = [...new Set(list.map((e) => e.season))].sort((a, b) => (a || 999) - (b || 999))
  const [chosen, setChosen] = useState<number>()
  const now = own ? current(own, places).season : undefined
  const season = [chosen, now, seasons[0]].find((s) => s !== undefined && seasons.includes(s))
  if (season === undefined) return null
  return (
    <section className="episodes">
      <h2>Episodes</h2>
      {seasons.length > 1 && (
        <div className="chips" role="group" aria-label="Season">
          {seasons.map((s) => <button key={s} aria-pressed={s === season} onClick={() => setChosen(s)}>{s ? `Season ${s}` : 'Specials'}</button>)}
        </div>
      )}
      <ol>
        {list.filter((e) => e.season === season).map((e) => {
          const p = placeOf(title, e)
          const missing = !here.has(label(e))
          const coming = missing ? askedFor(waiting, e) : undefined
          const now = coming && stage(queue, wantKey(coming.id, coming))
          const words = now ? `${now.words}${now.percent ? `, ${now.percent}%` : ''}` : missing && own ? 'Not in your folder' : ''
          return (
            <li key={e.episode} className={missing && own ? 'missing' : undefined}>
              <button onClick={() => play(title, { season: e.season, episode: e.episode })}>
                <span className="still"><b>{e.episode}</b><Picture src={e.still} /><span className="go"><Icon name="play" /></span>
                  {partway(p) && <span className="progress"><i style={{ width: `${Math.min(100, (100 * p!.at) / p!.of)}%` }} /></span>}
                </span>
                <span className="text"><b>{e.episode}. {e.name}</b>{(p?.done || words) && <small>{[p?.done && 'Watched', words].filter(Boolean).join(' · ')}</small>}{e.about && <span className="plot">{e.about}</span>}</span>
              </button>
              {mark && <button className="round mark" aria-pressed={!!p?.done} aria-label={`Episode ${e.episode} watched`} title={p?.done ? 'Mark not watched' : 'Mark watched'} onClick={() => mark(title, !p?.done, { season: e.season, episode: e.episode })}><Icon name="check" /></button>}
            </li>
          )
        })}
      </ol>
    </section>
  )
}
