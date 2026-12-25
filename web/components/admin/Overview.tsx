'use client'
import Link from 'next/link'
import type { ReactNode } from 'react'
import { ago, isAccount, NAMES, plural, useReady, type Request, type Service } from '@/lib/admin'
import { size, stage } from '@/lib/downloads'
import { Icon, type IconName } from '../icons'
import { Picture } from '../Posters'
import { Code, Head, Line } from './parts'
import { Art } from './Requests'

const NEWEST = 6

export function Overview() {
  const { state, titles, lost } = useReady()
  const movies = titles.filter((t) => t.kind === 'movie').length
  const shows = titles.filter((t) => t.kind === 'series')
  const fresh = titles.filter((t) => t.kind === 'movie' && state.now - t.added < 86400).length
  const watching = state.devices.filter((d) => d.watching)
  const refused = (Object.keys(state.keys) as Service[]).filter((k) => state.keys[k]?.refused)
  const failed = state.requests.filter((r) => r.state === 'failed').length
  const missing = state.requests.filter((r) => r.state === 'missing').length
  // Only the owner of a private account sees what it asked for, so those aren't put on the first page.
  const kept = new Set(state.titles.filter((t) => t.by.length && !t.shared).map((t) => t.id))
  const newest = titles.filter((t) => !kept.has(t.id)).sort((a, b) => b.added - a.added).slice(0, NEWEST)
  const needs: { title: string; text: string; label: string; to: string }[] = [
    ...state.folders.filter((f) => !f.found).map((f) => ({ title: "A folder can't be found", text: f.path, label: 'See folders', to: 'library#folders' })),
    ...(state.folders.length ? [] : [{ title: 'No folder is shared', text: 'Choose the folder your videos are in.', label: 'Add a folder', to: 'library#folders' }]),
    ...(state.worker && failed ? [{ title: `${plural(failed, 'request')} failed`, text: "They couldn't be added to your folder.", label: 'See requests', to: 'requests' }] : []),
    ...(state.worker && missing ? [{ title: `${plural(missing, "requested title isn't", "requested titles aren't")} here yet`, text: 'Den keeps looking. You can also add the files yourself.', label: 'See requests', to: 'requests' }] : []),
    ...(!state.worker && state.requests.length ? [{ title: `${plural(state.requests.length, 'title was', 'titles were')} requested`, text: "Someone tried to play what isn't in your folder.", label: 'See requests', to: 'requests' }] : []),
    ...refused.map((k) => ({ title: `${NAMES[k]} refused its key`, text: 'What it does in the apps stops until the key is replaced.', label: 'Replace the key', to: isAccount(k) ? 'library#play-from' : 'keys' })),
    ...(lost.length ? [{ title: plural(lost.length, 'title has no match', 'titles have no match'), text: lost.length === 1 ? 'It plays, but has no poster or description.' : 'They play, but have no poster or description.', label: lost.length === 1 ? 'Match it' : 'Match them', to: 'library#folders' }] : []),
  ]
  const tips = [
    ...(state.keys.tmdb ? [] : [{ title: 'TMDB has no key', text: 'Den works without one; a free key adds cast, Trending and more titles.', label: 'Add a key', to: 'keys' }]),
  ]
  const stats: [IconName, string, string | number, string, string][] = [
    ['film', 'library#folders', movies, movies === 1 ? 'movie' : 'movies', fresh ? `${fresh} added in the last day` : 'None added in the last day'],
    ['tv', 'library#folders', shows.length, shows.length === 1 ? 'show' : 'shows', plural(shows.reduce((n, t) => n + t.files.length, 0), 'episode')],
    ['devices', 'devices', state.devices.length, state.devices.length === 1 ? 'device' : 'devices', watching.length ? `${watching.length} watching now` : 'None watching now'],
    ['folder', 'library#folders', size(state.items.reduce((n, f) => n + f.size, 0)), 'of videos', plural(state.items.length, 'file')],
  ]
  const asks = [...needs, ...tips]
  return (
    <>
      <Head title={needs.length ? `${plural(needs.length, 'thing needs', 'things need')} you` : 'Everything is running'}>{state.name} is sharing {plural(state.folders.length, 'folder')} with {plural(state.devices.length, 'device')}.</Head>
      <div className="stats four">{stats.map(([icon, to, n, what, more]) => <Link className="card" href={`/admin/${to}`} key={what}><Icon name={icon} /><b>{n}</b><span>{what}</span><small>{more}</small></Link>)}</div>
      <div className="board">
        <div className="stack">
          {asks.length > 0 && (
            <section className="card"><h2>{needs.length ? 'Needs you' : 'Worth adding'}</h2>
              <ul>{asks.map((n) => <Line key={n.title + n.text} title={n.title} detail={n.text}><Link className="button quiet" href={`/admin/${n.to}`}>{n.label}</Link></Line>)}</ul>
            </section>
          )}
          <Part title="Recently added" to="library#folders" label="See library">
            {newest.length ? (
              <ul className="newest">{newest.map((t) => (
                <li key={t.id}><span className="art"><b>{t.name}</b><Picture src={t.poster} /></span><span className="name">{t.name}</span><small>{ago(t.added, state.now).split(',')[0]}</small></li>
              ))}</ul>
            ) : <p className="muted">Videos show here once they are in your folder.</p>}
          </Part>
        </div>
        <div className="stack">
          <Now />
          <Code />
          <section className="card"><h2>This computer</h2>
            <dl className="facts-list">
              <div><dt>Address</dt><dd>{state.address}:{state.port}</dd></div>
              <div><dt>Devices play from</dt><dd>{state.source === 'local' ? 'My folder' : NAMES[state.source as Service] ?? state.source}</dd></div>
              <div><dt>Folders read</dt><dd>{state.checked === null ? 'Not yet' : state.checked < 60 ? 'Just now' : `${plural(Math.round(state.checked / 60), 'minute')} ago`}</dd></div>
            </dl>
          </section>
        </div>
      </div>
    </>
  )
}

