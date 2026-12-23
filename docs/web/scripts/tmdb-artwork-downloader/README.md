# TMDB Artwork Downloader

A Node.js CLI project that downloads TMDB artwork for films and TV shows.

- Covers: **1920 × 1080** (backdrops)
- Thumbnails: **300 × 450** (posters)
- Output: `artwork/Covers`, `artwork/Thumbnails`, and `artwork.zip`

## Requirements

- Node.js 18+
- A TMDB API Read Access Token or v3 API key. This project uses the **v3 API key** in `.env`.

## Setup

```bash
npm install
cp .env.example .env
```

Edit `.env` and set your key:

```dotenv
TMDB_API_KEY=your_actual_tmdb_v3_api_key
```

Do not commit `.env`.

## Usage

Pass each title and year as a repeated argument. Use `--movie` for films and
`--tv` for television shows. The title and year are separated by `|`.

```bash
npm start -- \
  --movie "Oppenheimer|2023" \
  --movie "Barbie|2023" \
  --movie "Interstellar|2014" \
  --tv "The Pitt|2025" \
  --tv "Breaking Bad|2008"
```

You can pass as many `--movie` and `--tv` arguments as needed.

### All requested titles

```bash
npm start -- \
  --movie "Oppenheimer|2023" \
  --movie "Barbie|2023" \
  --movie "Interstellar|2014" \
  --movie "Titanic|1997" \
  --movie "Jurassic Park|1993" \
  --movie "Inception|2010" \
  --movie "Sinners|2025" \
  --movie "Avatar|2009" \
  --movie "Top Gun: Maverick|2022" \
  --movie "Gladiator|2000" \
  --tv "The Pitt|2025" \
  --tv "The Last of Us|2023" \
  --tv "Breaking Bad|2008" \
  --tv "The Office|2005" \
  --tv "Lost|2004" \
  --tv "Game of Thrones|2011" \
  --tv "The X-Files|1993"
```

## Output structure

```text
artwork/
├── Covers/
│   ├── Oppenheimer (2023).jpg
│   └── ...
├── Thumbnails/
│   ├── Oppenheimer (2023).jpg
│   └── ...
└── artwork.zip
```

The ZIP is created at the project root as `artwork.zip` and contains the
`Covers/` and `Thumbnails/` directories.

## Notes

- The script matches both title and release/first-air year.
- It prefers English or language-neutral artwork, then ranks by TMDB votes.
- Images are center-cropped to the exact requested dimensions. This may crop
  some source artwork; it does not stretch images.
- If a title has no matching backdrop or poster, the script reports it and
  continues with the remaining titles.
- Existing files with matching names are overwritten.
- TMDB API usage requires attribution. This product uses the TMDB API but is
  not endorsed or certified by TMDB.
