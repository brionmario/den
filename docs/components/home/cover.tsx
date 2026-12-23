import type { CSSProperties } from 'react';
import { basePath } from '@/lib/shared';
import css from './cover.module.css';
import { TITLES, type Title, type TitleKey } from './titles';

const info = (name: TitleKey): Title => TITLES[name];

/** Where a title's picture is. */
export const art = (name: TitleKey) => `${basePath}/img/${info(name).colour ? `covers/${name}.svg` : `posters/${name}.jpg`}`;

/** A film or show as a 2:3 cover, with its title. */
export function Cover({ name, className = '', style, lazy }: { name: TitleKey; className?: string; style?: CSSProperties; lazy?: boolean }) {
  const { title, colour } = info(name);
  return (
    <div className={`${css.cover} ${className}`} style={style}>
      <img src={art(name)} alt={colour ? '' : title} loading={lazy ? 'lazy' : undefined} decoding="async" />
      {colour ? <b style={{ color: colour }}>{title}</b> : null}
    </div>
  );
}
