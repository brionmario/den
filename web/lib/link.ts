import type { Title } from './catalog'

export const linkTo = (t: Title) => `/title?kind=${t.kind}&id=${encodeURIComponent(t.id)}`
