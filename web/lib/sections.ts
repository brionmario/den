/** The admin's pages, in order. Used by the build too, so it isn't a client file. */
export const SECTIONS = [
  { id: 'overview', icon: 'overview', name: 'Overview', href: '/admin' },
  { id: 'library', icon: 'film', name: 'Library', href: '/admin/library' },
  { id: 'requests', icon: 'requests', name: 'Requests', href: '/admin/requests' },
  { id: 'downloads', icon: 'downloads', name: 'Downloads', href: '/admin/downloads' },
  { id: 'keys', icon: 'keys', name: 'API keys', href: '/admin/keys' },
  { id: 'devices', icon: 'devices', name: 'Devices', href: '/admin/devices' },
  { id: 'accounts', icon: 'accounts', name: 'Accounts', href: '/admin/accounts' },
  { id: 'logs', icon: 'logs', name: 'Logs', href: '/admin/logs' },
  { id: 'server', icon: 'server', name: 'Server', href: '/admin/server' },
] as const
export type Section = (typeof SECTIONS)[number]['id']
