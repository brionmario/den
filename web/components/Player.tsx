'use client'
import { useCallback, useEffect, useRef, useState } from 'react'
import { useDen, type Playing } from '@/lib/den'
import { detail, useLoaded } from '@/lib/catalog'
import { after, episodes, label, partway, type Video } from '@/lib/folder'
import { pressed, step, STEP } from '@/lib/controls'
import { load, store } from '@/lib/found'
import { converts, USUAL, type About } from '@/lib/plays'
import { keyFor, useProfiles } from '@/lib/profiles'
import { activeAt, asMode, PARTS, times, usable, type Segment } from '@/lib/skip'
import { beside, heardIn, inside, pick, shift, sounds as soundsIn, type Sound, type Track } from '@/lib/subtitles'
import { Icon } from './icons'
import { full, leaveFull, PlayerBar, toggleFull, type Menu, type SafariVideo, type Season } from './PlayerBar'

const vtt = (text: string) => 'WEBVTT\n\n' + text.replace(/^\uFEFF/, '').replace(/\r\n?/g, '\n').replace(/(\d\d:\d\d:\d\d),(\d{3})/g, '$1.$2')

/** What is in a file, and whether the computer can convert it. */
const ask = (file: string): Promise<About> => fetch(`${file}/play/about`).then((r) => (r.ok ? r.json() : { convert: false })).catch(() => ({ convert: false }))

/** Seconds before the end that the next episode is offered, and how long its countdown is. */
const BEFORE_END = 30, COUNT = 10
/** How long the note about a part that was skipped by itself stays, in milliseconds. */
const NOTE = 6000
/** How long the controls stay over a video that plays, in milliseconds. */
const AWAKE = 3000
/** Whether the video is alone on the screen or in a small window, where nothing else of the page shows. */
const alone = (v: SafariVideo) => document.pictureInPictureElement === v || v.webkitDisplayingFullscreen === true || v.webkitPresentationMode === 'picture-in-picture'

