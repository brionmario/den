// What is kept in this browser, and what the catalog says each file name is.
import { useCallback, useEffect, useRef, useState } from 'react'
import { look, nameKey, nameOf, type Found, type Item } from './folder'

export function load<T>(key: string, empty: T): T {
  try { return (JSON.parse(localStorage.getItem(key) ?? 'null') as T) ?? empty } catch { return empty }
}
export function store(key: string, value: unknown) {
  try { localStorage.setItem(key, JSON.stringify(value)) } catch { /* Private browsing: kept until the page closes. */ }
}

/** Posters and names from the catalog, a few at a time; each name once. The second value asks
    again about the names that had no match. */
export function useFound(items: Item[] | null): [Found, () => void] {
  const [found, setFound] = useState<Found>({})
  const [round, setRound] = useState(0)
  const looking = useRef(new Set<string>())
  // Read after the first draw, which has to match the file the server sent.
  useEffect(() => setFound(load('found', {})), [])
  useEffect(() => {
    const names = new Map((items ?? []).map((i) => { const n = nameOf(i); return [nameKey(n), n] as const }))
    const kept = load<Found>('found', {})
    const waiting = [...names].filter(([k]) => !(k in kept) && !looking.current.has(k))
    if (!waiting.length) return
    waiting.forEach(([k]) => looking.current.add(k))
    const worker = async () => {
      for (let next = waiting.shift(); next; next = waiting.shift()) {
        const [k, name] = next
        try {
          const title = await look(name)
          setFound((old) => { const all = { ...old, [k]: title }; store('found', all); return all })
        } catch { looking.current.delete(k) /* Offline: asked again next time. */ }
      }
    }
    void Promise.all([worker(), worker(), worker(), worker()])
  }, [items, round])
  const again = useCallback(() => {
    const kept = Object.fromEntries(Object.entries(load<Found>('found', {})).filter(([, t]) => t))
    store('found', kept)
    setFound(kept)
    looking.current.clear()
    setRound((n) => n + 1)
  }, [])
  return [found, again]
}
