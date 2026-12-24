import { useCallback, useEffect, useRef } from 'react'

/** For what covers the whole page without an address of its own: the browser's Back closes it, rather than change the page
    under it. Gives what its own buttons call to close it, which takes that step back too. */
export function useBack(onDone: () => void) {
  const done = useRef(onDone)
  const added = useRef(false)
  useEffect(() => { done.current = onDone })
  useEffect(() => {
    if (!added.current) {
      added.current = true
      history.pushState(history.state, '')
      scrollTo(0, 0)
    }
    const back = () => { added.current = false; done.current() }
    addEventListener('popstate', back)
    return () => removeEventListener('popstate', back)
  }, [])
  return useCallback(() => {
    if (added.current) { added.current = false; history.back() }
    done.current()
  }, [])
}
