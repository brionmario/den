// What a profile keeps, and how it stays the same on every device: records with a time each, of which the newest wins.
// server/den_kept.py stores them. Kept.swift and Kept.kt make the same records from what the apps keep: change the three together.
import type { Title } from './catalog'
import type { Place } from './folder'

/** Where a movie or episode was left. */
export interface Spot extends Place { title: Title; season?: number; episode?: number }
export interface Saved extends Title { added: number }
/** `as` is the profile's name when it was asked for: the request list has it by that, whatever the name is now. */
export interface Asked extends Title { as?: string }
/** Something asked for that became ready, newest first in the bell's panel. */
export interface News { title: Title; at: number; seen: boolean }
type Value = Record<string, unknown>
export interface Kind { key: string; at: number; value: Value | null }
export interface Kept {
  /** By `spotKey`. */
  spots: Record<string, Spot>
  /** Newest first, as are `news` and `searches`. */
  watchlist: Saved[]
  asked: Asked[]
  news: News[]
  searches: string[]
  /** Titles an app took off Continue watching. Playing one again puts it back. */
  hidden: string[]
  /** How far this browser has read what the computer keeps, and what it knows that has: a mark of each record, null for one taken away. */
  cursor: string
  sent: Record<string, { at: number; mark: string | null }>
}
export const EMPTY: Kept = { spots: {}, watchlist: [], asked: [], news: [], searches: [], hidden: [], cursor: '', sent: {} }
export const MOST_NEWS = 30, MOST_SEARCHES = 8
const A_MINUTE = 60

export const spotKey = (id: string, season?: number, episode?: number) => (season === undefined || episode === undefined ? id : `${id}:${season}:${episode}`)

// A title only the folder knows goes by its name. Each app has its own ID for one.
const shared = (id: string) => (id.includes('|') ? `folder|${id}` : id)
const own = (id: string) => (id.startsWith('folder|') ? id.slice('folder|'.length) : id)

const out = ({ id, kind, name, year, poster, background, score, tmdb, adult }: Title): Value => ({ id: shared(id), kind, name, year, poster, background, score, tmdb, adult })
function into(value: Value | null): Title | null {
  const t = value?.title as Title | undefined
  return t && typeof t.id === 'string' && typeof t.name === 'string' && (t.kind === 'movie' || t.kind === 'series') ? { ...t, id: own(t.id) } : null
}

/** Short, so what was sent isn't kept twice. */
function markOf(value: Value): string {
  const text = JSON.stringify(value)
  let a = 5381, b = 52711
  for (let i = 0; i < text.length; i++) { const c = text.charCodeAt(i); a = (a * 33) ^ c; b = (b * 31) ^ c }
  return (a >>> 0).toString(36) + (b >>> 0).toString(36)
}

const kindOf = (key: string) => key.split(':', 1)[0]
/** These say when they happened, so a record is new only when that is later. */
const timed = (key: string) => ['place', 'seen'].includes(kindOf(key))

/** `known`: whether a title's ID is settled. One the catalog wasn't asked about yet waits. */
function records(k: Kept, known: (id: string) => boolean): Map<string, { value: Value; at?: number }> {
  const all = new Map<string, { value: Value; at?: number }>()
  for (const t of k.watchlist) all.set(`list:${shared(t.id)}`, { value: { title: out(t) }, at: t.added })
  for (const [key, s] of Object.entries(k.spots)) {
    if (!known(s.title.id)) continue
    const where = { title: out(s.title), season: s.season, episode: s.episode }
    all.set(`place:${shared(key)}`, { value: { ...where, ms: Math.round(s.at * 1000), of: s.of ? Math.round(s.of * 1000) : null, done: s.done }, at: s.when })
    if (s.done || s.at >= A_MINUTE) all.set(`seen:${shared(key)}`, { value: { ...where, at: s.when }, at: s.when })
  }
  for (const id of k.hidden) all.set(`hidden:${shared(id)}`, { value: {} })
  for (const a of k.asked) all.set(`asked:${shared(a.id)}`, { value: { title: out(a), as: a.as ?? '' } })
  for (const n of k.news) all.set(`news:${shared(n.title.id)}`, { value: { title: out(n.title), at: n.at, seen: n.seen }, at: n.at })
  if (k.searches.length) all.set('searches', { value: { list: k.searches } })
  return all
}

