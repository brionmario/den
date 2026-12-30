// The videos in the folder, as titles.
import * as catalog from './catalog'
import type { Title } from './catalog'
import { key, parse, pick, type FileName, type Kind } from './names'

export interface Subtitle { id: string; name: string; tag: string }
export interface Item { id: string; path: string; size: number; modified: number; subtitles: Subtitle[]; match?: string; matchName?: string; matchYear?: number }
export interface Video { item: Item; season?: number; episode?: number }
/** A title that is in the folder. Its `id` is the catalog's when the catalog knows it. */
export interface Mine extends Title { files: Video[]; added: number }
/** Where a video was left, by file. */
export interface Place { at: number; of: number; done: boolean; when: number }
export type Places = Record<string, Place>
/** What the catalog says each name is; null when it has none. */
export type Found = Record<string, Title | null>

export function nameOf(item: Item): FileName {
  const name = parse(item.path)
  if (!item.match) return name
  // Chosen on the admin page.
  return { ...name, imdb: item.match, ...(item.matchName ? { title: item.matchName, year: item.matchYear ?? null } : {}) }
}
export const nameKey = (n: FileName) => n.imdb ?? [n.kind, key(n.title), n.year ?? ''].join('|')

export function group(items: Item[], found: Found): Mine[] {
  const by = new Map<string, Mine>()
  for (const item of items) {
    const n = nameOf(item)
    const info = found[nameKey(n)]
    const id = info?.id ?? nameKey(n)
    const t: Mine = by.get(id) ?? { ...(info ?? { kind: n.kind, name: n.title, year: n.year ? String(n.year) : undefined }), id, files: [], added: 0 }
    t.files.push({ item, season: n.season, episode: n.episode })
    t.added = Math.max(t.added, item.modified)
    by.set(id, t)
  }
  for (const t of by.values()) t.files.sort((a, b) => (a.season ?? 0) - (b.season ?? 0) || (a.episode ?? 0) - (b.episode ?? 0) || b.item.size - a.item.size)
  return [...by.values()].sort((a, b) => b.added - a.added || a.name.localeCompare(b.name))
}

/** Asks the catalog what a name is. Throws when it can't be asked, so it is tried again. */
export async function look(n: FileName): Promise<Title | null> {
  if (n.imdb) return catalog.detail(n.kind, n.imdb).then((d) => d && slim(d))
  const hit = pick(n, await catalog.search(n.kind, n.title))
  return hit && catalog.detail(n.kind, hit.id).then((d) => slim(d ?? hit))
}
const slim = ({ id, kind, name, year, poster, background, logo, score, about, runtime, genres }: Title): Title =>
  ({ id, kind, name, year, poster, background, logo, score, about, runtime, genres })

export function same(a: Title, b: Title): boolean {
  return a.id === b.id || (a.kind === b.kind && key(a.name) === key(b.name) && !!a.year && a.year.slice(0, 4) === b.year?.slice(0, 4))
}

export const partway = (p?: Place): Place | null => (p && !p.done && p.at > 5 ? p : null)
export const label = (v: { season?: number; episode?: number }) => (v.episode === undefined ? '' : `S${v.season} E${v.episode}`)

export function after(t: Mine, v: Video): Video | null {
  if (v.episode === undefined) return null
  return t.files.slice(t.files.indexOf(v) + 1).find((n) => n.season !== v.season || n.episode !== v.episode) ?? null
}
/** Each episode in the folder once, by season with the specials last. Of two files, the one that is playing. */
export function episodes(t: Mine, playing: Video): [number, Video[]][] {
  const by = new Map<number, Video[]>()
  for (const f of t.files) {
    if (f.episode === undefined) continue
    const season = by.get(f.season!) ?? []
    const at = season.findIndex((o) => o.episode === f.episode)
    if (at < 0) season.push(f)
    else if (f.item.id === playing.item.id) season[at] = f
    by.set(f.season!, season)
  }
  return [...by].sort(([a], [b]) => (a || 999) - (b || 999))
}
/** The video Play starts: the one left partway, else the one after the last finished, else the first. */
export function current(t: Mine, places: Places): Video {
  const last = t.files.filter((f) => places[f.item.id]).sort((a, b) => places[b.item.id].when - places[a.item.id].when)[0]
  if (!last) return t.files.find((f) => f.season !== 0) ?? t.files[0]
  return places[last.item.id].done ? after(t, last) ?? t.files[0] : last
}
export const asKind = (v: string | null): Kind => (v === 'series' ? 'series' : 'movie')
