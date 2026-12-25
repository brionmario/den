import assert from 'node:assert/strict'
import { test } from 'node:test'
import type { Mine } from './folder.ts'
import { askedFor, covers, isHere, lostOf, partsOf, wantKey, wantName } from './wanted.ts'

const own = (...at: [number, number][]) => ({ id: 'tt1', kind: 'series', name: 'Show', added: 0, files: at.map(([season, episode]) => ({ season, episode })) }) as unknown as Mine
const show = { id: 'tt1', kind: 'series' as const, name: 'Show' }

test('what the computer calls each part', () => {
  assert.deepEqual([{}, { season: 4 }, { season: 4, episode: 2 }, { season: 0 }].map((p) => wantKey('tt1', p)), ['tt1', 'tt1:4', 'tt1:4:2', 'tt1:0'])
  assert.deepEqual([{}, { season: 4 }, { season: 4, episode: 2 }, { season: 0 }].map((p) => wantName('Show', p)), ['Show', 'Show: Season 4', 'Show: Season 4, episode 2', 'Show: Specials'])
  assert.deepEqual(partsOf({ season: 4, episode: 2 }), [{ season: 4, episode: 2 }, { season: 4 }, {}])
  assert.deepEqual(partsOf({})[0], { season: 1, episode: 1 })
})

test('the smallest request that brings an episode', () => {
  const all = [{}, { season: 4 }, { season: 4, episode: 2 }]
  assert.deepEqual(askedFor(all, { season: 4, episode: 2 }), { season: 4, episode: 2 })
  assert.deepEqual(askedFor(all, { season: 4, episode: 3 }), { season: 4 })
  assert.deepEqual(askedFor(all, { season: 1, episode: 1 }), {})
  assert.equal(askedFor(all.slice(1), { season: 1, episode: 1 }), undefined)
  // Play on the show itself: only a request for all of it is the one to follow.
  assert.deepEqual(askedFor(all, {}), {})
  assert.equal(askedFor(all.slice(1), {}), undefined)
  assert.equal(covers({ season: 4, episode: 2 }, { season: 4 }), false)
})

test('what was taken off the list is lost at the second look', () => {
  const first = lostOf(['tt1', 'tt2:4'], ['tt1'], new Set())
  assert.deepEqual([first.lost, [...first.gone]], [[], ['tt2:4']])
  assert.deepEqual(lostOf(['tt1', 'tt2:4'], ['tt1'], first.gone).lost, ['tt2:4'])
  assert.deepEqual(lostOf(['tt1', 'tt2:4'], ['tt1', 'tt2:4'], first.gone), { lost: [], gone: new Set() })
})

test('a request for more of a show stays on the admin page until it is done', () => {
  const asked = { ...show, had: Infinity }
  assert.equal(isHere({ ...asked, season: 4 }, own([4, 1]), 'working'), false)
  assert.equal(isHere({ ...asked, season: 4 }, own([4, 1], [4, 2]), 'missing'), false)
  assert.equal(isHere({ ...asked, season: 4 }, own([4, 1]), 'done'), true)
  assert.equal(isHere({ ...asked, season: 4, episode: 2 }, own([4, 1]), 'waiting'), false)
})

test('when what was asked for is here', () => {
  assert.equal(isHere({ ...show, kind: 'movie' }, own(), undefined), true)
  assert.equal(isHere({ ...show, season: 4, episode: 1 }, own([4, 2]), 'done'), false)
  assert.equal(isHere({ ...show, season: 4, episode: 1 }, own([4, 1]), 'working'), true)
  assert.equal(isHere({ ...show, season: 4 }, own([1, 1]), 'done'), false)
  assert.equal(isHere({ ...show, season: 4 }, own([4, 1]), 'working'), false)
  assert.equal(isHere({ ...show, season: 4, had: 1 }, own([4, 1]), 'missing'), false)
  assert.equal(isHere({ ...show, season: 4, had: 1 }, own([4, 1], [4, 2]), 'missing'), true)  // Added by hand.
  assert.equal(isHere({ ...show, had: 1 }, own([4, 1]), 'done'), true)
  assert.equal(isHere(show, own([4, 1]), undefined), true)
})
