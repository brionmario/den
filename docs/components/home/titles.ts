/** The films and shows on the home page. A drawn cover has the colour of its title, which is set over it; a real poster has its title printed. */
export interface Title { title: string; year: number; colour?: string }

export const TITLES = {
  // Drawn for Den, in public/img/covers.
  odyssey: { title: 'The Odyssey', year: 2026, colour: '#fff' },
  dune: { title: 'Dune: Part Two', year: 2024, colour: '#ffe9c9' },
  oppenheimer: { title: 'Oppenheimer', year: 2023, colour: '#fff' },
  barbie: { title: 'Barbie', year: 2023, colour: '#fff' },
  interstellar: { title: 'Interstellar', year: 2014, colour: '#fff' },
  matrix: { title: 'The Matrix', year: 1999, colour: '#c9ffd6' },
  titanic: { title: 'Titanic', year: 1997, colour: '#fff' },
  jaws: { title: 'Jaws', year: 1975, colour: '#fff' },
  jurassic: { title: 'Jurassic Park', year: 1993, colour: '#f7e6a8' },
  bttf: { title: 'Back to the Future', year: 1985, colour: '#fff' },
  inception: { title: 'Inception', year: 2010, colour: '#fff' },
  sinners: { title: 'Sinners', year: 2025, colour: '#ffd9b8' },
  avatar: { title: 'Avatar', year: 2009, colour: '#dff9ff' },
  topgun: { title: 'Top Gun: Maverick', year: 2022, colour: '#fff' },
  gladiator: { title: 'Gladiator', year: 2000, colour: '#ffe3b0' },
  stranger: { title: 'Stranger Things', year: 2016, colour: '#ff5a4e' },
  pitt: { title: 'The Pitt', year: 2025, colour: '#0f3b46' },
  severance: { title: 'Severance', year: 2022, colour: '#fff' },
  tlou: { title: 'The Last of Us', year: 2023, colour: '#f0ead2' },
  breaking: { title: 'Breaking Bad', year: 2008, colour: '#eaf7c0' },
  friends: { title: 'Friends', year: 1994, colour: '#fff' },
  office: { title: 'The Office', year: 2005, colour: '#1d2b3a' },
  lost: { title: 'Lost', year: 2004, colour: '#fff' },
  thrones: { title: 'Game of Thrones', year: 2011, colour: '#e6eef5' },
  xfiles: { title: 'The X-Files', year: 1993, colour: '#c8ffd8' },
  // Real posters in the public domain, from Wikimedia Commons, in public/img/posters.
  kid: { title: 'The Kid', year: 1921 },
  sherlock: { title: 'Sherlock Jr.', year: 1924 },
  goldrush: { title: 'The Gold Rush', year: 1925 },
  general: { title: 'The General', year: 1926 },
  friday: { title: 'His Girl Friday', year: 1940 },
  haunted: { title: 'House on Haunted Hill', year: 1959 },
  charade: { title: 'Charade', year: 1963 },
} satisfies Record<string, Title>;

export type TitleKey = keyof typeof TITLES;
