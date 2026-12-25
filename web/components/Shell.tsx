'use client'
import Link from 'next/link'
import { usePathname, useRouter } from 'next/navigation'
import { useEffect, useRef, useState, type ReactNode } from 'react'
import { canAskToNotify, choiceWords, stage, useDen, type Queued } from '@/lib/den'
import { useProfiles } from '@/lib/profiles'
import { askedFor, partsOf, partWords, wantKey, wantName, type Part } from '@/lib/wanted'
import type { Title } from '@/lib/catalog'
import { same } from '@/lib/folder'
import { Bell } from './Bell'
import { Choices } from './Choices'
import { Icon, Logo, type IconName } from './icons'
import { More } from './More'
import { Pairing } from './Pairing'
import { Player } from './Player'
import { linkTo, Picture } from './Posters'
import { ProfileEditor, ProfileButton, Who } from './Who'

const TABS: { href: string; name: string; icon: IconName }[] = [
  { href: '/', name: 'Home', icon: 'home' },
  { href: '/movies', name: 'Movies', icon: 'film' },
  { href: '/shows', name: 'Shows', icon: 'tv' },
  { href: '/my-den', name: 'My Den', icon: 'den' },
  { href: '/search', name: 'Search', icon: 'search' },
]

/** The bar at the top, which is at the bottom on a phone, and what can be over any page. */
export function Shell({ children }: { children: ReactNode }) {
  const { status, playing, refresh, rules } = useDen()
  const path = usePathname()
  const { read, shared, current, editing, edit } = useProfiles()
  if (status === 'unpaired') return <Pairing />
  // Nothing shows until someone is chosen, not even the page the server sent.
  if (!read || (shared === null && status === 'ready') || (!current && status === 'loading')) return <main className="message"><Logo /></main>
  if (!current) return <Who />
  if (editing) return <ProfileEditor key={editing.id} start={editing} onDone={() => edit(null)}>{rules.private && editing.id === current.id && <More />}</ProfileEditor>
  return (
    <>
      <header className="top">
        <Link href="/" className="brand" aria-label="Den, Home"><Logo /></Link>
        <nav className="tabs" aria-label="Main">
          {TABS.map((t) => (
            <Link key={t.href} href={t.href} aria-current={path === t.href ? 'page' : undefined}><Icon name={t.icon} /><span>{t.name}</span></Link>
          ))}
        </nav>
        <div className="corner"><Bell /><ProfileButton /></div>
      </header>
      {status === 'offline' && (
        <div className="offline" role="status">
          <p>Can&apos;t reach your computer. Check that Den is running there and this device is on the same network.</p>
          <button className="quiet" onClick={() => void refresh()}>Try again</button>
        </div>
      )}
      {children}
      {playing && <Player key={playing.video.item.id} playing={playing} />}
      <NoticeBox />
    </>
  )
}

function NoticeBox() {
  const { notice, setNotice, playing, queue, choose, play } = useDen()
  const router = useRouter()
  const box = useRef<HTMLDialogElement>(null)
  const main = useRef<HTMLButtonElement>(null)
  const open = !!notice && !playing
  const asks = !!notice?.want
  // The button that was pressed goes away once a part is chosen, so the focus moves on to OK.
  useEffect(() => {
    if (!open) return
    if (!box.current?.open) box.current?.showModal()
    main.current?.focus()
  }, [open, asks])
  if (!open) return null
  const ready = notice.ready
  const about = notice.asked ?? ready ?? notice.want
  const id = notice.asked ? wantKey(notice.asked.id, notice.asked) : ''
  const { season, episode } = ready ?? {}
  const at = notice.asked && queue ? queue.findIndex((q) => q.id === id) : -1
  const choices = queue?.[at]?.choices
  return (
    <dialog ref={box} className="notice" aria-labelledby="notice-title" onClose={() => setNotice(null)} onClick={(e) => { if (e.target === box.current) setNotice(null) }}>
      <div>
        <div className="about">
          {about?.poster && <span className="thumb"><Picture src={about.poster} eager /></span>}
          <div>
            <h2 id="notice-title">{choices ? 'Choose which one to get' : notice.title}</h2>
            <p>{choices ? choiceWords(wantName(notice.asked!.name, notice.asked!), choices) : notice.message}</p>
          </div>
        </div>
        {choices ? <Choices key={choices[0].key} choices={choices} pick={(key) => choose(id, key)} /> : queue && at >= 0 && <Progress key={id} queue={queue} id={id} />}
        {notice.want && <HowMuch key={wantKey(notice.want.id, notice.want)} want={notice.want} />}
        <div className="actions">
          {ready && <button className="quiet" onClick={() => setNotice(null)}>Not now</button>}
          <button ref={main} onClick={() => {
            setNotice(null)
            if (ready && season !== undefined && episode !== undefined) play(ready, { season, episode })
            else if (ready) router.push(linkTo(ready))
          }} className={choices || notice.want ? 'quiet' : undefined}>{ready ? (episode !== undefined ? 'Play' : 'Open') : choices || notice.want ? 'Not now' : 'OK'}</button>
        </div>
      </div>
    </dialog>
  )
}

