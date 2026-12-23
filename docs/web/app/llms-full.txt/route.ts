import { source, textOf } from '@/lib/source';

export const dynamic = 'force-static';

export async function GET() {
  return new Response((await Promise.all(source.getPages().map(textOf))).join('\n\n'));
}
