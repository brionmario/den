// Skipping intros, recaps and credits. The rules and words are those of Skip.swift, Skip.kt and SkipMode: change them together.

/** What happens when an intro or recap starts. */
export type SkipMode = 'button' | 'auto' | 'off'
export const SKIP_MODES: [SkipMode, string, string][] = [
  ['button', 'Show a button', 'A Skip button appears in intros and recaps.'],
  ['auto', 'Skip automatically', 'Intros and recaps are skipped without asking.'],
  ['off', 'Off', 'Den doesn\u2019t ask IntroDB.'],
]
export const asMode = (kept: unknown): SkipMode => SKIP_MODES.find(([id]) => id === kept)?.[0] ?? 'button'

export type Part = 'intro' | 'recap' | 'credits'
/** Where a part starts and ends in the video, in seconds. */
export interface Segment { part: Part; start: number; end: number }
export const PARTS: Record<Part, { skip: string; done: string; watch: string }> = {
  intro: { skip: 'Skip intro', done: 'Intro skipped', watch: 'Watch intro' },
  recap: { skip: 'Skip recap', done: 'Recap skipped', watch: 'Watch recap' },
  credits: { skip: 'Skip credits', done: 'Credits skipped', watch: 'Watch credits' },
}

/** What IntroDB says, without times that make no sense. */
export function read(body: unknown): Segment[] {
  const all = (body ?? {}) as Record<string, { start_ms?: unknown; end_ms?: unknown } | null | undefined>
  return ([['intro', all.intro], ['recap', all.recap], ['credits', all.outro]] as const).flatMap(([part, t]) => {
    const start = t?.start_ms, end = t?.end_ms
    return typeof start === 'number' && typeof end === 'number' && start >= 0 && start < end ? [{ part, start: start / 1000, end: end / 1000 }] : []
  })
}

/** Credits start at most this long before the end. */
const CREDITS_WITHIN = 15 * 60
/** Shorter than this, a part isn't worth a button. */
const SHORTEST = 5
/** The button goes away this long before the part ends: too late to be worth pressing. */
export const END_MARGIN = 1.5

/** The times that fit this file. They can be from another cut, so only plausible ones are kept: intros and recaps in the
    first half, credits in the second and near the end. */
export function usable(segments: Segment[], length: number): Segment[] {
  if (!(length > 0) || !Number.isFinite(length)) return []
  return segments.map((s) => ({ ...s, end: Math.min(s.end, length) })).filter((s) => s.start < length && s.end - s.start >= SHORTEST
    && (s.part === 'credits' ? s.start >= length / 2 && length - s.start <= CREDITS_WITHIN : s.end <= length / 2)).sort((a, b) => a.start - b.start)
}

/** The part playing at `at`, if there is something to skip. Credits last to the end of the file. */
export const activeAt = (segments: Segment[], at: number): Segment | null =>
  segments.find((s) => at >= s.start && (s.part === 'credits' || at < s.end - END_MARGIN)) ?? null

const answers = new Map<string, Promise<Segment[]>>()

/** The times of a film or an episode, asked for once while the page is open. Without an IMDb ID nothing is asked, and nothing
    waits for the answer: none known, or IntroDB slow or down, is the same as no times. A failure isn't kept. */
export function times(id: string, at: { season?: number; episode?: number }): Promise<Segment[]> {
  if (!/^tt\d+$/.test(id)) return Promise.resolve([])
  const what = at.season === undefined || at.episode === undefined ? 'is_movie=true' : `season=${at.season}&episode=${at.episode}`
  const path = `/via/introdb/segments?imdb_id=${id}&${what}`
  const kept = answers.get(path)
  if (kept) return kept
  // The computer asks: IntroDB answers no other website.
  const answer = fetch(path).then(async (r) => {
    if (r.status === 404) return []  // Nobody has added this title yet.
    if (!r.ok) throw new Error()
    return read(await r.json())
  }).catch(() => { answers.delete(path); return [] })
  answers.set(path, answer)
  return answer
}
