import test from 'node:test'
import assert from 'node:assert'
import { converts } from './plays.ts'

const can = (type: string) => /avc1|mp4a|vp9|opus/.test(type)

test('converts only what the browser lacks', () => {
  assert.equal(converts('avi', { convert: true, video: 'h264', audio: 'aac' }, can), true)
  assert.equal(converts('mkv', { convert: true, video: 'h264', audio: 'aac' }, can), false)
  assert.equal(converts('mkv', { convert: true, video: 'h264', audio: null }, can), false)
  assert.equal(converts('mkv', { convert: true, video: 'hevc', audio: 'aac' }, can), true)
  assert.equal(converts('mkv', { convert: true, video: 'h264', audio: 'dts' }, can), true) // It would play in silence.
  assert.equal(converts('avi', { convert: false }, can), false)
})
