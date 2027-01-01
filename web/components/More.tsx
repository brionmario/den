'use client'
import { useEffect, useRef, useState, type FormEvent } from 'react'
import { useDen, type Showing } from '@/lib/den'
import { Secret } from './Secret'

const PARTS: [keyof Showing, string, string][] = [
  ['history', 'Last watched', 'Continue watching, and your place in each video.'],
  ['downloads', 'Downloads', 'What you asked for, and how it is coming along.'],
  ['searches', 'Searches', 'Your last few searches.'],
]

/** The end of a private profile: its password shows what it keeps. Nothing here says so until it is typed, and the
 *  server checks it. The words stay plain on purpose. Each switch counts at once. */
export function More() {
  const { open, lock, showing, show } = useDen()
  const [asking, setAsking] = useState(false)
  return (
    <section className="extra">
      {/* Without the right password the switch goes back by itself. */}
      <label className="line">
        <span className="grow">More options</span>
        <input type="checkbox" role="switch" className="switch" checked={asking || open} onChange={(e) => { if (e.target.checked) setAsking(true); else lock() }} />
      </label>
      {open && PARTS.map(([id, name, about]) => (
        <label className="line" key={id}>
          <span className="grow"><b>{name}</b><small>{about}</small></span>
          <input type="checkbox" role="switch" className="switch" checked={showing[id]} onChange={(e) => show({ [id]: e.target.checked })} />
        </label>
      ))}
      {asking && <Ask onDone={() => setAsking(false)} />}
    </section>
  )
}

/** Asks for the password in a box over the page, so its button can't be taken for the profile's Save. It closes once the password is right. */
function Ask({ onDone }: { onDone: () => void }) {
  const { unlock } = useDen()
  const box = useRef<HTMLDialogElement>(null)
  const [problem, setProblem] = useState('')
  const [busy, setBusy] = useState(false)
  useEffect(() => { if (!box.current?.open) box.current?.showModal() }, [])
  async function submit(e: FormEvent<HTMLFormElement>) {
    e.preventDefault()
    if (busy) return
    const form = e.currentTarget
    setBusy(true)
    const wrong = await unlock(String(new FormData(form).get('password')))
    setBusy(false)
    if (!wrong) return onDone()
    setProblem(wrong)
    form.reset()
    form.querySelector('input')?.focus()
  }
  return (
    <dialog ref={box} className="notice" aria-labelledby="ask-title" onClose={onDone} onClick={(e) => { if (e.target === box.current) onDone() }}>
      <div>
        <h2 id="ask-title">More options</h2>
        <form onSubmit={submit}>
          <div><label htmlFor="password">Password</label><Secret id="password" name="password" autoComplete="off" required /></div>
          <p className="error" role="alert">{problem}</p>
          <div className="actions">
            <button type="button" className="quiet" onClick={onDone}>Cancel</button>
            <button disabled={busy}>Continue</button>
          </div>
        </form>
      </div>
    </dialog>
  )
}
