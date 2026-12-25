'use client'
import { useState, type FormEvent } from 'react'
import { useDen } from '@/lib/den'
import { Logo } from './icons'

/** What the admin page calls this browser. An iPad says it is a Mac, but has a touch screen. */
function device(): string {
  const ua = navigator.userAgent
  if (/iPad/.test(ua) || (/Macintosh/.test(ua) && navigator.maxTouchPoints > 1)) return 'iPad'
  const names: [RegExp, string][] = [[/iPhone/, 'iPhone'], [/Android/, 'Android device'], [/Macintosh/, 'Mac'], [/Windows/, 'Windows computer'], [/CrOS/, 'Chromebook'], [/Linux/, 'Linux computer']]
  return names.find(([r]) => r.test(ua))?.[1] ?? 'Browser'
}

export function Pairing() {
  const { refresh } = useDen()
  const [code, setCode] = useState('')
  const [problem, setProblem] = useState('')
  const [busy, setBusy] = useState(false)
  async function connect(e: FormEvent) {
    e.preventDefault()
    setBusy(true)
    setProblem('')
    try {
      const r = await fetch('/api/pair', { method: 'POST', headers: { 'Content-Type': 'application/json' }, body: JSON.stringify({ code, browser: true, name: device() }) })
      if (r.ok) await refresh()
      else setProblem(((await r.json()) as { error: string }).error)
    } catch { setProblem("The computer isn't answering.") }
    setBusy(false)
  }
  return (
    <main className="message">
      <form onSubmit={connect}>
        <Logo />
        <h1>Connect to your computer</h1>
        <label htmlFor="code">Type the six-digit code that Den shows on your computer.</label>
        <input id="code" type="text" inputMode="numeric" pattern="[0-9 ]*" autoComplete="one-time-code" maxLength={7} placeholder="000000" autoFocus value={code} onChange={(e) => setCode(e.target.value)} />
        <button disabled={busy || code.replace(/\D/g, '').length < 6}>{busy ? 'Connecting…' : 'Connect'}</button>
        <p className="error" role="alert">{problem}</p>
      </form>
    </main>
  )
}
