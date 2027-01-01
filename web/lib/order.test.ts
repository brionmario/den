import assert from 'node:assert/strict'
import { test } from 'node:test'
import { inOrder, NEWEST, press } from './order.ts'

const rows = [
  { name: 'Charade', added: 20, asked: 'Sam', access: 'Everyone' },
  { name: 'Alien', added: 10, asked: '', access: 'Sam' },
  { name: 'Brazil', added: 30, asked: 'Ana', access: 'Everyone' },
]
const names = (...order: Parameters<typeof inOrder>[1][]) => order.map((o) => inOrder(rows, o).map((r) => r.name[0]).join(''))

test('the newest is first, until another order is chosen', () => {
  assert.deepEqual(names(NEWEST, { by: 'added', down: false }, { by: 'name', down: false }, { by: 'name', down: true }), ['BCA', 'ACB', 'ABC', 'CBA'])
})

test('nobody is last either way, and the same go by name', () => {
  assert.deepEqual(names({ by: 'asked', down: false }, { by: 'asked', down: true }), ['BCA', 'CBA'])
  assert.deepEqual(names({ by: 'access', down: false }, { by: 'access', down: true }), ['BCA', 'ABC'])
})

test('pressing a column', () => {
  assert.deepEqual(press(NEWEST, 'added'), { by: 'added', down: false })
  assert.deepEqual(press(NEWEST, 'name'), { by: 'name', down: false })
  assert.deepEqual(press({ by: 'name', down: false }, 'added'), NEWEST)
})
