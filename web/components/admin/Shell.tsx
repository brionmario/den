'use client'
import Link from 'next/link'
import { usePathname } from 'next/navigation'
import { useEffect, useRef, type ReactNode } from 'react'
import { MIN_PASSWORD, useAdmin } from '@/lib/admin'
import { SECTIONS } from '@/lib/sections'
import { Icon, Logo } from '../icons'
import { Field, Form } from './parts'

export function AdminShell({ children }: { children: ReactNode }) {
  const { phase, state, problem, offline, said, refresh, signOut } = useAdmin()
  const path = usePathname()
  const nav = useRef<HTMLElement>(null)
  // On a phone the sections scroll sideways: the one that is open is brought into view.
  useEffect(() => {
    const row = nav.current
    const now = row?.querySelector<HTMLElement>('[aria-current]')
    if (row && now) row.scrollLeft = now.offsetLeft - (row.clientWidth - now.offsetWidth) / 2
  }, [path, phase])

  if (phase === 'loading') return <main className="message"><span className="spinner" role="status" aria-label="Loading" /></main>
  if (phase === 'down') return <main className="message"><Logo /><h1>Can&apos;t reach the computer</h1><p>{problem}</p><button onClick={() => void refresh()}>Try again</button></main>
  if (phase === 'signin') return <SignIn />
  if (phase === 'password' || !state) return <NewPassword />
  return (
    <>
      <header className="console">
        <Link href="/admin" className="brand" aria-label="Den admin, Overview"><Logo /><span>Admin<small>{state.name}</small></span></Link>
        <nav ref={nav} aria-label="Admin">
          {SECTIONS.map((s) => <Link key={s.id} href={s.href} aria-current={path === s.href ? 'page' : undefined}><Icon name={s.icon} /><span>{s.name}</span>{s.id === 'requests' && state.requests.length > 0 && <b className="count" aria-label={`${state.requests.length} waiting`}>{state.requests.length}</b>}</Link>)}
        </nav>
        <button className="out" onClick={signOut}><Icon name="out" />Sign out</button>
      </header>
      {offline && (
        <div className="offline" role="status">
          <p>{problem}</p>
          <button className="quiet" onClick={() => void refresh()}>Try again</button>
        </div>
      )}
      <main className="desk">{children}</main>
      <p className="toast" role="status">{said}</p>
    </>
  )
}

function SignIn() {
  return (
    <main className="message door">
      <Form name="login" data={(f) => ({ user: f.get('user'), password: f.get('pass') })}>
        {(busy) => (
          <>
            <Logo />
            <h1>Den admin</h1>
            <Field label="User name" name="user" defaultValue="admin" autoComplete="username" autoCapitalize="none" autoCorrect="off" spellCheck={false} required />
            <Field label="Password" name="pass" type="password" autoComplete="current-password" required autoFocus />
            <button disabled={busy}>{busy ? 'Signing in…' : 'Sign in'}</button>
            <p className="muted">First time here? The user name and password are both <b>admin</b>.</p>
          </>
        )}
      </Form>
    </main>
  )
}

function NewPassword() {
  return (
    <main className="message door">
      <Form key="new" name="password" data={(f) => (f.get('fresh') === f.get('again') ? { new: f.get('fresh') } : "The two passwords aren't the same.")}>
        {(busy) => (
          <>
            <Logo />
            <h1>Choose a new password</h1>
            <p>Anyone on your home network can open this page, and everyone knows <b>admin</b>. You can add keys once it is changed.</p>
            <input name="user" defaultValue="admin" autoComplete="username" hidden />
            <Field label="New password" name="fresh" type="password" autoComplete="new-password" minLength={MIN_PASSWORD} maxLength={256} required autoFocus />
            <Field label="Type it again" what="the second password" name="again" type="password" autoComplete="new-password" maxLength={256} required />
            <button disabled={busy}>Save and continue</button>
            <p className="muted">At least 8 characters. If you forget it, start the server with --reset-password on the computer.</p>
          </>
        )}
      </Form>
    </main>
  )
}
