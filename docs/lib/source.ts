import { loader } from 'fumadocs-core/source';
import { lucideIconsPlugin } from 'fumadocs-core/source/lucide-icons';
import { defineDocs } from 'fumadocs-mdx/macro';
import { basePath } from './shared';

const docs = defineDocs({ dir: 'content/docs' });

export const source = loader(docs.toFumadocsSource(), {
  baseUrl: '/docs',
  plugins: [lucideIconsPlugin()],
});

type Page = (typeof source)['$inferPage'];

/** A page's Markdown copy, for people who paste it into an assistant. */
export function markdownOf(page: Page) {
  const segments = [...page.slugs, 'content.md'];
  return { segments, url: `${basePath}/llms.mdx/docs/${segments.join('/')}` };
}

export async function textOf(page: Page) {
  return `# ${page.data.title} (${page.url})\n\n${await page.data.getText('processed')}`;
}
