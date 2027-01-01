import assert from 'node:assert/strict'
import { test } from 'node:test'
import { left, limit, ownPage, size, stage } from './downloads.ts'

test('sizes', () => {
  assert.deepEqual([0, 1500, 999_600, 3.14e6, 42e6, 999.6e6, 8.24e9, 1.52e12].map(size), ['0 KB', '2 KB', '1.0 MB', '3.1 MB', '42 MB', '1.0 GB', '8.2 GB', '1.5 TB'])
})
test('what a download is doing', () => {
  const words = (r: Parameters<typeof stage>[0]) => [stage(r).words, stage(r).percent]
  assert.deepEqual(words({ state: 'working' }), ['Looking for it', null])
  assert.deepEqual(words({ state: 'working', progress: 0 }), ['Getting it', 0])
  assert.deepEqual(words({ state: 'working', progress: 42 }), ['Getting it', 42])
  assert.deepEqual(words({ state: 'working', progress: 100 }), ['Adding it to your folder', null])
  assert.deepEqual(words({ state: 'waiting' }), ['Waiting', null])
  assert.deepEqual(words({ state: 'waiting', next: 5 }), ['Tries again soon', null])
})
test('what holds a download up', () => {
  assert.deepEqual(stage({ state: 'choose' }), { words: 'Waiting for a choice', tone: ' warn', percent: null })
  const at = (doing: string, progress?: number) => { const s = stage({ state: 'working', progress, going: { doing } }); return [s.words, s.tone, s.percent] }
  assert.deepEqual(at('finding'), ['Finding peers', '', null])
  assert.deepEqual(at('queued', 0), ['Waiting for its turn', '', 0])
  assert.deepEqual(at('checking', 20), ['Checking what it has', '', 20])
  assert.deepEqual(at('stalled', 42), ['Nothing is coming in', ' warn', 42])
  assert.deepEqual(at('stalled', 100), ['Adding it to your folder', ' ok', null])
  assert.deepEqual(at('paused', 42), ['Paused', '', 42])
  assert.deepEqual(at('other', 42), ['Getting it', ' ok', 42])
})
test('a speed limit', () => {
  assert.deepEqual(['', ' ', '500', '1'].map(limit), [null, null, 500_000, 1000])
  assert.deepEqual(['0', '-5', '1.5', 'fast', '1e12'].map(limit), [undefined, undefined, undefined, undefined, undefined])
})
test('the page of what downloads it', () => {
  assert.equal(ownPage('Transmission', 'localhost'), 'http://localhost:9091/transmission/web/')
  assert.deepEqual([ownPage('Transmission', '192.168.1.20'), ownPage('libtorrent', 'localhost'), ownPage(undefined, 'localhost')], ['', '', ''])
})
test('time left', () => {
  const at = (speed: number, progress = 50) => left({ state: 'working', progress, going: { size: 6e9, speed } })
  assert.deepEqual([at(1e6), at(5e6), at(1e8), at(1e3), at(0), at(1e6, 100)], ['50 min', '10 min', 'Under a minute', 'Over 2 days', '', ''])
  assert.equal(left({ state: 'working', progress: 0, going: { size: 6e9, speed: 1e6 } }), '1 h 40 min')
  assert.equal(left({ state: 'working', progress: 5 }), '')
})
