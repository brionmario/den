'use client'
import { useEffect, useState } from 'react'
import { accessOf, type Access } from '@/lib/access'
import { ago, call, clock, plural, useReady, wrong, type AccountRow } from '@/lib/admin'
import { search, useLoaded } from '@/lib/catalog'
import type { Mine } from '@/lib/folder'
import { inOrder, NEWEST, ORDERS, press, type By } from '@/lib/order'
import { asProfile } from '@/lib/profiles'
import { Avatar } from '../Avatar'
import { Icon } from '../icons'
import { Picture } from '../Posters'
import { PlayFrom } from './Keys'
import { Act, Field, Form, Head, Line, Sheet } from './parts'

const COLUMNS: [By, string][] = [['name', 'Title'], ['added', 'Added'], ['asked', 'Requested by'], ['access', 'Who can see it']]
const fileName = (path: string) => path.split(/[\\/]/).filter(Boolean).pop() ?? path

export function Library() {
  const { state, titles, lost, lookAgain } = useReady()
  const [adding, setAdding] = useState(false)
  const [open, setOpen] = useState(false)
  useEffect(() => { if (location.hash === '#folders') setOpen(true) }, [])  // A link from Overview.
  const [choosing, setChoosing] = useState<Mine | null>(null)
  const checked = state.checked === null ? 'not read yet' : state.checked < 60 ? 'read just now' : `read ${plural(Math.round(state.checked / 60), 'minute')} ago`
  const yours = (
    <>
      <section className="card"><h2>Shared folders</h2>
        {state.folders.length ? (
          <ul>{state.folders.map((f) => (
            <Line key={f.path} title={fileName(f.path)} detail={<>{f.path}<br />{f.found ? `${plural(f.videos, 'video')}, ${checked}` : <span className="error">This folder can&apos;t be found</span>}</>}>
              <Act name="folder-remove" data={{ path: f.path }} done="The folder is no longer shared." sure={{ title: 'Stop sharing this folder?', text: 'Its videos leave every device. Nothing in the folder changes.', label: 'Stop sharing' }}>Stop sharing</Act>
            </Line>
          ))}</ul>
        ) : <p className="muted">No folder is shared.</p>}
        <div className="actions">
          <button onClick={() => setAdding(true)}><Icon name="plus" />Add a folder</button>
          <Act name="rescan" data={{}} done="The folders were read again." before={lookAgain}>Look for new videos</Act>
        </div>
      </section>
      {state.worker && <><MovieStore /><Wanted /></>}
      {lost.length > 0 && (
        <section className="card"><h2>No match yet</h2><p className="muted">These play, but have no poster or description.</p>
          <ul>{lost.map((t) => (
            <Line key={t.id} title={fileName(t.files[0].item.path)} detail={<>Read as {t.name}{t.year ? `, ${t.year}` : ''}{t.kind === 'series' ? ' (show)' : ''}{t.files.length > 1 && `, and ${plural(t.files.length - 1, 'more file')}`}</>}>
              <button className="quiet" onClick={() => setChoosing(t)}>Choose a title</button>
            </Line>
          ))}</ul>
        </section>
      )}
      {titles.length > 0 && <Titles titles={titles} onMatch={setChoosing} />}
    </>
  )
  return (
    <>
      <Head title="Library">Where every device plays from, and the folders{state.worker && ' and movie store'} behind it.</Head>
      <PlayFrom />
      {state.source === 'local' ? yours : (
        <details className="folded" open={open} onToggle={(e) => setOpen(e.currentTarget.open)}>
          <summary className="card line">
            <span className="grow"><b>{state.worker ? 'Your folder and movie store' : 'Your folder'}</b><small>Still used for your own videos, and by Den in a browser.</small></span>
            <Icon name="right" />
          </summary>
          <div>{yours}</div>
        </details>
      )}
      {adding && <AddFolder onClose={() => setAdding(false)} />}
      {choosing && <ChooseTitle title={choosing} onClose={() => setChoosing(null)} />}
    </>
  )
}

