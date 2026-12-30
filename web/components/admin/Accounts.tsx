'use client'
import { useState } from 'react'
import { MIN_PASSWORD, useReady, type AccountRow } from '@/lib/admin'
import { asProfile } from '@/lib/profiles'
import { Avatar } from '../Avatar'
import { Act, Field, Form, Head } from './parts'

const SWITCHES: ['history' | 'share' | 'searches' | 'adult', string, string][] = [
  ['history', 'Save last watched', 'Keeps the place in each video, and shows Continue watching.'],
  ['share', 'Share downloads', 'What this account asks for shows up for everyone.'],
  ['searches', 'Save searches', 'Keeps the last few searches to use again.'],
  ['adult', 'Adult', 'Search finds adult titles too, once a private account is unlocked.'],
]

export function Accounts() {
  const { accounts } = useReady().state
  return (
    <>
      <Head title="Accounts">Everyone&apos;s profiles, the same on every device, and what each one saves and shares. A private one shows its downloads, last watched and searches only after a password.</Head>
      <div className="accounts">{accounts.map((a) => <Card key={a.key} account={a} />)}</div>
    </>
  )
}

function Card({ account: a }: { account: AccountRow }) {
  const { act, say, state } = useReady()
  const p = asProfile(a)
  // Why Adult does nothing yet, when it is on.
  const lacks = !a.adult ? '' : !a.private ? 'It does nothing until you make this account private.' : !state.keys.tmdb ? 'It does nothing until you add a TMDB key under API keys.'
    : state.keys.tmdb.refused ? 'It does nothing until you replace the TMDB key, which was refused.' : ''
  return (
    <section className="card" aria-label={a.name}>
      <div className="whose"><Avatar animal={p.avatar} /><div className="grow"><h2>{a.name}</h2>{a.guest && <small>For anyone, on every device</small>}</div>{a.private && <span className="state ok">Private</span>}</div>
      {!a.gone && SWITCHES.filter(([id]) => id !== 'share' || !a.private).map(([id, name, about]) => (
        <label className="line" key={id}>
          <span className="grow"><b>{name}</b><small>{about}</small>{id === 'adult' && lacks && <small className="lacks">{lacks}</small>}</span>
          <input type="checkbox" role="switch" className="switch" checked={a[id]} onChange={(e) => void act('account', { key: a.key, [id]: e.target.checked }, 'Saved.').then((bad) => bad && say(bad))} />
        </label>
      ))}
      {a.private && <Titles account={a} />}
      <Password account={a} />
    </section>
  )
}

/** The folder's titles for a private account: what it asked for first, which nobody else sees until its switch is on.
 *  Turning one off keeps any other title for this account too. What another private account has isn't listed. */
function Titles({ account: a }: { account: AccountRow }) {
  const { act, say, state } = useReady()
  const [find, setFind] = useState('')
  const has = (t: { by: string[] }) => t.by.includes(a.key)
  const [first] = useState(() => state.titles.filter(has).map((t) => t.id))  // Kept, so a row doesn't move when its switch is used.
  const listed = state.titles.filter((t) => has(t) || !a.gone && t.shared)
  const all = [...listed.filter((t) => first.includes(t.id)), ...listed.filter((t) => !first.includes(t.id))], shown = all.filter((t) => t.name.toLowerCase().includes(find.trim().toLowerCase()))
  const share = (id: string, on: boolean) => void act('private-title', { id, key: a.key, share: on }, on ? 'Everyone can see it now.' : 'Only this account sees it now.').then((bad) => bad && say(bad))
  return (
    <div className="own">
      <b>Downloads</b><small>What this account asks for from now on is only for it. Turn off Shared to hide a title from everyone else.</small>
      {all.length > 8 && <input type="search" autoComplete="off" aria-label="Find a title" placeholder="Find a title" value={find} onChange={(e) => setFind(e.target.value)} />}
      {all.length > 0 && (
        <div className="rows"><table>
          <thead><tr><th scope="col">Title</th><th scope="col">Shared</th></tr></thead>
          <tbody>{shown.map((t) => (
            <tr key={t.id}><td>{t.name}</td><td><input type="checkbox" role="switch" className="switch" aria-label={`Share ${t.name} with everyone`} checked={t.shared} onChange={(e) => share(t.id, e.target.checked)} /></td></tr>
          ))}</tbody>
        </table></div>
      )}
    </div>
  )
}

function Password({ account: a }: { account: AccountRow }) {
  const [typing, setTyping] = useState(false)
  if (typing) return (
    <Form name="private" done={a.private ? 'Saved. The old password no longer works.' : `${a.name} is private now.`} after={() => setTyping(false)}
      data={(f) => (String(f.get('password')).length < MIN_PASSWORD ? `Use a password of at least ${MIN_PASSWORD} characters.` : { key: a.key, password: f.get('password') })}>
      {(busy) => (
        <>
          <Field label={a.private ? 'New password' : 'Password'} name="password" type="password" autoComplete="new-password" minLength={MIN_PASSWORD} maxLength={256} required autoFocus />
          <small className="muted">In Den: Edit profile, then More options.</small>
          <div className="actions"><button disabled={busy}>{a.private ? 'Save' : 'Make private'}</button><button type="button" className="quiet" onClick={() => setTyping(false)}>Cancel</button></div>
        </>
      )}
    </Form>
  )
  return (
    <div className="actions">
      {!a.gone && <button type="button" className="quiet" onClick={() => setTyping(true)}>{a.private ? 'Change password' : 'Make private'}</button>}
      {a.private && <Act name="private" data={{ key: a.key, password: null }} done="It isn't private any more."
        sure={{ title: a.gone ? 'Show these to everyone?' : `Stop keeping ${a.name} private?`, text: a.gone ? 'Everyone can then see the titles only this account has.' : a.share ? 'Everyone can then see the titles only this account has, except those you chose people for in Library.' : 'Its last watched and searches then show without a password.', label: a.gone ? 'Show' : 'Stop' }}>{a.gone ? 'Show to everyone' : 'Stop being private'}</Act>}
      {!a.guest && !a.gone && <Act name="account-remove" data={{ key: a.key }} done={`${a.name} was removed.`}
        sure={{ title: `Remove ${a.name}?`, text: `Their watchlist, history and place in each title go too, on every device. This can't be undone.${a.private ? ' What only this account has stays hidden.' : ''}`, label: 'Remove' }}>Remove</Act>}
    </div>
  )
}
