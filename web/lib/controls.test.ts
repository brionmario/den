import test from 'node:test'
import assert from 'node:assert'
import { clock, pressed, speedLabel, step } from './controls.ts'

test('writes a time as a clock', () => {
  assert.deepEqual([0, 5.9, 65, 3600, 10355].map(clock), ['0:00', '0:05', '1:05', '1:00:00', '2:52:35'])
  assert.deepEqual([NaN, Infinity, -3].map(clock), ['0:00', '0:00', '0:00'])
})
test('Back and Forward stay inside the video', () => {
  assert.deepEqual([step(4, 100, -10), step(50, 100, 10), step(95, 100, 10)], [0, 60, 100])
  assert.equal(step(5, NaN, 10), 5)
})
test('names a speed as the apps do', () => assert.deepEqual([1, 0.5, 1.25, 2].map(speedLabel), ['Normal', '0.5×', '1.25×', '2×']))
test('a key works the player unless what has the keyboard needs it', () => {
  assert.deepEqual([' ', 'K', 'ArrowLeft', 'l', 'f', 'x'].map((k) => pressed(k, 'other')), ['play', 'play', 'back', 'forward', 'full', null])
  assert.equal(pressed(' ', 'button'), null)
  assert.equal(pressed('ArrowRight', 'button'), 'forward')
  assert.equal(pressed('ArrowUp', 'volume'), null)
  assert.equal(pressed('m', 'volume'), 'mute')
})
