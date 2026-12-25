'use client'
import { MIN_PASSWORD, useReady } from '@/lib/admin'
import { Field, Form, Head } from './parts'

export function Server() {
  const { state, act, say } = useReady()
  return (
    <>
      <Head title="Server">How this computer appears, and who can manage it.</Head>
      <section className="card"><h2>Name and address</h2>
        <Form name="settings" data={(f) => ({ name: f.get('called'), port: Number(f.get('port')) })}
          done={(f) => (Number(f.get('port')) === state.port ? 'Saved.' : 'Saved. The new port is used after you restart the server.')}>
          {(busy) => (
            <>
              <div className="fields">
                <Field label="Name shown in the apps" name="called" defaultValue={state.name} maxLength={60} autoComplete="off" required />
                <Field label="Port" name="port" type="number" inputMode="numeric" min={1024} max={65535} step={1} autoComplete="off" defaultValue={state.nextPort} required />
              </div>
              {state.nextPort !== state.port && <small>Port {state.nextPort} is used after you restart the server. Until then it stays {state.port}.</small>}
              <div className="actions"><button disabled={busy}>Save</button></div>
            </>
          )}
        </Form>
      </section>
      {state.canStayAwake && (
        <section className="card">
          <label className="line">
            <span className="grow"><b>Keep this computer awake</b><small>It can sleep again when you stop the server.</small></span>
            <input type="checkbox" role="switch" className="switch" checked={state.awake} onChange={(e) => void act('settings', { awake: e.target.checked }, 'Saved.').then((bad) => bad && say(bad))} />
          </label>
        </section>
      )}
      <section className="card"><h2>Admin password</h2>
        <Form name="password" data={(f) => ({ current: f.get('current'), new: f.get('fresh') })} done="The password was changed. Other browsers were signed out." after={(f) => f.reset()}>
          {(busy) => (
            <>
              <input name="user" defaultValue="admin" autoComplete="username" hidden />
              <div className="fields">
                <Field label="Current password" name="current" type="password" autoComplete="current-password" required />
                <Field label="New password" name="fresh" type="password" autoComplete="new-password" minLength={MIN_PASSWORD} maxLength={256} required />
              </div>
              <div className="actions"><button className="quiet" disabled={busy}>Change password</button></div>
            </>
          )}
        </Form>
      </section>
    </>
  )
}
