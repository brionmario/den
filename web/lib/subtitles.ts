import type { About } from './plays'

/** Subtitles the browser can show. `lang` is a two-letter code where there is one, and `und` when nobody said. */
export interface Track { src: string; lang: string; label: string; forced: boolean; sdh: boolean }

const MARKS = ['forced', 'sdh', 'cc', 'hi']

/** "eng", "fre" and "pt-BR" as "en", "fr" and "pt". */
export function language(code: string): string {
  try { return new Intl.Locale(code.trim().replace('_', '-')).language || 'und' } catch { return 'und' }
}

function nameOf(lang: string): string {
  if (lang === 'und') return ''
  try {
    const name = new Intl.DisplayNames(['en'], { type: 'language' }).of(lang) ?? ''
    return name === lang ? '' : name
  } catch { return '' }
}

const label = (lang: string, title: string, forced: boolean, sdh: boolean) => {
  const name = nameOf(lang)
  const said = title.trim() && title.trim().toLowerCase() !== name.toLowerCase() ? title.trim() : ''
  return [name, said, forced && !/forced/i.test(said) && 'Forced', sdh && !/sdh/i.test(said) && 'SDH'].filter(Boolean).join(' · ') || 'Subtitles'
}

/** A file beside the video. `tag` is what follows the video's own name: "en", "en.forced". */
export function beside(src: string, tag: string): Track {
  const words = tag.toLowerCase().split(/[. _]+/).filter(Boolean)
  const lang = words.filter((w) => !MARKS.includes(w)).map(language).find(nameOf) ?? 'und'
  const forced = words.includes('forced'), sdh = words.includes('sdh') || words.includes('cc')
  return { src, lang, label: label(lang, lang === 'und' ? tag : '', forced, sdh), forced, sdh }
}

/** Those in the video itself. The browser asks for one only when it is shown. */
export const inside = (file: string, about: About): Track[] => (about.subtitles ?? []).map((s) => {
  const lang = language(s.lang)
  return { src: `${file}/play/${s.track}.vtt`, lang, label: label(lang, s.title, s.forced, s.sdh), forced: s.forced, sdh: s.sdh }
})

/** The one to turn on: in the first language that has any, whole ones before those for foreign words only. `last` is what
    was chosen before: a language, or "off". One that doesn't say its language isn't taken to be in the viewer's. */
export function pick(tracks: Track[], languages: readonly string[], last: string | null): Track | null {
  if (last === 'off') return null
  for (const lang of [...(last ? [last] : []), ...languages.map(language).filter((l) => l !== 'und')]) {
    const found = tracks.filter((t) => t.lang === lang).sort((a, b) => Number(a.forced) - Number(b.forced) || Number(a.sdh) - Number(b.sdh))
    if (found.length) return found[0]
  }
  return null
}
