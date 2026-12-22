import type { Metadata } from 'next'
import type { ReactNode } from 'react'
import { AdminShell } from '@/components/admin/Shell'
import { AdminProvider } from '@/lib/admin'
import './admin.css'

export const metadata: Metadata = {
  title: { default: 'Den admin', template: '%s · Den admin' },
  description: 'Folders, keys and devices for Den.',
  appleWebApp: { capable: true, title: 'Den admin', statusBarStyle: 'black' },
}
export default function Layout({ children }: { children: ReactNode }) {
  return <AdminProvider><AdminShell>{children}</AdminShell></AdminProvider>
}