/** What the computer hasn't heard of yet. */
export function changes(k: Kept, now: number, known: (id: string) => boolean = () => true): Kind[] {
  const all = records(k, known), found: Kind[] = []
  for (const [key, { value, at }] of all) {
    const last = k.sent[key]
    if (last?.mark === markOf(value)) continue
    if (!last) found.push({ key, value, at: key === 'searches' ? 1 : at ?? now })  // Searches here from before join the others, below.
    else if (!timed(key)) found.push({ key, value, at: Math.max(now, last.at + 1) })
    else if (at! > last.at) found.push({ key, value, at: at! })
  }
  for (const [key, last] of Object.entries(k.sent)) {
    if (last.mark !== null && !all.has(key) && !timed(key)) found.push({ key, value: null, at: Math.max(now, last.at + 1) })
  }
  return found
}

/** After the computer took `pushed` and answered with `given`. Something changed here meanwhile stays, and goes next. */
export function follow(k: Kept, pushed: Kind[], given: Kind[], cursor: string, now: number, known: (id: string) => boolean = () => true): Kept {
  const sent = { ...k.sent }
  const first = !k.sent.searches
  for (const p of pushed) sent[p.key] = { at: p.at, mark: p.value && markOf(p.value) }
  const next: Kept = { ...k, sent, cursor }
  const newer = new Map(changes(next, now, known).map((c) => [c.key, c.at]))
  const taken: Kind[] = []
  for (const r of given) {
    if ((newer.get(r.key) ?? 0) > r.at) continue
    taken.push(r)
    const id = own(r.key.slice(r.key.indexOf(':') + 1)), title = into(r.value)
    switch (kindOf(r.key)) {
      case 'list':
        next.watchlist = next.watchlist.filter((t) => t.id !== id)
        if (title) next.watchlist = [...next.watchlist, { ...title, added: r.at }].sort((a, b) => b.added - a.added)
        break
      case 'place': {
        const { ms, of, done, season, episode } = (r.value ?? {}) as { ms?: number; of?: number; done?: boolean; season?: number; episode?: number }
        next.spots = { ...next.spots }
        if (r.value && typeof ms === 'number') {
          // One marked in an app can come without its title: the ID and the folder say which it is.
          const which = title ?? { id: season === undefined || episode === undefined ? id : id.replace(/:\d+:\d+$/, ''), kind: season === undefined ? 'movie' as const : 'series' as const, name: '' }
          next.spots[id] = { title: which, season: season ?? undefined, episode: episode ?? undefined, at: ms / 1000, of: (of ?? 0) / 1000, done: done === true, when: r.at }
        } else delete next.spots[id]
        break
      }
      case 'hidden':
        next.hidden = next.hidden.filter((h) => h !== id)
        if (r.value) next.hidden = [...next.hidden, id]
        break
      case 'asked':
        next.asked = next.asked.filter((a) => a.id !== id)
        if (title) next.asked = [...next.asked, { ...title, as: String(r.value!.as ?? '') }]
        break
      case 'news':
        next.news = next.news.filter((n) => n.title.id !== id)
        if (title) next.news = [...next.news, { title, at: Number(r.value!.at) || r.at, seen: r.value!.seen === true }].sort((a, b) => b.at - a.at).slice(0, MOST_NEWS)
        break
      case 'searches': {
        const list = (Array.isArray(r.value?.list) ? r.value.list : []).filter((q): q is string => typeof q === 'string')
        next.searches = (first ? [...new Set([...next.searches, ...list])] : list).slice(0, MOST_SEARCHES)
      }
    }
  }
  const all = records(next, known)
  for (const r of taken) {
    // What was joined of the searches goes back as something new.
    const now = r.key === 'searches' && first ? r.value : all.get(r.key)?.value
    sent[r.key] = { at: r.at, mark: now ? markOf(now) : null }
  }
  return next
}
