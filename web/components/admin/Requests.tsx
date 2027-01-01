'use client'
import Link from 'next/link'
import { useState } from 'react'
import { ago, useAdmin, useReady, type Request } from '@/lib/admin'
import { choiceWords, type Choice } from '@/lib/den'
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
            {state.worker && (r.state === 'missing' || r.state === 'failed') && r.others && <Switch request={r} />}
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
export function Choose({ request: r }: { request: Request }) {
  const [open, setOpen] = useState(false)
  return (
    <>
      <button type="button" onClick={() => setOpen(true)}>Choose</button>
      {open && <Pick request={r} name="request-choose" choices={r.choices!} words={choiceWords(wantName(r.name, r), r.choices!)} onClose={() => setOpen(false)} />}
    </>
  )
}

/** Another one instead of what was chosen, from the same list. When that list is gone, the movie store is asked for a new one. */
export function Switch({ request: r }: { request: Request }) {
  const [open, setOpen] = useState(false)
  if (!r.others?.length) {
    return <Act name="request-switch" data={{ id: r.id }} done={`Asking the movie store for others of ${r.name}.`} sure={{ title: `Switch the source of ${r.name}?`, text: 'Den asks the movie store again, and you choose from what it finds. This one stops, and what it has so far is deleted.', label: 'Ask again' }}>Switch source</Act>
  }
  return (
    <>
      <button type="button" className="quiet" onClick={() => setOpen(true)}>Switch source</button>
      {open && <Pick request={r} name="request-switch" choices={r.others} words={`The others the movie store had for ${wantName(r.name, r)}. Once you choose, this one stops and what it has so far is deleted.`} onClose={() => setOpen(false)} />}
    </>
  )
}

function Pick({ request: r, name, choices, words, onClose }: { request: Request; name: string; choices: Choice[]; words: string; onClose: () => void }) {
  const { act } = useAdmin()
  async function pick(key: string) {
    const problem = await act(name, { id: r.id, key }, `Getting the one you chose for ${r.name}.`)
    if (!problem) onClose()
    return problem
  }
  return (
    <Sheet title="Choose which one to get" onClose={onClose}>
      <p>{words}</p>
      <Choices choices={choices} pick={pick} />
      <div className="actions"><button type="button" className="quiet" onClick={onClose}>Not now</button></div>
    </Sheet>
  )
}

export function Art({ request: r }: { request: Request }) {
  const id = r.title ?? r.id
  const { data } = useLoaded(/^tt\d{5,}$/.test(id) ? id : null, () => detail(r.kind, id))
  return <span className="thumb"><Picture src={data?.poster} /></span>
}
