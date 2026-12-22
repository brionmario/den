import type { ReactNode } from 'react'
import { Shell } from '@/components/Shell'
import { DenProvider } from '@/lib/den'
import { ProfileProvider } from '@/lib/profiles'

export default function Layout({ children }: { children: ReactNode }) {
  return <ProfileProvider><DenProvider><Shell>{children}</Shell></DenProvider></ProfileProvider>
}
