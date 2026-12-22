'use client'
import { useMemo } from 'react'
import { browse, useLoaded, type Title } from '@/lib/catalog'
import { useDen } from '@/lib/den'
import { same } from '@/lib/folder'
import { Hero } from './Hero'
import { CatalogShelf, ContinueShelf, TitleShelf } from './Posters'

export function Home() {
  const { mine, watchlist } = useDen()
  const { data: popular, failed } = useLoaded('home', async () => {
    const [movies, shows] = await Promise.all([browse('movie'), browse('series')])
    // One of each in turn.
    return [0, 1, 2].flatMap((i) => [movies[i], shows[i]]).filter((t): t is Title => !!t?.background)
  })
  // The newest in the folder, then what is popular.
  const featured = useMemo(() => {
    const own: Title[] = mine.filter((t) => t.background).slice(0, 2)
    return [...own, ...(popular ?? []).filter((p) => !own.some((o) => same(o, p)))].slice(0, 6)
  }, [mine, popular])
  return (
    <main>
      {(featured.length > 0 || !failed) && <Hero items={featured} />}
      <div className={featured.length || !failed ? 'shelves over' : 'shelves'}>
        <ContinueShelf />
        <TitleShelf title="Recently added to your folder" items={mine.slice(0, 20)} />
        <TitleShelf title="Watchlist" items={watchlist} />
        <CatalogShelf title="Top 10 shows" kind="series" ranked />
        <CatalogShelf title="Top 10 movies" kind="movie" ranked />
        <CatalogShelf title="Featured movies" kind="movie" from="imdbRating" />
        <CatalogShelf title="Featured shows" kind="series" from="imdbRating" />
        <CatalogShelf title="Comedy movies" kind="movie" genre="Comedy" />
        <CatalogShelf title="Crime shows" kind="series" genre="Crime" />
        <p className="credit">Titles and posters from Cinemeta</p>
      </div>
    </main>
  )
}
