'use client'
import type { ReactNode } from 'react'
import { ago, useReady, type Device } from '@/lib/admin'
import { byKind, latest, type Kind } from '@/lib/devices'
import { Icon } from '../icons'
import { Act, Code, Head, Line } from './parts'

export function Devices() {
  const { state } = useReady()
  const groups = byKind(state.devices)
  return (
    <>
      <Head title="Devices">Everything that can watch from this computer.</Head>
      <Code />
      {groups.length ? (
        <section><h2>Paired devices</h2>
          <div className="kinds">
            {groups.map((g) => (
              <Group key={g.kind} art={<Drawing kind={g.kind} />} title={g.title} devices={g.devices}
                detail={[g.names, g.devices[0].watching ? '' : `Last used: ${ago(g.devices[0].last, state.now)}`].filter(Boolean).join(' · ')}>
                {g.devices[0].watching && <span className="state ok">Watching now</span>}
              </Group>
            ))}
            {groups.length > 1 && <Group title="All devices" devices={latest(state.devices)}><span className="total">{state.devices.length}</span></Group>}
          </div>
        </section>
      ) : <div className="empty"><p>No device is paired yet.</p></div>}
    </>
  )
}

/** A row that opens to its devices. */
function Group({ art, title, detail, devices, children }: { art?: ReactNode; title: string; detail?: string; devices: Device[]; children?: ReactNode }) {
  const { state } = useReady()
  return (
    <details>
      <summary><span className="kind">{art}<span className="grow"><b>{title}</b>{detail && <small>{detail}</small>}</span>{children}<Icon name="right" /></span></summary>
      <ul>{devices.map((d) => (
        <Line key={d.id} title={d.name} detail={[d.app || 'App not known', d.watching ? '' : `Last used: ${ago(d.last, state.now)}`].filter(Boolean).join(' · ')}>
          {d.watching && <span className="state ok">Watching now</span>}
          <Act name="device-remove" data={{ id: d.id }} done={`${d.name} was removed.`} sure={{ title: `Remove ${d.name}?`, text: 'It stops playing from here, and has to be paired again with a new code.', label: 'Remove' }}>Remove</Act>
        </Line>
      ))}</ul>
    </details>
  )
}

const LAPTOP = <><rect x="10" y="8" width="36" height="25" rx="2.5" /><path d="M5 37.500h46" /></>
const SHAPES: Record<Kind, ReactNode> = {
  tv: <><rect x="6" y="7" width="44" height="28" rx="3" /><path d="M19 39.500h18" /></>,
  iphone: <><rect x="18" y="3" width="20" height="38" rx="4.500" /><path d="M25.500 7h5" /></>,
  ipad: <><rect x="13" y="4" width="30" height="36" rx="4" /><path d="M25 36.500h6" /></>,
  phone: <><rect x="18" y="3" width="20" height="38" rx="3.500" /><path d="M28 7.200v.100" /></>,
  mac: LAPTOP,
  windows: <><rect x="8" y="5" width="40" height="27" rx="2.500" /><path d="M28 32v6.500M19 39h18" /></>,
  computer: LAPTOP,
  other: <><rect x="7" y="8" width="32" height="23" rx="2.500" /><path d="M14 36h16" /><rect x="34" y="17" width="15" height="23" rx="3" /></>,
}
const Drawing = ({ kind }: { kind: Kind }) => <svg className="drawing" viewBox="0 0 56 44" aria-hidden="true">{SHAPES[kind]}</svg>
