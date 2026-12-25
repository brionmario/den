// Which kind of device each paired one is, for the admin's Devices page. A device sends only its name and
// its app: a browser is named by web/components/Pairing.tsx, an app by what its owner or its system calls it.

export type Kind = 'tv' | 'iphone' | 'ipad' | 'phone' | 'mac' | 'windows' | 'computer' | 'other'
interface Row { name: string; app: string; last: number; watching: boolean }

/** In the order they are listed: one, and several. */
const KINDS: [Kind, string, string][] = [
  ['tv', 'TV', 'TVs'],
  ['iphone', 'iPhone', 'iPhones'],
  ['ipad', 'iPad', 'iPads'],
  ['phone', 'phone or tablet', 'phones and tablets'],
  ['mac', 'Mac', 'Macs'],
  ['windows', 'Windows computer', 'Windows computers'],
  ['computer', 'computer', 'computers'],
  ['other', 'other device', 'other devices'],
]
const BROWSERS: Record<string, Kind> = { iPhone: 'iphone', iPad: 'ipad', 'Android device': 'phone', Mac: 'mac', 'Windows computer': 'windows', Chromebook: 'computer', 'Linux computer': 'computer' }

export function kindOf({ name, app }: Pick<Row, 'name' | 'app'>): Kind {
  if (app === 'Browser') return BROWSERS[name] ?? 'other'
  if (app === 'Den for TV') return 'tv'
  if (/ipad/i.test(name)) return 'ipad'
  if (/iphone/i.test(name)) return 'iphone'
  return app === 'Den' ? 'phone' : 'other' // The iPhone, iPad and Android apps all call themselves Den.
}

/** The one used last first, after any that is watching. */
export const latest = <T extends Row>(devices: T[]): T[] => [...devices].sort((a, b) => Number(b.watching) - Number(a.watching) || b.last - a.last)

/** The devices by kind, without the kinds there are none of. `title` counts them, `names` tells them apart. */
export function byKind<T extends Row>(devices: T[]): { kind: Kind; title: string; names: string; devices: T[] }[] {
  return KINDS.flatMap(([kind, one, many]) => {
    const rows = latest(devices.filter((d) => kindOf(d) === kind))
    if (!rows.length) return []
    const names = [...new Set(rows.map((d) => d.name))].filter((n) => n !== one)
    return [{ kind, title: `${rows.length} ${rows.length === 1 ? one : many}`, names: names.slice(0, 2).join(', ') + (names.length > 2 ? ', …' : ''), devices: rows }]
  })
}
