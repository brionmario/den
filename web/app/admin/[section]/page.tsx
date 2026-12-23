import { Accounts } from '@/components/admin/Accounts'
import { Devices } from '@/components/admin/Devices'
import { Downloads } from '@/components/admin/Downloads'
import { Keys } from '@/components/admin/Keys'
import { Library } from '@/components/admin/Library'
import { Logs } from '@/components/admin/Logs'
import { Requests } from '@/components/admin/Requests'
import { Server } from '@/components/admin/Server'
import { SECTIONS, type Section } from '@/lib/sections'

const PAGES = { library: Library, requests: Requests, downloads: Downloads, keys: Keys, devices: Devices, accounts: Accounts, logs: Logs, server: Server }
type Props = { params: Promise<{ section: Exclude<Section, 'overview'> }> }

export const dynamicParams = false
export const generateStaticParams = () => Object.keys(PAGES).map((section) => ({ section }))
export async function generateMetadata({ params }: Props) {
  const { section } = await params
  return { title: SECTIONS.find((s) => s.id === section)?.name }
}
export default async function Page({ params }: Props) {
  const Shown = PAGES[(await params).section]
  return <Shown />
}
