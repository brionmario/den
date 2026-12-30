/** What the computer says of a file: the formats of its video and sound, each sound and subtitles in it, and whether it can convert it. */
export interface About { convert: boolean; video?: string; audio?: string | null
  sounds?: { track: number; lang: string; title: string; channels: number; default: boolean }[]
  subtitles?: { track: number; lang: string; title: string; forced: boolean; sdh: boolean }[]
}

/** Files a browser opens as they are, nearly always. Tried first, and converted only when they fail. */
export const USUAL = ['mp4', 'm4v', 'webm']
const FILES = [...USUAL, 'mov', 'mkv']
const VIDEO: Record<string, string> = {
  h264: 'video/mp4; codecs="avc1.640028"', hevc: 'video/mp4; codecs="hvc1.1.6.L120.B0"', av1: 'video/mp4; codecs="av01.0.08M.08"',
  vp8: 'video/webm; codecs="vp8"', vp9: 'video/webm; codecs="vp9"',
}
const AUDIO: Record<string, string> = {
  aac: 'audio/mp4; codecs="mp4a.40.2"', mp3: 'audio/mpeg', ac3: 'audio/mp4; codecs="ac-3"', eac3: 'audio/mp4; codecs="ec-3"',
  opus: 'audio/webm; codecs="opus"', vorbis: 'audio/webm; codecs="vorbis"', flac: 'audio/mp4; codecs="flac"',
}

/** Whether to have the computer convert it, rather than give the browser the file. A sound format it lacks counts: it would play in silence. */
export function converts(ext: string, about: About, can: (type: string) => boolean): boolean {
  if (!about.convert) return false
  const plays = (known: Record<string, string>, codec: string) => codec in known && can(known[codec])
  return !FILES.includes(ext) || !plays(VIDEO, about.video ?? '') || (!!about.audio && !plays(AUDIO, about.audio))
}
