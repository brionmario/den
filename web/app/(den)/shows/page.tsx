import { Suspense } from 'react'
import { Browse } from '@/components/Browse'
export const metadata = { title: 'Shows' }
export default function Page() { return <Suspense><Browse kind="series" /></Suspense> }
