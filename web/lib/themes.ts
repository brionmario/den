// The themes and their accent colours, the same as in the phone apps (android/shared/.../data/AppTheme.kt).

/** What a profile chooses, on top of the theme. The first is what a new one starts with. */
export const ACCENTS = ['Ink', 'Violet', 'Aurora', 'Velvet', 'Ember'] as const
export type Accent = (typeof ACCENTS)[number]

/** Five colours chosen by hand: the ground, the accent's own at its darkest, its strong one, buttons and progress, and text. */
type Five = readonly [ground: number, wall: number, mid: number, accent: number, text: number]
/** A theme says what the app looks like in each accent. There is one so far, and nobody chooses it. */
export const THEMES = {
  Default: {
    Ink: [0x08080a, 0x4a4a52, 0x8c8c95, 0xffffff, 0xf7f7f8],
    Violet: [0x08080b, 0x3b3480, 0x8175e8, 0xc5bdfb, 0xf2f0f8],
    Aurora: [0x060d17, 0x14506a, 0x2fa59a, 0xb9f5b0, 0xeffaf6],
    Velvet: [0x10040a, 0x5e1230, 0xb8224f, 0xffb3b4, 0xfff0ef],
    Ember: [0x0d0908, 0x54231c, 0xd5482b, 0xff9e6b, 0xfff1e8],
  },
} as const satisfies Record<string, Record<Accent, Five>>

const parts = (c: number) => [c >> 16, (c >> 8) & 255, c & 255]
export const hex = (c: number) => `#${c.toString(16).padStart(6, '0')}`
/** `a` with `amount` (0 to 1) of `b` in it. */
export const mix = (a: number, b: number, amount: number) =>
  parts(a).reduce((out, x, i) => (out << 8) | Math.round(x + (parts(b)[i] - x) * amount), 0)

/** What globals.css draws with. Ink's are written there, so it has none here. */
export function themeColors(accent: Accent): Record<string, string> {
  if (accent === 'Ink') return {}
  const [ground, wall, mid, strong, text] = THEMES.Default[accent]
  return {
    '--ground': hex(ground), '--ground-rgb': parts(ground).join(', '), '--surface': hex(mix(ground, wall, 0.3)), '--panel': hex(mix(ground, wall, 0.38)),
    '--high': hex(mix(ground, wall, 0.45)), '--line': hex(mix(ground, wall, 0.7)), '--muted': hex(mix(text, ground, 0.36)), '--soft': hex(mix(text, ground, 0.12)),
    '--text': hex(text), '--accent': hex(strong), '--accent-high': hex(mix(strong, ground, 0.14)), '--wall': hex(wall), '--mid': hex(mid),
    '--quiet': `rgba(${parts(mix(wall, mid, 0.35)).join(', ')}, .5)`, '--quiet-high': `rgba(${parts(mix(wall, mid, 0.35)).join(', ')}, .7)`,
  }
}
