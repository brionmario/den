// The colour themes, the same as in the phone apps (android/shared/.../data/AppTheme.kt).

/** Five colours chosen by hand: the ground, the theme's own at its darkest, its strong one, buttons and progress, and text. */
type Five = [ground: number, wall: number, mid: number, accent: number, text: number]
export const THEMES = {
  Ink: { help: 'Black and white', five: [0x08080a, 0x4a4a52, 0x8c8c95, 0xffffff, 0xf7f7f8] },
  Dusk: { help: 'Purple sky, last light', five: [0x0e091f, 0x4a2c7a, 0xc2578f, 0xffc27a, 0xfbf0ff] },
  Seventies: { help: 'Burnt orange and brown', five: [0x140a06, 0x8a3b1c, 0xe0812b, 0xffc56b, 0xfff3dc] },
  Velvet: { help: 'Cinema seats and curtains', five: [0x10040a, 0x5e1230, 0xb8224f, 0xffb3b4, 0xfff0ef] },
  Midnight: { help: 'Navy with a warm window', five: [0x060a1c, 0x23306b, 0x4f6bd8, 0xffe3a3, 0xf0f3ff] },
  Aurora: { help: 'Teal and pale green', five: [0x060d17, 0x14506a, 0x2fa59a, 0xb9f5b0, 0xeffaf6] },
  Ember: { help: 'Coals in the dark', five: [0x0d0908, 0x54231c, 0xd5482b, 0xff9e6b, 0xfff1e8] },
  Pine: { help: 'Forest green and lamplight', five: [0x07110e, 0x2a5243, 0x6e8f63, 0xffe2a0, 0xf1f5ef] },
  Citrus: { help: 'Bright, hard to miss', five: [0x0c0e05, 0x4a5412, 0x9db01e, 0xe6f75c, 0xfafde8] },
  Violet: { help: 'Lavender on near black', five: [0x08080b, 0x3b3480, 0x8175e8, 0xc5bdfb, 0xf2f0f8] },
  Popcorn: { help: 'Deep red and cream', five: [0x170507, 0x7a1a22, 0xde4a44, 0xffe3b8, 0xfff6e0] },
} as const satisfies Record<string, { help: string; five: Five }>
export type ThemeName = keyof typeof THEMES
export const themeNames = Object.keys(THEMES) as ThemeName[]
/** The accents a new profile chooses from; Edit profile has every theme. */
export const ACCENTS: ThemeName[] = ['Ink', 'Violet', 'Aurora', 'Velvet', 'Ember']

const parts = (c: number) => [c >> 16, (c >> 8) & 255, c & 255]
export const hex = (c: number) => `#${c.toString(16).padStart(6, '0')}`
/** `a` with `amount` (0 to 1) of `b` in it. */
export const mix = (a: number, b: number, amount: number) =>
  parts(a).reduce((out, x, i) => (out << 8) | Math.round(x + (parts(b)[i] - x) * amount), 0)

/** What globals.css draws with. Ink's are written there, so it has none here. */
export function themeColors(name: ThemeName): Record<string, string> {
  if (name === 'Ink') return {}
  const [ground, wall, mid, accent, text] = THEMES[name].five
  return {
    '--ground': hex(ground), '--ground-rgb': parts(ground).join(', '), '--surface': hex(mix(ground, wall, 0.3)), '--panel': hex(mix(ground, wall, 0.38)),
    '--high': hex(mix(ground, wall, 0.45)), '--line': hex(mix(ground, wall, 0.7)), '--muted': hex(mix(text, ground, 0.36)), '--soft': hex(mix(text, ground, 0.12)),
    '--text': hex(text), '--accent': hex(accent), '--accent-high': hex(mix(accent, ground, 0.14)), '--wall': hex(wall), '--mid': hex(mid),
    '--quiet': `rgba(${parts(mix(wall, mid, 0.35)).join(', ')}, .5)`, '--quiet-high': `rgba(${parts(mix(wall, mid, 0.35)).join(', ')}, .7)`,
  }
}
