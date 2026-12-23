import { useState } from 'react'
import type { Choice } from '@/lib/den'

const OTHER = { movie: 'Another movie', series: 'Another show', title: 'Another title' }
const size = (bytes: number) => (bytes < 1e9 ? `${Math.max(1, Math.round(bytes / 1e6))} MB` : `${(bytes / 1e9).toFixed(1)} GB`)

/** What the computer found for a title when it can't decide between them. `pick` gives what went wrong, or nothing. */
export function Choices({ choices, pick }: { choices: Choice[]; pick: (key: string) => Promise<string> }) {
  const [busy, setBusy] = useState(false)
  const [problem, setProblem] = useState('')
  async function choose(key: string) {
    setBusy(true)
    setProblem(await pick(key))
    setBusy(false)
  }
  const about = (c: Choice) => [c.other && OTHER[c.other], c.about].filter(Boolean).join(' · ')
  return (
    <div className="choices">
      {choices.map((c) => (
        <button key={c.key} type="button" className="quiet" disabled={busy} onClick={() => void choose(c.key)}>
          <span>{c.name}{about(c) && <small>{about(c)}</small>}</span>{c.size !== null && <small>{size(c.size)}</small>}
        </button>
      ))}
      <p className="error" role="alert">{problem}</p>
    </div>
  )
}
