'use client'
import { useEffect, useRef, useState, type InputHTMLAttributes } from 'react'
import { Icon } from './icons'

/** A box for a password or a key, with an eye that shows what was typed. Sending the form hides it again. */
export function Secret({ what = 'password', ...input }: { what?: string } & Omit<InputHTMLAttributes<HTMLInputElement>, 'type'>) {
  const box = useRef<HTMLInputElement>(null)
  const [shown, setShown] = useState(false)
  useEffect(() => {
    const form = box.current?.form
    const hide = () => setShown(false)
    form?.addEventListener('submit', hide)
    return () => form?.removeEventListener('submit', hide)
  }, [])
  return (
    <span className="secret">
      <input autoCapitalize="none" autoCorrect="off" spellCheck={false} {...input} ref={box} type={shown ? 'text' : 'password'} />
      {/* Pressing it leaves the cursor in the box. */}
      <button type="button" className="eye" aria-label={`${shown ? 'Hide' : 'Show'} ${what}`} onMouseDown={(e) => e.preventDefault()} onClick={() => setShown(!shown)}><Icon name={shown ? 'eyeOff' : 'eye'} /></button>
    </span>
  )
}
