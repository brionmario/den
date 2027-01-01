'use client'
// What the admin pages share: the server's state, sign-in, and changes. The server's side is
// server/den_admin.py. Keys go to it once and never come back.
import { createContext, useCallback, useContext, useEffect, useMemo, useRef, useState, type ReactNode } from 'react'
import type { Choice } from './den'
import { group, nameKey, nameOf, type Item, type Mine } from './folder'
import { useFound } from './found'
import { key, type Kind } from './names'
import { isHere } from './wanted'

export type Service = 'tmdb' | 'opensubtitles' | 'torbox' | 'real_debrid' | 'all_debrid'
export interface Device { id: string; name: string; app: string; last: number; watching: boolean }
/** A profile on one device, and what it saves and shares. */
export interface AccountRow { key: string; name: string; guest: boolean; avatar: string; theme: string; history: boolean; share: boolean; searches: boolean; adult: boolean
  private: boolean
  /** It was private and is no longer there, but titles are still hidden for it. */
  gone?: boolean
}
export interface Request { id: string
  /** For a part of a show: the show's own ID, and which part. */
  title?: string; season?: number; episode?: number
  kind: Kind; name: string; year: number | null; by: string[]; at: number
  /** `missing`: it isn't on the computer yet, and is looked for again later. */
  state: 'waiting' | 'working' | 'done' | 'failed' | 'missing' | 'choose'
  /** What went wrong last time. */
  note?: string
  /** The last percentage the script printed, while it runs. */
  progress?: number
  /** What the movie store says of its download, while it runs: bytes, bytes a second, how many it is connected to and how many have
   *  all of it, what holds it up, and the program that downloads it. */
  going?: { percent?: number; size?: number; speed?: number; upload?: number; peers?: number; seeders?: number; doing?: string; using?: string
    /** Its speed limits, and which buttons it can have. */
    down?: number; up?: number; can?: ('pause' | 'check' | 'peers' | 'limits')[] }
  /** When a failed one is tried again. */
  next?: number
  /** What the movie store has, when it can't decide. */
  choices?: Choice[]
  /** What else it had when one was picked, to switch to. Empty when that isn't known any more. */
  others?: Choice[]
}
export interface State {
  name: string; address: string; port: number; nextPort: number
  code: string; codeSeconds: number
  source: string; awake: boolean; canStayAwake: boolean
  folders: { path: string; videos: number; found: boolean }[]
  /** Seconds since the folders were read. */
  checked: number | null
  items: Item[]; devices: Device[]; requests: Request[]
  /** Whether this computer runs a script for each request. */
  worker: boolean
  /** That script is Den's own, which looks on this computer. */
  finds: boolean
  /** What gets the titles that aren't on the computer, and the ones to choose from. */
  provider: string
  providers: { list: { name: string; image: number | null
    /** Whether it can get a magnet link the owner has. */
    magnets: boolean }[]; folder: string; formats: string[] }
  /** How many requests are worked on at a time, 1 to 10. */
  atOnce: number
  /** What the store's files should be like, in GB. Null is for any. */
  want: { format: string | null; from: number | null; to: number | null; most: number | null }
  keys: Partial<Record<Service, { saved: number; refused: boolean; login: boolean }>>
  accounts: AccountRow[]
  /** The titles in the folder that Den knows by an ID, or the owner chose people for. `files`: its videos, by ID. `asked`: the accounts that
   *  asked for it. `access`: those that see it, or null for everyone. `by`: the private accounts that have it. `shared`: everyone sees it. */
  titles: { id: string; name: string; files: string[]; asked: string[]; access: string[] | null; by: string[]; shared: boolean }[]
  now: number
  /** When the pairing code changes, by this browser's clock. */
  until: number
}
type Phase = 'loading' | 'signin' | 'password' | 'down' | 'ready'
interface Admin {
  phase: Phase
  problem: string
  offline: boolean
  state: State | null
  titles: Mine[]
  /** Titles the catalog has no match for. */
  lost: Mine[]
  refresh: () => Promise<void>
  /** Sends a change, says `done` and reads the state again. Gives the problem, or ''. */
  act: (name: string, data: object, done?: string) => Promise<string>
  say: (words: string) => void
  said: string
  lookAgain: () => void
  signOut: () => void
}
const Context = createContext<Admin | null>(null)
export const useAdmin = (): Admin => useContext(Context)!
/** For what is only drawn once signed in. */
export const useReady = () => { const a = useAdmin(); return { ...a, state: a.state! } }

export const NAMES: Record<Service, string> = { tmdb: 'TMDB', opensubtitles: 'OpenSubtitles', torbox: 'TorBox', real_debrid: 'Real-Debrid', all_debrid: 'AllDebrid' }
export const ACCOUNTS: [Service, string][] = [
  ['torbox', 'From torbox.app/settings. Your TorBox plan has to include API access.'],
  ['real_debrid', 'From real-debrid.com/apitoken.'],
  ['all_debrid', 'From alldebrid.com/apikeys.'],
]
export const MIN_PASSWORD = 8
export const isAccount = (s: Service) => ACCOUNTS.some(([id]) => id === s)
export const plural = (n: number, one: string, many = one + 's') => `${n} ${n === 1 ? one : many}`

export const clock = (seconds: number) => new Date(seconds * 1000).toLocaleTimeString([], { hour: 'numeric', minute: '2-digit' })

