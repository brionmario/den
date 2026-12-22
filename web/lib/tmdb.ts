// Titles from TMDB, for a private account the owner lets have them, while it is open. The computer holds the key and
// adds it: each call goes there with what the account's password gave, and it decides what TMDB is asked for.
import type { Detail, Episode, Kind, Title } from './catalog'

type Raw = Record<string, unknown>
const PATH: Record<Kind, 'movie' | 'tv'> = { movie: 'movie', series: 'tv' }
const AT_ONCE = 20  // Seasons in one call: TMDB's own limit.

const text = (v: unknown): string | undefined => (typeof v === 'string' && v.trim() ? v.trim() : undefined)
const rows = (v: unknown): Raw[] => (Array.isArray(v) ? v.filter((x): x is Raw => !!x && typeof x === 'object') : [])
const image = (path: unknown, size: string) => (typeof path === 'string' && /^\/[\w.-]+\.(jpg|png)$/.test(path) && !path.includes('..') ? `https://image.tmdb.org/t/p/${size}${path}` : undefined)

/** The number in one of these IDs, `tmdb:movie:27205`, or null when it is the catalog's own. */
export const numberOf = (kind: Kind, id: string): number | null => {
  const m = /^tmdb:(movie|tv):(\d{1,10})$/.exec(id)
  return m && m[1] === PATH[kind] ? Number(m[2]) : null
}

async function ask(pass: string, path: string, params: Record<string, string> = {}): Promise<Raw> {
  const r = await fetch(`/via/tmdb/${path}?${new URLSearchParams({ language: 'en-US', ...params })}`, { headers: { 'X-Den-Open': pass } })
  if (!r.ok) throw new Error('TMDB sent an error.')
  return r.json() as Promise<Raw>
}

/** A row of a list, or a title's own page. Its ID is IMDb's when TMDB gives one, so it is the same title everywhere in Den. */
export function title(m: Raw, kind: Kind): Title | null {
  const tmdb = Number(m.id)
  const name = text(m.title) ?? text(m.name)
  if (!Number.isInteger(tmdb) || tmdb <= 0 || !name) return null
  const imdb = text((m.external_ids as Raw | undefined)?.imdb_id) ?? text(m.imdb_id)
  const score = Number(m.vote_average)
  const minutes = Number(m.runtime)
  return {
    id: imdb && /^tt\d{7,10}$/.test(imdb) ? imdb : `tmdb:${PATH[kind]}:${tmdb}`,
    tmdb, kind, name,
    year: /^\d{4}/.exec(text(m.release_date) ?? text(m.first_air_date) ?? '')?.[0],
    poster: image(m.poster_path, 'w500'),
    background: image(m.backdrop_path, 'w1280'),
    score: score > 0 && score <= 10 ? score.toFixed(1) : undefined,
    about: text(m.overview),
    runtime: minutes > 0 ? `${minutes} min` : undefined,
    genres: rows(m.genres).map((g) => text(g.name)).filter((g): g is string => !!g).slice(0, 4),
  }
}
const titles = (body: Raw, kind: Kind) => rows(body.results).map((m) => title(m, kind)).filter((t): t is Title => !!t)

export function episodes(season: Raw): Episode[] {
  return rows(season.episodes).filter((e) => Number.isInteger(e.season_number) && Number(e.episode_number) > 0).map((e) => ({
    season: Number(e.season_number), episode: Number(e.episode_number), name: text(e.name) ?? `Episode ${e.episode_number}`,
    about: text(e.overview), still: image(e.still_path, 'w300'), released: text(e.air_date),
  }))
}

/** Movies and shows in turn, the best of each first. */
export async function search(pass: string, words: string): Promise<Title[]> {
  const [movies, shows] = await Promise.all((['movie', 'series'] as const).map(async (kind) => titles(await ask(pass, `search/${PATH[kind]}`, { query: words, page: '1' }), kind)))
  return Array.from({ length: Math.max(movies.length, shows.length) }, (_, i) => [movies[i], shows[i]]).flat().filter((t): t is Title => !!t)
}

/** A title's page, by one of TMDB's IDs or IMDb's. Null when TMDB doesn't have it. */
export async function detail(pass: string, kind: Kind, id: string): Promise<Detail | null> {
  let tmdb = numberOf(kind, id)
  if (tmdb === null) {
    const found = await ask(pass, `find/${id}`, { external_source: 'imdb_id' })
    tmdb = Number(rows(kind === 'movie' ? found.movie_results : found.tv_results)[0]?.id) || null
    if (tmdb === null) return null
  }
  const at = `${PATH[kind]}/${tmdb}`
  const body = await ask(pass, at, { append_to_response: 'external_ids,credits,videos' })
  const t = title(body, kind)
  if (!t) return null
  const seasons = kind === 'series' ? rows(body.seasons).map((s) => Number(s.season_number)).filter((n) => Number.isInteger(n) && n >= 0) : []
  const parts = Array.from({ length: Math.ceil(seasons.length / AT_ONCE) }, (_, i) => seasons.slice(i * AT_ONCE, (i + 1) * AT_ONCE).map((n) => `season/${n}`))
  const known = await Promise.all(parts.map(async (part) => {
    const all = await ask(pass, at, { append_to_response: part.join() })
    return part.flatMap((p) => episodes((all[p] ?? {}) as Raw))
  }))
  const trailer = rows((body.videos as Raw | undefined)?.results).find((v) => v.site === 'YouTube' && v.type === 'Trailer')?.key
  return {
    ...t,
    cast: rows((body.credits as Raw | undefined)?.cast).map((c) => text(c.name)).filter((n): n is string => !!n).slice(0, 6),
    trailer: typeof trailer === 'string' && /^[\w-]{6,20}$/.test(trailer) ? trailer : undefined,
    episodes: known.flat(),
  }
}

export async function like(pass: string, kind: Kind, tmdb: number): Promise<Title[]> {
  return titles(await ask(pass, `${PATH[kind]}/${tmdb}/recommendations`, { page: '1' }), kind)
}
