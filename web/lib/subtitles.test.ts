import test from 'node:test'
import assert from 'node:assert'
import { beside, fullName, heardIn, inside, language, move, pick, shift, sounds, timing } from './subtitles.ts'

test('reads a language however it is written', () => {
  assert.deepEqual(['eng', 'fre', 'ger', 'pt-BR', 'pt_BR', 'und', '', '1080p!'].map(language), ['en', 'fr', 'de', 'pt', 'pt', 'und', 'und', 'und'])
})

test('says which kind of a language it is', () => {
  assert.deepEqual(['pt-BR', 'es-419', 'zh-Hant', 'en_US', 'en-GB', 'fre', 'und', ''].map(fullName),
    ['Portuguese (Brazil)', 'Spanish (Latin America)', 'Chinese (Traditional)', 'English (US)', 'English (UK)', 'French', '', ''])
  assert.deepEqual([beside('x', 'pt-BR').label, beside('x', 'pt-BR').lang], ['Portuguese (Brazil)', 'pt'])
  const [a, b] = inside('/file/1', { convert: true, subtitles: ['Portuguese (Brazil)', 'English SDH'].map((title, i) => ({ track: i, lang: ['por', 'eng'][i], title, forced: false, sdh: i === 1 })) })
  assert.deepEqual([a.label, b.label], ['Portuguese (Brazil)', 'English SDH'])
})

test('reads the name of a file beside the video', () => {
  const read = (tag: string) => { const { lang, label, forced, sdh } = beside('x', tag); return [lang, label, forced, sdh] }
  assert.deepEqual(read('en'), ['en', 'English', false, false])
  assert.deepEqual(read('forced.eng'), ['en', 'English · Forced', true, false])
  assert.deepEqual(read('en.sdh'), ['en', 'English · SDH', false, true])
  assert.deepEqual(read(''), ['und', 'Subtitles', false, false])
})

test('lists those in the video', () => {
  const [a, b] = inside('/file/1', { convert: true, subtitles: [
    { track: 2, lang: 'eng', title: 'English', forced: false, sdh: false }, { track: 3, lang: '', title: 'Signs', forced: true, sdh: false }] })
  assert.deepEqual([a.src, a.lang, a.label], ['/file/1/play/2.vtt', 'en', 'English'])
  assert.deepEqual([b.lang, b.label], ['und', 'Signs · Forced'])
  assert.deepEqual(inside('/file/1', { convert: false }), [])
})

test('names each sound in the video, and finds the language chosen before', () => {
  const said = (...all: [string, string, number][]) => sounds({ convert: true, sounds: all.map(([lang, title, channels], i) => ({ track: i + 1, lang, title, channels, default: i === 0 })) })
  assert.deepEqual(said(['eng', 'English', 6], ['eng', 'Commentary', 2], ['jpn', '', 2], ['', '', 2]).map((s) => s.label), ['English', 'English · Commentary', 'Japanese', 'Audio 4'])
  assert.deepEqual(said(['eng', '', 6], ['eng', '', 2], ['eng', '', 2]).map((s) => s.label), ['English · 5.1', 'English · Stereo · 2', 'English · Stereo · 3'])
  assert.deepEqual([sounds({ convert: false }), sounds({ convert: true })], [[], []])
  const all = said(['jpn', '', 2], ['eng', '', 2], ['jpn', 'Commentary', 2], ['', '', 2])
  assert.deepEqual(['en', 'ja', 'fr', 'und', null].map((last) => heardIn(all, last)?.track), [2, 1, undefined, undefined, undefined])
})

test('turns on those in the viewer\'s language', () => {
  const all = ['en.forced', 'en.sdh', 'en', 'fr', ''].map((tag) => beside(tag, tag))
  const on = (languages: string[], last: string | null = null, from = all) => pick(from, languages, last)?.src ?? null
  assert.equal(on(['en-US', 'fr']), 'en')
  assert.equal(on(['de', 'fr-CA']), 'fr')
  assert.equal(on(['de']), null)
  assert.equal(on(['en'], 'fr'), 'fr')
  assert.equal(on(['en'], 'off'), null)
  assert.equal(on(['en'], 'und'), '')
  assert.equal(on(['en'], null, [beside('', '')]), null)
})

test('moves subtitles by a quarter of a second, up to 30', () => {
  assert.deepEqual([move(0, 1), move(0, -1), move(move(0, 7), -7), move(30_000, 1), move(-29_900, -1)], [250, -250, 0, 30_000, -30_000])
  assert.deepEqual([0, 250, -500, 10_000, -1_250].map(timing), ['On time', '0.25 s later', '0.5 s earlier', '10 s later', '1.25 s earlier'])
})

test('moves each line from its own time', () => {
  const lines = [{ startTime: 1, endTime: 3 }, { startTime: 10, endTime: 12 }], own = new WeakMap<object, [number, number]>()
  const at = () => lines.map((l) => [l.startTime, l.endTime])
  shift(lines, own, 1500)
  assert.deepEqual(at(), [[2.5, 4.5], [11.5, 13.5]])
  shift(lines, own, -2000)
  assert.deepEqual(at(), [[0, 1], [8, 10]])
  shift(lines, own, 0)
  assert.deepEqual(at(), [[1, 3], [10, 12]])
})
