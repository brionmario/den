import type { CSSProperties } from 'react';
import { basePath } from '@/lib/shared';
import css from './cover.module.css';
import { TITLES, type TitleKey } from './titles';

/** Where a title's poster is. */
export const art = (name: TitleKey) => `${basePath}/img/posters/${name}.jpg`;

/** Where a wide picture is. */
export const still = (name: string) => `${basePath}/img/stills/${name}.webp`;

/** A film or show's poster, 2:3. */
export function Cover({ name, className = '', style, lazy }: { name: TitleKey; className?: string; style?: CSSProperties; lazy?: boolean }) {
  return (
    <div className={`${css.cover} ${className}`} style={style}>
      <img src={art(name)} alt={TITLES[name].title} loading={lazy ? 'lazy' : undefined} decoding="async" />
    </div>
  );
}