/** A video over the page, with Den's own controls. */
export function Player({ playing: { title, video, fromStart, speed: carried } }: { playing: Playing }) {
  const { places, keep, setPlaying, refresh } = useDen()
  const { current } = useProfiles()
  const box = useRef<HTMLDivElement>(null)
  const view = useRef<HTMLVideoElement>(null)
  const start = useRef(fromStart ? null : partway(places[video.item.id]))
  const [problem, setProblem] = useState('')
  const [tracks, setTracks] = useState<Track[]>([])
  /** What this profile last chose: a language, or "off". */
  const choice = keyFor(current?.id ?? '', 'subtitles')
  const shown = useRef<string | null>(null)
  const [unread, setUnread] = useState(false)
  /** The subtitles showing, and how far they are moved. Each video starts on time, and so do other subtitles. */
  const [showing, setShowing] = useState<string | null>(null)
  const [moved, setMoved] = useState(0)
  const own = useRef(new WeakMap<object, [number, number]>())
  const next = after(title, video)
  const ext = video.item.path.split('.').pop()!.toLowerCase()
  const saved = useRef(0)
  const file = `/file/${video.item.id}`
  const speaks = keyFor(current?.id ?? '', 'audio')
  /** The language of the sound this profile last chose. */
  const [spoken] = useState(() => load<string | null>(speaks, null))
  /** The file as it is, or converted by the computer while it plays. Null until that is known. */
  const [how, setHow] = useState<'file' | 'converted' | null>(USUAL.includes(ext) && !spoken ? 'file' : null)
  /** Whether the browser plays the file itself: then it is converted only for another sound. */
  const asIs = useRef(true)
  const [sounds, setSounds] = useState<Sound[]>([])
  /** The sound it is converted with. Null is the one that plays by itself. */
  const [heard, setHeard] = useState<number | null>(null)
  const [unheard, setUnheard] = useState(false)

  /** The countdown to the next episode. Null until the end is near; false once it was sent away. */
  const [left, setLeft] = useState<number | null | false>(null)

  /** Where the intro, recap and credits are, and the one playing. */
  const [skipping] = useState(() => asMode(load(keyFor(current?.id ?? '', 'skip'), null)))
  const [segments, setSegments] = useState<Segment[]>([])
  const [active, setActive] = useState<Segment | null>(null)
  /** What was just skipped by itself: a note offers to watch it. Each is skipped so only once. */
  const [skipped, setSkipped] = useState<Segment | null>(null)
  const once = useRef(new Set<string>())

  /** The controls: over the video while it is paused, a menu is open, or something was just moved or pressed. */
  const [running, setRunning] = useState(false)
  const [waiting, setWaiting] = useState(true)
  const [awake, setAwake] = useState(true)
  const [menu, setMenu] = useState<Menu>(null)
  const [speed, setSpeed] = useState(carried ?? 1)
  const sleep = useRef<ReturnType<typeof setTimeout>>(undefined)
  const wake = useCallback(() => {
    setAwake(true)
    clearTimeout(sleep.current)
    sleep.current = setTimeout(() => setAwake(false), AWAKE)
  }, [])
  useEffect(() => () => clearTimeout(sleep.current), [])
  // Opening another source puts the speed back to the default one.
  useEffect(() => { const v = view.current!; v.defaultPlaybackRate = speed; v.playbackRate = speed }, [speed])

  const save = useCallback((done = false) => {
    const v = view.current
    if (!v?.currentTime || !Number.isFinite(v.duration)) return
    keep(title, video, { at: Math.floor(v.currentTime), of: Math.floor(v.duration), done: done || v.currentTime > v.duration * 0.92, when: Date.now() })
  }, [keep, title, video])
  const close = useCallback(() => { save(); leaveFull(); setPlaying(null) }, [save, setPlaying])
  const goOn = useCallback(() => {
    if (!next) leaveFull()
    setPlaying(next ? { title, video: next, fromStart: false, speed } : null)
  }, [next, setPlaying, title, speed])

  /** The show's episodes in the folder, under the names the catalog has. */
  const { data } = useLoaded(video.episode !== undefined && /^tt\d+$/.test(title.id) ? `detail|${title.id}` : null, () => detail('series', title.id))
  const goTo = (to: Video) => {
    setMenu(null)
    if (to.item.id === video.item.id) return
    save()
    setPlaying({ title, video: to, fromStart: false, speed })
  }
  const all = video.episode === undefined ? [] : episodes(title, video)
  const seasons: Season[] = all.flatMap(([, of]) => of).length < 2 ? [] : all.map(([season, of]) => ({
    name: season ? `Season ${season}` : 'Specials',
    episodes: of.map((e) => {
      const place = places[e.item.id], left = partway(place)
      return {
        id: e.item.id, playing: e.item.id === video.item.id, open: () => goTo(e),
        name: `${e.episode}. ${data?.episodes.find((x) => x.season === e.season && x.episode === e.episode)?.name ?? `Episode ${e.episode}`}`,
        note: place?.done ? 'Watched' : left ? `${Math.max(1, Math.round((left.of - left.at) / 60))} min left` : '',
      }
    }),
  }))

  useEffect(() => {
    const v = view.current!
    const before = document.activeElement as HTMLElement | null
    const leave = () => save()
    box.current?.focus()
    document.body.style.overflow = 'hidden'
    addEventListener('pagehide', leave)
    return () => {
      document.body.style.overflow = ''
      removeEventListener('pagehide', leave)
      v.pause()
      before?.focus?.()
    }
  }, [save])

  const toggle = () => {
    const v = view.current!
    if (v.paused) void v.play().catch(() => {}); else v.pause()
  }
  const seek = useCallback((to: number) => { view.current!.currentTime = to; wake() }, [wake])
  const seekBy = (by: number) => { const v = view.current!; if (Number.isFinite(v.duration)) seek(step(v.currentTime, v.duration, by)) }
  useEffect(() => {
    const keys = (e: KeyboardEvent) => {
      const v = view.current!
      if (e.ctrlKey || e.metaKey || e.altKey) return
      if (e.key === 'Escape') {
        if (menu) { box.current?.querySelector<HTMLElement>('.opens[aria-expanded=true]')?.focus(); setMenu(null) } else if (!full()) close()
        return
      }
      wake()
      if (problem) return
      const on = e.target as HTMLElement
      const action = pressed(e.key, on.closest?.('[data-volume]') ? 'volume' : on.closest?.('button, a') ? 'button' : 'other')
      if (!action) return
      e.preventDefault()
      if (e.repeat && (action === 'play' || action === 'mute' || action === 'full')) return
      const louder = (by: number) => { v.volume = Math.min(1, Math.max(0, Math.round((v.volume + by) * 20) / 20)); v.muted = false }
      if (action === 'play') toggle()
      else if (action === 'back') seekBy(-STEP)
      else if (action === 'forward') seekBy(STEP)
      else if (action === 'louder') louder(0.05)
      else if (action === 'quieter') louder(-0.05)
      else if (action === 'mute') v.muted = !v.muted
      else toggleFull(v)
    }
    addEventListener('keydown', keys)
    return () => removeEventListener('keydown', keys)
  })
  /** A mouse plays and pauses on the picture; a finger only shows or hides the controls. */
  const finger = useRef(false)
  /** The press that closed a menu does nothing else. */
  const closing = useRef(false)

  // It waits while the video is paused, or shows without the page: there the next one starts when this one ends.
  const counting = typeof left === 'number'
  useEffect(() => {
    if (!counting) return
    const timer = setInterval(() => {
      const v = view.current
      if (v && !v.paused && !alone(v)) setLeft((n) => (typeof n === 'number' ? Math.max(0, n - 1) : n))
    }, 1000)
    return () => clearInterval(timer)
  }, [counting])
  // The card comes with the credits, which can be long before the end: what is left of it counts as watched.
  const onward = useCallback(() => { save(true); goOn() }, [save, goOn])
  useEffect(() => { if (left === 0) onward() }, [left, onward])
  const near = (v: HTMLVideoElement) => {
    if (!next || !Number.isFinite(v.duration) || v.duration <= BEFORE_END * 4) return
    const credits = usable(segments, v.duration).find((s) => s.part === 'credits')
    const soon = credits ? v.currentTime >= credits.start : v.duration - v.currentTime <= BEFORE_END
    if (soon && left === null) setLeft(COUNT)
    if (!soon && left !== null) setLeft(null)  // Gone back to an earlier part.
  }

  useEffect(() => {
    if (skipping === 'off') return
    let live = true
    void times(title.id, video).then((found) => { if (live) setSegments(found) })
    return () => { live = false }
  }, [skipping, title.id, video])
  // The next episode's, ready before it starts.
  useEffect(() => { if (counting && next && skipping !== 'off') void times(title.id, next) }, [counting, next, skipping, title.id])
  useEffect(() => {
    if (!skipped) return
    const timer = setTimeout(() => setSkipped(null), NOTE)
    return () => clearTimeout(timer)
  }, [skipped])
  const follow = (v: HTMLVideoElement) => {
    if (v.seeking) return  // On its way to where it was left, for one.
    const now = activeAt(usable(segments, v.duration), v.currentTime)
    if (now && now.part !== 'credits' && skipping === 'auto' && !once.current.has(now.part)) {
      once.current.add(now.part)
      v.currentTime = now.end
      setActive(null)
      return setSkipped(now)
    }
    setActive((old) => (old?.part === now?.part ? old : now))
  }
  /** Moves to a time, and leaves the keyboard with the video, as the button that was pressed goes away. */
  const jump = (to: number) => {
    const v = view.current!
    v.currentTime = to
    setActive(null)
    setSkipped(null)
    box.current?.focus()
    void v.play().catch(() => {})
  }

  useEffect(() => {
    let live = true
    const links: string[] = []
    void (async () => {
      const about = await ask(file)
      if (live) setSounds(soundsIn(about))
      const own = await Promise.all(video.item.subtitles.map(async (s) => {
        const kind = s.name.split('.').pop()!.toLowerCase()
        // Only the computer can turn these into what a browser shows.
        if (kind !== 'srt' && kind !== 'vtt') return about.convert ? beside(`/file/${s.id}/play/subtitles.vtt`, s.tag) : null
        try {
          const r = await fetch(`/file/${s.id}/subtitles.${kind}`)
          if (!r.ok) return null
          const text = await r.text()
          if (!live) return null
          const src = URL.createObjectURL(new Blob([kind === 'vtt' ? text : vtt(text)], { type: 'text/vtt' }))
          links.push(src)
          return beside(src, s.tag)
        } catch { return null }
      }))
      if (live) setTracks([...own.filter((t) => t !== null), ...inside(file, about)])
    })()
    return () => { live = false; links.forEach((l) => URL.revokeObjectURL(l)) }
  }, [video, file])

  /** What is chosen holds for the next video too. */
  const chosen = useCallback((now: Track | null) => {
    if ((now?.src ?? null) === shown.current) return
    shown.current = now?.src ?? null
    setUnread(false)
    setShowing(shown.current)
    setMoved(0)
    store(choice, now?.lang ?? 'off')
  }, [choice])
  const choose = (track: Track | null) => {
    view.current!.querySelectorAll('track').forEach((el, i) => { el.track.mode = tracks[i] === track ? 'showing' : 'disabled' })
    chosen(track)
  }
  // A browser leaves subtitles off until it is told. An iPhone in full screen has a menu of its own for them.
  useEffect(() => {
    const v = view.current!
    if (!tracks.length) return
    const all = [...v.querySelectorAll('track')]
    const on = pick(tracks, navigator.languages, load<string | null>(choice, null))
    shown.current = on?.src ?? null
    setShowing(shown.current)
    if (on) {
      for (const t of Array.from(v.textTracks)) t.mode = 'disabled'
      all[tracks.indexOf(on)].track.mode = 'showing'
    }
    const changed = () => {
      if (!v.readyState) return  // Another source is being opened: nobody chose anything.
      chosen(tracks.find((_, i) => all[i].track.mode === 'showing') ?? null)
    }
    v.textTracks.addEventListener('change', changed)
    return () => v.textTracks.removeEventListener('change', changed)
  }, [tracks, choice, chosen])

  // The lines are there once their file has loaded, which can be after they were moved.
  useEffect(() => {
    const file = view.current!.querySelectorAll('track')[tracks.findIndex((t) => t.src === showing)]
    if (!file) return
    const place = () => { if (file.track.cues) shift(Array.from(file.track.cues), own.current, moved) }
    place()
    file.addEventListener('load', place)
    return () => file.removeEventListener('load', place)
  }, [tracks, showing, moved])

  useEffect(() => {
    if (how) return
    let live = true
    const can = (type: string) => !!view.current?.canPlayType(type)
    void ask(file).then((about) => {
      if (!live) return
      asIs.current = !converts(ext, about, can)
      // Safari changes the sound of a file it plays by itself: PlayerBar does that.
      const on = asIs.current && (view.current as SafariVideo).audioTracks ? null : heardIn(soundsIn(about), spoken)
      const other = on && !on.usual ? on.track : null
      setHeard(other)
      setHow(asIs.current && other === null ? 'file' : 'converted')
    })
    return () => { live = false }
  }, [how, file, ext, spoken])

  /** Opens the video again where it is, with this sound. */
  const reopen = (sound: number | null) => {
    const v = view.current!
    if (v.currentTime) start.current = { at: v.currentTime, of: 0, done: false, when: 0 }
    if (v.readyState) v.autoplay = !v.paused  // While one is still opening, it is as it was.
    setWaiting(true)
    setHeard(sound)
    setHow(asIs.current && sound === null ? 'file' : 'converted')
  }
  const hear = (sound: Sound) => {
    store(speaks, sound.lang)
    setUnheard(false)
    const to = sound.usual ? null : sound.track
    if (to !== heard) reopen(to)
  }

  useEffect(() => {
    if (how !== 'converted') return
    const v = view.current!
    const list = `${file}/play/${heard === null ? '' : `${heard}/`}index.m3u8`
    let live = true
    let stop = () => {}
    const broke = () => {
      // The length a file gives can be a little more than what is in it.
      if (v.duration - v.currentTime < 15) { save(true); goOn() }
      else void failed(true)
    }
    void import('hls.js/light').then(({ default: Hls }) => {
      if (!live) return
      // An iPhone plays these by itself, and only so.
      if (!Hls.isSupported()) { v.src = list; stop = () => { if (v.getAttribute('src') === list) { v.removeAttribute('src'); v.load() } }; return }
      const wait = { maxTimeToFirstByteMs: 30000, maxLoadTimeMs: 60000, timeoutRetry: { maxNumRetry: 2, retryDelayMs: 0, maxRetryDelayMs: 0 }, errorRetry: { maxNumRetry: 3, retryDelayMs: 1000, maxRetryDelayMs: 8000 } }
      const hls = new Hls({ enableWorker: false, startPosition: start.current?.at ?? 0, fragLoadPolicy: { default: wait } })
      hls.on(Hls.Events.ERROR, (_, e) => { if (e.fatal) { hls.destroy(); broke() } })
      hls.loadSource(list)
      hls.attachMedia(v)
      stop = () => hls.destroy()
    }).catch(() => { if (live) void failed(true) })
    return () => { live = false; stop() }
    // Only when it starts: a new place or list of titles mustn't load it again.
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [how, file, heard])

  async function failed(converted = how === 'converted') {
    if (converted && heard !== null) {  // The usual sound may still play.
      store(speaks, null)
      setUnheard(true)
      return reopen(null)
    }
    if (!converted && (await ask(file)).convert) {
      const at = view.current?.currentTime
      if (at) start.current = { at, of: 0, done: false, when: 0 }
      asIs.current = false
      return setHow('converted')
    }
    try {
      // A file that was moved or renamed has a new id, which this page may not have heard of yet.
      if ((await fetch(file, { method: 'HEAD' })).status === 404) {
        void refresh()
        return setProblem('This video was moved, renamed or deleted. Close it, then play it again.')
      }
      setProblem(converted ? `This ${ext.toUpperCase()} file couldn't be converted to play here. Den's own apps may play it.` : `This browser can't play this ${ext.toUpperCase()} file. MP4 files with H.264 video play here; Den's own apps play the rest.`)
    } catch { setProblem("The computer isn't answering. Check that Den is running there.") }
  }
  const idle = running && !awake && !menu && !problem
  return (
    <div
      className={idle ? 'player idle' : 'player'} role="dialog" aria-modal="true" aria-label={title.name} ref={box} tabIndex={-1}
      onPointerMove={(e) => { if (e.pointerType === 'mouse' || e.buttons) wake() }}
      onPointerDown={(e) => {
        const on = e.target as HTMLElement
        finger.current = e.pointerType === 'touch'
        closing.current = menu !== null && !on.closest('.menu, .opens')
        if (closing.current) setMenu(null)
        if (on !== view.current) wake()
      }}
    >
      <video
        ref={view} src={how === 'file' ? `${file}/video.${encodeURIComponent(ext)}` : undefined} playsInline autoPlay preload="metadata"
        onClick={() => {
          if (closing.current) return
          if (!finger.current) toggle()
          else if (idle) wake()
          else setAwake(false)
        }}
        onDoubleClick={() => { if (!finger.current) toggleFull(view.current!) }}
        onLoadedMetadata={(e) => { if (start.current) e.currentTarget.currentTime = start.current.at }}
        onTimeUpdate={(e) => { near(e.currentTarget); follow(e.currentTarget); if (Math.abs(e.currentTarget.currentTime - saved.current) > 10) { saved.current = e.currentTarget.currentTime; save() } }}
        onPlay={() => { setRunning(true); wake() }} onPause={() => { setRunning(false); setWaiting(false); save() }}
        onWaiting={() => setWaiting(true)} onPlaying={() => setWaiting(false)} onCanPlay={() => setWaiting(false)} onSeeked={() => setWaiting(false)} onSuspend={() => setWaiting(false)}
        onEnded={() => { save(true); goOn() }} onError={(e) => { if (e.currentTarget.getAttribute('src')) void failed() }}
      >
        {tracks.map((t) => <track key={t.src} kind="subtitles" src={t.src} srcLang={t.lang} label={t.label} onError={() => { if (shown.current === t.src) setUnread(true) }} />)}
      </video>
      {waiting && !problem && <span className="loading" role="status"><span className="unseen">Loading</span></span>}
      <div className="controls">
        <button className="round" aria-label="Close" title="Close" onClick={close}><Icon name="close" /></button>
        <p>{[title.name, label(video)].filter(Boolean).join(' · ')}</p>
        {next && <button className="quiet" onClick={() => { save(); goOn() }}>Next episode</button>}
      </div>
      {(problem || unread || unheard) && <p className="error" role="alert">{problem || (unheard ? "That audio track couldn't be played." : "These subtitles couldn't be read.")}</p>}
      {!problem && <PlayerBar {...{ view, toggle, seek, seekBy, menu, setMenu, tracks, showing, choose, sounds, heard, hear, spoken, speak: (lang: string) => store(speaks, lang), moved, setMoved, seasons, speed, setSpeed }} playing={running} />}
      {counting && next && !problem && (
        <section className="next" aria-label="Next episode">
          <p role="status">Next episode in <span aria-live="off">{left} s</span></p>
          <b>{label(next)}</b>
          <div>
            <button className="quiet" onClick={() => setLeft(false)}>Watch credits</button>
            <button onClick={onward}><Icon name="play" />Play now</button>
          </div>
        </section>
      )}
      {!problem && (skipped ? (
        <div className="skip done"><span role="status">{PARTS[skipped.part].done}</span><button className="quiet" onClick={() => jump(skipped.start)}>{PARTS[skipped.part].watch}</button></div>
      ) : active && (active.part !== 'credits' || !next) && (
        <div className="skip"><button onClick={() => (active.part === 'credits' ? onward() : jump(active.end))}>{PARTS[active.part].skip}</button></div>
      ))}
    </div>
  )
}
