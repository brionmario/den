// The same cases as FolderNameTests.swift, FolderNameTest.kt and server/web/names.test.js. Run: npm test
import test from 'node:test'
import assert from 'node:assert'
import { parse, pick, key } from './names.ts'

const brief = (p: string) => { const n = parse(p); return [n.title, n.year, n.season, n.episode] }

test('movies', () => {
  for (const [path, title, year] of [
    ['Tears of Steel (2012).mov', 'Tears of Steel', 2012], ['Blade.Runner.2049.2017.1080p.BluRay.x264.mkv', 'Blade Runner 2049', 2017],
    ['2012 (2009).mkv', '2012', 2009], ['1917.2019.2160p.mkv', '1917', 2019], ['Heat (1995)/heat-disc1.mkv', 'Heat', 1995],
    ['Mr. Nobody (2009).mkv', 'Mr. Nobody', 2009], ['Some.Film.1080p.WEB-DL.mkv', 'Some Film', null], ['Holiday video.mp4', 'Holiday video', null], ['1984.mkv', '1984', null]
  ] as [string, string, number | null][]) assert.deepStrictEqual(brief(path), [title, year, undefined, undefined])
})
test('episodes', () => {
  for (const [path, ...want] of [
    ['The.Wire.S01E02.720p.mkv', 'The Wire', null, 1, 2], ['The Wire/Season 1/S01E02 - The Detail.mkv', 'The Wire', null, 1, 2],
    ['Fargo (2014)/Season 02/02 - Before the Law.mkv', 'Fargo', 2014, 2, 2], ['Show/Specials/Episode 3.mkv', 'Show', null, 0, 3],
    ['Show 3x04.avi', 'Show', null, 3, 4], ['Doctor Who (2005) - s10e12.mkv', 'Doctor Who', 2005, 10, 12]
  ] as [string, ...unknown[]][]) assert.deepStrictEqual(brief(path), want)
})
test('an IMDb ID is kept', () => assert.strictEqual(parse('Dune {imdb-tt1160419}/Dune.mkv').imdb, 'tt1160419'))
test('picks only what is certain', () => {
  const dunes = [{ id: '1', name: 'Dune', year: '1984' }, { id: '2', name: 'Dune', year: '2021' }]
  assert.strictEqual(pick({ title: 'Dune', year: 2021 }, dunes)?.id, '2')
  assert.strictEqual(pick({ title: 'dune', year: 2020 }, dunes)?.id, '2')
  assert.strictEqual(pick({ title: 'Dune', year: null }, dunes), null)
  assert.strictEqual(key('Amélie & Friend\'s'), key('amelie and friends'))
})