/** One episode, its season or the whole show. What is on the request list already can't be asked for again. */
function HowMuch({ want }: { want: Title & Part }) {
  const { ask, asked } = useDen()
  const [busy, setBusy] = useState(false)
  const mine = asked.filter((a) => same(a, want))
  return (
    <div className="choices">
      {partsOf(want).map((part) => {
        const listed = !!askedFor(mine, part)
        return (
          <button key={wantKey('', part)} type="button" className="quiet" disabled={busy || listed} onClick={() => { setBusy(true); void ask(want, part).finally(() => setBusy(false)) }}>
            <span>{part.season === undefined ? 'The full show' : part.episode === undefined ? (part.season ? 'The whole season' : 'All the specials') : 'One episode'}
              <small>{listed ? 'On the request list' : partWords(part) || 'Every season'}</small></span>
          </button>
        )
      })}
    </div>
  )
}

const STEPS = ['Find it', 'Get it', 'Ready']

/** How a title on the request list is coming along. */
function Progress({ queue, id }: { queue: Queued[]; id: string }) {
  const [canAsk, setCanAsk] = useState(canAskToNotify)
  const { showing } = useDen()
  const now = stage(queue, id)
  // While downloads are hidden the title doesn't come up when it is here, so there is nothing more to wait for.
  const over = !showing.downloads && queue.some((q) => q.id === id && q.state === 'done')
  const { words, step, percent, failed } = over ? { words: 'Ready', step: STEPS.length, percent: undefined, failed: false } : now
  const left = useLeft(percent)
  if (failed) return <p role="status">{words}</p>
  return (
    <div className="follow">
      <p><span><span role="status">{words}</span>{left && <small>{left}</small>}</span>{!!percent && <b>{percent}%</b>}</p>
      {step !== undefined && (
        <div className="steps" role="progressbar" aria-label={words} aria-valuemin={0} aria-valuemax={100} aria-valuenow={percent ?? undefined}>
          {STEPS.map((name, n) => (
            <span key={name} className={n < step ? 'past' : n === step ? 'now' : undefined}>
              <span className={n === step && percent === null ? 'track moving' : 'track'}><i style={n === step && percent === null ? undefined : { width: `${n < step ? 100 : n === step ? percent : 0}%` }} /></span>
              <small>{n < step && <Icon name="check" />}{name}</small>
            </span>
          ))}
        </div>
      )}
      {!over && <p className="muted">You can close this. Den says when it is ready to watch.</p>}
      {canAsk && !over && <button className="quiet" onClick={() => void Notification.requestPermission().then(() => setCanAsk(canAskToNotify()))}>Notify me</button>}
    </div>
  )
}

/** About how long the rest takes, from how fast it went while this was open. Nothing until that says enough. */
function useLeft(percent?: number | null) {
  const from = useRef<{ percent: number; at: number }>(null)
  const [left, setLeft] = useState('')
  useEffect(() => {
    if (!percent || !from.current || percent < from.current.percent) {
      from.current = percent ? { percent, at: Date.now() } : null
      setLeft('')
      return
    }
    const gone = percent - from.current.percent, time = Date.now() - from.current.at
    if (gone < 2 || time < 8000) return
    const minutes = Math.round(((100 - percent) * time) / gone / 60_000)
    setLeft(minutes < 1 ? 'Less than a minute left' : minutes < 90 ? `About ${minutes === 1 ? 'a minute' : `${minutes} minutes`} left` : `About ${Math.round(minutes / 60)} hours left`)
  }, [percent])
  return left
}
