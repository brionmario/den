import { notFound } from 'next/navigation';
import { markdownOf, source, textOf } from '@/lib/source';

export const dynamic = 'force-static';

export async function GET(_: Request, { params }: RouteContext<'/llms.mdx/docs/[[...slug]]'>) {
  const page = source.getPage((await params).slug?.slice(0, -1));
  if (!page) notFound();
  return new Response(await textOf(page), { headers: { 'Content-Type': 'text/markdown' } });
}

export function generateStaticParams() {
  return source.getPages().map((page) => ({ slug: markdownOf(page).segments }));
}
