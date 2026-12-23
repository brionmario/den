/** The films and shows on the home page. Each has its poster in public/img/posters, with the title printed on it. */
export interface Title { title: string; year: number }

export const TITLES = {
  // From TMDB. These belong to their studios.
  odyssey: { title: 'The Odyssey', year: 2026 },
  dune: { title: 'Dune: Part Two', year: 2024 },
  oppenheimer: { title: 'Oppenheimer', year: 2023 },
  barbie: { title: 'Barbie', year: 2023 },
  interstellar: { title: 'Interstellar', year: 2014 },
  matrix: { title: 'The Matrix', year: 1999 },
  titanic: { title: 'Titanic', year: 1997 },
  jaws: { title: 'Jaws', year: 1975 },
  jurassic: { title: 'Jurassic Park', year: 1993 },
  bttf: { title: 'Back to the Future', year: 1985 },
  inception: { title: 'Inception', year: 2010 },
  sinners: { title: 'Sinners', year: 2025 },
  avatar: { title: 'Avatar', year: 2009 },
  topgun: { title: 'Top Gun: Maverick', year: 2022 },
  gladiator: { title: 'Gladiator', year: 2000 },
  stranger: { title: 'Stranger Things', year: 2016 },
  pitt: { title: 'The Pitt', year: 2025 },
  severance: { title: 'Severance', year: 2022 },
  tlou: { title: 'The Last of Us', year: 2023 },
  breaking: { title: 'Breaking Bad', year: 2008 },
  friends: { title: 'Friends', year: 1994 },
  office: { title: 'The Office', year: 2005 },
  lost: { title: 'Lost', year: 2004 },
  thrones: { title: 'Game of Thrones', year: 2011 },
  xfiles: { title: 'The X-Files', year: 1993 },
  // In the public domain, from Wikimedia Commons.
  kid: { title: 'The Kid', year: 1921 },
  sherlock: { title: 'Sherlock Jr.', year: 1924 },
  goldrush: { title: 'The Gold Rush', year: 1925 },
  general: { title: 'The General', year: 1926 },
  friday: { title: 'His Girl Friday', year: 1940 },
  haunted: { title: 'House on Haunted Hill', year: 1959 },
  charade: { title: 'Charade', year: 1963 },
} satisfies Record<string, Title>;

export type TitleKey = keyof typeof TITLES;
