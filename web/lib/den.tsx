'use client'
// What every page shares: the folder, where videos were left, the watchlist, requests and the player.
import { useRouter } from 'next/navigation'
import { createContext, useCallback, useContext, useEffect, useMemo, useRef, useState, type ReactNode } from 'react'
import type { Title } from './catalog'
import { current, group, nameKey, nameOf, same, type Item, type Mine, type Place, type Places, type Video } from './folder'
import { load, store, useFound } from './found'
import { linkTo } from './link'
import { changes, EMPTY, history, MOST_NEWS, MOST_SEARCHES, played, spotKey, type Asked, type Kept, type News, type Spot } from './kept'
import { post } from './post'
import { exchange, GUEST, keyFor, loadKept, RULES, useProfiles, type Everyone, type Profile, type Rules } from './profiles'
import { askedFor, countOf, isHere, lostOf, wantKey, wantName, type Part } from './wanted'

export { post, type Asked, type News, type Rules }

type Status = 'loading' | 'unpaired' | 'ready' | 'offline'
/** `speed` is carried from the episode before. */
export interface Playing { title: Mine; video: Video; fromStart?: boolean; speed?: number }
/** `asked` is the title a notice follows on the request list. */
export interface Notice { title: string; message: string; ready?: Title & Part; asked?: Title & Part
  /** An episode that isn't in the folder: the popup asks how much of its show to get. */
  want?: Title & Part }
/** A title on the computer's request list, oldest first. */
export interface Queued { id: string; state: 'waiting' | 'working' | 'done' | 'failed' | 'missing' | 'choose'; progress: number | null
  /** The computer found several and can't decide. Only for a title this device asked for. */
  choices?: Choice[]
  /** Another title was chosen in its place: the path of its file in the folder. */
  became?: string
}
export interface Choice { key: string; name: string; size: number | null
  /** It isn't the title asked for, but another one, saved under its own name. "title": not known which kind. */
  other?: 'movie' | 'series' | 'title' | null
  /** What sets it apart, written by the computer: "54 seeders · 1080p · HEVC". */
  about?: string | null
  /** Where it comes from, in the computer's words: "Internet Archive". */
  source?: string
}
/** Above the choices: whether the title itself is among them. */
export const choiceWords = (name: string, choices: Choice[]) =>
  choices.every((c) => c.other) ? `Den couldn't find ${name}. These come closest, and are added under their own name.` : `There is more than one ${name}.`
/** What a private profile shows once its password was typed. */
export interface Showing { history: boolean; downloads: boolean; searches: boolean }
const NOWHERE: Places = {}
const ALL: Showing = { history: true, downloads: true, searches: true }
const NONE: Showing = { history: false, downloads: false, searches: false }
const NOTHING: never[] = []
interface Den {
  rules: Rules
  /** A private profile's password was typed in this tab, and it hasn't been closed since. */
  open: boolean
  /** Gives the problem, or ''. */
  unlock: (password: string) => Promise<string>
  lock: () => void
  showing: Showing
  show: (what: Partial<Showing>) => void
  /** The last few searches that led somewhere, newest first. */
  searches: string[]
  searched: (words: string) => void
  clearSearches: () => void
  status: Status
  mine: Mine[]
  /** The title as it is in the folder, or undefined. */
  find: (t: Title) => Mine | undefined
  refresh: () => Promise<void>
  places: Places
  keep: (title: Mine, video: Video, place: Place) => void
  /** Whether a movie or episode was watched. Undefined when it wasn't started, or while that isn't kept or shown. */
  placeOf: (t: Title, at?: { season: number; episode: number }) => Place | undefined
  /** Marks a movie or an episode as watched or not. Null while a history isn't kept or shown. */
  mark: ((t: Title, done: boolean, at?: { season: number; episode: number }) => void) | null
  /** Titles taken off Continue watching. Their places stay. */
  hidden: string[]
  hide: (t: Title) => void
  /** Titles watched, newest first. */
  watched: Title[]
  clearHistory: () => void
  /** What lets this account ask TMDB: '' when it can't, null while that isn't known yet. */
  tmdb: string | null
  watchlist: Title[]
  toggle: (t: Title) => void
  asked: Asked[]
  /** The request list, or null when nothing on the computer works through it. */
  queue: Queued[] | null
  news: News[]
  /** How many things in the bell's panel are new or need an answer. */
  unseen: number
  /** The panel was looked at. A choice still to be made keeps counting. */
  seeNews: () => void
  clearNews: () => void
  /** Says which one to get. Gives the problem, or ''. */
  choose: (id: string, key: string) => Promise<string>
  /** Plays a title from the folder; one that isn't there goes on the request list. */
  play: (t: Title, at?: { season: number; episode: number }, fromStart?: boolean) => void
  /** Puts a title, or a part of a show, on the request list. */
  ask: (t: Title, part?: Part) => Promise<void>
  playing: Playing | null
  setPlaying: (p: Playing | null) => void
  notice: Notice | null
  setNotice: (n: Notice | null) => void
}
const Context = createContext<Den | null>(null)
export const useDen = (): Den => useContext(Context)!

