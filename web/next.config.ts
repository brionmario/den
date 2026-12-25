import type { NextConfig } from 'next'

const dev = process.env.NODE_ENV === 'development'
/** The folder server that `npm run dev` talks to. */
const server = process.env.DEN_SERVER ?? 'http://127.0.0.1:8642'

const config: NextConfig = {
  // `npm run build` writes plain files to out/, which the folder server serves: no Node.js needed there.
  ...(dev
    ? { rewrites: async () => ['/api/:path*', '/admin/api/:path*', '/file/:path*', '/via/:path*'].map((source) => ({ source, destination: server + source })) }
    : { output: 'export' as const }),
  images: { unoptimized: true },
  poweredByHeader: false,
}
export default config
