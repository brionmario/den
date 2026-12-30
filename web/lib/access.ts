// Who asked for a title in the folders, and who sees it. The computer keeps that by its own ID for a title, and one title here can have several.
import type { State } from './admin'

export interface Access {
  asked: string[]
  /** The accounts that see it, or null for everyone. */
  access: string[] | null
  /** Not all of its files are for the same people. `access` then has everyone who sees some of it. */
  mixed: boolean
}

/** `files` are the IDs of the title's videos. One the computer has nothing on is everyone's. */
export function accessOf(files: string[], titles: State['titles']): Access {
  const rows = titles.filter((t) => t.files.some((f) => files.includes(f)))
  const known = new Set(rows.flatMap((t) => t.files))
  const each = [...rows.map((t) => t.access), ...(files.every((f) => known.has(f)) ? [] : [null])]
  const some = each.filter((a) => a !== null)
  return {
    asked: [...new Set(rows.flatMap((t) => t.asked))],
    access: some.length ? [...new Set(some.flat())] : null,
    mixed: new Set(each.map((a) => a && [...a].sort().join())).size > 1,
  }
}