/** A time in words, by the server's clock. */
export function ago(seconds: number, now: number): string {
  if (!seconds) return 'Not yet'
  const day = new Date(seconds * 1000)
  const today = new Date(now * 1000)
  const start = (d: Date) => new Date(d.getFullYear(), d.getMonth(), d.getDate()).getTime()
  const days = Math.round((start(today) - start(day)) / 864e5)
  if (days < 1) return 'Today, ' + clock(seconds)
  return days === 1 ? 'Yesterday' : day.toLocaleDateString([], { day: 'numeric', month: 'long', ...(day.getFullYear() === today.getFullYear() ? {} : { year: 'numeric' }) })
}

class Problem extends Error { constructor(message: string, readonly status = 0) { super(message) } }
export async function call<T = object>(name: string, data?: object): Promise<T> {
  let r: Response
  try {
    r = await fetch('/admin/api/' + name, data ? { method: 'POST', headers: { 'Content-Type': 'application/json' }, body: JSON.stringify(data) } : { cache: 'no-store' })
  } catch { throw new Problem("The computer isn't answering. Check that Den is running there.") }
  const body = (await r.json().catch(() => ({}))) as T & { error?: string }
  if (!r.ok) throw new Problem(body.error ?? `The server answered with error ${r.status}.`, r.status)
  return body
}
export const wrong = (e: unknown) => (e instanceof Error ? e.message : 'Something went wrong.')

export function AdminProvider({ children }: { children: ReactNode }) {
  const [phase, setPhase] = useState<Phase>('loading')
  const [problem, setProblem] = useState('')
  const [offline, setOffline] = useState(false)
  const [state, setState] = useState<State | null>(null)
  const [said, setSaid] = useState('')
  const quiet = useRef<ReturnType<typeof setTimeout>>(undefined)
  const [found, lookAgain] = useFound(state?.items ?? null)

  const say = useCallback((words: string) => {
    setSaid(words)
    clearTimeout(quiet.current)
    quiet.current = setTimeout(() => setSaid(''), 5000)
  }, [])
  const out = useCallback(() => { setState(null); setOffline(false); setPhase('signin') }, [])

  const refresh = useCallback(async () => {
    try {
      const s = await call<State & { mustChange?: boolean }>('state')
      setOffline(false)
      if (s.mustChange) { setState(null); setPhase('password'); return }
      // The same files keep their identity, so nothing is grouped or looked up again.
      setState((old) => ({ ...s, items: old && JSON.stringify(old.items) === JSON.stringify(s.items) ? old.items : s.items, until: Date.now() + s.codeSeconds * 1000 }))
      setPhase('ready')
    } catch (e) {
      if (e instanceof Problem && e.status === 401) return out()
      setProblem(wrong(e))
      setOffline(true)
      setPhase((p) => (p === 'loading' ? 'down' : p))
    }
  }, [out])
  useEffect(() => {
    void refresh()
    const seen = () => { if (!document.hidden) void refresh() }
    document.addEventListener('visibilitychange', seen)
    return () => document.removeEventListener('visibilitychange', seen)
  }, [refresh])
  // Devices, requests and files change by themselves. What is being typed stays as it is.
  useEffect(() => {
    if (phase !== 'ready') return
    const timer = setInterval(() => { if (!document.hidden) void refresh() }, 10_000)
    return () => clearInterval(timer)
  }, [phase, refresh])

  const act = useCallback(async (name: string, data: object, done?: string) => {
    try {
      await call(name, data)
      if (done) say(done)
      await refresh()
      return ''
    } catch (e) {
      if (e instanceof Problem && e.status === 401) out()
      return wrong(e)
    }
  }, [out, refresh, say])
  const signOut = useCallback(() => { void call('logout', {}).then(out, (e) => say(wrong(e))) }, [out, say])

  const titles = useMemo(() => group(state?.items ?? [], found).sort((a, b) => a.name.localeCompare(b.name)), [state?.items, found])
  const lost = useMemo(() => titles.filter((t) => found[nameKey(nameOf(t.files[0].item))] === null), [titles, found])

  // Requests whose title is in a folder by now leave the list. Of a show some may have been there before, so an episode has to be there itself,
  // and a season or the whole show has to be done: no number of files says that it is.
  const clearing = useRef(new Set<string>())
  const here = useMemo(() => new Set((state?.requests ?? []).filter((r) => titles.some((t) =>
    (t.id === (r.title ?? r.id) || (t.kind === r.kind && key(t.name) === key(r.name) && (!t.year || !r.year || parseInt(t.year, 10) === r.year))) && isHere({ ...r, year: undefined, had: Infinity }, t, r.state))).map((r) => r.id)), [state?.requests, titles])
  useEffect(() => {
    const ids = [...here].filter((id) => !clearing.current.has(id))
    if (!ids.length) return
    ids.forEach((id) => clearing.current.add(id))
    // Once removed, the same title can be asked for again later. A failure is tried at the next look.
    void call('request-remove', { ids }).catch(() => {}).then(() => ids.forEach((id) => clearing.current.delete(id)))
  }, [here])
  const shown = useMemo(() => state && { ...state, requests: state.requests.filter((r) => !here.has(r.id)) }, [state, here])

  const value = useMemo(
    () => ({ phase, problem, offline, state: shown, titles, lost, refresh, act, say, said, lookAgain, signOut }),
    [phase, problem, offline, shown, titles, lost, refresh, act, say, said, lookAgain, signOut],
  )
  return <Context.Provider value={value}>{children}</Context.Provider>
}
