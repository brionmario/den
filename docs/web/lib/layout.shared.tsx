import type { BaseLayoutProps } from 'fumadocs-ui/layouts/shared';
import { DenLogo } from '@/components/logo';
import { repo } from './shared';

export function baseOptions(): BaseLayoutProps {
  return {
    nav: { title: <DenLogo height={26} /> },
    links: [
      { text: 'Documentation', url: '/docs' },
      { text: 'Roadmap', url: '/docs/roadmap' },
    ],
    githubUrl: repo,
  };
}
