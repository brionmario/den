import assert from 'node:assert/strict'
import { test } from 'node:test'
import { byKind, kindOf } from './devices.ts'

const device = (name: string, app: string, last = 0, watching = false) => ({ name, app, last, watching })

test('the kind of a device', () => {
  const kinds = (rows: [string, string][]) => rows.map(([name, app]) => kindOf({ name, app }))
  assert.deepEqual(kinds([['iPhone', 'Browser'], ['iPad', 'Browser'], ['Android device', 'Browser'], ['Mac', 'Browser'], ['Windows computer', 'Browser'], ['Linux computer', 'Browser'], ['Browser', 'Browser']]),
    ['iphone', 'ipad', 'phone', 'mac', 'windows', 'computer', 'other'])
  assert.deepEqual(kinds([['Living room', 'Den for TV'], ['iPhone', 'Den'], ["Sam's iPad", 'Den'], ['Pixel 9', 'Den'], ['Paired earlier', '']]), ['tv', 'iphone', 'ipad', 'phone', 'other'])
})
test('devices by kind', () => {
  assert.deepEqual(byKind([]), [])
  const groups = byKind([device('Mac', 'Browser', 5), device('Bedroom', 'Den for TV', 9), device('Mac', 'Browser', 7), device('Kitchen', 'Den for TV', 1, true), device('Attic', 'Den for TV', 2)])
  assert.deepEqual(groups.map((g) => [g.kind, g.title, g.names]), [['tv', '3 TVs', 'Kitchen, Bedroom, …'], ['mac', '2 Macs', '']])
  assert.deepEqual(groups[1].devices.map((d) => d.last), [7, 5])
  assert.equal(byKind([device('iPhone', 'Den')])[0].title, '1 iPhone')
})
