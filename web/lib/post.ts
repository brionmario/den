/** Asks the computer for something. `pass` is what a private profile's password opened. */
export const post = (path: string, body: unknown, pass = '', keepalive = false) =>
  fetch(path, { method: 'POST', keepalive, headers: { 'Content-Type': 'application/json', ...(pass && { 'X-Den-Open': pass }) }, body: JSON.stringify(body) })
