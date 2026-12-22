// The movie or episode a path names: the rules of FolderName.swift, FolderName.kt and
// server/web/names.js. No lookbehind: iPadOS 15's Safari can't read it.
export type Kind = 'movie' | 'series'
export interface FileName { kind: Kind; title: string; year: number | null; season?: number; episode?: number; imdb: string | null }

const IMDB = /\b(tt\d{7,})\b/
const SEASON = /^(?:season|series|s)[ ._\-]*(\d{1,2})$|^specials$/i
const EPISODES = [/(?:^|[ ._\-\[(])S(\d{1,2})[ ._\-]?E(\d{1,3})(?!\d)/i, /(?:^|[ ._\-\[(])(\d{1,2})x(\d{2,3})(?!\d)/i]
const IN_SEASON = /^(?:episode|ep|e)?[ ._\-]*(\d{1,3})(?:[ ._\-]|$)/i
const IMDB_TAG = /[\[{(]?(?:imdb(?:id)?[-=:])?tt\d{7,}[\]})]?/gi
const TAGS = /[ ._\-\[(](?:2160p|1080[pi]|720p|576p|480p|4k|uhd|hdr(?:10)?|blu-?ray|b[dr]rip|web-?dl|web-?rip|hdtv|dvd-?rip|dvd|remux|x26[45]|h[ .]?26[45]|hevc|extended|unrated|remastered)(?=[ ._\-\])]|$)/i

function clean(text: string): string {
  const spaced = /\s/.test(text.trim()) ? text : text.replace(/\./g, ' ')
  return spaced.replace(/_/g, ' ').replace(/^\s*\[[^\]]*\]/, '').replace(/\s+/g, ' ').replace(/^[ \-–(\[{]+|[ \-–(\[{]+$/g, '')
}

function titled(text: string): { title: string; year: number | null } {
  const name = text.replace(IMDB_TAG, ' ')
  // A year in brackets is always the year; else the last one that has a name before it.
  const bracketed = /[(\[]((?:19|20)\d{2})[)\]]/.exec(name)
  if (bracketed && clean(name.slice(0, bracketed.index))) return { title: clean(name.slice(0, bracketed.index)), year: Number(bracketed[1]) }
  const plain = /[ ._\-]((?:19|20)\d{2})(?=[ ._\-]|$)/g
  let last: RegExpExecArray | null = null
  for (let m = plain.exec(name); m; m = plain.exec(name)) last = m
  if (last && clean(name.slice(0, last.index))) return { title: clean(name.slice(0, last.index)), year: Number(last[1]) }
  const tag = TAGS.exec(name)
  return { title: clean(tag ? name.slice(0, tag.index) : name), year: null }
}

export function parse(path: string): FileName {
  const folders = path.split('/').filter(Boolean)
  const file = folders.pop() || path
  const stem = file.replace(/(.)\.[^.]*$/, '$1')
  const imdb = [stem, ...[...folders].reverse()].map((t) => IMDB.exec(t)?.[1]).find(Boolean) ?? null
  const named = folders.filter((f) => !SEASON.test(f)).pop()
  const made = (t: { title: string; year: number | null }, season?: number, episode?: number): FileName =>
    ({ kind: episode === undefined ? 'movie' : 'series', title: t.title || clean(stem), year: t.year, season, episode, imdb })
  for (const pattern of EPISODES) {
    const m = pattern.exec(stem)
    if (!m) continue
    let show = titled(stem.slice(0, m.index))
    if (!show.title && named) show = titled(named)
    return made(show, Number(m[1]), Number(m[2]))
  }
  const parent = folders[folders.length - 1]
  const season = parent ? SEASON.exec(parent) : null
  const episode = IN_SEASON.exec(stem)
  if (season && named && episode) return made(titled(named), Number(season[1] ?? 0), Number(episode[1]))
  const own = titled(stem)
  // A folder with a year says more than a file without one.
  if (own.year === null && parent) {
    const folder = titled(parent)
    if (folder.year !== null && folder.title) return made(folder)
  }
  return made(own)
}

/** Case, accents, punctuation and "&" or "and" don't count. */
export function key(name: string): string {
  return name.replace(/&/g, ' and ').normalize('NFKD').replace(/[\u0300-\u036f'’`]/g, '').toLowerCase().split(/[^\p{L}\p{N}]+/u).filter(Boolean).join(' ')
}

/** The one title these names can be, or null: never a guess. */
export function pick<T extends { name: string; year?: string }>(name: Pick<FileName, 'title' | 'year'>, found: T[]): T | null {
  const wanted = key(name.title)
  if (!wanted) return null
  const same = found.filter((t) => key(t.name) === wanted)
  const only = (list: T[]) => (list.length === 1 ? list[0] : null)
  const year = name.year
  if (year === null) return only(same)
  const off = (t: T) => Math.abs((parseInt(t.year ?? '', 10) || 0) - year)
  const exact = same.filter((t) => off(t) === 0)
  return exact.length ? only(exact) : only(same.filter((t) => off(t) <= 1))
}
