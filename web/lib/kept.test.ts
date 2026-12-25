// Two devices and the computer between them. The same cases as KeptTests.swift and KeptTest.kt. Run: npm test
import test from 'node:test'
import assert from 'node:assert'
import { changes, complete, EMPTY, follow, history, played, type Kept, type Kind } from './kept.ts'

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
  let a: Kept = follow(played(EMPTY, spot('tt1', 100, 10)), [], [], '1', 20)
  const pushed = changes(a, 20)
  assert.deepStrictEqual(pushed.map((r) => r.key), ['place:tt1', 'seen:tt1'])
  a = follow(a, pushed, [], '2', 20)
  a = follow(a, [], [{ key: 'seen:tt1', at: 30, value: null }], '3', 30)
  assert.equal(a.spots.tt1.at, 100)
  assert.deepStrictEqual(a.seen, {})
  assert.deepStrictEqual(changes(a, 40), [])
  assert.deepStrictEqual(changes(played(a, spot('tt1', 200, 50)), 51).map((r) => [r.key, r.at]), [['place:tt1', 50], ['seen:tt1', 50]])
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
test('a history cleared here goes everywhere, and what is marked as watched is never in it', () => {
  const sync = computer()
  let a = played(played(EMPTY, spot('tt1', 100, 10)), spot('tt2', 90, 20)), b = EMPTY
  a = sync(a, 30); b = sync(b, 31)
  assert.deepStrictEqual(history(b.seen).map((t) => t.id), ['tt2', 'tt1'])
  b = sync({ ...b, seen: {}, spots: { ...b.spots, tt3: spot('tt3', 0, 32, true) } }, 32)
  a = sync(a, 33)
  assert.deepStrictEqual([a.seen, a.spots.tt1.at, a.spots.tt3.done], [{}, 100, true])
  assert.deepStrictEqual([changes(a, 40), changes(b, 40)], [[], []])
})
test('a title that is not looked up yet stays in the history', () => {
  const sync = computer()
  const k = sync(played(EMPTY, { ...spot('movie|holiday|', 100, 10) }), 20)
  assert.deepStrictEqual(changes(k, 30, () => false), [])
})
test('a browser from before it had a history gets it from the computer, and takes nothing away', () => {
  const sync = computer()
  const app = sync(played(played(EMPTY, spot('tt1', 100, 10)), spot('tt2', 900, 20)), 30)
  const { seen: _, ...old } = { ...app, spots: { ...app.spots, tt3: spot('tt3', 500, 40) } }
  let k = complete(old)
  assert.deepStrictEqual(changes(k, 50).map((r) => [r.key, !!r.value]), [['place:tt3', true], ['seen:tt3', true]])
  k = sync(k, 50)
  assert.deepStrictEqual(history(k.seen).map((t) => t.id), ['tt3', 'tt2', 'tt1'])
  assert.deepStrictEqual(changes(k, 60), [])
})

test('parts of a show asked for are records of their own', () => {
  const show = { id: 'tt5', kind: 'series' as const, name: 'Show' }
  const a: Kept = { ...EMPTY, asked: [{ ...show, as: '' }, { ...show, as: '', season: 4, had: 2 }, { ...show, as: '', season: 4, episode: 1 }], news: [{ title: show, season: 3, at: 5, seen: false }] }
  const sent = changes(a, 10)
  assert.deepStrictEqual(sent.map((r) => r.key), ['asked:tt5', 'asked:tt5:4', 'asked:tt5:4:1', 'news:tt5:3'])
  const b = follow(EMPTY, [], JSON.parse(JSON.stringify(sent)), 'x', 11)
  assert.deepStrictEqual(b.asked.map((t) => [t.id, t.season, t.episode, t.had]), [['tt5', undefined, undefined, undefined], ['tt5', 4, undefined, 2], ['tt5', 4, 1, undefined]])
  assert.deepStrictEqual(b.news.map((n) => [n.title.id, n.season]), [['tt5', 3]])
  assert.deepStrictEqual(changes(b, 12), [])
})
