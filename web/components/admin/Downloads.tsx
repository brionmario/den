'use client'
import Link from 'next/link'
import { useEffect, useState } from 'react'
import { call, useReady, wrong, type Request } from '@/lib/admin'
import { partWords } from '@/lib/wanted'
import { left, ownPage, size, stage } from '@/lib/downloads'
import { Art } from './Requests'
import { Act, Head } from './parts'

const ORDER = { working: 0, waiting: 1, failed: 2, done: 3, missing: 4, choose: 4 }

/** What is on its way to the folder, as it happens. Requests has the rest: who asked, and what isn't found yet. */
export function Downloads() {
  const { state, refresh } = useReady()
  const [rows, setRows] = useState<Request[] | null>(null)
  const [problem, setProblem] = useState('')
  useEffect(() => {
    let gone = false
    const look = () => {
      if (document.hidden) return
      call<{ rows: Request[] }>('downloads').then((r) => { if (!gone) { setRows(r.rows ?? []); setProblem('') } }, (e) => {
        if (gone) return
        setProblem(wrong(e))
        void refresh()  // Asks for the password when the sign-in has ended.
      })
    }
    look()
    const timer = setInterval(look, 2000)
    return () => { gone = true; clearInterval(timer) }
  }, [refresh])

  const all = [...(rows ?? [])].sort((a, b) => ORDER[a.state] - ORDER[b.state])
  const working = all.filter((r) => r.state === 'working')
  const known = working.some((r) => r.going?.speed !== undefined)  // Not every movie store says.
  const speed = working.reduce((n, r) => n + (r.going?.speed ?? 0), 0)
  const upload = working.reduce((n, r) => n + (r.going?.upload ?? 0), 0)
  const waiting = all.filter((r) => r.state === 'waiting').length
  return (
    <>
      <Head title="Downloads">What Den is getting for your folder right now. Up to {state.atOnce} at a time; change that on the <Link href="/admin/library">Library</Link> page.</Head>
      <div className={known ? 'stats' : 'stats two'}>
        <div className="card"><b>{working.length}</b><span>in progress</span></div>
        {known && <div className="card"><b>{size(speed)}</b><span>a second</span><small>{upload > 0 ? `${size(upload)} a second sent` : 'Download speed'}</small></div>}
        <div className="card"><b>{waiting}</b><span>waiting</span></div>
      </div>
      {all.length > 0 && <section className="card"><ul>{all.map((r) => <Row key={r.id} request={r} />)}</ul></section>}
      {rows && !all.length && <div className="empty"><p>Nothing is downloading.</p></div>}
      <p className="error" role="alert">{problem}</p>
    </>
  )
}

function Row({ request: r }: { request: Request }) {
  const { state } = useReady()
  const { words, tone, percent } = stage(r)
  const g = r.state === 'working' ? r.going : undefined
  const time = left(r)
  const page = ownPage(g?.using, location.hostname)  // Drawn only once signed in, so never on the server.
  const facts: [string, string][] = []
  if (g?.size) facts.push(['Size', percent === null ? size(g.size) : `${size(g.size * percent / 100)} of ${size(g.size)}`])
  if (g?.speed !== undefined) facts.push(['Speed', `${size(g.speed)}/s`])
  if (g?.upload !== undefined) facts.push(['Sending', `${size(g.upload)}/s`])
  if (g?.peers !== undefined) facts.push(['Peers', String(g.peers)])
  if (time) facts.push(['Time left', time])
  return (
    <li className="line download">
      <Art request={r} />
      <div className="grow">
        <b>{r.name}{r.year ? ` (${r.year})` : ''}{partWords(r) && `: ${partWords(r)}`}</b>{g?.using && <span className="using">{g.using}</span>}
        <span className={`state${tone}`}>{words}{percent !== null && ` ${percent}%`}</span>
        {r.state === 'working' && (
          <div className={`going${percent === null ? ' moving' : ''}`} role="progressbar" aria-label={r.name} aria-valuemin={0} aria-valuemax={100} aria-valuenow={percent ?? undefined}>
            <i style={percent === null ? undefined : { width: `${percent}%` }} />
          </div>
        )}
        {facts.length > 0 && <dl>{facts.map(([k, v]) => <div key={k}><dt>{k}</dt><dd>{v}</dd></div>)}</dl>}
        {r.note && <small>{r.note}</small>}
      </div>
      {state.worker && (r.state === 'failed' || r.state === 'done') && <Act name="request-retry" data={{ id: r.id }} done={`${r.name} is waiting to run again.`}>Try again</Act>}
      {page && <a className="button quiet" href={page} target="_blank" rel="noreferrer">Open {g!.using}</a>}
      <Link className="button quiet" href={`/admin/logs#${encodeURIComponent(r.id)}`}>See log</Link>
      {r.state === 'working'
        ? <Act name="request-remove" data={{ ids: [r.id] }} done={`${r.name} was stopped.`} sure={{ title: `Stop getting ${r.name}?`, text: 'What it has so far is deleted, and it leaves the list.', label: 'Stop' }}>Stop</Act>
        : <Act name="request-remove" data={{ ids: [r.id] }} done={`${r.name} was removed from the list.`}>Remove</Act>}
    </li>
  )
}
