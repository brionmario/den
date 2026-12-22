'use client'
import { ago, useReady } from '@/lib/admin'
import { Act, Code, Head, Line } from './parts'

export function Devices() {
  const { state } = useReady()
  return (
    <>
      <Head title="Devices">Everything that can watch from this computer.</Head>
      <Code />
      {state.devices.length ? (
        <section className="card"><h2>Paired devices</h2>
          <ul>{state.devices.map((d) => (
            <Line key={d.id} title={d.name} detail={[d.app || 'App not known', d.watching ? '' : `Last used: ${ago(d.last, state.now)}`].filter(Boolean).join(' · ')}>
              {d.watching && <span className="state ok">Watching now</span>}
              <Act name="device-remove" data={{ id: d.id }} done={`${d.name} was removed.`} sure={{ title: `Remove ${d.name}?`, text: 'It stops playing from here, and has to be paired again with a new code.', label: 'Remove' }}>Remove</Act>
            </Line>
          ))}</ul>
        </section>
      ) : <div className="empty"><p>No device is paired yet.</p></div>}
    </>
  )
}
