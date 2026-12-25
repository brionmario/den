'use client'
// Who is watching in this browser. Nothing opens until someone is chosen; a profile has no password.
import { createContext, useCallback, useContext, useEffect, useMemo, useRef, useState, type ReactNode } from 'react'
import type { Title } from './catalog'
import { load, store } from './found'
import { complete, changes, EMPTY, follow, type Kept, type Kind as Change } from './kept'
import { post } from './post'
import { ACCENTS, hex, themeColors, THEMES, type Accent } from './themes'

export const ANIMALS = ['Bear', 'Cat', 'Hare', 'Dog', 'Fox', 'Owl', 'Panda', 'Frog', 'Chick', 'Mouse'] as const
export type Animal = (typeof ANIMALS)[number]
export interface Profile { id: string; name: string; avatar: Animal; accent: Accent }
export const NAME_LIMIT = 20

/** What the owner lets a profile do. */
export interface Rules { history: boolean; share: boolean; searches: boolean; private: boolean }
export const RULES: Rules = { history: true, share: true, searches: true, private: false }

/** The Guest is always there, on every device. Its things are kept under plain names; those of the others have names of their own. */
export const FIRST = 'main', GUEST = 'Guest'
export const keyFor = (id: string, name: string) => (id === FIRST ? name : `profile:${id}:${name}`)
/** `kept` has it all; the others are from before it was shared between devices, but for `showing`, `subtitles` and `skip`. */
const KEPT = ['kept', 'places', 'watchlist', 'asked', 'news', 'seenFailed', 'searches', 'rules', 'showing', 'subtitles', 'skip']
export const loadKept = (id: string): Kept => {
  const kept = load<Partial<Kept> | null>(keyFor(id, 'kept'), null)
  if (kept) return complete(kept)
  const now = Date.now()
  return {
    ...EMPTY, asked: load(keyFor(id, 'asked'), []), news: load(keyFor(id, 'news'), []), searches: load(keyFor(id, 'searches'), []),
    watchlist: load<Title[]>(keyFor(id, 'watchlist'), []).map((t, i) => ({ ...t, added: now - i * 1000 })),
  }
}
const forget = (id: string) => { try { for (const k of KEPT) localStorage.removeItem(keyFor(id, k)) } catch { /* Nothing was kept. */ } }

/** The computer's list of profiles, and what each may do. */
export interface Everyone { profiles: { id: string; name: string; avatar: string; theme: string }[]; accounts: Record<string, Rules> }
/** One round of what a profile keeps, to the computer and back. `latest` gives it as it is once the answer is here. */
export async function exchange(id: string, kept: Kept, latest: () => Kept, pass = '', known?: (id: string) => boolean): Promise<{ kept: Kept; everyone: Everyone; more: boolean } | null> {
  const all = changes(kept, Date.now(), known), pushed = all.slice(0, 500)
  const body = { profile: id, cursor: kept.cursor, records: pushed }
  // One sent as the page goes away is let through only when it is small.
  const r = await post('/api/sync', body, pass, document.hidden && JSON.stringify(body).length < 60_000)
  if (r.status === 401) return null
  if (!r.ok) throw new Error()
  const answer = (await r.json()) as Everyone & { cursor: string; records: Change[] }
  // One that was removed gives no cursor, and nothing to follow.
  return { kept: answer.cursor ? follow(latest(), pushed, answer.records, answer.cursor, Date.now(), known) : latest(), everyone: answer, more: all.length > pushed.length }
}

interface Profiles {
  /** False until what this browser keeps has been read. */
  read: boolean
  /** The profiles are the computer's, not only this browser's. Null until that was tried. */
  shared: boolean | null
  /** Brings this browser's own profiles together with the computer's, once. Then sends what was changed while it didn't answer. */
  meet: () => Promise<void>
  adopt: (answer: Everyone) => void
  accounts: Record<string, Rules>
  all: Profile[]
  current: Profile | null
  /** Null asks who's watching again. */
  use: (id: string | null) => void
  save: (p: Profile) => void
  remove: (id: string) => void
  /** The Guest stays, and so do the one in use and a private one. */
  removable: (id: string) => boolean
  /** A new profile to fill in, with an animal nobody has yet, in Ink. */
  draft: () => Profile
  /** The profile being changed or added from the menu. */
  editing: Profile | null
  edit: (p: Profile | null) => void
}
const Context = createContext<Profiles | null>(null)
export const useProfiles = (): Profiles => useContext(Context)!

