'use client'
import { useCallback, useEffect, useRef, useState } from 'react'
import { useDen, type Playing } from '@/lib/den'
import { after, label, partway } from '@/lib/folder'
import { converts, USUAL, type About } from '@/lib/plays'
import { Icon } from './icons'

const vtt = (text: string) => 'WEBVTT\n\n' + text.replace(/^\uFEFF/, '').replace(/\r\n?/g, '\n').replace(/(\d\d:\d\d:\d\d),(\d{3})/g, '$1.$2')

/** What is in a file, and whether the computer can convert it. */
const ask = (file: string): Promise<About> => fetch(`${file}/play/about`).then((r) => (r.ok ? r.json() : { convert: false })).catch(() => ({ convert: false }))

/** The browser's own player over the page, which knows what each device can do with full screen and AirPlay. */
export function Player({ playing: { title, video, fromStart } }: { playing: Playing }) {
  const { places, keep, setPlaying, refresh } = useDen()
  const box = useRef<HTMLDivElement>(null)
  const view = useRef<HTMLVideoElement>(null)
  const start = useRef(fromStart ? null : partway(places[video.item.id]))
  const [problem, setProblem] = useState('')
  const [tracks, setTracks] = useState<{ src: string; tag: string }[]>([])
  const next = after(title, video)
  const ext = video.item.path.split('.').pop()!.toLowerCase()
  const saved = useRef(0)
  const file = `/file/${video.item.id}`
  /** The file as it is, or converted by the computer while it plays. Null until that is known. */
  const [how, setHow] = useState<'file' | 'converted' | null>(USUAL.includes(ext) ? 'file' : null)

  const save = useCallback((done = false) => {
    const v = view.current
    if (!v?.currentTime || !Number.isFinite(v.duration)) return
    keep(title, video, { at: Math.floor(v.currentTime), of: Math.floor(v.duration), done: done || v.currentTime > v.duration * 0.92, when: Date.now() })
  }, [keep, title, video])
  const close = useCallback(() => { save(); setPlaying(null) }, [save, setPlaying])
  const goOn = useCallback(() => setPlaying(next ? { title, video: next, fromStart: false } : null), [next, setPlaying, title])

  useEffect(() => {
    const v = view.current!
    const before = document.activeElement as HTMLElement | null
    const leave = () => save()
    const keys = (e: KeyboardEvent) => { if (e.key === 'Escape' && !document.fullscreenElement) close() }
    box.current?.focus()
    document.body.style.overflow = 'hidden'
    addEventListener('pagehide', leave)
    addEventListener('keydown', keys)
    return () => {
      document.body.style.overflow = ''
      removeEventListener('pagehide', leave)
      removeEventListener('keydown', keys)
      v.pause()
      before?.focus?.()
    }
  }, [save, close])

  useEffect(() => {
    let live = true
    const links: string[] = []
    for (const s of video.item.subtitles) {
      const kind = s.name.split('.').pop()!.toLowerCase()
      if (kind !== 'srt' && kind !== 'vtt') continue
      fetch(`/file/${s.id}/subtitles.${kind}`).then((r) => (r.ok ? r.text() : Promise.reject(new Error()))).then((text) => {
        if (!live) return
        const src = URL.createObjectURL(new Blob([kind === 'vtt' ? text : vtt(text)], { type: 'text/vtt' }))
        links.push(src)
        setTracks((old) => [...old, { src, tag: s.tag }])
      }).catch(() => {})
    }
    return () => { live = false; links.forEach((l) => URL.revokeObjectURL(l)) }
  }, [video])

  useEffect(() => {
    if (how) return
    let live = true
    const can = (type: string) => !!view.current?.canPlayType(type)
    void ask(file).then((about) => { if (live) setHow(converts(ext, about, can) ? 'converted' : 'file') })
    return () => { live = false }
  }, [how, file, ext])

  useEffect(() => {
    if (how !== 'converted') return
    const v = view.current!
    const list = `${file}/play/index.m3u8`
    let live = true
    let stop = () => {}
    const broke = () => {
      // The length a file gives can be a little more than what is in it.
      if (v.duration - v.currentTime < 15) { save(true); goOn() } else void failed(true)
    }
    void import('hls.js/light').then(({ default: Hls }) => {
      if (!live) return
      // An iPhone plays these by itself, and only so.
      if (!Hls.isSupported()) { v.src = list; stop = () => { v.removeAttribute('src'); v.load() }; return }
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
  }, [how, file])

  async function failed(converted = how === 'converted') {
    if (!converted && (await ask(file)).convert) {
      const at = view.current?.currentTime
      if (at) start.current = { at, of: 0, done: false, when: 0 }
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
  return (
    <div className="player" role="dialog" aria-modal="true" aria-label={title.name} ref={box} tabIndex={-1}>
      <div className="controls">
        <button className="round" aria-label="Close" onClick={close}><Icon name="close" /></button>
        <p>{[title.name, label(video)].filter(Boolean).join(' · ')}</p>
        {next && <button className="quiet" onClick={() => { save(); goOn() }}>Next episode</button>}
      </div>
      {problem && <p className="error" role="alert">{problem}</p>}
      <video
        ref={view} src={how === 'file' ? `${file}/video.${encodeURIComponent(ext)}` : undefined} controls playsInline autoPlay preload="metadata"
        onLoadedMetadata={(e) => { if (start.current) e.currentTarget.currentTime = start.current.at }}
        onTimeUpdate={(e) => { if (Math.abs(e.currentTarget.currentTime - saved.current) > 10) { saved.current = e.currentTarget.currentTime; save() } }}
        onPause={() => save()} onEnded={() => { save(true); goOn() }} onError={(e) => { if (e.currentTarget.getAttribute('src')) void failed() }}
      >
        {tracks.map((t) => <track key={t.src} kind="subtitles" src={t.src} srcLang={t.tag.split('.')[0] || 'und'} label={t.tag || 'Subtitles'} />)}
      </video>
    </div>
  )
}
