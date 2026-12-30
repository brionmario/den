import assert from 'node:assert/strict'
import { test } from 'node:test'
import { accessOf } from './access.ts'

const row = (id: string, files: string[], asked: string[], access: string[] | null) => ({ id, name: id, files, asked, access, by: [], shared: !access })
const titles = [row('tt1', ['a'], ['brion'], null), row('tt2', ['b', 'c'], ['brion'], ['sam', 'ana']), row('in:x', ['d'], [], ['ana', 'sam']), row('in:y', ['e'], [], ['brion'])]

test('who asked for a title and who sees it', () => {
  assert.deepEqual(accessOf(['a'], titles), { asked: ['brion'], access: null, mixed: false })
  assert.deepEqual(accessOf(['b', 'c'], titles), { asked: ['brion'], access: ['sam', 'ana'], mixed: false })
})

test('a file the computer has nothing on is for everyone', () => {
  assert.deepEqual(accessOf(['z'], titles), { asked: [], access: null, mixed: false })
})

test('a title whose files are for different people says so', () => {
  assert.equal(accessOf(['b', 'd'], titles).mixed, false)  // The same people, in another order.
  assert.deepEqual(accessOf(['d', 'e'], titles), { asked: [], access: ['ana', 'sam', 'brion'], mixed: true })
  assert.deepEqual(accessOf(['e', 'z'], titles), { asked: [], access: ['brion'], mixed: true })
})
