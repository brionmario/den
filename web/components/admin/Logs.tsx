'use client'
import { useEffect, useRef, useState } from 'react'
import { ago, call, useReady, wrong } from '@/lib/admin'
import { Head } from './parts'
import { wantName } from '@/lib/wanted'

/** One thing that happened. `about` is the ID of the request it belongs to. */
interface Row { id: number; at: number; kind: '' | 'ok' | 'warn' | 'error' | 'output'; text: string; about: string; title: string }

export function Logs() {
  const { state, refresh } = useReady()
  const [rows, setRows] = useState<Row[] | null>(null)
  const [problem, setProblem] = useState('')
  const [about, setAbout] = useState('')
  const box = useRef<HTMLDivElement>(null)
  const follow = useRef(true)
  useEffect(() => {  // A link from Requests.
    const read = () => { follow.current = true; setAbout(decodeURIComponent(location.hash.slice(1))) }
    read()
    addEventListener('hashchange', read)
    return () => removeEventListener('hashchange', read)
  }, [])
  useEffect(() => {
    let gone = false
    const look = () => {
      if (document.hidden) return
      call<{ lines: Row[] }>('log').then((r) => { if (!gone) { setRows(r.lines ?? []); setProblem('') } }, (e) => {
        if (gone) return
        setProblem(wrong(e))
        void refresh()  // Asks for the password when the sign-in has ended.
      })
    }
    look()
    const timer = setInterval(look, 2000)
    return () => { gone = true; clearInterval(timer) }
  }, [refresh])

  const titles = new Map([...state.requests.map((r) => [r.id, wantName(r.name, r)] as const), ...(rows ?? []).filter((r) => r.about).map((r) => [r.about, r.title] as const)])
  const shown = (rows ?? []).filter((r) => !about || r.about === about)
  // The newest line stays in sight, unless someone has scrolled up to read.
  useEffect(() => { if (follow.current && box.current) box.current.scrollTop = box.current.scrollHeight }, [rows, about])

  return (
    <>
      <Head title="Logs">What this computer is doing for each request, as it happens. It starts empty when you restart the server.</Head>
      <section className="card">
        <label className="field">Show
          <select value={titles.has(about) ? about : ''} onChange={(e) => { follow.current = true; setAbout(e.target.value) }}>
            <option value="">Everything</option>
            {[...titles].map(([id, name]) => <option key={id} value={id}>{name}</option>)}
          </select>
        </label>
        <div ref={box} className="log" role="log" aria-label="Log" tabIndex={0} onScroll={(e) => { const b = e.currentTarget; follow.current = b.scrollHeight - b.scrollTop - b.clientHeight < 40 }}>
          {shown.map((r) => (
            <p key={r.id} className={r.kind}><time title={ago(r.at, state.now)}>{new Date(r.at * 1000).toLocaleTimeString([], { hour12: false })}</time><span>{!about && r.title && <b>{r.title}</b>}{r.text}</span></p>
          ))}
          {rows && !shown.length && <p>Nothing has happened yet.</p>}
        </div>
        <p className="error" role="alert">{problem}</p>
      </section>
    </>
  )
}
