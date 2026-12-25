import test from 'node:test'
import assert from 'node:assert'
import { activeAt, asMode, END_MARGIN, read, times, usable, type Segment } from './skip.ts'

const MIN = 60, length = 45 * MIN
const intro: Segment = { part: 'intro', start: 60, end: 110 }
const credits: Segment = { part: 'credits', start: 43 * MIN, end: 45 * MIN }

test('reads what IntroDB sends', () => {
  assert.deepEqual(read({ intro: { start_ms: 2500, end_ms: 58000 }, recap: null, outro: { start_ms: 2580000, end_ms: 2700000 } }),
    [{ part: 'intro', start: 2.5, end: 58 }, { part: 'credits', start: 2580, end: 2700 }])
  assert.deepEqual(read({ intro: { start_ms: 5000, end_ms: 1000 }, recap: { start_ms: '0', end_ms: '9' }, outro: { start_ms: -1, end_ms: 10 } }), [])
  assert.deepEqual([read(null), read([])], [[], []])
})

test('keeps only times that fit the file', () => {
  assert.deepEqual(usable([credits, intro], length), [intro, credits])
  assert.deepEqual(usable([
    { part: 'intro', start: 50 * MIN, end: 51 * MIN }, { part: 'intro', start: 30 * MIN, end: 31 * MIN }, { part: 'recap', start: 0, end: 2 },
    { part: 'credits', start: 20 * MIN, end: 45 * MIN }, { part: 'credits', start: 25 * MIN, end: 45 * MIN }], length), [])
  assert.deepEqual([usable([intro], 0), usable([intro], NaN), usable([intro], Infinity)], [[], [], []])
  assert.deepEqual(usable([{ part: 'credits', start: 44 * MIN, end: 47 * MIN }], length), [{ part: 'credits', start: 44 * MIN, end: length }])
})

test('offers to skip during a part, but not in its last moment', () => {
  const all = [intro, credits]
  assert.deepEqual([59.9, 60, 110 - END_MARGIN - 0.1, 110 - END_MARGIN, 20 * MIN, 43 * MIN, length].map((at) => activeAt(all, at)?.part),
    [undefined, 'intro', 'intro', undefined, undefined, 'credits', 'credits'])
  assert.equal(activeAt([{ part: 'intro', start: 0, end: 30 }], 0)?.part, 'intro')
})

test('shows a button until something else is chosen', () => {
  assert.deepEqual([null, 'Auto', 3, 'auto', 'off'].map(asMode), ['button', 'button', 'button', 'auto', 'off'])
})

test('asks once, for what has an IMDb ID, and again after a failure', async (t) => {
  const asked: string[] = []
  let status = 500
  t.mock.method(globalThis, 'fetch', async (path: string) => { asked.push(path); return new Response('{"intro":{"start_ms":1000,"end_ms":9000}}', { status }) })
  const found = [{ part: 'intro', start: 1, end: 9 }]
  assert.deepEqual(await times('movie|a film|2010', {}), [])
  assert.deepEqual(asked, [])
  assert.deepEqual(await times('tt1', { season: 1, episode: 2 }), [])
  status = 200
  assert.deepEqual(await times('tt1', { season: 1, episode: 2 }), found)
  assert.deepEqual(await times('tt1', { season: 1, episode: 2 }), found)
  assert.deepEqual(asked, Array(2).fill('/via/introdb/segments?imdb_id=tt1&season=1&episode=2'))
  status = 404
  assert.deepEqual(await times('tt2', {}), [])
  assert.deepEqual(await times('tt2', {}), [])
  assert.deepEqual(asked.slice(2), ['/via/introdb/segments?imdb_id=tt2&is_movie=true'])
})
