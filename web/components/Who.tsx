'use client'
import { useRouter } from 'next/navigation'
import { useRef, useState, type FormEvent, type ReactNode } from 'react'
import { ANIMALS, NAME_LIMIT, useProfiles, type Profile } from '@/lib/profiles'
import { ACCENTS, hex, THEMES, type Accent } from '@/lib/themes'
import { useAway } from '@/lib/away'
import { useBack } from '@/lib/back'
import { Avatar } from './Avatar'
import { Icon, Logo } from './icons'

/** "Who's watching?": nothing else in Den opens until someone is chosen. */
export function Who() {
  const { all, use, draft } = useProfiles()
  const [changing, setChanging] = useState(false)
  const [open, setOpen] = useState<Profile | null>(null)
  if (open) return <ProfileEditor start={open} onDone={() => setOpen(null)} />
  return (
    <main className="who">
      <Logo />
      <h1>{changing ? 'Edit profiles' : <>Who&apos;s watching?</>}</h1>
      <ul>
        {all.map((p) => (
          <li key={p.id}><button aria-label={changing ? `Edit ${p.name}` : p.name} onClick={() => (changing ? setOpen(p) : use(p.id))}>
            <span className="face"><Avatar animal={p.avatar} />{changing && <span><Icon name="edit" /></span>}</span><b>{p.name}</b>
          </button></li>
        ))}
        {!changing && <li><button aria-label="Add a profile" onClick={() => setOpen(draft())}><span className="face add"><Icon name="plus" /></span><b>Add</b></button></li>}
      </ul>
      <button className="quiet" onClick={() => setChanging(!changing)}><Icon name={changing ? 'check' : 'edit'} />{changing ? 'Done' : 'Edit profiles'}</button>
    </main>
  )
}

/** A profile's name, animal and accent colour. Nothing changes until Save. */
export function ProfileEditor({ start, onDone, children }: { start: Profile; onDone: () => void; children?: ReactNode }) {
  const { all, save, remove, removable } = useProfiles()
  const [p, setP] = useState(start)
  const [removing, setRemoving] = useState(false)
  const leave = useBack(onDone)
  const isNew = !all.some((o) => o.id === start.id)
  function submit(e: FormEvent) { e.preventDefault(); save(p); leave() }
  if (removing) return (
    <main className="message">
      <Avatar animal={p.avatar} />
      <h1>Remove {start.name}?</h1>
      <p>Their watchlist, history and place in each title go too, on every device. This can&apos;t be undone.</p>
      <div className="actions"><button className="quiet" autoFocus onClick={() => setRemoving(false)}>Keep</button><button onClick={() => { remove(start.id); leave() }}>Remove</button></div>
    </main>
  )
  return (
    <main className="editor">
      <form id="profile" onSubmit={submit}>
        <button type="button" className="round" aria-label="Back" onClick={leave}><Icon name="left" /></button>
        <h1>{isNew ? 'New profile' : 'Edit profile'}</h1>
        <div className="naming">
          <Avatar animal={p.avatar} />
          <label>Name<input value={p.name} maxLength={NAME_LIMIT} autoFocus={isNew} autoComplete="off" onChange={(e) => setP({ ...p, name: e.target.value })} /></label>
        </div>
        <fieldset><legend>Animal</legend><div className="animals">
          {ANIMALS.map((a) => <label key={a} className={a === p.avatar ? 'on' : undefined}><input type="radio" className="unseen" name="animal" checked={a === p.avatar} onChange={() => setP({ ...p, avatar: a })} /><Avatar animal={a} /><span className="unseen">{a}</span></label>)}
        </div></fieldset>
        <fieldset><legend>Accent colour</legend><div className="accents">
          {ACCENTS.map((a) => (
            <label key={a} className={a === p.accent ? 'on' : undefined}><input type="radio" className="unseen" name="accent" checked={a === p.accent} onChange={() => setP({ ...p, accent: a })} />
              <span className="accent" style={{ background: accentFill(a) }} aria-hidden="true" />{a}
            </label>
          ))}
        </div></fieldset>
      </form>
      {children}
      {/* After everything, and always in view: what comes before can be longer than the window. */}
      <div className="actions">
        <button form="profile" disabled={!p.name.trim()}>Save</button>
        <button type="button" className="quiet" onClick={leave}>Cancel</button>
        {removable(start.id) && <button type="button" className="link" onClick={() => setRemoving(true)}>Remove this profile</button>}
      </div>
    </main>
  )
}

/** Ink's circle is its near-black ground, as its accent is white. */
const accentFill = (a: Accent) => {
  const [ground, , mid, accent] = THEMES.Default[a].map(hex)
  return a === 'Ink' ? ground : `linear-gradient(135deg, ${accent}, ${mid})`
}

/** Who is watching, in the bar: its menu changes profile. */
export function ProfileButton() {
  const { all, current, use, edit, draft } = useProfiles()
  const [open, setOpen] = useState(false)
  const box = useRef<HTMLDivElement>(null)
  const button = useRef<HTMLButtonElement>(null)
  const router = useRouter()
  useAway(open, setOpen, box, button)
  if (!current) return null
  return (
    <div className="me" ref={box}>
      <button ref={button} className="round" aria-label={`Profile: ${current.name}`} aria-expanded={open} aria-controls="profiles" onClick={() => setOpen(!open)}><Avatar animal={current.avatar} /></button>
      {open && (
        <section id="profiles" className="panel" aria-label="Profiles">
          <ul>{all.map((p) => (
            <li key={p.id}><button aria-current={p.id === current.id ? 'true' : undefined} onClick={() => { setOpen(false); if (p.id !== current.id) { router.push('/'); use(p.id) } }}>
              <Avatar animal={p.avatar} /><b>{p.name}</b>{p.id === current.id && <Icon name="check" />}
            </button></li>
          ))}</ul>
          <ul>
            <li><button onClick={() => { setOpen(false); edit(current) }}><Icon name="edit" />Edit profile</button></li>
            <li><button onClick={() => { setOpen(false); edit(draft()) }}><Icon name="plus" />Add a profile</button></li>
            <li><button onClick={() => { setOpen(false); router.push('/settings') }}><Icon name="settings" />Settings</button></li>
            <li><button onClick={() => { router.push('/'); use(null) }}><Icon name="out" />Who&apos;s watching?</button></li>
          </ul>
        </section>
      )}
    </div>
  )
}
