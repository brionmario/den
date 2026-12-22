// Titles to browse, from Cinemeta: public, no key. It gets what is searched for and the names
// of the videos in the folder, to find their posters; nothing else.
import { useEffect, useState } from 'react'
import type { Kind } from './names'

export type { Kind }
export interface Title {
  id: string
  kind: Kind
  name: string
  year?: string
  poster?: string
  background?: string
  logo?: string
  score?: string
  about?: string
  runtime?: string
  genres?: string[]
  /** TMDB's number, for a title that came from there. It shows only while the account that found it is open. */
  tmdb?: number
  /** An app marked it as an adult title: treated as one from TMDB. */
  adult?: boolean
}
export interface Episode { season: number; episode: number; name: string; about?: string; still?: string; released?: string }
export interface Detail extends Title { cast: string[]; trailer?: string; episodes: Episode[] }
export type List = 'top' | 'imdbRating'

const BASE = 'https://v3-cinemeta.strem.io'
const FRESH = 30 * 60 * 1000
const KEPT = 200

export const GENRES: Record<Kind, string[]> = {
  movie: ['Action', 'Adventure', 'Animation', 'Comedy', 'Crime', 'Documentary', 'Drama', 'Family', 'Fantasy', 'History', 'Horror', 'Mystery', 'Romance', 'Sci-Fi', 'Thriller', 'War', 'Western'],
  series: ['Action', 'Adventure', 'Animation', 'Comedy', 'Crime', 'Documentary', 'Drama', 'Family', 'Fantasy', 'History', 'Horror', 'Mystery', 'Reality-TV', 'Romance', 'Sci-Fi', 'Thriller', 'War', 'Western'],
}

const text = (v: unknown): string | undefined => (typeof v === 'string' && v.trim() ? v.trim() : undefined)
const https = (v: unknown): string | undefined => (typeof v === 'string' && v.startsWith('https://') ? v : undefined)
const list = (v: unknown): string[] => (Array.isArray(v) ? v.filter((x): x is string => typeof x === 'string') : [])

type Raw = Record<string, unknown>
const answers = new Map<string, { at: number; value: Promise<Raw> }>()
/** Every title seen, so its page has something to draw at once. */
const seen = new Map<string, Title>()

function ask(path: string): Promise<Raw> {
  const kept = answers.get(path)
  if (kept && Date.now() - kept.at < FRESH) return kept.value
  const value = fetch(BASE + path, { referrerPolicy: 'no-referrer' }).then((r) => {
    if (!r.ok) throw new Error('The catalog sent an error.')
    return r.json() as Promise<Raw>
  })
  value.catch(() => answers.delete(path))
  answers.set(path, { at: Date.now(), value })
  if (answers.size > KEPT) answers.delete(answers.keys().next().value!)
  return value
}

function title(m: Raw, kind: Kind): Title | null {
  const id = text(m.id)
  const name = text(m.name)
  if (!id || !/^tt\d{5,}$/.test(id) || !name) return null
  const score = Number(m.imdbRating)
  const t: Title = {
    id, kind, name,
    year: text(m.releaseInfo)?.replace(/[–-]$/, ''),
    poster: https(m.poster),
    background: https(m.background),
    logo: https(m.logo),
    score: score > 0 && score <= 10 ? score.toFixed(1) : undefined,
    about: text(m.description),
    runtime: text(m.runtime),
    genres: list(m.genres ?? m.genre).slice(0, 4),
  }
  seen.set(id, { ...seen.get(id), ...Object.fromEntries(Object.entries(t).filter(([, v]) => v !== undefined)) } as Title)
  return t
}

function titles(body: Raw, kind: Kind): Title[] {
  const by = new Map<string, Title>()
  for (const m of Array.isArray(body.metas) ? (body.metas as Raw[]) : []) {
    const t = title(m, kind)
    if (t && !by.has(t.id)) by.set(t.id, t)
  }
  return [...by.values()]
}

export const known = (id: string): Title | undefined => seen.get(id)

/** A page of popular or best rated titles that are out, of one genre or all. */
export async function browse(kind: Kind, from: List = 'top', genre?: string, skip = 0): Promise<Title[]> {
  const extra = [genre && 'genre=' + encodeURIComponent(genre), skip && 'skip=' + skip].filter(Boolean).join('&')
  const body = await ask(`/catalog/${kind}/${from}${extra ? '/' + extra : ''}.json`)
  const early = new Set((body.metas as Raw[] | undefined)?.filter((m) => Date.parse(String(m.released)) > Date.now()).map((m) => m.id))
  return titles(body, kind).filter((t) => !early.has(t.id))
}

export async function search(kind: Kind, words: string): Promise<Title[]> {
  return titles(await ask(`/catalog/${kind}/top/search=${encodeURIComponent(words)}.json`), kind)
}

export async function detail(kind: Kind, id: string): Promise<Detail | null> {
  const meta = (await ask(`/meta/${kind}/${id}.json`)).meta as Raw | undefined
  const t = meta && title(meta, kind)
  if (!t) return null
  const episodes = new Map<string, Episode>()
  for (const v of Array.isArray(meta.videos) ? (meta.videos as Raw[]) : []) {
    const season = Number(v.season)
    const episode = Number(v.episode ?? v.number)
    if (!Number.isInteger(season) || !(episode > 0)) continue
    episodes.set(`${season}x${episode}`, {
      season, episode,
      name: text(v.name) ?? text(v.title) ?? `Episode ${episode}`,
      about: text(v.overview) ?? text(v.description),
      still: https(v.thumbnail),
      released: text(v.released),
    })
  }
  const trailers = Array.isArray(meta.trailers) ? (meta.trailers as Raw[]) : []
  const trailer = text(trailers[0]?.source)
  return {
    ...t,
    cast: list(meta.cast).slice(0, 6),
    trailer: trailer && /^[\w-]{6,20}$/.test(trailer) ? trailer : undefined,
    episodes: [...episodes.values()].sort((a, b) => a.season - b.season || a.episode - b.episode),
  }
}

/** What `load` gives for `key`. A new key starts afresh; `again` asks once more after a failure. */
export function useLoaded<T>(key: string | null, load: () => Promise<T>): { data?: T; failed: boolean; again: () => void } {
  const [state, setState] = useState<{ key: string | null; data?: T; failed: boolean }>({ key: null, failed: false })
  const [tries, setTries] = useState(0)
  useEffect(() => {
    if (key === null) return
    let live = true
    load().then((data) => live && setState({ key, data, failed: false }), () => live && setState({ key, failed: true }))
    return () => { live = false }
    // eslint-disable-next-line react-hooks/exhaustive-deps -- `key` says what `load` asks for.
  }, [key, tries])
  const mine = state.key === key
  return { data: mine ? state.data : undefined, failed: mine && state.failed, again: () => { setState({ key: null, failed: false }); setTries((n) => n + 1) } }
}
