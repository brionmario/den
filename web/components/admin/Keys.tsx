'use client'
import { useState } from 'react'
import { ACCOUNTS, ago, isAccount, NAMES, useReady, type Service } from '@/lib/admin'
import { Act, Field, Form, Head } from './parts'

/** Where every device plays from: the folder, or one online account. A part of the Library page. */
export function PlayFrom() {
  const { state } = useReady()
  return (
    <section className="group" id="play-from">
      <h2>Play from</h2><p className="muted">One choice for every device. You can switch back at any time; keys stay saved.</p>
      <section className={state.source === 'local' ? 'card used' : 'card'}>
        <div className="line">
          <div className="grow"><h3>My folder</h3><p className="muted">Only the videos on this computer. Playing a title you don&apos;t have adds it to Requests.</p></div>
          {state.source === 'local' ? <span className="state ok">In use</span> : <Act className="" name="source" data={{ source: 'local' }} done="Every device now plays from your folder.">Use my folder</Act>}
        </div>
      </section>
      {ACCOUNTS.map(([id, where]) => <KeyCard key={id} id={id} what={`Any title, through your ${NAMES[id]} account. Videos in your folder still play from this computer.`} where={where} />)}
      <p className="muted">Apps change the next time they check this computer. Den in a browser always plays from your folder.</p>
    </section>
  )
}

export function Keys() {
  return (
    <>
      <Head title="API keys">Add each key once, here. The apps ask this computer, so no key is stored on a phone, tablet or TV.</Head>
      <KeyCard id="tmdb" what="Cast, Trending, Top rated, more titles and better matches. Optional: posters and details work without it." where="The API Key or the API Read Access Token from themoviedb.org/settings/api." />
      <KeyCard id="opensubtitles" what="Subtitles for videos that have none beside them. Optional." where="From opensubtitles.com/consumers. With your login too, you can download more each day." />
    </>
  )
}

function KeyCard({ id, what, where }: { id: Service; what: string; where: string }) {
  const { state } = useReady()
  const [typing, setTyping] = useState(false)
  const now = state.keys[id]
  const online = isAccount(id)
  const used = online && state.source === id
  const name = NAMES[id]
  const editing = typing || !!now?.refused || (!now && !online)
  const [status, look] = !now ? [online ? 'No key' : 'Not set', ''] : now.refused ? ['Key refused', 'warn'] : used ? ['In use', 'ok'] : online ? ['Ready', ''] : ['Saved', 'ok']
  /** A first key for an account is also the choice to play from it. */
  const use = online && !now
  const secret = { type: 'password', autoComplete: 'off', spellCheck: false }
  const remove = now && (
    <Act name="key-remove" data={{ service: id }} done="The key was removed." sure={{ title: `Remove the ${name} key?`, text: used ? 'Every device goes back to playing from your folder.' : online ? 'You can add it again later.' : 'What it does stops on every device.', label: 'Remove' }}>Remove</Act>
  )
  return (
    <section className={used ? 'card used' : 'card'}>
      <div className="line">
        <div className="grow">{online ? <h3>{name}</h3> : <h2>{name}</h2>}<p className="muted">{what}</p></div>
        <span className={`state ${look}`}>{status}</span>
        {!editing && !now && <button className="quiet" onClick={() => setTyping(true)}>Add a key</button>}
      </div>
      {!editing && now && (
        <div className="line">
          <p className="muted grow">Saved {ago(now.saved, state.now).replace(/^[TY]/, (c) => c.toLowerCase())}{now.login && ', with your login'}. It is never shown again.</p>
          {online && !used && <Act className="" name="source" data={{ source: id }} done={`Every device now plays from ${name}.`}>Use {name}</Act>}
          <button className="quiet" onClick={() => setTyping(true)}>Replace</button>{remove}
        </div>
      )}
      {editing && (
        <Form name="key-save" done={`${name} took the key. ${use ? 'Every device now plays from it.' : 'Saved.'}`} after={(f) => { f.reset(); setTyping(false) }}
          data={(f) => ({ service: id, key: String(f.get('key')).trim(), use, ...(id === 'opensubtitles' ? { user: String(f.get('login')).trim(), password: f.get('pass') } : {}) })}>
          {(busy) => (
            <>
              <div className="fields">
                <Field label="API key" what="API key" name="key" required autoFocus={typing} {...secret} />
                {id === 'opensubtitles' && <Field label="User name (optional)" name="login" autoComplete="off" autoCapitalize="none" autoCorrect="off" spellCheck={false} />}
                {id === 'opensubtitles' && <Field label="Password (optional)" what="password" name="pass" {...secret} />}
              </div>
              <small>{where}</small>
              <div className="actions">
                <button disabled={busy}>{busy ? 'Checking…' : use ? 'Check and use' : 'Check and save'}</button>
                {typing ? <button type="button" className="quiet" onClick={() => setTyping(false)}>Cancel</button> : remove}
              </div>
            </>
          )}
        </Form>
      )}
    </section>
  )
}
