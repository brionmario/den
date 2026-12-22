'use client'
import Link from 'next/link'
import { useDen } from '@/lib/den'
import { GUEST, useProfiles } from '@/lib/profiles'
import { ContinueShelf, Poster } from './Posters'

export function MyDen() {
  const { status, mine, watchlist, asked, refresh } = useDen()
  const { current } = useProfiles()
  const grid = (items: typeof watchlist) => <div className="grid">{items.map((t) => <Poster key={t.id} title={t} />)}</div>
  return (
    <main className="page">
      <h1>{!current || current.name === GUEST ? 'My Den' : `${current.name}\u2019s Den`}</h1>
      <div className="shelves">
        <ContinueShelf />
        <section><h2>Your folder</h2>
          {mine.length ? grid(mine) : status === 'loading' ? <p className="muted">Reading your folder…</p> : (
            <div className="empty"><p>No videos yet. Add some to the folder on your computer, then look again.</p><button className="quiet" onClick={() => void refresh()}>Look again</button></div>
          )}
        </section>
        <section><h2>Watchlist</h2>
          {watchlist.length ? grid(watchlist) : <div className="empty"><p>Titles you save for later are kept here.</p><Link className="button quiet" href="/">Find something</Link></div>}
        </section>
        {asked.length > 0 && <section><h2>Asked for</h2>{grid(asked)}</section>}
      </div>
    </main>
  )
}
