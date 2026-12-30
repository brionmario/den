import assert from 'node:assert/strict'
import { test } from 'node:test'
import { bySource } from './sources.ts'

const one = (key: string, source?: string) => ({ key, ...(source ? { source } : {}) })
const seen = (...choices: { key: string; source?: string }[]) => bySource(choices).map((s) => [s.name, s.choices.map((c) => c.key).join('')])

test('choices are in sections by where they come from, first seen first', () => {
  assert.deepEqual(seen(one('a', 'Wikimedia Commons'), one('b', 'Internet Archive'), one('c', 'Wikimedia Commons')), [['Wikimedia Commons', 'ac'], ['Internet Archive', 'b']])
})

test('without a source it is one plain list', () => {
  assert.deepEqual(seen(one('a'), one('b')), [['', 'ab']])
})

test('those without a source go last', () => {
  assert.deepEqual(seen(one('a'), one('b', 'Internet Archive'), one('c')), [['Internet Archive', 'b'], ['Other', 'ac']])
})
