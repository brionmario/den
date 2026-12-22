import { Suspense } from 'react'
import { Browse } from '@/components/Browse'
export const metadata = { title: 'Movies' }
export default function Page() { return <Suspense><Browse kind="movie" /></Suspense> }
