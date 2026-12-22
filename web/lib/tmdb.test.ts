// What TMDB sends, as titles. Run: npm test
import test from 'node:test'
import assert from 'node:assert'
import { detail, episodes, numberOf, search, title } from './tmdb.ts'

test('IDs', () => {
  assert.equal(numberOf('movie', 'tmdb:movie:12'), 12)
  for (const [kind, id] of [['series', 'tmdb:movie:12'], ['movie', 'tt0133093'], ['movie', 'tmdb:movie:1/../2']] as const) assert.equal(numberOf(kind, id), null)
  assert.equal(title({ id: 12, title: 'A' }, 'movie')?.id, 'tmdb:movie:12')
  assert.equal(title({ id: 12, name: 'A', external_ids: { imdb_id: 'tt0133093' } }, 'series')?.id, 'tt0133093')
  assert.equal(title({ id: 0, title: 'A' }, 'movie'), null)
})
test('only pictures from TMDB', () => {
  assert.equal(title({ id: 1, title: 'A', poster_path: '/a.jpg' }, 'movie')?.poster, 'https://image.tmdb.org/t/p/w500/a.jpg')
  for (const bad of ['/../a.jpg', '//elsewhere/a.jpg', 'a.jpg', 5]) assert.equal(title({ id: 1, title: 'A', poster_path: bad }, 'movie')?.poster, undefined)
})
test('calls go to the computer with the pass in a header, and a show gets every season', async () => {
  const seen: { url: string; pass: string }[] = []
  globalThis.fetch = (async (url: string, o: { headers: Record<string, string> }) => {
    seen.push({ url, pass: o.headers['X-Den-Open'] })
    const u = new URL(url, 'http://x'), more = u.searchParams.get('append_to_response') ?? ''
    const body: Record<string, unknown> = { id: 5, name: 'Show', results: [{ id: 5, title: 'Film', name: 'Show' }], seasons: Array.from({ length: 23 }, (_, n) => ({ season_number: n })) }
    for (const s of more.split(',').filter((p) => p.startsWith('season/'))) body[s] = { episodes: [{ season_number: Number(s.slice(7)), episode_number: 1 }] }
    return new Response(JSON.stringify(body))
  }) as unknown as typeof fetch
  assert.deepEqual((await search('secret', 'a&b')).map((t) => t.id), ['tmdb:movie:5', 'tmdb:tv:5'])
  assert.equal(await detail('secret', 'movie', 'tt0133093'), null)  // TMDB doesn't know it.
  assert.equal((await detail('secret', 'series', 'tmdb:tv:5'))?.episodes.length, 23)
  assert.ok(seen.every((s) => s.url.startsWith('/via/tmdb/') && s.pass === 'secret' && !s.url.includes('secret')))
  assert.ok(seen[0].url.includes('query=a%26b'))
  assert.deepEqual(episodes({}), [])
})