/** Only these, so nothing else of a request goes with it. */
const partOf = ({ season, episode }: Part): Part => (season === undefined ? {} : episode === undefined ? { season } : { season, episode })
const brief = ({ id, kind, name, year, poster, background, score, tmdb, adult }: Title): Title => ({ id, kind, name, year, poster, background, score, tmdb, adult })
/** How a title on the request list is coming along. `step` is 0 while it is looked for, 1 while it is fetched and 2 while it is put in the
 *  folder. `percent` is how far that step is: null when it isn't known, and undefined when nothing is going on. */
export function stage(queue: Queued[] | null, id: string): { words: string; step?: 0 | 1 | 2; percent?: number | null; choose?: boolean; failed?: boolean } {
  const at = queue ? queue.findIndex((q) => q.id === id) : -1
  if (!queue || at < 0) return { words: 'On the request list' }
  const { state, progress } = queue[at]
  if (state === 'failed') return { words: "It couldn't be added to your folder.", failed: true }
  if (state === 'choose') return { words: 'Choose which one to get', choose: true }
  if (state === 'missing') return { words: 'Not found yet. Den keeps looking.' }
  if (state === 'done' || (state === 'working' && progress === 100)) return { words: 'Adding it to your folder', step: 2, percent: null }
  if (state === 'working') return progress === null ? { words: 'Looking for it', step: 0, percent: null } : { words: 'Getting it', step: 1, percent: progress || null }  // 0% says only that it began.
  const ahead = queue.slice(0, at).filter((q) => q.state === 'waiting' || q.state === 'working').length
  return { words: ahead ? `Waiting, ${ahead} ahead of it` : 'Starting', step: 0, percent: ahead ? 0 : null }
}

/** Whether this browser can still be asked for notifications. It offers them on HTTPS and on the computer itself only. */
export const canAskToNotify = () => typeof Notification !== 'undefined' && window.isSecureContext && Notification.permission === 'default'

function notify(title: string, body: string, tag: string, open: () => void) {
  if (typeof Notification === 'undefined' || Notification.permission !== 'granted') return
  try {
    // One tag for a title, so two open tabs show one notification.
    const n = new Notification(title, { body, tag, icon: '/icon.png' })
    n.onclick = () => { window.focus(); n.close(); open() }
  } catch { /* Chrome on Android has none for a page; the popup is there. */ }
}

/** Starts afresh for each profile, which has its own places, watchlist and requests. */
export function DenProvider({ children }: { children: ReactNode }) {
  const { current } = useProfiles()
  return <Own key={current?.id ?? ''} profile={current}>{children}</Own>
}

