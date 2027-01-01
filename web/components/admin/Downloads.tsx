'use client'
import Link from 'next/link'
import { useEffect, useState } from 'react'
import { call, useReady, wrong, type Request } from '@/lib/admin'
import { partWords } from '@/lib/wanted'
import { left, limit, ownPage, size, stage } from '@/lib/downloads'
import { Art, Choose, Switch, useSwitch } from './Requests'
import { Act, Field, Form, Head, Sheet } from './parts'

const ORDER = { working: 0, waiting: 1, failed: 2, done: 3, missing: 4, choose: 1 }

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
  const switches = useSwitch()(r)
  const { words, tone, percent } = stage(r)
  const g = r.state === 'working' ? r.going : undefined
  const time = left(r)
  const page = ownPage(g?.using, location.hostname)  // Drawn only once signed in, so never on the server.
  const facts: [string, string][] = []
  if (g?.size) facts.push(['Size', percent === null ? size(g.size) : `${size(g.size * percent / 100)} of ${size(g.size)}`])
  if (g?.speed !== undefined) facts.push(['Speed', `${size(g.speed)}/s`])
  if (g?.upload !== undefined) facts.push(['Sending', `${size(g.upload)}/s`])
  if (g?.seeders !== undefined) facts.push(['Seeders', String(g.seeders)])
  if (g?.peers !== undefined) facts.push(['Peers', String(g.peers)])
  if (time) facts.push(['Time left', time])
  if (g?.down) facts.push(['Download limit', `${size(g.down)}/s`])
  if (g?.up) facts.push(['Upload limit', `${size(g.up)}/s`])
  return (
    <li className="line download">
      <Art request={r} />
      <div className="grow">
        <b>{r.name}{r.year ? ` (${r.year})` : ''}{partWords(r) && `: ${partWords(r)}`}</b>{g?.using && <span className="using">{g.using}</span>}
        <span className={`state${tone}`}>{words}{percent !== null && ` ${percent}%`}</span>
        {r.state === 'working' && (
          <div className={`going${percent === null && g?.doing !== 'paused' ? ' moving' : ''}`} role="progressbar" aria-label={r.name} aria-valuemin={0} aria-valuemax={100} aria-valuenow={percent ?? undefined}>
            <i style={percent === null ? undefined : { width: `${percent}%` }} />
          </div>
        )}
        {facts.length > 0 && <dl>{facts.map(([k, v]) => <div key={k}><dt>{k}</dt><dd>{v}</dd></div>)}</dl>}
        {r.note && <small>{r.note}</small>}
        {(g?.can || switches) && <Controls request={r} switches={switches} />}
      </div>
      {state.worker && (r.state === 'failed' || r.state === 'done') && <Act name="request-retry" data={{ id: r.id }} done={`${r.name} is waiting to run again.`}>Try again</Act>}
      {state.worker && r.choices && <Choose request={r} />}
      {page && <a className="button quiet" href={page} target="_blank" rel="noreferrer">Open {g!.using}</a>}
      <Link className="button quiet" href={`/admin/logs#${encodeURIComponent(r.id)}`}>See log</Link>
      {r.state === 'working'
        ? <Act name="request-remove" data={{ ids: [r.id] }} done={`${r.name} was stopped.`} sure={{ title: `Stop getting ${r.name}?`, text: 'What it has so far is deleted, and it leaves the list.', label: 'Stop' }}>Stop</Act>
        : <Act name="request-remove" data={{ ids: [r.id] }} done={`${r.name} was removed from the list.`}>Remove</Act>}
    </li>
  )
}

/** What the movie store can do with this download while it runs. The page says so once it has, up to a few seconds later. */
function Controls({ request: r, switches }: { request: Request; switches: boolean }) {
  const [limiting, setLimiting] = useState(false)
  const { can = [], doing, down, up } = r.going ?? {}
  const paused = doing === 'paused'
  const button = (what: string, done: string, label: string) => <Act key={what} name="request-control" data={{ id: r.id, do: what }} done={done}>{label}</Act>
  return (
    <div className="steer">
      {can.includes('pause') && (paused ? button('resume', `${r.name} goes on.`, 'Resume') : button('pause', `${r.name} is being paused.`, 'Pause'))}
      {can.includes('check') && doing !== 'checking' && button('check', `The files of ${r.name} are being checked.`, 'Check files')}
      {can.includes('peers') && !paused && button('peers', `Looking for more peers for ${r.name}.`, 'Find more peers')}
      {switches && <Switch request={r} />}
      {can.includes('limits') && <button type="button" className="quiet" onClick={() => setLimiting(true)}>Limit speed</button>}
      {limiting && (
        <Sheet title="Limit speed" onClose={() => setLimiting(false)}>
          <p>For {r.name} only, in KB a second. Leave one empty for no limit.</p>
          <Form name="request-control" done="The speed limits were changed." after={() => setLimiting(false)} data={(f) => {
            const [most, sent] = [limit(String(f.get('down'))), limit(String(f.get('up')))]
            return most === undefined || sent === undefined ? 'Use whole numbers from 1, or leave it empty.' : { id: r.id, do: 'limits', down: most, up: sent }
          }}>
            {(busy) => <>
              <div className="fields">
                <Field label="Download" name="down" type="number" inputMode="numeric" min={1} step={1} autoComplete="off" defaultValue={down ? down / 1000 : ''} />
                <Field label="Upload" name="up" type="number" inputMode="numeric" min={1} step={1} autoComplete="off" defaultValue={up ? up / 1000 : ''} />
              </div>
              <div className="actions"><button type="button" className="quiet" onClick={() => setLimiting(false)}>Cancel</button><button disabled={busy}>Save</button></div>
            </>}
          </Form>
        </Sheet>
      )}
    </div>
  )
}
