'use client'
import { useCallback, useEffect, useRef, useState } from 'react'
import { useDen, type Playing } from '@/lib/den'
import { after, label, partway } from '@/lib/folder'
import { Icon } from './icons'

const vtt = (text: string) => 'WEBVTT\n\n' + text.replace(/^\uFEFF/, '').replace(/\r\n?/g, '\n').replace(/(\d\d:\d\d:\d\d),(\d{3})/g, '$1.$2')

/** The browser's own player over the page, which knows what each device can do with full screen and AirPlay. */
export function Player({ playing: { title, video, fromStart } }: { playing: Playing }) {
  const { places, keep, setPlaying } = useDen()
  const box = useRef<HTMLDivElement>(null)
  const view = useRef<HTMLVideoElement>(null)
  const start = useRef(fromStart ? null : partway(places[video.item.id]))
  const [problem, setProblem] = useState('')
  const [tracks, setTracks] = useState<{ src: string; tag: string }[]>([])
  const next = after(title, video)
  const ext = video.item.path.split('.').pop()!.toLowerCase()
  const saved = useRef(0)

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

  async function failed() {
    try {
      await fetch('/api/info')
      setProblem(`This browser can't play this ${ext.toUpperCase()} file. MP4 files with H.264 video play here; Den's own apps play the rest.`)
    } catch { setProblem("The computer isn't answering. Check that Den Server is running there.") }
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
        ref={view} src={`/file/${video.item.id}/video.${encodeURIComponent(ext)}`} controls playsInline autoPlay preload="metadata"
        onLoadedMetadata={(e) => { if (start.current) e.currentTarget.currentTime = start.current.at }}
        onTimeUpdate={(e) => { if (Math.abs(e.currentTarget.currentTime - saved.current) > 10) { saved.current = e.currentTarget.currentTime; save() } }}
        onPause={() => save()} onEnded={() => { save(true); goOn() }} onError={() => void failed()}
      >
        {tracks.map((t) => <track key={t.src} kind="subtitles" src={t.src} srcLang={t.tag.split('.')[0] || 'und'} label={t.tag || 'Subtitles'} />)}
      </video>
    </div>
  )
}
