import type { ReactNode } from 'react'
import type { Animal } from '@/lib/profiles'

/** Each animal's own colours, whatever the profile's accent: the disc from corner to corner, fur, eyes and shade. The same as in Profiles.kt on Android. */
const COLORS: Record<Animal, [top: string, bottom: string, fur: string, dark: string, shade: string]> = {
  Bear: ['#f26a4b', '#b8301f', '#ffd9a0', '#4a1c0c', '#f2b070'],
  Cat: ['#8b6cff', '#5a35db', '#ffc27a', '#2a1608', '#e0863a'],
  Hare: ['#f0609a', '#be2c66', '#fff1f5', '#4a1230', '#f5b8ce'],
  Dog: ['#2e9be0', '#125aa0', '#ffe2b8', '#2b1a10', '#9a5b34'],
  Fox: ['#1fb592', '#075e52', '#ffc08a', '#3a1608', '#d9601a'],
  Owl: ['#3f56c4', '#1c286f', '#e8bc82', '#1e1430', '#ffc93c'],
  Panda: ['#7cc93f', '#2e7d1e', '#ffffff', '#1c1f24', '#d8dce2'],
  Frog: ['#ffe066', '#f5a814', '#237030', '#0e2a12', '#154f1d'],
  Chick: ['#1fa3b8', '#0a5f73', '#ffe04d', '#3a2a05', '#ff8a1f'],
  Mouse: ['#e07bff', '#9a28bd', '#edeff7', '#2a2440', '#ff9ebb'],
}

/** A profile's animal on a disc. Drawn on a square of 100, as in the Android app (Profiles.kt). */
export function Avatar({ animal }: { animal: Animal }) {
  const [top, bottom, fur, dark, shade] = COLORS[animal]
  const id = `disc-${animal}`
  return (
    <svg className="avatar" viewBox="0 0 100 100" aria-hidden="true">
      <defs><linearGradient id={id} x1="0" y1="0" x2="1" y2="1"><stop stopColor={top} /><stop offset="1" stopColor={bottom} /></linearGradient></defs>
      <circle cx="50" cy="50" r="50" fill={`url(#${id})`} />
      <g fill={fur}>{face(animal, fur, dark, shade)}</g>
    </svg>
  )
}

function face(animal: Animal, fur: string, dark: string, shade: string): ReactNode {
  const dot = (x: number, y: number, r: number, c = fur) => <circle cx={x} cy={y} r={r} fill={c} />
  const oval = (x: number, y: number, w: number, h: number, c = fur) => <ellipse cx={x} cy={y} rx={w / 2} ry={h / 2} fill={c} />
  const bar = (x: number, y: number, w: number, h: number, c = fur, turn = '') => <rect x={x - w / 2} y={y} width={w} height={h} rx={w / 2} fill={c} transform={turn || undefined} />
  const shape = (points: string, c = fur) => <polygon points={points} fill={c} />
  const eyes = (y: number, apart = 9, r = 3.5) => <>{dot(50 - apart, y, r, dark)}{dot(50 + apart, y, r, dark)}</>
  const nose = (y: number) => oval(50, y, 10, 7, dark)
  switch (animal) {
    case 'Bear': return <>{dot(32, 34, 12)}{dot(68, 34, 12)}{dot(50, 54, 27)}{eyes(52)}{nose(61)}</>
    case 'Cat': return <>{shape('25,24 46,40 25,58')}{shape('75,24 54,40 75,58')}{oval(50, 55, 52, 46)}{eyes(53, 10)}{nose(62)}</>
    case 'Hare': return <>{bar(38, 14, 13, 44)}{bar(62, 14, 13, 44)}{dot(50, 60, 22)}{eyes(59, 8)}{nose(68)}</>
    case 'Dog': return <>{dot(50, 53, 25)}{bar(28, 30, 15, 38, shade, 'rotate(14 28 34)')}{bar(72, 30, 15, 38, shade, 'rotate(-14 72 34)')}{eyes(50)}{oval(50, 61, 13, 9, dark)}</>
    case 'Fox': return <>{shape('22,22 48,38 26,56')}{shape('78,22 52,38 74,56')}{shape('24,44 76,44 50,82')}{oval(50, 45, 52, 26)}{eyes(49, 11)}{dot(50, 77, 5, dark)}</>
    case 'Owl': return <>{shape('27,22 50,36 27,50')}{shape('73,22 50,36 73,50')}{oval(50, 54, 50, 54)}{dot(40, 48, 10, dark)}{dot(60, 48, 10, dark)}{dot(40, 48, 4)}{dot(60, 48, 4)}{shape('45,59 55,59 50,68', shade)}</>
    case 'Panda': return <>{dot(31, 33, 11, dark)}{dot(69, 33, 11, dark)}{dot(50, 54, 27)}{oval(40, 52, 13, 16, dark)}{oval(60, 52, 13, 16, dark)}{dot(41, 51, 3)}{dot(59, 51, 3)}{nose(64)}</>
    case 'Frog': return <>{dot(34, 35, 13)}{dot(66, 35, 13)}{oval(50, 57, 58, 44)}{dot(34, 35, 5.5, dark)}{dot(66, 35, 5.5, dark)}<rect x="34" y="62" width="32" height="5" rx="2.5" fill={dark} /></>
    case 'Chick': return <>{bar(44, 18, 6, 16)}{bar(54, 16, 6, 18)}{dot(50, 55, 27)}{eyes(50, 12)}{shape('42,57 58,57 50,68', shade)}</>
    case 'Mouse': return <>{dot(29, 35, 16)}{dot(71, 35, 16)}{dot(29, 35, 9, shade)}{dot(71, 35, 9, shade)}{oval(50, 58, 46, 44)}{eyes(55, 8)}{dot(50, 68, 4.5, dark)}</>
  }
}