/** A card with a way to the page that has the rest. */
function Part({ title, to, label, children }: { title: string; to: string; label: string; children: ReactNode }) {
  return <section className="card"><div className="heading"><h2>{title}</h2><Link className="more" href={`/admin/${to}`}>{label}<Icon name="right" /></Link></div>{children}</section>
}

/** Who is watching, and what is on its way. */
function Now() {
  const { state } = useReady()
  const watching = state.devices.filter((d) => d.watching)
  const working = state.worker ? state.requests.filter((r) => r.state === 'working') : []
  const waiting = state.worker ? state.requests.filter((r) => r.state === 'waiting').length : 0
  return (
    <Part title="Right now" to="downloads" label="See downloads">
      {watching.length + working.length + waiting ? (
        <ul>
          {watching.map((d) => <Line key={d.id} title={d.name} detail={d.app}><span className="state ok">Watching</span></Line>)}
          {working.map((r) => <Getting key={r.id} request={r} />)}
          {waiting > 0 && <Line title={`${plural(waiting, 'request')} waiting`} detail={`Up to ${state.atOnce} run at a time.`} />}
        </ul>
      ) : <p className="muted">Nobody is watching, and nothing is downloading.</p>}
    </Part>
  )
}

function Getting({ request: r }: { request: Request }) {
  const { words, percent } = stage(r)
  return (
    <li className="line download">
      <Art request={r} />
      <div className="grow">
        <b>{r.name}</b><small>{words}{percent !== null && ` ${percent}%`}</small>
        <div className={`going${percent === null ? ' moving' : ''}`} role="progressbar" aria-label={r.name} aria-valuemin={0} aria-valuemax={100} aria-valuenow={percent ?? undefined}><i style={percent === null ? undefined : { width: `${percent}%` }} /></div>
      </div>
    </li>
  )
}
