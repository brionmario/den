'use client'
import { useEffect, useId, useRef, useState, type FormEvent, type InputHTMLAttributes, type ReactNode } from 'react'
import { useAdmin, useReady } from '@/lib/admin'
import { Secret } from '../Secret'

export const Head = ({ title, children }: { title: string; children: ReactNode }) => <div className="head"><h1>{title}</h1><p>{children}</p></div>
/** With `type="password"` it has an eye to show what was typed; `what` is the eye's word for it. */
export function Field({ label, what, ...input }: { label: string; what?: string } & InputHTMLAttributes<HTMLInputElement>) {
  const id = useId()
  const { type, ...rest } = input
  if (type === 'password') return <div className="field"><label htmlFor={id}>{label}</label><Secret id={id} what={what ?? label.toLowerCase()} {...rest} /></div>
  return <label className="field">{label}<input {...input} /></label>
}

/** One line of a card: words, then what can be done. */
export function Line({ title, detail, art, children }: { title: ReactNode; detail?: ReactNode; art?: ReactNode; children?: ReactNode }) {
  return <li className="line">{art}<div className="grow"><b>{title}</b>{detail && <small>{detail}</small>}</div>{children}</li>
}

/** A box over the page. Escape, a press outside and `close` all shut it. */
export function Sheet({ title, onClose, children }: { title: string; onClose: () => void; children: ReactNode }) {
  const box = useRef<HTMLDialogElement>(null)
  useEffect(() => { if (!box.current?.open) box.current?.showModal() }, [])
  return (
    <dialog ref={box} className="notice sheet" aria-label={title} onClose={onClose} onClick={(e) => { if (e.target === box.current) onClose() }}>
      <div><h2>{title}</h2>{children}</div>
    </dialog>
  )
}

/** A button that changes something on the computer, after asking when `sure` is given. */
export function Act({ name, data, done, className = 'quiet', sure, before, children }: {
  name: string; data: object; done: string; className?: string; sure?: { title: string; text: string; label: string }; before?: () => void; children: ReactNode
}) {
  const { act, say } = useAdmin()
  const [busy, setBusy] = useState(false)
  const [asking, setAsking] = useState(false)
  async function go() {
    setAsking(false)
    setBusy(true)
    before?.()
    const problem = await act(name, data, done)
    if (problem) say(problem)
    setBusy(false)
  }
  return (
    <>
      <button type="button" className={className} disabled={busy} onClick={() => (sure ? setAsking(true) : void go())}>{children}</button>
      {asking && sure && (
        <Sheet title={sure.title} onClose={() => setAsking(false)}>
          <p>{sure.text}</p>
          <div className="actions"><button type="button" className="quiet" onClick={() => setAsking(false)}>Cancel</button><button type="button" onClick={() => void go()}>{sure.label}</button></div>
        </Sheet>
      )}
    </>
  )
}

/** A form that changes something. `data` gives what to send, or the words for what is wrong. */
export function Form({ name, data, done, after, className, children }: {
  name: string; data: (f: FormData) => object | string; done?: string | ((sent: FormData) => string); after?: (form: HTMLFormElement) => void; className?: string; children: (busy: boolean) => ReactNode
}) {
  const { act } = useAdmin()
  const [busy, setBusy] = useState(false)
  const [problem, setProblem] = useState('')
  async function submit(e: FormEvent<HTMLFormElement>) {
    e.preventDefault()
    if (busy) return
    const form = e.currentTarget
    const typed = new FormData(form)
    const sent = data(typed)
    if (typeof sent === 'string') { setProblem(sent); return }
    setBusy(true)
    setProblem('')
    const wrong = await act(name, sent, typeof done === 'function' ? done(typed) : done)
    setProblem(wrong)
    setBusy(false)
    if (!wrong) after?.(form)
  }
  return <form className={className} onSubmit={submit}>{children(busy)}<p className="error" role="alert">{problem}</p></form>
}

/** The pairing code, and how long it lasts. */
export function Code() {
  const { state, refresh } = useReady()
  const [now, setNow] = useState(() => Date.now())
  const asked = useRef(0)
  useEffect(() => { const t = setInterval(() => setNow(Date.now()), 1000); return () => clearInterval(t) }, [])
  const left = Math.max(0, Math.round((state.until - now) / 1000))
  useEffect(() => {
    if (left || Date.now() - asked.current < 5000) return
    asked.current = Date.now()
    void refresh()
  }, [left, now, refresh])
  return (
    <section className="card code">
      <div className="grow">
        <h2>Add a device</h2>
        <p className="muted">In Den on the device, pick {state.name} and type this code. Without the app, open http://{state.address}:{state.port} in its browser.</p>
      </div>
      <div><b>{state.code.slice(0, 3)} {state.code.slice(3)}</b><small>New code in {left > 90 ? `${Math.round(left / 60)} minutes` : left === 1 ? '1 second' : `${left} seconds`}</small></div>
    </section>
  )
}