/** An animal or accent this version doesn't know falls back. The computer, and browsers from before, call the accent `theme`. */
export const asProfile = (p: { avatar: string; accent?: string; theme?: string }): Pick<Profile, 'avatar' | 'accent'> => ({
  avatar: ANIMALS.find((a) => a === p.avatar) ?? 'Bear', accent: ACCENTS.find((a) => a === (p.accent ?? p.theme)) ?? 'Ink',
})
/** As the computer takes it. */
const asSent = (p: Profile) => { const { avatar, accent } = asProfile(p); return { id: p.id, name: p.name, avatar, theme: accent } }
const clean = (saved: unknown): Profile[] => {
  const all = (Array.isArray(saved) ? saved : []).filter((p) => p && typeof p.id === 'string' && typeof p.name === 'string' && p.name).map((p): Profile => ({
    id: p.id, name: p.id === FIRST && p.name === 'Me' ? GUEST : p.name, ...asProfile(p),
  }))
  return all.some((p) => p.id === FIRST) ? all : [{ id: FIRST, name: GUEST, avatar: 'Bear', accent: 'Ink' }, ...all]
}

/** What was changed here and the computer hasn't heard of: null for one that was removed. */
type Unsent = Record<string, Profile | null>

/** This browser had profiles of its own. The computer says which of everyone's each one is, and what each kept goes there with it. */
async function join(computer: string, adopt: (answer: Everyone) => void, choose: (now: (id: string | null) => string | null) => void) {
  const mine = clean(load('profiles', [])), before = load<Record<string, Rules>>('accounts', {})
  const locked = (id: string) => ({ ...RULES, ...load(keyFor(id, 'rules'), {}), ...before[id] }).private
  const r = await post('/api/profiles', { profiles: mine.map((p) => ({ ...asSent(p), private: locked(p.id) })) })
  if (!r.ok) throw new Error()
  const { ids, accounts } = (await r.json()) as { ids: Record<string, string>; accounts: Record<string, Rules> }
  // First, as until then an ID can still mean the one this browser had by it. Asking to join again gives the same.
  const all = await post('/api/profiles/moved', {})
  if (!all.ok) throw new Error()
  const everyone = (await all.json()) as Everyone
  const moved: { to: string; kept: Kept; places: unknown; showing: unknown }[] = []
  for (const p of mine) {
    // What was hidden here isn't sent to where nothing hides it.
    if (!ids[p.id] || (locked(p.id) && !accounts[p.id]?.private)) continue
    let kept: Kept = { ...loadKept(p.id), cursor: '', sent: {} }
    for (let more = true; more;) {
      const got = await exchange(ids[p.id], kept, () => kept)
      if (!got) throw new Error()
      ;({ kept, more } = got)
    }
    moved.push({ to: ids[p.id], kept, places: load(keyFor(p.id, 'places'), {}), showing: load(keyFor(p.id, 'showing'), {}) })
  }
  if (load('shared', '') !== computer) {  // Another tab didn't do it meanwhile.
    // What was hidden and has no place to go stays in this browser, out of sight.
    for (const p of mine) if (locked(p.id) && !accounts[p.id]?.private) store('aside:' + p.id, loadKept(p.id))
    for (const p of mine) forget(p.id)
    for (const m of moved) for (const k of ['kept', 'places', 'showing'] as const) store(keyFor(m.to, k), m[k])
    store('unsent', {})
    store('shared', computer)
  }
  choose((old) => {
    const now = old && (ids[old] ?? null)
    try { if (now) sessionStorage.setItem('profile', now) } catch { /* Asks who is watching after a reload. */ }
    return now
  })
  adopt(everyone)
}

