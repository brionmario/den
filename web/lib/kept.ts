// What a profile keeps, and how it stays the same on every device: records with a time each, of which the newest wins.
// server/den_kept.py stores them. Kept.swift and Kept.kt make the same records from what the apps keep: change the three together.
import type { Title } from './catalog'
import type { Place } from './folder'
import { wantKey, type Part } from './wanted.ts'

/** Where a movie or episode was left. */
export interface Spot extends Place { title: Title; season?: number; episode?: number }
/** A movie or episode in the history, which only watching it puts there. */
export interface Seen { title: Title; season?: number; episode?: number; at: number }
export interface Saved extends Title { added: number }
/** `as` is the profile's name when it was asked for: the request list has it by that, whatever the name is now. */
export interface Asked extends Title, Part { as?: string
  /** How many episodes of it the folder had then. */
  had?: number }
/** Something asked for that became ready, newest first in the bell's panel. */
export interface News extends Part { title: Title; at: number; seen: boolean }
type Value = Record<string, unknown>
export interface Kind { key: string; at: number; value: Value | null }
export interface Kept {
  /** By `spotKey`. */
  spots: Record<string, Spot>
  /** By `spotKey` too. */
  seen: Record<string, Seen>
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
export const EMPTY: Kept = { spots: {}, seen: {}, watchlist: [], asked: [], news: [], searches: [], hidden: [], cursor: '', sent: {} }
export const MOST_NEWS = 30, MOST_SEARCHES = 8
/** A full history, as in the apps. */
const MOST_SEEN = 300
const A_MINUTE = 60

export const spotKey = (id: string, season?: number, episode?: number) => (season === undefined || episode === undefined ? id : `${id}:${season}:${episode}`)

const newest = (seen: Record<string, Seen>): Record<string, Seen> => {
  const all = Object.entries(seen)
  return all.length <= MOST_SEEN ? seen : Object.fromEntries(all.sort((a, b) => b[1].at - a[1].at).slice(0, MOST_SEEN))
}
/** What a video leaves as it plays. It is in the history once it ran for a minute, or to its end. */
export function played(k: Kept, spot: Spot): Kept {
  const key = spotKey(spot.title.id, spot.season, spot.episode)
  const seen = spot.done || spot.at >= A_MINUTE ? newest({ ...k.seen, [key]: { title: spot.title, season: spot.season, episode: spot.episode, at: spot.when } }) : k.seen
  return { ...k, spots: { ...k.spots, [key]: spot }, seen, hidden: k.hidden.filter((id) => id !== spot.title.id) }
}
/** Titles watched, newest first, each once. */
export function history(seen: Record<string, Seen>): Title[] {
  const by = new Map<string, Title>()
  for (const s of Object.values(seen).sort((a, b) => b.at - a.at)) if (!by.has(s.title.id)) by.set(s.title.id, s.title)
  return [...by.values()]
}
/**
 * What a browser stored before it had a history of its own: that was made from the places each time. All of it is
 * read from the computer again, which has the real one, and only what it hasn't heard of is made from a place.
 */
export function complete(old: Partial<Kept>): Kept {
  const k: Kept = { ...EMPTY, ...old }
  if (old.seen) return k
  const seen: Record<string, Seen> = {}
  for (const [key, s] of Object.entries(k.spots)) {
    if (!k.sent[`place:${shared(key)}`] && (s.done || s.at >= A_MINUTE)) seen[key] = { title: s.title, season: s.season, episode: s.episode, at: s.when }
  }
  return { ...k, seen, cursor: '', sent: Object.fromEntries(Object.entries(k.sent).filter(([key]) => kindOf(key) !== 'seen')) }
}

// A title only the folder knows goes by its name. Each app has its own ID for one.
const shared = (id: string) => (id.includes('|') ? `folder|${id}` : id)
const own = (id: string) => (id.startsWith('folder|') ? id.slice('folder|'.length) : id)

const out = ({ id, kind, name, year, poster, background, score, tmdb, adult }: Title): Value => ({ id: shared(id), kind, name, year, poster, background, score, tmdb, adult })
function into(value: Value | null): Title | null {
  const t = value?.title as Title | undefined
  return t && typeof t.id === 'string' && typeof t.name === 'string' && (t.kind === 'movie' || t.kind === 'series') ? { ...t, id: own(t.id) } : null
}

/** Which part of a show a record is about. The apps can leave out what there is none of, or say null. */
function partIn({ season, episode }: Value): Part {
  if (typeof season !== 'number') return {}
  return typeof episode === 'number' ? { season, episode } : { season }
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
  }
  for (const [key, s] of Object.entries(k.seen)) {
    if (known(s.title.id)) all.set(`seen:${shared(key)}`, { value: { title: out(s.title), season: s.season, episode: s.episode, at: s.at }, at: s.at })
  }
  for (const id of k.hidden) all.set(`hidden:${shared(id)}`, { value: {} })
  for (const a of k.asked) all.set(`asked:${wantKey(shared(a.id), a)}`, { value: { title: out(a), as: a.as ?? '', season: a.season, episode: a.episode, had: a.had } })
  for (const n of k.news) all.set(`news:${wantKey(shared(n.title.id), n)}`, { value: { title: out(n.title), at: n.at, seen: n.seen, season: n.season, episode: n.episode }, at: n.at })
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
    if (last.mark === null || all.has(key) || kindOf(key) === 'place') continue
    // One whose title isn't looked up yet is still here, and the oldest leave a full history by themselves. Only one that was cleared goes everywhere.
    if (kindOf(key) === 'seen' && (k.seen[own(key.slice('seen:'.length))] || Object.keys(k.seen).length >= MOST_SEEN)) continue
    found.push({ key, value: null, at: Math.max(now, last.at + 1) })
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
      case 'seen': {
        const { season, episode } = (r.value ?? {}) as { season?: number; episode?: number }
        next.seen = { ...next.seen }
        if (title) next.seen = newest({ ...next.seen, [id]: { title, season: season ?? undefined, episode: episode ?? undefined, at: r.at } })
        else delete next.seen[id]
        break
      }
      case 'hidden':
        next.hidden = next.hidden.filter((h) => h !== id)
        if (r.value) next.hidden = [...next.hidden, id]
        break
      case 'asked':
        next.asked = next.asked.filter((a) => wantKey(a.id, a) !== id)
        if (title) next.asked = [...next.asked, { ...title, as: String(r.value!.as ?? ''), ...partIn(r.value!), ...(typeof r.value!.had === 'number' ? { had: r.value!.had } : {}) }]
        break
      case 'news':
        next.news = next.news.filter((n) => wantKey(n.title.id, n) !== id)
        if (title) next.news = [...next.news, { title, at: Number(r.value!.at) || r.at, seen: r.value!.seen === true, ...partIn(r.value!) }].sort((a, b) => b.at - a.at).slice(0, MOST_NEWS)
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
