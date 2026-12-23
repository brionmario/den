// Checks the built site: every link, picture and #heading it points at in itself has to be there. Run after "npm run build".
import { existsSync, readdirSync, readFileSync, statSync } from 'node:fs';
import { join } from 'node:path';

const out = join(import.meta.dirname, '..', 'out');
const base = process.env.NEXT_PUBLIC_BASE_PATH || '';
const pages = readdirSync(out, { recursive: true }).filter((f) => f.endsWith('.html'));
const file = (path) =>
  [path, `${path}.html`, join(path, 'index.html')].map((p) => join(out, p)).find((p) => existsSync(p) && statSync(p).isFile());
const ids = (html) => new Set([...html.matchAll(/ id="([^"]+)"/g)].map((m) => m[1]));

let count = 0;
const wrong = new Set();
for (const page of pages) {
  const html = readFileSync(join(out, page), 'utf8');
  for (const [, link] of html.matchAll(/ (?:href|src)="([/#][^"]*)"/g)) {
    count++;
    const [path, hash] = link.split('#');
    if (path && path !== base && !path.startsWith(`${base}/`)) wrong.add(`${page}: ${link} is outside ${base}`);
    const target = path ? file(decodeURI(path.slice(base.length).split('?')[0]) || '/') : join(out, page);
    if (!target) wrong.add(`${page}: ${link} isn't there`);
    else if (hash && target.endsWith('.html') && !ids(readFileSync(target, 'utf8')).has(decodeURIComponent(hash))) wrong.add(`${page}: ${link} has no such heading`);
  }
}
console.log(`${count} links in ${pages.length} pages, ${wrong.size} wrong`);
for (const line of wrong) console.log(`  ${line}`);
process.exit(wrong.size || !count ? 1 : 0);
