'use client'
import Link from 'next/link'
import { isAccount, NAMES, plural, useReady, type Service } from '@/lib/admin'
import { Code, Head, Line } from './parts'

export function Overview() {
  const { state, titles, lost } = useReady()
  const movies = titles.filter((t) => t.kind === 'movie').length
  const shows = titles.filter((t) => t.kind === 'series')
  const fresh = state.items.filter((f) => state.now - f.modified < 86400).length
  const watching = state.devices.filter((d) => d.watching).length
  const refused = (Object.keys(state.keys) as Service[]).filter((k) => state.keys[k]?.refused)
  const failed = state.requests.filter((r) => r.state === 'failed').length
  const missing = state.requests.filter((r) => r.state === 'missing').length
  const needs: { title: string; text: string; label: string; to: string }[] = [
    ...state.folders.filter((f) => !f.found).map((f) => ({ title: "A folder can't be found", text: f.path, label: 'See folders', to: 'library#folders' })),
    ...(state.folders.length ? [] : [{ title: 'No folder is shared', text: 'Choose the folder your videos are in.', label: 'Add a folder', to: 'library#folders' }]),
    ...(state.worker && failed ? [{ title: `${plural(failed, 'request')} failed`, text: "They couldn't be added to your folder.", label: 'See requests', to: 'requests' }] : []),
    ...(state.worker && missing ? [{ title: `${plural(missing, "requested title isn't", "requested titles aren't")} here yet`, text: 'Den keeps looking. You can also add the files yourself.', label: 'See requests', to: 'requests' }] : []),
    ...(!state.worker && state.requests.length ? [{ title: `${plural(state.requests.length, 'title was', 'titles were')} requested`, text: "Someone tried to play what isn't in your folder.", label: 'See requests', to: 'requests' }] : []),
    ...refused.map((k) => ({ title: `${NAMES[k]} refused its key`, text: 'What it does in the apps stops until the key is replaced.', label: 'Replace the key', to: isAccount(k) ? 'library#play-from' : 'keys' })),
    ...(lost.length ? [{ title: plural(lost.length, 'title has no match', 'titles have no match'), text: 'They play, but have no poster or description.', label: 'Match them', to: 'library#folders' }] : []),
    ...(state.keys.tmdb ? [] : [{ title: 'TMDB has no key', text: 'Den works without one; a free key adds cast, Trending and more titles.', label: 'Add a key', to: 'keys' }]),
  ]
  const stats: [number, string, string][] = [
    [movies, movies === 1 ? 'movie' : 'movies', `${plural(fresh, 'video')} added in the last day`],
    [shows.length, shows.length === 1 ? 'show' : 'shows', plural(shows.reduce((n, t) => n + t.files.length, 0), 'episode')],
    [state.devices.length, state.devices.length === 1 ? 'device' : 'devices', watching ? `${watching} watching now` : 'None watching now'],
  ]
  return (
    <>
      <Head title="Everything is running">{state.name} is sharing {plural(state.folders.length, 'folder')} with {plural(state.devices.length, 'device')}.</Head>
      <div className="stats">{stats.map(([n, what, more]) => <div className="card" key={what}><b>{n}</b><span>{what}</span><small>{more}</small></div>)}</div>
      <div className="board">
      {needs.length > 0 && (
        <section className="card"><h2>Needs you</h2>
          <ul>{needs.map((n) => <Line key={n.title + n.text} title={n.title} detail={n.text}><Link className="button quiet" href={`/admin/${n.to}`}>{n.label}</Link></Line>)}</ul>
        </section>
      )}
      <Code />
      </div>
    </>
  )
}
