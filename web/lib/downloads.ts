/** The words and sums of the admin's Downloads page. */
interface Going { size?: number; speed?: number; doing?: string }
interface Row { state: string; progress?: number; going?: Going; next?: number }

export function size(bytes: number): string {
  if (bytes < 999_500) return `${Math.round(bytes / 1e3)} KB`
  if (bytes < 999.5e6) return `${(bytes / 1e6).toFixed(bytes < 9.95e6 ? 1 : 0)} MB`
  return bytes < 999.5e9 ? `${(bytes / 1e9).toFixed(1)} GB` : `${(bytes / 1e12).toFixed(1)} TB`
}

/** What holds a download up, by `DOING` in den_provider.py. */
const DOING = new Map([['queued', 'Waiting for its turn'], ['checking', 'Checking what it has'], ['finding', 'Finding peers'], ['stalled', 'Nothing is coming in'], ['paused', 'Paused']])

/** The same words as in the apps while it runs, or what holds it up when the movie store says. */
export function stage(r: Row): { words: string; tone: '' | ' ok' | ' warn'; percent: number | null } {
  if (r.state === 'failed') return { words: 'Failed', tone: ' warn', percent: null }
  if (r.state === 'done') return { words: 'In your folder', tone: ' ok', percent: null }
  if (r.state === 'choose') return { words: 'Waiting for a choice', tone: ' warn', percent: null }
  if (r.state !== 'working') return { words: r.next ? 'Tries again soon' : 'Waiting', tone: '', percent: null }
  const doing = r.progress !== undefined && r.progress >= 100 ? undefined : DOING.get(r.going?.doing ?? '')
  if (doing) return { words: doing, tone: r.going?.doing === 'stalled' ? ' warn' : '', percent: r.progress ?? null }
  if (r.progress === undefined) return { words: 'Looking for it', tone: '', percent: null }
  if (r.progress >= 100) return { words: 'Adding it to your folder', tone: ' ok', percent: null }
  return { words: 'Getting it', tone: ' ok', percent: r.progress }
}

/** How long the rest takes at this speed, or '' when that isn't known. */
export function left(r: Row): string {
  const { percent } = stage(r)
  if (percent === null || !r.going?.size || !r.going.speed) return ''
  const seconds = r.going.size * (1 - percent / 100) / r.going.speed
  if (seconds < 60) return 'Under a minute'
  const minutes = Math.round(seconds / 60)
  if (minutes < 60) return `${minutes} min`
  return minutes < 48 * 60 ? `${Math.floor(minutes / 60)} h ${minutes % 60} min` : 'Over 2 days'
}

/** A speed limit as it is typed, in KB a second, to bytes: null for none, and undefined when it isn't one. */
export function limit(typed: string): number | null | undefined {
  if (!typed.trim()) return null
  const kb = Number(typed)
  return Number.isInteger(kb) && kb >= 1 && kb < 1e9 ? kb * 1000 : undefined
}

/** The page of the program that downloads it. It answers only on the computer itself, so only a browser there gets it. */
export function ownPage(using: string | undefined, host: string): string {
  const here = host === 'localhost' || host === '127.0.0.1' || host === '[::1]'
  return here && using?.toLowerCase() === 'transmission' ? 'http://localhost:9091/transmission/web/' : ''
}