export function ProfileProvider({ children }: { children: ReactNode }) {
  const [read, setRead] = useState(false)
  const [all, setAll] = useState<Profile[]>([])
  const [id, setId] = useState<string | null>(null)
  const [editing, edit] = useState<Profile | null>(null)
  const [accounts, setAccounts] = useState<Record<string, Rules>>({})
  const [shared, setShared] = useState<boolean | null>(null)
  const current = all.find((p) => p.id === id) ?? null

  useEffect(() => {
    const mine = clean(load('profiles', []))
    setAll(mine)
    setAccounts(load('accounts', Object.fromEntries(mine.map((p) => [p.id, { ...RULES, ...load(keyFor(p.id, 'rules'), {}) }]))))
    // For as long as this tab is open, so a reload doesn't ask again.
    try { setId(sessionStorage.getItem('profile')) } catch { /* Private browsing: asks each time. */ }
    setRead(true)
    const changed = (e: StorageEvent) => { if (e.key === 'profiles') setAll(clean(load('profiles', []))) }
    window.addEventListener('storage', changed)
    return () => window.removeEventListener('storage', changed)
  }, [])

  const accent = current?.accent ?? 'Ink'
  useEffect(() => {
    const colors = Object.entries(themeColors(accent)), root = document.documentElement
    for (const [k, v] of colors) root.style.setProperty(k, v)
    document.querySelector('meta[name="theme-color"]')?.setAttribute('content', hex(THEMES.Default[accent][0]))
    return () => { for (const [k] of colors) root.style.removeProperty(k) }
  }, [accent])

  const use = useCallback((next: string | null) => {
    try { if (next) sessionStorage.setItem('profile', next); else sessionStorage.removeItem('profile') } catch { /* As above. */ }
    edit(null)
    setId(next)
  }, [])
  const adopt = useCallback((answer: Everyone) => {
    // What was changed here and not sent yet stays as it is here.
    const unsent: Unsent = Object.fromEntries(Object.entries(load<Unsent>('unsent', {})).map(([k, p]) => [k, p && { id: p.id, name: p.name, ...asProfile(p) }]))
    const next = clean(answer.profiles).filter((p) => unsent[p.id] !== null).map((p) => unsent[p.id] ?? p)
    next.push(...Object.values(unsent).filter((p): p is Profile => !!p && !next.some((o) => o.id === p.id)))
    const same = <T,>(old: T, now: T) => (JSON.stringify(old) === JSON.stringify(now) ? old : now)
    for (const p of clean(load('profiles', []))) if (!next.some((n) => n.id === p.id)) forget(p.id)  // Removed on another device.
    store('profiles', next)
    store('accounts', answer.accounts)
    setAll((old) => same(old, next))
    setAccounts((old) => same(old, answer.accounts))
    setId((old) => (old === null || next.some((p) => p.id === old) ? old : null))
  }, [])

  const sending = useRef(false)
  /** Sends the profiles that were added, changed or removed here, oldest first. */
  const send = useCallback(async () => {
    if (sending.current) return
    sending.current = true
    try {
      for (let next; (next = Object.entries(load<Unsent>('unsent', {}))[0]);) {
        const [which, p] = next
        const r = await post(p ? '/api/profile' : '/api/profile/remove', p ? asSent(p) : { id: which })
        if (r.status === 401 || r.status >= 500) return
        const left = load<Unsent>('unsent', {})
        if (JSON.stringify(left[which]) === JSON.stringify(p)) delete left[which]  // Else it was changed again meanwhile.
        store('unsent', left)
        if (r.ok) adopt((await r.json()) as Everyone)
      }
    } catch { /* The computer isn't answering: with the next round. */ } finally { sending.current = false }
  }, [adopt])

  const meet = useCallback(async () => {
    if (shared) return send()
    try {
      const { id: computer } = (await (await fetch('/api/info')).json()) as { id: string }
      if (load('shared', '') !== computer) await join(computer, adopt, setId)
      setShared(true)
    } catch { setShared((old) => old ?? false) }
  }, [shared, send, adopt])

  const change = useCallback((which: string, p: Profile | null) => {
    const old = clean(load('profiles', all))
    const next = !p ? old.filter((o) => o.id !== which) : old.some((o) => o.id === which) ? old.map((o) => (o.id === which ? p : o)) : [...old, p]
    store('profiles', next)
    setAll(next)
    if (!p) forget(which)
    if (!load('shared', '')) return  // It joins the others with the rest.
    store('unsent', { ...load<Unsent>('unsent', {}), [which]: p })
    void send()
  }, [all, send])
  const save = useCallback((p: Profile) => {
    const named = { ...p, name: p.name.trim().slice(0, NAME_LIMIT) }
    if (named.name) change(p.id, named)
  }, [change])
  const removable = useCallback((which: string) => which !== FIRST && which !== id && !accounts[which]?.private && all.some((p) => p.id === which), [all, id, accounts])
  const remove = useCallback((which: string) => { if (removable(which)) change(which, null) }, [removable, change])
  const draft = useCallback((): Profile => ({
    // Not randomUUID, which browsers have only on HTTPS and on the computer itself.
    id: Date.now().toString(36) + Math.random().toString(36).slice(2, 8), name: '',
    avatar: ANIMALS.find((a) => !all.some((p) => p.avatar === a)) ?? 'Bear', accent: 'Ink',
  }), [all])

  const value = useMemo(() => ({ read, shared, meet, adopt, accounts, all, current, use, save, remove, removable, draft, editing, edit }), [read, shared, meet, adopt, accounts, all, current, use, save, remove, removable, draft, editing])
  return <Context.Provider value={value}>{children}</Context.Provider>
}