/** Every title in the folders: who asked for it, and who sees it. */
function Titles({ titles, onMatch }: { titles: Mine[]; onMatch: (t: Mine) => void }) {
  const { state } = useReady()
  const [find, setFind] = useState('')
  const [changing, setChanging] = useState<Mine | null>(null)
  const words = find.trim().toLowerCase()
  const names = (keys: string[]) => state.accounts.filter((a) => keys.includes(a.key)).map((a) => a.name).join(', ')
  const [order, setOrder] = useState(NEWEST)
  const shown = inOrder(titles.filter((t) => t.name.toLowerCase().includes(words)).map((t) => {
    const { asked, access, mixed } = accessOf(t.files.map((f) => f.item.id), state.titles)
    return { t, name: t.name, added: t.added, asked: names(asked), access: mixed ? 'Differs between files' : access ? names(access) || 'Nobody' : 'Everyone' }
  }), order)
  return (
    <section className="card"><h2>In your folders</h2><p className="muted">Choose who can see each title. Wrong title? Press its name to pick another.</p>
      {titles.length > 8 && <input type="search" className="find" autoComplete="off" aria-label="Find a title" placeholder="Find a title" value={find} onChange={(e) => setFind(e.target.value)} />}
      <label className="field order">Sort by
        <select value={ORDERS.findIndex(([, o]) => o.by === order.by && (o.down === order.down || o.by === 'asked' || o.by === 'access'))} onChange={(e) => setOrder(ORDERS[Number(e.target.value)][1])}>{ORDERS.map(([name], i) => <option key={name} value={i}>{name}</option>)}</select>
      </label>
      {shown.length ? (
        <table className="titles">
          <thead><tr>
            {COLUMNS.map(([by, name]) => (
              <th key={by} scope="col" aria-sort={order.by !== by ? undefined : order.down ? 'descending' : 'ascending'}>
                <button type="button" onClick={() => setOrder(press(order, by))}>{name}<span aria-hidden="true">{order.by !== by ? '' : order.down ? '↓' : '↑'}</span></button>
              </th>
            ))}
            <th scope="col"><span className="unseen">Change</span></th>
          </tr></thead>
          <tbody>{shown.map(({ t, added, asked, access }) => (
            <tr key={t.id}>
              <td><button type="button" className="pick" onClick={() => onMatch(t)}>
                <span className="thumb"><Picture src={t.poster} /></span>
                <span>{t.name}<small>{[t.year, t.kind === 'series' ? plural(t.files.length, 'episode') : '', t.files.some((f) => f.item.match) ? 'Chosen by you' : ''].filter(Boolean).join(' · ')}</small></span>
              </button></td>
              <td data-label="Added">{ago(added, state.now).split(',')[0]}{added > 0 && <small>{clock(added)}</small>}</td>
              <td data-label="Requested by">{asked || <span className="muted">Nobody</span>}</td>
              <td data-label="Who can see it">{access}</td>
              <td><button type="button" className="quiet" aria-label={`Change who can see ${t.name}`} onClick={() => setChanging(t)}>Change</button></td>
            </tr>
          ))}</tbody>
        </table>
      ) : <p className="muted">No title has that name.</p>}
      {changing && <WhoSees title={changing} now={accessOf(changing.files.map((f) => f.item.id), state.titles)} onClose={() => setChanging(null)} />}
    </section>
  )
}

/** Everyone, or the people the owner picks. Nothing changes until it is saved. */
function WhoSees({ title: t, now, onClose }: { title: Mine; now: Access; onClose: () => void }) {
  const { act, state } = useReady()
  const people = state.accounts.filter((a) => !a.gone)
  const [all, setAll] = useState(now.access === null)
  const [picked, setPicked] = useState(() => people.filter((a) => (now.access ?? now.asked).includes(a.key)).map((a) => a.key))
  const [problem, setProblem] = useState('')
  const [busy, setBusy] = useState(false)
  const who = people.filter((a) => picked.includes(a.key))
  const toggle = (a: AccountRow) => setPicked((old) => (old.includes(a.key) ? old.filter((k) => k !== a.key) : [...old, a.key]))
  async function save() {
    setBusy(true)
    const bad = await act('access', { ids: t.files.map((f) => f.item.id), who: all ? null : who.map((a) => a.key) }, all ? `Everyone can see ${t.name} now.` : `Only ${who.map((a) => a.name).join(', ')} can see ${t.name} now.`)
    setBusy(false)
    if (bad) setProblem(bad); else onClose()
  }
  const choice = (everyone: boolean, name: string, about: string) => (
    <label className="choice"><input type="radio" name="who" checked={all === everyone} onChange={() => setAll(everyone)} /><span>{name}<small>{about}</small></span></label>
  )
  return (
    <Sheet title={`Who can see ${t.name}?`} onClose={onClose}>
      <fieldset><legend className="unseen">Who can see it</legend>
        {choice(true, 'Everyone', 'Every profile, new ones too.')}
        {choice(false, 'Only people you choose', 'Nobody else sees it, even if they asked for it.')}
      </fieldset>
      {!all && (
        <fieldset className="people"><legend className="unseen">People</legend>{people.map((a) => (
          <label className="choice" key={a.key}>
            <input type="checkbox" checked={picked.includes(a.key)} onChange={() => toggle(a)} />
            <span className="face"><Avatar animal={asProfile(a).avatar} /></span>
            <span>{a.name}{(a.private || now.asked.includes(a.key)) && <small>{[now.asked.includes(a.key) ? 'Requested it' : '', a.private ? 'Private: sees it after the password' : ''].filter(Boolean).join(' · ')}</small>}</span>
          </label>
        ))}</fieldset>
      )}
      <p className="error" role="alert">{problem}</p>
      <div className="actions"><button className="quiet" onClick={onClose}>Cancel</button><button disabled={busy || (!all && !who.length)} onClick={() => void save()}>Save</button></div>
    </Sheet>
  )
}

