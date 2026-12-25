'use client'
import { useEffect, useRef, useState, type CSSProperties, type RefObject } from 'react'
import { clock, speedLabel, SPEEDS, STEP } from '@/lib/controls'
import { load, store } from '@/lib/found'
import { MOST, move, timing, type Track } from '@/lib/subtitles'
import { Icon } from './icons'

/** What only Safari has: more than one sound in a video, AirPlay, and full screen for a video alone. */
interface Sound { id: string; label: string; language: string; enabled: boolean }
export type SafariVideo = HTMLVideoElement & {
  audioTracks?: EventTarget & ArrayLike<Sound>
  webkitShowPlaybackTargetPicker?: () => void
  webkitEnterFullscreen?: () => void
  webkitDisplayingFullscreen?: boolean
  webkitPresentationMode?: string
}
type SafariDocument = Document & { webkitFullscreenElement?: Element | null; webkitExitFullscreen?: () => void }

export const full = () => !!(document.fullscreenElement ?? (document as SafariDocument).webkitFullscreenElement)
export function leaveFull() {
  if (!full()) return
  if (document.exitFullscreen) void document.exitFullscreen().catch(() => {})
  else (document as SafariDocument).webkitExitFullscreen?.()
}
/** The whole page fills the screen, not the video alone: Den's buttons stay, and so does full screen for the next episode.
    An iPhone can only do it with the video, and its own controls. */
export function toggleFull(v: SafariVideo) {
  const page = document.documentElement as HTMLElement & { webkitRequestFullscreen?: () => void }
  if (full()) leaveFull()
  else if (page.requestFullscreen) void page.requestFullscreen().catch(() => {})
  else if (page.webkitRequestFullscreen) page.webkitRequestFullscreen()
  else v.webkitEnterFullscreen?.()
}

export type Menu = 'subtitles' | 'speed' | null
interface Props {
  view: RefObject<HTMLVideoElement | null>
  playing: boolean
  toggle: () => void
  seek: (to: number) => void
  seekBy: (by: number) => void
  menu: Menu
  setMenu: (menu: Menu) => void
  tracks: Track[]
  showing: string | null
  choose: (track: Track | null) => void
  moved: number
  setMoved: (ms: number) => void
  speed: number
  setSpeed: (speed: number) => void
}

