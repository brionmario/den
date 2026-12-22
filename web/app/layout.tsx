import type { Metadata, Viewport } from 'next'
import type { ReactNode } from 'react'
import './globals.css'

export const metadata: Metadata = {
  title: { default: 'Den', template: '%s · Den' },
  description: 'Your own theatre, from a folder on your computer.',
  icons: { icon: '/favicon.svg', apple: '/icon.png' },
  appleWebApp: { capable: true, title: 'Den', statusBarStyle: 'black' },
}
export const viewport: Viewport = { themeColor: '#08080a', viewportFit: 'cover' }

export default function Layout({ children }: { children: ReactNode }) {
  return (
    <html lang="en">
      <body>{children}</body>
    </html>
  )
}
