// Two devices and the computer between them. The same cases as KeptTests.swift and KeptTest.kt. Run: npm test
import test from 'node:test'
import assert from 'node:assert'
import { changes, EMPTY, follow, type Kept, type Kind } from './kept.ts'

const film = (id: string, more = {}) => ({ id, kind: 'movie' as const, name: 'Film ' + id, ...more })
const spot = (id: string, at: number, when: number, done = false) => ({ title: film(id), at, of: 6000, done, when })

/** What den_kept.py does. */
function computer() {
  const all = new Map<string, Kind & { rev: number }>()
  let rev = 0
  return (k: Kept, now: number): Kept => {
    const pushed = JSON.parse(JSON.stringify(changes(k, now))) as Kind[], since = Number(k.cursor || 0), sent = new Set<string>(), refused = new Set<string>()
    for (const r of pushed) {
      const old = all.get(r.key)
      if (old && old.at >= r.at) { refused.add(r.key); continue }
      all.set(r.key, { ...r, rev: ++rev })
      sent.add(r.key)
    }
    return follow(k, pushed, [...all.values()].filter((r) => (r.rev > since && !sent.has(r.key)) || refused.has(r.key)), String(rev), now)
  }
}

test('two devices end up with the same, and then have nothing to say', () => {
  const sync = computer()
  let a: Kept = { ...EMPTY, watchlist: [{ ...film('tt1'), added: 5 }], spots: { tt1: spot('tt1', 100, 10), tt2: spot('tt2', 900, 30) }, searches: ['heat', 'dune'] }
  let b: Kept = { ...EMPTY, watchlist: [{ ...film('tt3'), added: 7 }], spots: { tt1: spot('tt1', 500, 20), tt2: spot('tt2', 50, 9) }, searches: ['alien'], asked: [{ ...film('tt9'), as: 'Sam' }] }
  for (let n = 100; n < 104; n++) { a = sync(a, n); b = sync(b, n) }
  for (const k of [a, b]) {
    assert.deepStrictEqual(k.watchlist.map((t) => t.id), ['tt3', 'tt1'])
    assert.deepStrictEqual([k.spots.tt1.at, k.spots.tt2.at], [500, 900])  // The latest place in each.
    assert.deepStrictEqual([...k.searches].sort(), ['alien', 'dune', 'heat'])
    assert.deepStrictEqual(k.asked.map((t) => [t.id, t.as]), [['tt9', 'Sam']])
    assert.deepStrictEqual(changes(k, 200), [])
  }
})
test('what is taken away goes everywhere, and can come back', () => {
  const sync = computer()
  let a: Kept = { ...EMPTY, watchlist: [{ ...film('tt1'), added: 5 }], asked: [film('tt9')], searches: ['heat'] }, b = EMPTY
  a = sync(a, 10); b = sync(b, 11)
  assert.equal(b.watchlist.length, 1)
  b = sync({ ...b, watchlist: [], asked: [], searches: [], news: [{ title: film('tt9'), at: 12, seen: false }] }, 12)
  a = sync(a, 13)
  assert.deepStrictEqual([a.watchlist, a.asked, a.searches, a.news.map((n) => n.title.id)], [[], [], [], ['tt9']])
  a = sync({ ...a, news: a.news.map((n) => ({ ...n, seen: true })), watchlist: [{ ...film('tt1'), added: 14 }] }, 14)
  b = sync(b, 15)
  assert.deepStrictEqual([b.watchlist.length, b.news[0].seen], [1, true])
  assert.deepStrictEqual([changes(a, 20), changes(b, 20)], [[], []])
})
test('a history cleared in an app leaves the places', () => {
  let a: Kept = follow({ ...EMPTY, spots: { tt1: spot('tt1', 100, 10) } }, [], [], '1', 20)
  const pushed = changes(a, 20)
  assert.deepStrictEqual(pushed.map((r) => r.key), ['place:tt1', 'seen:tt1'])
  a = follow(a, pushed, [], '2', 20)
  a = follow(a, [], [{ key: 'seen:tt1', at: 30, value: null }], '3', 30)
  assert.equal(a.spots.tt1.at, 100)
  assert.deepStrictEqual(changes(a, 40), [])
  assert.deepStrictEqual(changes({ ...a, spots: { tt1: spot('tt1', 200, 50) } }, 51).map((r) => [r.key, r.at]), [['place:tt1', 50], ['seen:tt1', 50]])
})
test('something changed while the computer answered stays, and goes next', () => {
  const k: Kept = { ...EMPTY, spots: { tt1: spot('tt1', 300, 50) } }
  const next = follow(k, [], [{ key: 'place:tt1', at: 40, value: { title: film('tt1'), ms: 1000, of: null, done: false } }], '1', 60)
  assert.equal(next.spots.tt1.at, 300)
  assert.ok(changes(next, 61).some((r) => r.key === 'place:tt1'))
})
test('names of titles only the folder knows, and ones not looked up yet', () => {
  const k: Kept = { ...EMPTY, spots: { 'movie|holiday|': { ...spot('movie|holiday|', 100, 10) } } }
  assert.deepStrictEqual(changes(k, 20, () => false), [])
  const [place] = changes(k, 20)
  assert.equal(place.key, 'place:folder|movie|holiday|')
  const other = follow(EMPTY, [], [place], '1', 20)
  assert.deepStrictEqual(Object.keys(other.spots), ['movie|holiday|'])
  assert.equal(other.spots['movie|holiday|'].title.id, 'movie|holiday|')
})
test('an episode marked in an app without its title', () => {
  const k = follow(EMPTY, [], [{ key: 'place:tt1:2:3', at: 5, value: { season: 2, episode: 3, ms: 0, of: null, done: true } }], '1', 20)
  assert.deepStrictEqual([k.spots['tt1:2:3'].title.id, k.spots['tt1:2:3'].done], ['tt1', true])
  assert.deepStrictEqual(changes(k, 30).filter((r) => r.key.startsWith('place')), [])
})
