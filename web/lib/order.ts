// The order of the titles on the admin's Library page.
export type By = 'name' | 'added' | 'asked' | 'access'
export interface Order { by: By; down: boolean }
/** What a title is sorted by. `asked` and `access` are the words shown, and '' is nobody. */
export interface Sortable { name: string; added: number; asked: string; access: string }

export const NEWEST: Order = { by: 'added', down: true }
export const ORDERS: [words: string, order: Order][] = [
  ['Newest first', NEWEST],
  ['Oldest first', { by: 'added', down: false }],
  ['Title, A to Z', { by: 'name', down: false }],
  ['Title, Z to A', { by: 'name', down: true }],
  ['Requested by', { by: 'asked', down: false }],
  ['Who can see it', { by: 'access', down: false }],
]

/** A column that is pressed again turns around. Dates start with the newest, words with A. */
export const press = (now: Order, by: By): Order => ({ by, down: now.by === by ? !now.down : by === 'added' })

/** Titles that are the same go by name, and those with nobody are last either way. */
export function inOrder<T extends Sortable>(rows: T[], { by, down }: Order): T[] {
  const turn = down ? -1 : 1
  return [...rows].sort((a, b) => {
    const x = a[by], y = b[by]
    if (x === '' || y === '') return (x === '' ? 1 : 0) - (y === '' ? 1 : 0) || a.name.localeCompare(b.name)
    return turn * (typeof x === 'number' ? x - (y as number) : x.localeCompare(y as string)) || a.name.localeCompare(b.name)
  })
}
