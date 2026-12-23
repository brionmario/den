import { createMDX } from 'fumadocs-mdx/next';

/** @type {import('next').NextConfig} */
const config = {
  reactStrictMode: true,
  agentRules: false, // The repository's own AGENTS.md has the rules.
  experimental: { agentUpgrade: false },
  output: 'export', // Plain files in out/, for GitHub Pages.
  basePath: process.env.NEXT_PUBLIC_BASE_PATH || '', // "/den" there, nothing with "npm run dev".
  images: { unoptimized: true },
  turbopack: { root: import.meta.dirname },
};

export default createMDX()(config);
