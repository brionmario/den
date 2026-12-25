'use client'
import { useState } from 'react'
import { load, store } from '@/lib/found'
import { keyFor, useProfiles } from '@/lib/profiles'
import { asMode, SKIP_MODES, type SkipMode } from '@/lib/skip'

/** What this profile chose for this browser. It is kept at once. */
export function Settings() {
  const { current } = useProfiles()
  const key = keyFor(current?.id ?? '', 'skip')
  const [mode, setMode] = useState<SkipMode>(() => asMode(load(key, null)))
  const choose = (next: SkipMode) => { setMode(next); store(key, next) }
  return (
    <main className="page settings">
      <h1>Settings</h1>
      <fieldset>
        <legend>Skip intros and recaps</legend>
        {SKIP_MODES.map(([id, name, about]) => (
          <label key={id}>
            <input type="radio" name="skip" checked={mode === id} onChange={() => choose(id)} />
            <span><b>{name}</b><small>{about}</small></span>
          </label>
        ))}
        <p className="muted">Times come from IntroDB, a shared list kept by viewers, and also say when the credits start. It gets the IMDb ID, season and episode you play.</p>
        <p className="muted">This is for you in this browser.</p>
      </fieldset>
    </main>
  )
}
