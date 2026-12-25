'use client'
import { useState, type FormEvent } from 'react'
import { useDen, type Showing } from '@/lib/den'
import { Secret } from './Secret'

const PARTS: [keyof Showing, string, string][] = [
  ['history', 'Last watched', 'Continue watching, and your place in each video.'],
  ['downloads', 'Downloads', 'What you asked for, and how it is coming along.'],
  ['searches', 'Searches', 'Your last few searches.'],
]

/** The end of a private profile: its password shows what it keeps. Nothing here says so until it is typed, and the
 *  server checks it. The words stay plain on purpose. */
export function More() {
  const { open, unlock, lock, showing, show } = useDen()
  const [on, setOn] = useState(open)
  const [problem, setProblem] = useState('')
  const [busy, setBusy] = useState(false)
  function turn(next: boolean) { setOn(next); setProblem(''); if (!next) lock() }
  async function submit(e: FormEvent<HTMLFormElement>) {
    e.preventDefault()
    if (busy) return
    setBusy(true)
    setProblem(await unlock(String(new FormData(e.currentTarget).get('password'))))
    setBusy(false)
  }
  return (
    <section className="extra">
      <label className="line">
        <span className="grow">More options</span>
        <input type="checkbox" role="switch" className="switch" checked={on} onChange={(e) => turn(e.target.checked)} />
      </label>
      {on && !open && (
        <form onSubmit={submit}>
          <div className="typed"><label htmlFor="password">Password</label><Secret id="password" name="password" autoComplete="off" autoFocus required /></div>
          <button className="quiet" disabled={busy}>Continue</button>
        </form>
      )}
      {on && open && PARTS.map(([id, name, about]) => (
        <label className="line" key={id}>
          <span className="grow"><b>{name}</b><small>{about}</small></span>
          <input type="checkbox" role="switch" className="switch" checked={showing[id]} onChange={(e) => show({ [id]: e.target.checked })} />
        </label>
      ))}
      <p className="error" role="alert">{problem}</p>
    </section>
  )
}