/** The stores that can get titles this computer doesn't have: files of the owner's, each with its picture. */
function MovieStore() {
  const { provider, providers: { list, folder } } = useReady().state
  const stores = list.some((s) => s.name === provider) ? list : [...list, { name: provider, image: null, magnets: false }]
  return (
    <section className="card">
      <h2>Movie store</h2><p className="muted">Where Den gets a title that isn&apos;t on this computer. Choose one.</p>
      <div className="stores">{stores.map((s) => (
        <Store key={s.name} name={s.name} image={s.image} used={s.name === provider} missing={!list.includes(s)} />
      ))}</div>
      <small>Your own stores go in {folder} on this computer. Default gets films that are free to download, from the Internet Archive and Wikimedia Commons. Copy its folder there to write your own, and add an image.png for its picture.</small>
    </section>
  )
}

/** The browser takes only a number the server would. */
const SIZE = { type: 'number', inputMode: 'decimal', min: 0.01, max: 1000, step: 'any', autoComplete: 'off' } as const

/** What the store is asked to prefer, and the size nothing may be over. */
function Wanted() {
  const { want, atOnce, providers: { formats } } = useReady().state
  const size = (f: FormData, name: string) => (f.get(name) ? Number(f.get(name)) : null)
  return (
    <section className="card">
      <h2>Downloads</h2><p className="muted">Format and size are for each movie or episode from your movie store. Leave a size empty for no limit.</p>
      <Form name="want" done="Saved."
        data={(f) => {
          const [from, to, most] = ['from', 'to', 'most'].map((n) => size(f, n))
          if ([from, to, most].some((n) => n !== null && !(n >= 0.01 && n <= 1000))) return 'Use sizes from 0.01 to 1000 GB.'
          if (from !== null && to !== null && from > to) return 'The preferred size has to go from smaller to larger.'
          if (most !== null && Math.max(from ?? 0, to ?? 0) > most) return 'The maximum has to be at least the preferred size.'
          return { format: f.get('format') || null, from, to, most, atOnce: Number(f.get('atOnce')) }
        }}>
        {(busy) => (
          <>
            <div className="fields wanted">
              <label className="field">Preferred format
                <select name="format" defaultValue={want.format ?? ''}><option value="">Any</option>{formats.map((f) => <option key={f} value={f}>{f.toUpperCase()}</option>)}</select>
              </label>
              <Field label="Preferred size from (GB)" name="from" defaultValue={want.from ?? ''} {...SIZE} placeholder="Any" />
              <Field label="Preferred size to (GB)" name="to" defaultValue={want.to ?? ''} {...SIZE} placeholder="Any" />
              <Field label="Maximum size (GB)" name="most" defaultValue={want.most ?? ''} {...SIZE} placeholder="No maximum" />
              <label className="field">Requests at once
                <select name="atOnce" defaultValue={atOnce}>{Array.from({ length: 10 }, (_, i) => <option key={i}>{i + 1}</option>)}</select>
              </label>
            </div>
            <small>More at once shares your connection and disk between them. Den never saves a file over the maximum. If the store can&apos;t decide between several, Den asks whoever wanted the title.</small>
            <div className="actions"><button disabled={busy}>Save</button></div>
          </>
        )}
      </Form>
    </section>
  )
}

function Store({ name, image, used, missing }: { name: string; image: number | null; used: boolean; missing: boolean }) {
  const { act, say } = useReady()
  const [busy, setBusy] = useState(false)
  const words = name.replace(/[_-]+/g, ' ').trim()
  const title = words.charAt(0).toUpperCase() + words.slice(1)
  async function choose() {
    if (used || busy) return
    setBusy(true)
    const bad = await act('provider', { name }, `Den gets titles from ${title} now.`)
    if (bad) say(bad)
    setBusy(false)
  }
  return (
    <button type="button" className="store" aria-pressed={used} disabled={busy} onClick={() => void choose()}>
      <span className="art"><Icon name="film" />{image !== null && <Picture src={`/admin/api/provider-image?name=${encodeURIComponent(name)}&v=${image}`} />}</span>
      <span className="name">{title}</span>
      {missing ? <span className="state warn">File is missing</span> : used && <span className="state ok">In use</span>}
    </button>
  )
}