function Own({ profile, children }: { profile: Profile | null; children: ReactNode }) {
  const { read, shared, meet, adopt, accounts } = useProfiles()
  const owner = profile?.id ?? ''
  // The request list says who asked. "Guest" says nothing more than the browser's name does.
  const who = !profile || profile.name === GUEST ? '' : profile.name
  const [status, setStatus] = useState<Status>('loading')
  const [items, setItems] = useState<Item[] | null>(null)
  const [found] = useFound(items)
  const [kept, setKept] = useState<Kept>(EMPTY)
  const { watchlist: allWatchlist, asked: waitingFor, news: arrived, searches: lastSearches } = kept
  const [playing, setPlaying] = useState<Playing | null>(null)
  const [notice, setNotice] = useState<Notice | null>(null)
  const [queue, setQueue] = useState<Queued[] | null>(null)
  const [heard, setHeard] = useState(false)  // The computer said what is on its list, or that nothing works through it.
  const [seenFailed, setSeenFailed] = useState<string[]>([])
  const rules = accounts[owner] ?? RULES
  const [token, setToken] = useState('')
  const [chosen, setChosen] = useState(ALL)
  const [settled, setSettled] = useState(false)  // What this browser keeps was read.
  const [adult, setAdult] = useState<{ token: string; yes: boolean } | null>(null)
  const asking = useRef(false)
  const latest = useRef(0)
  const told = useRef(new Set<string>())
  const router = useRouter()

  /** All of it is stored together, so another tab can't mix two of them. */
  const latestKept = useRef(EMPTY)
  const change = useCallback((make: (old: Kept) => Kept) => {
    const next = make(latestKept.current)
    if (next === latestKept.current) return
    latestKept.current = next
    if (owner) store(keyFor(owner, 'kept'), next)
    setKept(next)
  }, [owner])

  // A private profile keeps everything as usual, and shows none of it until its password is typed.
  const open = rules.private && !!token
  const showing = !rules.private ? ALL : open ? chosen : NONE
  const asked = showing.downloads ? waitingFor : NOTHING
  const news = showing.downloads ? arrived : NOTHING
  const pass = showing.downloads ? token : ''
  const tmdb = !settled ? null : !open ? '' : adult?.token !== token ? null : adult.yes ? token : ''
  // The watchlist itself isn't hidden, but what came from TMDB is while the account is locked.
  const watchlist = useMemo(() => (tmdb ? allWatchlist : allWatchlist.filter((t) => !t.tmdb && !t.adult)), [allWatchlist, tmdb])

  /** What was hidden goes at once, even when the computer doesn't answer. */
  const drop = useCallback(() => { latest.current++; setItems(null); setStatus((s) => (s === 'ready' ? 'loading' : s)) }, [])
  const lock = useCallback(() => {
    drop()
    setToken((old) => {
      if (old) void post('/api/private/close', { profile: owner, token: old }).catch(() => {})
      return ''
    })
    try { sessionStorage.removeItem('open') } catch { /* Nothing was kept. */ }
  }, [owner, drop])
  const refresh = useCallback(async () => {
    const turn = ++latest.current
    try {
      const r = await fetch('/api/library?profile=' + owner, { headers: pass ? { 'X-Den-Open': pass } : {} })
      if (r.status === 401) { setItems(null); setStatus('unpaired'); return }
      if (!r.ok) throw new Error()
      const { items: next, open: still } = (await r.json()) as { items: Item[]; open?: boolean }
      if (pass && still === false) lock()  // Its time is up, or the password was changed.
      if (turn !== latest.current) return  // An older answer may still have what is hidden now.
      // The same list keeps its identity, so an unchanged folder doesn't redraw the page.
      setItems((old) => (JSON.stringify(old) === JSON.stringify(next) ? old : next))
      setStatus('ready')
    } catch { setStatus('offline') }
  }, [owner, pass, lock])
  const unlock = useCallback(async (password: string) => {
    try {
      const r = await post('/api/private/open', { profile: owner, password })
      const body = (await r.json()) as { token?: string; error?: string }
      if (!r.ok || !body.token) return body.error ?? 'Something went wrong. Try again.'
      // For as long as this tab is open, so a reload doesn't ask again.
      try { sessionStorage.setItem('open', JSON.stringify({ owner, token: body.token })) } catch { /* Private browsing: asks again. */ }
      setToken(body.token)
      return ''
    } catch { return "The computer isn't answering." }
  }, [owner])
  const show = useCallback((what: Partial<Showing>) => {
    if (what.downloads === false) drop()
    setChosen((old) => { const all = { ...old, ...what }; store(keyFor(owner, 'showing'), all); return all })
  }, [owner, drop])

  useEffect(() => {
    if (!read || shared === null) return  // Who is watching, and what they kept, isn't known yet.
    let was: { owner?: string; token?: string } = {}
    try { was = JSON.parse(sessionStorage.getItem('open') ?? '{}') } catch { /* Starts closed. */ }
    if (was.owner === owner && was.token) setToken(was.token)
    else if (was.token) {  // Someone else is watching now.
      void post('/api/private/close', { profile: was.owner, token: was.token }).catch(() => {})
      try { sessionStorage.removeItem('open') } catch { /* As above. */ }
    }
    // What is kept is read after the first draw, which has to match the file the server sent.
    if (owner) {
      latestKept.current = loadKept(owner)
      setKept(latestKept.current)
      setSeenFailed(load(keyFor(owner, 'seenFailed'), []))
      setChosen({ ...ALL, ...load(keyFor(owner, 'showing'), {}) })
    }
    setSettled(true)
  }, [read, shared, owner])

  // The computer says whether an open account may ask TMDB. That can change, or the account's time can be up.
  useEffect(() => {
    if (!open) { setAdult(null); return }
    let over = false
    const look = async () => {
      if (document.hidden) return
      try {
        const r = await fetch('/api/settings', { headers: { 'X-Den-Open': token } })
        const yes = r.ok && ((await r.json()) as { adult?: boolean }).adult === true
        if (!over) setAdult((old) => (old?.token === token && old.yes === yes ? old : { token, yes }))
      } catch { if (!over) setAdult((old) => (old?.token === token ? old : { token, yes: false })) }
    }
    void look()
    document.addEventListener('visibilitychange', look)
    const timer = setInterval(look, 30_000)
    return () => { over = true; document.removeEventListener('visibilitychange', look); clearInterval(timer) }
  }, [open, token])
  useEffect(() => {
    void refresh()
    const seen = () => { if (!document.hidden) void refresh() }
    document.addEventListener('visibilitychange', seen)
    const timer = setInterval(seen, 60_000)
    return () => { document.removeEventListener('visibilitychange', seen); clearInterval(timer) }
  }, [refresh])

  const mine = useMemo(() => group(items ?? [], found), [items, found])
  const find = useCallback((t: Title) => mine.find((m) => same(m, t)), [mine])
  /** The catalog was asked what this title is. Until then its ID can still change. */
  const known = useCallback((id: string) => !id.includes('|') || found[id] === null, [found])

  // The computer keeps the profiles, and what each one keeps, for every device. What changed goes there and comes back.
  const busy = useRef(false)
  const missed = useRef(false)
  const sync = useCallback(async () => {
    if (busy.current) { missed.current = true; return }
    busy.current = true
    try {
      await meet()
      if (!shared) return  // Asked again as soon as they are.
      if (!owner) {
        const r = await fetch('/api/profiles')
        if (r.ok) adopt((await r.json()) as Everyone)
        return
      }
      for (let more = true; more;) {
        const got = await exchange(owner, latestKept.current, () => latestKept.current, token, known)
        if (!got) return
        change(() => got.kept)
        adopt(got.everyone)
        more = got.more
      }
    } catch { /* The computer isn't answering: asked again soon. */ } finally {
      busy.current = false
      if (missed.current) { missed.current = false; void again.current() }
    }
  }, [meet, shared, owner, token, known, adopt, change])
  const again = useRef(sync)
  useEffect(() => { again.current = sync }, [sync])
  const ready = status === 'ready' && read && (settled || shared === null)
  useEffect(() => {
    if (!ready) return
    void sync()
    const look = () => { if (!document.hidden) void sync() }
    // Leaving the page sends what is new, as someone may go on with another device.
    const leave = () => { void sync() }
    document.addEventListener('visibilitychange', leave)
    const timer = setInterval(look, 15_000)
    return () => { document.removeEventListener('visibilitychange', leave); clearInterval(timer) }
  }, [ready, sync])
  useEffect(() => {
    if (!ready || !shared || !changes(kept, Date.now(), known).length) return
    const timer = setTimeout(() => void again.current(), 1500)
    return () => clearTimeout(timer)
  }, [ready, shared, kept, known])

  // Places from before were kept by file. They move over once the catalog has said what each file is.
  useEffect(() => {
    if (!settled || !owner) return
    const old = load<Places>(keyFor(owner, 'places'), {})
    const moved: Record<string, Spot> = {}
    for (const t of mine) for (const f of known(t.id) ? t.files : []) {
      const place = old[f.item.id], key = spotKey(t.id, f.season, f.episode)
      if (place && !(moved[key]?.when > place.when)) moved[key] = { ...place, title: brief(t), season: f.season, episode: f.episode }
      delete old[f.item.id]
    }
    if (!Object.keys(moved).length) return
    change((k) => ({ ...Object.entries(moved).filter(([key, s]) => !(k.spots[key]?.when >= s.when)).reduce((all, [, s]) => played(all, s), k), hidden: k.hidden }))
    store(keyFor(owner, 'places'), old)
  }, [settled, owner, mine, known, change])
  /** By file, which is how the pages ask. */
  const spots = useMemo(() => {
    const by: Places = {}
    for (const t of mine) for (const f of t.files) {
      const of = (id: string) => kept.spots[spotKey(id, f.season, f.episode)]
      const spot = of(t.id) ?? of(nameKey(nameOf(f.item)))
      if (spot) by[f.item.id] = spot
    }
    return by
  }, [mine, kept.spots])

  // Follows what was asked for: closely while its popup is open or it is being worked on. It goes on in a tab
  // that isn't in front, so its notification comes; browsers slow the timer there to about once a minute.
  const following = notice?.asked && wantKey(notice.asked.id, notice.asked)
  const waiting = showing.downloads ? asked.map((a) => wantKey(a.id, a)).join() : following ?? ''  // While hidden, only what was just asked for.
  const gone = useRef({ owner, ids: new Set<string>() })
  useEffect(() => {
    if (!waiting || status === 'unpaired') return
    if (gone.current.owner !== owner) gone.current = { owner, ids: new Set() }
    const ids = waiting.split(',')
    let timer: ReturnType<typeof setTimeout>
    let over = false
    const look = async () => {
      let pause = 60_000
      try {
        const r = await fetch('/api/requests?profile=' + owner, { headers: pass ? { 'X-Den-Open': pass } : {} })
        if (!r.ok) throw new Error()
        const { worker, requests } = (await r.json()) as { worker: boolean; requests: Queued[] }
        if (over) return
        setQueue(worker ? requests : null)
        setHeard(true)
        // Not while a video plays: what is ready is said after, and needs its request until then.
        const sure = worker && showing.downloads && !playing && status === 'ready'
        const { lost, gone: missed } = lostOf(sure ? ids : [], requests.map((q) => q.id), gone.current.ids)
        if (lost.length) {
          change((k) => ({ ...k, asked: k.asked.filter((a) => !lost.includes(wantKey(a.id, a))) }))
          setNotice((old) => (old?.asked && lost.includes(wantKey(old.asked.id, old.asked))
            ? { title: 'No longer on the request list', message: `${wantName(old.asked.name, old.asked)} was taken off it. Press Play to ask for it again.` } : old))
        }
        gone.current.ids = new Set()
        if (worker) {
          const mine = ids.map((id) => requests.find((q) => q.id === id))
          // Finished, cleared by another device, or being fetched by something else: the file may be in the folder.
          if (mine.some((q) => !q || q.state === 'done' || q.state === 'missing')) await refresh()
          pause = missed.size || following || mine.some((q) => q?.state === 'working') ? 2_000 : 10_000
        }
        if (!over) gone.current.ids = missed
      } catch { pause = 10_000 }
      if (!over) timer = setTimeout(look, pause)
    }
    void look()
    return () => { over = true; clearTimeout(timer) }
  }, [waiting, following, status, refresh, owner, pass, playing, showing.downloads, change])

  // Something asked for is in the folder now.
  useEffect(() => {
    if (playing) return
    // What was chosen for it can be another title: then that is the one that is ready.
    const got = new Map<Asked, Title & Part>()
    for (const a of asked) {
      const q = queue?.find((q) => q.id === wantKey(a.id, a))
      if (q?.became) {
        const it = mine.find((m) => m.files.some((f) => f.item.path === q.became))
        if (it) got.set(a, brief(it))
      } else if ((heard || a.kind === 'movie' || a.episode !== undefined) && isHere(a, mine.find((m) => same(m, a)), q?.state)) got.set(a, { ...brief(a), ...partOf(a) })
    }
    const here = [...got.keys()], ready = [...got.values()]
    if (!here.length) return
    for (const by of new Set(here.map((t) => t.as ?? ''))) {
      void post('/api/requests/ready', { ids: here.filter((t) => (t.as ?? '') === by).map((t) => wantKey(t.id, t)), profile: by, account: owner }).catch(() => {})
    }
    change((k) => ({
      ...k, asked: k.asked.filter((a) => !here.some((h) => wantKey(h.id, h) === wantKey(a.id, a))),
      news: [...ready.map((t) => ({ title: brief(t), ...partOf(t), at: Date.now(), seen: false })), ...k.news.filter((n) => !ready.some((t) => same(t, n.title) && wantKey('', t) === wantKey('', n)))].slice(0, MOST_NEWS),
    }))
    const names = ready.map((t) => wantName(t.name, t)).join(', ')
    const said = { title: 'Ready to watch', message: `${names} ${here.length > 1 ? 'are' : 'is'} in your folder now.` }
    setNotice({ ...said, ready: ready[0] })
    if (!document.hasFocus()) notify(said.title, said.message, wantKey(ready[0].id, ready[0]), () => { setNotice(null); router.push(linkTo(ready[0])) })
  }, [owner, asked, mine, queue, heard, playing, router, change])

  // The computer can't decide which one to get. The popup asks, at once when it is open for this title already.
  useEffect(() => {
    for (const q of queue ?? []) {
      const title = asked.find((a) => wantKey(a.id, a) === q.id)
      if (!title || !q.choices?.length) continue
      const which = q.id + q.choices[0].key
      if (told.current.has(which)) continue
      const open = () => setNotice({ title: 'On the request list', message: `Den is getting ${wantName(title.name, title)}.`, asked: title })  // Shown once one is chosen.
      if (!document.hasFocus() && !told.current.has('away' + which)) {
        told.current.add('away' + which)
        notify('Choose which one to get', choiceWords(wantName(title.name, title), q.choices), q.id, open)
      }
      if (playing || (notice && (!notice.asked || wantKey(notice.asked.id, notice.asked) !== q.id))) continue  // Its turn comes when that is closed.
      told.current.add(which)
      if (!notice) open()
      return
    }
  }, [queue, asked, notice, playing])

  const failed = useMemo(() => asked.map((a) => wantKey(a.id, a)).filter((id) => queue?.some((q) => q.id === id && q.state === 'failed')), [asked, queue])
  const unseen = news.filter((n) => !n.seen).length + failed.filter((id) => !seenFailed.includes(id)).length
    + asked.filter((a) => queue?.some((q) => q.id === wantKey(a.id, a) && q.choices?.length)).length
  const seeNews = useCallback(() => {
    change((k) => (k.news.every((n) => n.seen) ? k : { ...k, news: k.news.map((n) => ({ ...n, seen: true })) }))
    setSeenFailed((old) => {
      if (old.join() === failed.join()) return old
      store(keyFor(owner, 'seenFailed'), failed)
      return failed
    })
  }, [owner, failed, change])
  const clearNews = useCallback(() => change((k) => ({ ...k, news: [] })), [change])

  const choose = useCallback(async (id: string, key: string) => {
    try {
      const r = await post('/api/requests/choose', { id, key, account: owner }, pass)
      if (r.status === 401) setStatus('unpaired')
      if (!r.ok) return ((await r.json().catch(() => ({}))) as { error?: string }).error ?? 'Something went wrong. Try again.'
      setNotice((old) => (old?.asked && wantKey(old.asked.id, old.asked) === id ? { ...old, title: 'On the request list', message: 'Den is getting the one you chose.' } : old))  // It can be another title.
      setQueue((old) => old && old.map((q) => (q.id === id ? { id, state: 'waiting', progress: null } : q)))
      return ''
    } catch { return "The computer isn't answering." }
  }, [owner, pass])

  const keep = useCallback((t: Mine, f: Video, place: Place) => {
    if (!rules.history) return
    const spot: Spot = { ...place, title: brief(t), season: f.season, episode: f.episode }
    change((k) => played(k, spot))
  }, [rules.history, change])
  const remembers = rules.history && showing.history
  const placeOf = useCallback((t: Title, at?: { season: number; episode: number }) => {
    if (!remembers) return undefined
    const own = find(t)
    const file = own && (at ? own.files.find((f) => f.season === at.season && f.episode === at.episode) : own.files[0])
    return kept.spots[spotKey(own?.id ?? t.id, at?.season, at?.episode)] ?? (file && spots[file.item.id]) ?? kept.spots[spotKey(t.id, at?.season, at?.episode)]
  }, [remembers, find, kept.spots, spots])
  // It isn't in the history, which is what was played.
  const marking = useCallback((t: Title, done: boolean, at?: { season: number; episode: number }) => {
    const title = brief(find(t) ?? t)
    change((k) => ({ ...k, spots: { ...k.spots, [spotKey(title.id, at?.season, at?.episode)]: { at: 0, of: 0, done, when: Date.now(), title, ...at } } }))
  }, [find, change])
  const mark = remembers ? marking : null
  const hide = useCallback((t: Title) => change((k) => (k.hidden.includes(t.id) ? k : { ...k, hidden: [...k.hidden, t.id] })), [change])
  // As with the watchlist, what came from TMDB isn't shown while the account is locked.
  const watched = useMemo(() => (remembers ? history(kept.seen).filter((t) => tmdb || (!t.tmdb && !t.adult)) : NOTHING), [remembers, kept.seen, tmdb])
  const clearHistory = useCallback(() => change((k) => ({ ...k, seen: {} })), [change])

  // Kept while they aren't used, so turning them on again brings them back.
  const places = remembers ? spots : NOWHERE
  const searches = showing.searches ? lastSearches : NOTHING
  const searched = useCallback((words: string) => {
    const q = words.trim().slice(0, 200)
    if (!rules.searches || q.length < 2) return
    change((k) => ({ ...k, searches: [q, ...k.searches.filter((o) => o.toLowerCase() !== q.toLowerCase())].slice(0, MOST_SEARCHES) }))
  }, [rules.searches, change])
  const clearSearches = useCallback(() => change((k) => ({ ...k, searches: [] })), [change])

  const toggle = useCallback((t: Title) => change((k) => ({
    ...k, watchlist: k.watchlist.some((w) => same(w, t)) ? k.watchlist.filter((w) => !same(w, t)) : [{ ...brief(t), added: Date.now() }, ...k.watchlist],
  })), [change])

  const ask = useCallback(async (t: Title, part: Part = {}) => {
    if (asking.current) return
    const year = parseInt(t.year ?? '', 10) || null
    const name = wantName(year ? `${t.name} (${year})` : t.name, part)
    const title = "This isn't in your folder yet"
    // Without IMDb's ID the computer couldn't keep it from everyone else's list once it is there.
    if (t.tmdb && !/^tt\d+$/.test(t.id)) { setNotice({ title, message: `${name} can't be asked for, as it isn't on IMDb.` }); return }
    asking.current = true
    try {
      const r = await post('/api/requests', { id: t.id, kind: t.kind, name: t.name, year, ...part, profile: who, account: owner }, pass)
      const body = (await r.json()) as { added?: boolean; here?: boolean; error?: string }
      if (r.status === 401) { setStatus('unpaired'); return }
      if (!r.ok) throw new Error(body.error)
      if (body.here) { await refresh(); setNotice({ title: 'Ready to watch', message: `${wantName(t.name, part)} is in your folder now.`, ready: { ...brief(t), ...part } }); return }
      const own = mine.find((m) => same(m, t))
      const row: Asked = { ...brief(t), ...part, as: who, ...(own && t.kind === 'series' ? { had: countOf(own.files, part) } : {}) }
      change((k) => (k.asked.some((a) => same(a, t) && wantKey('', a) === wantKey('', part)) ? k : { ...k, asked: [...k.asked, row] }))
      setNotice({ title, message: body.added ? `We've added ${name} to the request list.` : `${name} is already on the request list.`, asked: { ...brief(t), ...part } })
    } catch (e) {
      const why = e instanceof Error && e.message && !(e instanceof TypeError) ? e.message : "The computer isn't answering."
      setNotice({ title, message: `${name} couldn't be added to the request list. ${why}` })
    } finally { asking.current = false }
  }, [owner, who, pass, mine, refresh, change])

  const play = useCallback((t: Title, at?: { season: number; episode: number }, fromStart?: boolean) => {
    const own = mine.find((m) => same(m, t))
    const video = own && (at ? own.files.find((f) => f.season === at.season && f.episode === at.episode) : current(own, places))
    if (own && video) setPlaying({ title: own, video, fromStart })
    else if (t.kind === 'movie') void ask(t)
    else {
      const name = wantName(t.name, at ?? {})
      const coming = askedFor(asked.filter((a) => same(a, t)), at ?? {})  // Without an episode, only the full show leaves nothing to choose.
      if (coming) setNotice({ title: 'On the request list', message: `Den is getting ${wantName(coming.name, coming)}.`, asked: coming })
      else setNotice({ title: "This isn't in your folder yet", message: `${name} can be added to the request list. How much do you want?`, want: { ...brief(t), ...at } })
    }
  }, [mine, places, asked, ask])

  const value = useMemo(
    () => ({ rules, open, unlock, lock, showing, show, searches, searched, clearSearches, status, mine, find, refresh, places, keep, placeOf, mark, hidden: kept.hidden, hide, watched, clearHistory, tmdb, watchlist, toggle, asked, queue, news, unseen, seeNews, clearNews, choose, play, ask, playing, setPlaying, notice, setNotice }),
    [rules, open, unlock, lock, showing, show, searches, searched, clearSearches, status, mine, find, refresh, places, keep, placeOf, mark, kept.hidden, hide, watched, clearHistory, tmdb, watchlist, toggle, asked, queue, news, unseen, seeNews, clearNews, choose, play, ask, playing, notice],
  )
  return <Context.Provider value={value}>{children}</Context.Provider>
}
