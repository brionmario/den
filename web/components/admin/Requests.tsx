'use client'
import Link from 'next/link'
import { useState } from 'react'
import { ago, useAdmin, useReady, type Request } from '@/lib/admin'
import { choiceWords } from '@/lib/den'
import { partWords, wantName } from '@/lib/wanted'
import { detail, useLoaded } from '@/lib/catalog'
import { Choices } from '../Choices'
import { Picture } from '../Posters'
import { Act, Head, Line, Sheet } from './parts'

const STATES = { waiting: ['Waiting', ''], working: ['Working', ''], done: ['Script finished', ' ok'], failed: ['Failed', ' warn'], missing: ['Not here yet', ''], choose: ['Waiting for a choice', ' warn'] }

export function Requests() {
  const { state } = useReady()
  return (
    <>
      <Head title="Requests">Titles someone tried to play that aren&apos;t in your folder. {state.finds ? 'Den looks for each one on this computer and its drives, and copies it in.' : state.worker ? 'Your script runs for each one.' : 'Add the file yourself.'} Once the file is in your folder, the request clears and the app that asked says it is ready.</Head>
      {state.requests.length ? (
        <section className="card"><ul>{state.requests.map((r) => (
          <Line key={r.id} art={<Art request={r} />} title={r.name} detail={<>{r.year ? `${r.year} · ` : ''}{r.kind === 'series' ? partWords(r) || 'Full show' : 'Movie'}<br />{r.by.join(', ')} · {ago(r.at, state.now)}{state.worker && r.note && <><br />{r.note}</>}</>}>
            {state.worker && <span className={`state${STATES[r.state][1]}`}>{state.finds && r.state === 'done' ? 'Copied in' : STATES[r.state][0]}{r.progress !== undefined && ` ${r.progress}%`}</span>}
            {state.worker && r.choices && <Choose request={r} />}
            {state.worker && (r.state === 'failed' || r.state === 'done' || r.state === 'missing' || r.state === 'choose') && <Act name="request-retry" data={{ id: r.id }} done={`${r.name} is waiting to run again.`}>{r.state === 'missing' || r.state === 'choose' ? 'Look again' : 'Try again'}</Act>}
            {state.worker && <Link className="button quiet" href={`/admin/logs#${encodeURIComponent(r.id)}`}>See log</Link>}
            <Act name="request-remove" data={{ ids: [r.id] }} done={`${r.name} was removed from the list.`}>Remove</Act>
          </Line>
        ))}</ul></section>
      ) : <div className="empty"><p>Nothing is requested.</p></div>}
    </>
  )
}

/** The same choice whoever asked gets in Den. The first answer counts. */
function Choose({ request: r }: { request: Request }) {
  const { act } = useAdmin()
  const [open, setOpen] = useState(false)
  async function pick(key: string) {
    const problem = await act('request-choose', { id: r.id, key }, `Getting the one you chose for ${r.name}.`)
    if (!problem) setOpen(false)
    return problem
  }
  return (
    <>
      <button type="button" onClick={() => setOpen(true)}>Choose</button>
      {open && (
        <Sheet title="Choose which one to get" onClose={() => setOpen(false)}>
          <p>{choiceWords(wantName(r.name, r), r.choices!)}</p>
          <Choices choices={r.choices!} pick={pick} />
          <div className="actions"><button type="button" className="quiet" onClick={() => setOpen(false)}>Not now</button></div>
        </Sheet>
      )}
    </>
  )
}

export function Art({ request: r }: { request: Request }) {
  const id = r.title ?? r.id
  const { data } = useLoaded(/^tt\d{5,}$/.test(id) ? id : null, () => detail(r.kind, id))
  return <span className="thumb"><Picture src={data?.poster} /></span>
}