/** On Windows the drives are above every folder. That list isn't a folder itself, so it can't be shared. */
interface Inside { path: string; parent: string | null; folders: string[]; error?: string; drives?: boolean }
function AddFolder({ onClose }: { onClose: () => void }) {
  const { act } = useReady()
  const [path, setPath] = useState('')
  const [at, setAt] = useState<Inside | null>(null)
  const [problem, setProblem] = useState('')
  const [busy, setBusy] = useState(false)
  useEffect(() => {
    let live = true
    call<Inside>('browse?path=' + encodeURIComponent(path)).then((b) => { if (live) { setAt(b); setProblem(b.error ?? '') } }, (e) => live && setProblem(wrong(e)))
    return () => { live = false }
  }, [path])
  const slash = at?.path.includes('\\') ? '\\' : '/'
  async function share() {
    setBusy(true)
    const bad = await act('folder-add', { path: at!.path }, 'The folder is shared.')
    setBusy(false)
    if (bad) setProblem(bad); else onClose()
  }
  return (
    <Sheet title="Add a folder" onClose={onClose}>
      <p className="path">{at?.path ?? 'Opening…'}</p>
      <div className="list" key={at?.path}>
        {at?.parent && <button className="pick" onClick={() => setPath(at.parent!)}><Icon name="left" />{at.parent === ':drives' ? 'All drives' : 'Up one folder'}</button>}
        {at?.folders.map((name) => <button key={name} className="pick" onClick={() => setPath(at.drives ? name : at.path.replace(/[\\/]$/, '') + slash + name)}><Icon name="folder" />{name}</button>)}
        {at && !at.folders.length && !at.error && <p className="muted">No folders inside this one.</p>}
      </div>
      <p className="error" role="alert">{problem}</p>
      <div className="actions"><button className="quiet" onClick={onClose}>Cancel</button><button disabled={busy || !at || !!at.error || !!at.drives} onClick={() => void share()}>Share this folder</button></div>
    </Sheet>
  )
}

function ChooseTitle({ title: t, onClose }: { title: Mine; onClose: () => void }) {
  const { act } = useReady()
  const [typed, setTyped] = useState(t.name)
  const [words, setWords] = useState(t.name.trim())
  const [problem, setProblem] = useState('')
  useEffect(() => { const wait = setTimeout(() => setWords(typed.trim()), 350); return () => clearTimeout(wait) }, [typed])
  const { data, failed, again } = useLoaded(words ? `${t.kind}|${words}` : null, () => search(t.kind, words))
  const ids = t.files.map((f) => f.item.id)
  const found = data?.filter((m) => /^tt\d{7,10}$/.test(m.id)).slice(0, 20)
  async function choose(to: object, done: string) {
    const bad = await act('match', { ids, ...to }, done)
    if (bad) setProblem(bad); else onClose()
  }
  return (
    <Sheet title="Choose a title" onClose={onClose}>
      <p className="path">{fileName(t.files[0].item.path)}{t.files.length > 1 && ` and ${plural(t.files.length - 1, 'more file')}`}</p>
      <input type="search" autoComplete="off" aria-label={t.kind === 'series' ? 'Search shows' : 'Search movies'} value={typed} onChange={(e) => setTyped(e.target.value)} />
      <div className="list">
        {failed && <p className="muted">The catalog isn&apos;t answering. <button className="link" onClick={again}>Try again</button></p>}
        {words && !failed && !data && <span className="spinner" role="status" aria-label="Searching" />}
        {found?.length === 0 && <p className="muted">Nothing found. Try fewer words.</p>}
        {found?.map((m) => (
          <button key={m.id} className="pick" onClick={() => void choose({ imdb: m.id, name: m.name, year: parseInt(m.year ?? '', 10) || null }, `Matched to ${m.name}.`)}>
            <span className="thumb"><Picture src={m.poster} /></span><span>{m.name}<small>{m.year}</small></span>
          </button>
        ))}
      </div>
      <p className="error" role="alert">{problem}</p>
      <div className="actions">
        {t.files.some((f) => f.item.match) && <button className="quiet" onClick={() => void choose({ imdb: null }, 'The file is matched by its name again.')}>Match by file name</button>}
        <button className="quiet" onClick={onClose}>Cancel</button>
      </div>
    </Sheet>
  )
}
