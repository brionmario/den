import test from 'node:test'
import assert from 'node:assert'
import { beside, inside, language, pick } from './subtitles.ts'

test('reads a language however it is written', () => {
  assert.deepEqual(['eng', 'fre', 'ger', 'pt-BR', 'pt_BR', 'und', '', '1080p!'].map(language), ['en', 'fr', 'de', 'pt', 'pt', 'und', 'und', 'und'])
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
