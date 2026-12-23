import { Cat, Clapperboard, House, Info, Plus, Search, Sofa, Tv, type LucideIcon } from 'lucide-react';
import type { ReactNode } from 'react';
import { DenLogo } from '@/components/logo';
import { basePath } from '@/lib/shared';
import { art, Cover } from './cover';
import type { Device } from './scenes';
import css from './screens.module.css';
import { TITLES, type TitleKey } from './titles';

const TABS: { icon: LucideIcon; name: string }[] = [
  { icon: House, name: 'Home' }, { icon: Clapperboard, name: 'Movies' }, { icon: Tv, name: 'Shows' }, { icon: Sofa, name: 'My Den' }, { icon: Search, name: 'Search' },
];

interface Watching { name: TitleKey; left: string; seen: number }
const MATRIX: Watching = { name: 'matrix', left: '48 min left', seen: 64 };
const SEVERANCE: Watching = { name: 'severance', left: 'S1 E4 · 21 min left', seen: 55 };
const JAWS: Watching = { name: 'jaws', left: '1 h 10 min left', seen: 42 };
const FRIENDS: Watching = { name: 'friends', left: 'S2 E7 · 9 min left', seen: 60 };
const BACK: Watching = { name: 'bttf', left: '36 min left', seen: 68 };

const Me = () => <span className={css.me}><Cat /></span>;
const Play = () => <span className={css.play}><i />Play</span>;
const Round = ({ icon: Icon }: { icon: LucideIcon }) => <span className={css.round}><Icon /></span>;
const Bar = ({ seen }: { seen: number }) => <span className={css.bar}><i style={{ width: `${seen}%` }} /></span>;

/** The logo, the pages in a pill, and who is watching: TV, tablet and browser. */
const TopBar = ({ on }: { on: string }) => (
  <div className={css.top}>
    <DenLogo />
    <div className={css.pages}>{TABS.map(({ name }) => <span key={name} data-on={name === on || undefined}>{name}</span>)}</div>
    <Me />
  </div>
);

/** The same on a phone, where the pages are at the bottom. */
const PhoneBars = () => (
  <>
    <div className={css.top}><DenLogo /><Me /></div>
    <div className={css.tabs}>{TABS.map(({ icon: Icon, name }) => <span key={name}><Icon />{name}</span>)}</div>
  </>
);

const Row = ({ title, names }: { title: string; names: TitleKey[] }) => (
  <div className={css.section}>
    <div className={css.head}>{title}</div>
    <div className={css.row}>{names.map((name) => <Cover key={name} name={name} className={css.cover} />)}</div>
  </div>
);

const Continue = ({ films }: { films: Watching[] }) => (
  <div className={css.section}>
    <div className={css.head}>Continue watching</div>
    <div className={css.row}>
      {films.map(({ name, left, seen }) => (
        <div key={name} className={css.still}>
          <div><img src={art(name)} alt="" /><Bar seen={seen} /></div>
          <strong>{TITLES[name].title}</strong>
          <span>{left}</span>
        </div>
      ))}
    </div>
  </div>
);

const Hero = ({ picture, title, about, story }: { picture: string; title: string; about: string; story?: string }) => (
  <div className={css.hero}>
    <img src={picture} alt="" />
    <div>
      <strong>{title}</strong>
      <span>{about}</span>
      {story ? <p>{story}</p> : null}
      <div className={css.actions}><Play /><Round icon={Plus} /><Round icon={Info} /></div>
    </div>
  </div>
);

const wide = (name: string) => `${basePath}/img/covers/wide-${name}.svg`;

/** The bars stay; the page under them follows `--y`, which the stage sets. */
const Screen = ({ device, bars, children }: { device: Device; bars: ReactNode; children: ReactNode }) => (
  <div className={`${css.screen} ${css[device]}`}>
    <div className={css.shade} />
    {bars}
    <div className={css.page}>{children}</div>
  </div>
);

const MOVIES: TitleKey[] = [
  'odyssey', 'charade', 'goldrush', 'matrix', 'haunted', 'sinners', 'kid', 'interstellar', 'friday', 'jaws', 'general', 'barbie', 'sherlock', 'titanic',
];

/** Den's own screens, drawn from the apps. Sizes are in each device's points. */
export const SCREENS: Record<Device, ReactNode> = {
  tv: (
    <Screen device="tv" bars={<TopBar on="Home" />}>
      <Hero picture={wide('odyssey')} title="The Odyssey" about="2026 · Adventure" story="The war is won. Now a king has to find his way home." />
      <div className={css.over}>
        <Row title="In your folder" names={['odyssey', 'charade', 'dune', 'goldrush', 'haunted', 'matrix', 'friday', 'general']} />
        <Continue films={[MATRIX, SEVERANCE, JAWS, FRIENDS, BACK]} />
        <Row title="Shows" names={['stranger', 'friends', 'severance', 'breaking', 'pitt', 'thrones', 'tlou', 'office']} />
      </div>
    </Screen>
  ),
  browser: (
    <Screen device="browser" bars={<TopBar on="Movies" />}>
      <div className={css.movies}>
        <strong>Movies</strong>
        <div>
          <div className={css.feature}>
            <img src={art('dune')} alt="" />
            <div>
              <small>Added last night</small>
              <strong>Dune: Part Two</strong>
              <span>2024 · Sci-fi</span>
              <div className={css.actions}><Play /><Round icon={Plus} /></div>
            </div>
          </div>
          {MOVIES.map((name) => (
            <div key={name} className={css.movie}><Cover name={name} /><strong>{TITLES[name].title}</strong><span>{TITLES[name].year}</span></div>
          ))}
        </div>
      </div>
    </Screen>
  ),
  ipad: (
    <Screen device="ipad" bars={<TopBar on="Home" />}>
      <Hero picture={wide('dune')} title="Dune: Part Two" about="2024 · Sci-fi" story="The desert has chosen a side." />
      <Continue films={[SEVERANCE, JAWS, FRIENDS, BACK, MATRIX]} />
      <Row title="In your folder" names={['friday', 'odyssey', 'kid', 'haunted', 'inception', 'charade', 'sherlock']} />
      <Row title="Shows" names={['pitt', 'breaking', 'stranger', 'lost', 'tlou', 'office', 'xfiles']} />
    </Screen>
  ),
  iphone: (
    <Screen device="iphone" bars={<PhoneBars />}>
      <div className={css.card}>
        <img src={art('odyssey')} alt="" />
        <div>
          <strong>The Odyssey</strong>
          <span>Movie · Adventure</span>
          <div><Play /><span className={css.add}>+ Watchlist</span></div>
        </div>
      </div>
      <div className={css.section}>
        <div className={css.head}>Continue watching</div>
        <div className={css.row}>
          {([['stranger', 58], ['matrix', 64], ['friends', 32], ['jaws', 42]] as const).map(([name, seen]) => (
            <div key={name} className={css.watching}><Cover name={name} /><Bar seen={seen} /></div>
          ))}
        </div>
      </div>
      <Row title="In your folder" names={['charade', 'dune', 'goldrush', 'friday']} />
      <Row title="Shows" names={['pitt', 'severance', 'breaking', 'thrones']} />
    </Screen>
  ),
  android: (
    <Screen device="android" bars={<PhoneBars />}>
      <Hero picture={art('stranger')} title="Stranger Things" about="2016 · Mystery" />
      <Continue films={[SEVERANCE, MATRIX, FRIENDS]} />
      <Row title="In your folder" names={['haunted', 'sinners', 'general', 'kid']} />
      <Row title="Shows" names={['lost', 'tlou', 'office', 'xfiles']} />
    </Screen>
  ),
};
