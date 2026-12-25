// What the player's own controls say and do. No page here: PlayerBar.tsx and Player.tsx use it.

/** Seconds that Back and Forward move, as in the apps. */
export const STEP = 10
export const SPEEDS = [0.5, 0.75, 1, 1.25, 1.5, 2]
/** The words of speedLabel in PlayerModel.swift. */
export const speedLabel = (speed: number) => (speed === 1 ? 'Normal' : `${speed}×`)

/** "0:05", or "2:52:35" from an hour on. */
export function clock(seconds: number): string {
  const all = Number.isFinite(seconds) ? Math.max(0, Math.floor(seconds)) : 0
  const two = (n: number) => String(n).padStart(2, '0')
  const h = Math.floor(all / 3600), m = Math.floor(all / 60) % 60
  return h ? `${h}:${two(m)}:${two(all % 60)}` : `${m}:${two(all % 60)}`
}

/** Where Back or Forward lands, inside the video. */
export const step = (at: number, length: number, by: number) => Math.min(Math.max(0, at + by), Number.isFinite(length) ? length : at)

export type Action = 'play' | 'back' | 'forward' | 'louder' | 'quieter' | 'mute' | 'full'
const KEYS: Record<string, Action> = {
  ' ': 'play', k: 'play', arrowleft: 'back', j: 'back', arrowright: 'forward', l: 'forward', arrowup: 'louder', arrowdown: 'quieter', m: 'mute', f: 'full',
}
/** What a key does. `on` is what has the keyboard: Space presses a button, and the arrows move the volume's own slider. */
export function pressed(key: string, on: 'button' | 'volume' | 'other'): Action | null {
  const k = key.toLowerCase()
  if ((on === 'button' && k === ' ') || (on === 'volume' && k.startsWith('arrow'))) return null
  return KEYS[k] ?? null
}
