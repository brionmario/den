'use client'
import Link from 'next/link'
import { useEffect, useRef, useState, type ReactNode } from 'react'
import type { Title } from '@/lib/catalog'
import { useAway } from '@/lib/away'
import { canAskToNotify, stage, useDen } from '@/lib/den'
import { linkTo } from '@/lib/link'
import { partWords, wantKey, wantName, type Part } from '@/lib/wanted'
import { Icon } from './icons'
import { Picture } from './Posters'

/** The bell in the bar: how each title asked for from here is coming along, and which became ready. */
export function Bell() {
  const { asked, queue, news, unseen, seeNews, clearNews, setNotice } = useDen()
  const [open, setOpen] = useState(false)
  const box = useRef<HTMLDivElement>(null)
  const bell = useRef<HTMLButtonElement>(null)

  useAway(open, setOpen, box, bell)
  // What comes while it is open has been seen too.
  useEffect(() => { if (open) seeNews() }, [open, news, queue, seeNews])

  const label = unseen ? `Notifications, ${unseen} new` : 'Notifications'
  return (
    <div className="bell" ref={box}>
      <button ref={bell} className="round" aria-label={label} aria-expanded={open} aria-controls="news" onClick={() => setOpen(!open)}>
        <Icon name="bell" />{unseen > 0 && <b aria-hidden="true">{unseen > 9 ? '9+' : unseen}</b>}
      </button>
      {open && (
        <section id="news" className="panel news" aria-label="Notifications">
          <div className="news-head"><h2>Notifications</h2>{news.length > 0 && <button className="link" onClick={clearNews}>Clear ready</button>}</div>
          {asked.length + news.length === 0 && <p className="muted">Nothing yet. When you play a title that isn&apos;t in your folder, how it is coming along shows here.</p>}
          <ul>
            {[...asked].reverse().map((t) => {
              const { words, percent, choose, failed } = stage(queue, wantKey(t.id, t))
              return (
                <Row key={wantKey(t.id, t)} title={t} part={t} strong={choose || failed} words={percent && percent < 100 ? `${words} · ${percent}%` : words} onOpen={() => {
                  setOpen(false)
                  setNotice({ title: 'On the request list', message: failed ? wantName(t.name, t) : `Den is getting ${wantName(t.name, t)}.`, asked: t })
                }}>
                  {percent !== undefined && <span className={percent === null ? 'track moving' : 'track'} aria-hidden="true"><i style={percent === null ? undefined : { width: `${percent}%` }} /></span>}
                </Row>
              )
            })}
            {news.map((n) => <Row key={wantKey(n.title.id, n) + n.at} title={n.title} part={n} words={`Ready to watch · ${when(n.at)}`} href={linkTo(n.title)} onOpen={() => setOpen(false)} />)}
          </ul>
          <Allow />
        </section>
      )}
    </div>
  )
}

function Row({ title, part, words, strong, href, onOpen, children }: { title: Title; part: Part; words: string; strong?: boolean; href?: string; onOpen: () => void; children?: ReactNode }) {
  const inside = <><span className="thumb"><Picture src={title.poster} /></span><span className="told"><b>{title.name}</b>{partWords(part) && <small>{partWords(part)}</small>}<small className={strong ? 'strong' : undefined}>{words}</small>{children}</span></>
  return <li>{href ? <Link href={href} onClick={onOpen}>{inside}</Link> : <button onClick={onOpen}>{inside}</button>}</li>
}

/** Notifications outside the page, while this browser can still be asked for them. */
function Allow() {
  const [canAsk, setCanAsk] = useState(canAskToNotify)
  if (!canAsk) return null
  return <button className="quiet" onClick={() => void Notification.requestPermission().then(() => setCanAsk(canAskToNotify()))}>Notify me in other tabs too</button>
}

function when(at: number) {
  const day = new Date(at), today = new Date().toDateString() === day.toDateString()
  return today ? day.toLocaleTimeString([], { hour: 'numeric', minute: '2-digit' }) : day.toLocaleDateString([], { day: 'numeric', month: 'short' })
}
