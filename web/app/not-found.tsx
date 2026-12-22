import Link from 'next/link'
export default function NotFound() {
  return <main className="message"><h1>This page isn&apos;t here</h1><Link className="button" href="/">Go to Home</Link></main>
}