/** Den's own controls, the same in every browser. */
export function PlayerBar({ view, playing, toggle, seek, seekBy, menu, setMenu, tracks, showing, choose, moved, setMoved, speed, setSpeed }: Props) {
  const [{ at, of, ready }, setTime] = useState({ at: 0, of: 0, ready: 0 })
  /** Where the bar is held. The video goes there when it is let go: each place on the way could be one more to convert. */
  const [held, setHeld] = useState<number | null>(null)
  const bar = useRef<HTMLInputElement>(null)
  const [sound, setSound] = useState({ level: 1, muted: false })
  /** An iPhone or iPad keeps the volume to its own buttons. */
  const [adjusts, setAdjusts] = useState(true)
  const [sounds, setSounds] = useState<Sound[]>([])
  const [can, setCan] = useState({ pip: false, airplay: false })
  const [fills, setFills] = useState(false)

  useEffect(() => {
    const v = view.current! as SafariVideo
    const time = () => {
      let ready = 0
      for (let i = 0; i < v.buffered.length; i++) if (v.buffered.start(i) <= v.currentTime + 1) ready = v.buffered.end(i)
      setTime({ at: v.currentTime, of: Number.isFinite(v.duration) ? v.duration : 0, ready })
    }
    const times = ['timeupdate', 'durationchange', 'progress', 'seeking', 'seeked']
    times.forEach((t) => v.addEventListener(t, time))

    const kept = load<{ level: number; muted: boolean }>('volume', { level: 1, muted: false })
    v.volume = 0.5
    setAdjusts(v.volume === 0.5)
    v.volume = Math.min(Math.max(Number(kept.level) || 0, 0), 1)
    v.muted = kept.muted === true
    const heard = () => { const now = { level: v.volume, muted: v.muted }; setSound(now); store('volume', now) }
    heard()
    v.addEventListener('volumechange', heard)

    const list = () => setSounds(Array.from(v.audioTracks ?? []).map(({ id, label, language, enabled }) => ({ id, label, language, enabled })))
    for (const e of ['addtrack', 'removetrack', 'change']) v.audioTracks?.addEventListener(e, list)

    setCan({ pip: document.pictureInPictureEnabled === true && 'requestPictureInPicture' in v, airplay: false })
    const airplay = (e: Event) => setCan((c) => ({ ...c, airplay: (e as Event & { availability?: string }).availability === 'available' }))
    v.addEventListener('webkitplaybacktargetavailabilitychanged', airplay)

    const filled = () => setFills(full())
    filled()
    document.addEventListener('fullscreenchange', filled)
    document.addEventListener('webkitfullscreenchange', filled)
    return () => {
      times.forEach((t) => v.removeEventListener(t, time))
      v.removeEventListener('volumechange', heard)
      for (const e of ['addtrack', 'removetrack', 'change']) v.audioTracks?.removeEventListener(e, list)
      v.removeEventListener('webkitplaybacktargetavailabilitychanged', airplay)
      document.removeEventListener('fullscreenchange', filled)
      document.removeEventListener('webkitfullscreenchange', filled)
    }
  }, [view])

  // React's onChange is every move; the browser's own "change" is when it is let go, or a key was pressed.
  useEffect(() => {
    const b = bar.current!
    const drop = () => { seek(Number(b.value)); setHeld(null) }
    b.addEventListener('change', drop)
    return () => b.removeEventListener('change', drop)
  }, [seek])

  const now = held ?? at
  const part = (n: number) => `${of ? Math.min(100, (n / of) * 100) : 0}%`
  const level = sound.muted ? 0 : sound.level
  const mute = () => { const v = view.current!; if (v.muted || !v.volume) { v.muted = false; if (!v.volume) v.volume = 0.5 } else v.muted = true }
  const open = (which: Menu) => setMenu(menu === which ? null : which)
  const listen = (id: string) => { for (const s of Array.from((view.current as SafariVideo).audioTracks ?? [])) s.enabled = s.id === id }

  return (
    <div className="deck">
      <input
        ref={bar} className="slide seek" type="range" aria-label="Seek" min={0} max={of || 1} step="any" value={Math.min(now, of || 1)} disabled={!of}
        aria-valuetext={`${clock(now)} of ${clock(of)}`} style={{ '--at': part(now), '--ready': part(Math.max(ready, now)) } as CSSProperties}
        onChange={(e) => setHeld(Number(e.target.value))}
      />
      <div className="transport">
        <button className="round" aria-label={`Back ${STEP} seconds`} title={`Back ${STEP} seconds`} disabled={!of} onClick={() => seekBy(-STEP)}><Icon name="back10" /></button>
        <button className="round main" aria-label={playing ? 'Pause' : 'Play'} title={playing ? 'Pause' : 'Play'} onClick={toggle}><Icon name={playing ? 'pause' : 'play'} /></button>
        <button className="round" aria-label={`Forward ${STEP} seconds`} title={`Forward ${STEP} seconds`} disabled={!of} onClick={() => seekBy(STEP)}><Icon name="forward10" /></button>
      </div>
      <div className="volume">
        <button className="round" aria-label={level ? 'Mute' : 'Unmute'} title={level ? 'Mute' : 'Unmute'} onClick={mute}><Icon name={level ? 'volume' : 'muted'} /></button>
        {adjusts && <input
          className="slide" type="range" aria-label="Volume" data-volume min={0} max={1} step={0.05} value={level} aria-valuetext={`${Math.round(level * 100)}%`}
          style={{ '--at': `${level * 100}%`, '--ready': '0%' } as CSSProperties}
          onChange={(e) => { const v = view.current!; v.volume = Number(e.target.value); v.muted = false }}
        />}
      </div>
      <p className="clock">{clock(now)} <span>/ {clock(of)}</span></p>
      <div className="tools">
        <button className="round opens" aria-label={`Playback speed: ${speedLabel(speed)}`} title="Playback speed" aria-expanded={menu === 'speed'} onClick={() => open('speed')}>{speed}×</button>
        {(tracks.length > 0 || sounds.length > 1) && (
          <button className="round opens" aria-label={sounds.length > 1 ? 'Subtitles and audio' : 'Subtitles'} title={sounds.length > 1 ? 'Subtitles and audio' : 'Subtitles'} aria-expanded={menu === 'subtitles'} onClick={() => open('subtitles')}><Icon name="captions" /></button>
        )}
        {can.airplay && <button className="round" aria-label="AirPlay" title="AirPlay" onClick={() => (view.current as SafariVideo).webkitShowPlaybackTargetPicker?.()}><Icon name="airplay" /></button>}
        {can.pip && <button className="round" aria-label="Picture in Picture" title="Picture in Picture" onClick={() => void (document.pictureInPictureElement ? document.exitPictureInPicture() : view.current!.requestPictureInPicture()).catch(() => {})}><Icon name="pip" /></button>}
        <button className="round" aria-label={fills ? 'Leave full screen' : 'Full screen'} title={fills ? 'Leave full screen' : 'Full screen'} onClick={() => toggleFull(view.current!)}><Icon name={fills ? 'shrink' : 'expand'} /></button>
      </div>
      {menu === 'speed' && (
        <section className="menu" aria-label="Playback speed">
          <h2>Playback speed</h2>
          {SPEEDS.map((s) => <Choice key={s} on={s === speed} onClick={() => { setSpeed(s); setMenu(null) }}>{speedLabel(s)}</Choice>)}
        </section>
      )}
      {menu === 'subtitles' && (
        <section className="menu" aria-label="Subtitles and audio">
          {tracks.length > 0 && <>
            <h2>Subtitles</h2>
            <Choice on={showing === null} onClick={() => choose(null)}>Off</Choice>
            {tracks.map((t) => <Choice key={t.src} on={t.src === showing} onClick={() => choose(t)}>{t.label}</Choice>)}
          </>}
          {showing !== null && (
            <div className="timing">
              <h2>Timing</h2>
              <b role="status">{timing(moved)}</b>
              <button className="quiet" disabled={moved <= -MOST} onClick={() => setMoved(move(moved, -1))}>Earlier</button>
              <button className="quiet" disabled={moved >= MOST} onClick={() => setMoved(move(moved, 1))}>Later</button>
              <button className="quiet" disabled={!moved} onClick={() => setMoved(0)}>Reset</button>
            </div>
          )}
          {sounds.length > 1 && <>
            <h2>Audio</h2>
            {sounds.map((s, i) => <Choice key={s.id} on={s.enabled} onClick={() => listen(s.id)}>{s.label || s.language || `Audio ${i + 1}`}</Choice>)}
          </>}
        </section>
      )}
    </div>
  )
}

const Choice = ({ on, onClick, children }: { on: boolean; onClick: () => void; children: string }) => (
  <button className="choice" aria-pressed={on} onClick={onClick}><span>{children}</span>{on && <Icon name="check" />}</button>
)
