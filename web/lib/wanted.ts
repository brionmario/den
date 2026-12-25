// How much of a show is asked for: all of it, a season or an episode. Wanted.swift and Wanted.kt have the same rules: change the three together.
import type { Title } from './catalog'
import type { Mine, Video } from './folder'

/** Neither for a movie or a whole show, and only a season for all of that season. */
export interface Part { season?: number; episode?: number }

/** What the computer's request list calls it: "tt1", "tt1:4" or "tt1:4:2". */
export const wantKey = (id: string, { season, episode }: Part = {}) => [id, season, season === undefined ? undefined : episode].filter((x) => x !== undefined).join(':')

export function partWords({ season, episode }: Part): string {
  if (season === undefined) return ''
  const of = season ? `Season ${season}` : 'Specials'
  return episode === undefined ? of : `${of}, episode ${episode}`
}
/** "From: Season 4, episode 1", or only the title. */
export const wantName = (name: string, part: Part) => [name, partWords(part)].filter(Boolean).join(': ')

/** Whether `part` is all or some of what `whole` asks for. */
export const covers = (whole: Part, part: Part) =>
  whole.season === undefined || (whole.season === part.season && (whole.episode === undefined || whole.episode === part.episode))

/** What was asked for that brings this part, the smallest first: an episode can come by itself, with its season or with the show. */
export const askedFor = <A extends Part>(asked: A[], part: Part): A | undefined => {
  const size = (a: Part) => (a.season === undefined ? 0 : a.episode === undefined ? 1 : 2)
  return asked.filter((a) => covers(a, part)).sort((a, b) => size(b) - size(a))[0]
}

/** The choices for a show, the smallest first. Without an episode in mind it is the first one. */
export const partsOf = ({ season = 1, episode = 1 }: Part): Part[] => [{ season, episode }, { season }, {}]

/** What isn't on the computer's list any more: taken off there, or the list is a new one. It counts from the second look, as the folder is
 *  read between the two: what is there by then was cleared because it is ready. `gone` is what the last look missed. */
export function lostOf(asked: string[], listed: string[], gone: ReadonlySet<string>): { lost: string[]; gone: Set<string> } {
  const missed = asked.filter((id) => !listed.includes(id))
  const lost = missed.filter((id) => gone.has(id))
  return { lost, gone: new Set(missed.filter((id) => !lost.includes(id))) }
}

/** Episodes of a part that the folder has, each once. */
export const countOf = (files: Video[], part: Part) => new Set(files.filter((f) => covers(part, f)).map((f) => `${f.season}:${f.episode}`)).size

/**
 * Whether what was asked for is here. An episode or a movie is once it is in the folder. Nobody can tell that of a season or a
 * show from its files, so the computer has to be done with it, or, when it isn't at work on it, there have to be more than the `had` there were.
 */
export function isHere(a: Title & Part & { had?: number }, own: Mine | undefined, state: string | undefined): boolean {
  if (!own) return false
  if (a.kind === 'movie') return true
  const now = countOf(own.files, a)
  if (!now) return false
  if (a.episode !== undefined || state === 'done') return true
  return state !== 'working' && now > (a.had ?? 0)
}
