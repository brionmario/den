#!/usr/bin/env node

import "dotenv/config";
import fs from "node:fs/promises";
import path from "node:path";
import process from "node:process";
import archiver from "archiver";
import sharp from "sharp";

const API_BASE = "https://api.themoviedb.org/3";
const IMAGE_BASE = "https://image.tmdb.org/t/p";
const OUTPUT_DIR = path.resolve("artwork");
const ZIP_PATH = path.resolve("artwork.zip");
const COVER_SIZE = { width: 1920, height: 1080 };
const THUMBNAIL_SIZE = { width: 300, height: 450 };

function usage() {
  console.log(`
TMDB Artwork Downloader

Usage:
  npm start -- --movie "Title|Year" --tv "Show Title|Year"

Options:
  --movie  Film title and release year (repeatable)
  --tv     TV show title and first-air year (repeatable)
  --help   Show this help

Example:
  npm start -- --movie "Oppenheimer|2023" --tv "The Pitt|2025"
`);
}

function parseArgs(argv) {
  const items = [];

  for (let i = 0; i < argv.length; i += 1) {
    const arg = argv[i];

    if (arg === "--help" || arg === "-h") {
      usage();
      process.exit(0);
    }

    if (arg !== "--movie" && arg !== "--tv") {
      throw new Error(`Unknown argument: ${arg}`);
    }

    const value = argv[i + 1];
    if (!value || value.startsWith("--")) {
      throw new Error(`Missing value after ${arg}. Expected "Title|Year".`);
    }
    i += 1;

    const separator = value.lastIndexOf("|");
    if (separator < 1) {
      throw new Error(`Invalid item "${value}". Expected "Title|Year".`);
    }

    const title = value.slice(0, separator).trim();
    const yearText = value.slice(separator + 1).trim();
    const year = Number(yearText);

    if (!title || !/^\d{4}$/.test(yearText) || !Number.isInteger(year)) {
      throw new Error(`Invalid item "${value}". Expected a title and 4-digit year.`);
    }

    items.push({
      type: arg === "--movie" ? "movie" : "tv",
      title,
      year,
    });
  }

  if (items.length === 0) {
    throw new Error("No titles supplied. Pass one or more --movie or --tv arguments.");
  }

  return items;
}

async function tmdbRequest(endpoint, apiKey, params = {}) {
  const url = new URL(`${API_BASE}${endpoint}`);
  url.searchParams.set("api_key", apiKey);

  for (const [key, value] of Object.entries(params)) {
    if (value !== undefined && value !== null) {
      url.searchParams.set(key, String(value));
    }
  }

  const response = await fetch(url, {
    headers: { "User-Agent": "tmdb-artwork-downloader/1.0" },
  });

  if (!response.ok) {
    const body = await response.text();
    throw new Error(`TMDB API returned ${response.status}: ${body.slice(0, 400)}`);
  }

  return response.json();
}

function findMatchingTitle(results, item) {
  const dateField = item.type === "movie" ? "release_date" : "first_air_date";
  const nameField = item.type === "movie" ? "title" : "name";

  const yearMatches = (results ?? []).filter((result) =>
    result[dateField]?.slice(0, 4) === String(item.year)
  );

  if (yearMatches.length === 0) return null;

  const exactMatches = yearMatches.filter((result) =>
    result[nameField]?.trim().toLocaleLowerCase() === item.title.toLocaleLowerCase()
  );

  const candidates = exactMatches.length > 0 ? exactMatches : yearMatches;
  return candidates.sort((a, b) => (b.popularity ?? 0) - (a.popularity ?? 0))[0];
}

function chooseArtwork(images = []) {
  if (images.length === 0) return null;

  const languageScore = (image) => {
    if (image.iso_639_1 === "en") return 2;
    if (image.iso_639_1 === null) return 1;
    return 0;
  };

  return [...images].sort((a, b) =>
    languageScore(b) - languageScore(a) ||
    (b.vote_count ?? 0) - (a.vote_count ?? 0) ||
    (b.vote_average ?? 0) - (a.vote_average ?? 0)
  )[0];
}

async function downloadImage(filePath) {
  const response = await fetch(`${IMAGE_BASE}/original${filePath}`);

  if (!response.ok) {
    throw new Error(`Image download returned HTTP ${response.status}`);
  }

  return Buffer.from(await response.arrayBuffer());
}

function safeFilename(title, year) {
  return `${title} (${year})`.replace(/[<>:"/\\|?*\x00-\x1F]/g, "_");
}

async function saveImage(buffer, destination, dimensions) {
  await sharp(buffer)
    .rotate()
    .resize(dimensions.width, dimensions.height, {
      fit: "cover",
      position: "centre",
    })
    .jpeg({ quality: 94, mozjpeg: true })
    .toFile(destination);
}

async function processTitle(item, apiKey, directories) {
  const { type, title, year } = item;
  console.log(`\n[${type.toUpperCase()}] ${title} (${year})`);

  const search = await tmdbRequest(`/search/${type}`, apiKey, {
    query: title,
    language: "en-US",
    include_adult: false,
    page: 1,
  });

  const match = findMatchingTitle(search.results, item);
  if (!match) {
    throw new Error(`No TMDB match found for "${title}" (${year}).`);
  }

  console.log(`  TMDB match: ${match[type === "movie" ? "title" : "name"]} (ID ${match.id})`);

  const imageResults = await tmdbRequest(`/${type}/${match.id}/images`, apiKey, {
    include_image_language: "en,null",
  });

  const backdrop = chooseArtwork(imageResults.backdrops);
  const poster = chooseArtwork(imageResults.posters);
  const filename = `${safeFilename(title, year)}.jpg`;
  let downloaded = 0;

  if (backdrop) {
    const buffer = await downloadImage(backdrop.file_path);
    await saveImage(buffer, path.join(directories.covers, filename), COVER_SIZE);
    console.log("  ✓ Cover saved (1920 × 1080)");
    downloaded += 1;
  } else {
    console.log("  ! No backdrop available");
  }

  if (poster) {
    const buffer = await downloadImage(poster.file_path);
    await saveImage(buffer, path.join(directories.thumbnails, filename), THUMBNAIL_SIZE);
    console.log("  ✓ Thumbnail saved (300 × 450)");
    downloaded += 1;
  } else {
    console.log("  ! No poster available");
  }

  if (downloaded === 0) {
    throw new Error("TMDB returned no usable backdrop or poster.");
  }
}

function createZip(sourceDirectory, zipPath) {
  return new Promise((resolve, reject) => {
    const output = fsSyncCreateWriteStream(zipPath);
    const archive = archiver("zip", { zlib: { level: 9 } });

    output.on("close", resolve);
    output.on("error", reject);
    archive.on("warning", (error) => {
      if (error.code === "ENOENT") console.warn(error.message);
      else reject(error);
    });
    archive.on("error", reject);

    archive.pipe(output);
    archive.directory(path.join(sourceDirectory, "Covers"), "Covers");
    archive.directory(path.join(sourceDirectory, "Thumbnails"), "Thumbnails");
    archive.finalize();
  });
}

// Kept separate so ZIP output can be streamed without loading it into memory.
import { createWriteStream as fsSyncCreateWriteStream } from "node:fs";

async function main() {
  const apiKey = process.env.TMDB_API_KEY?.trim();
  if (!apiKey || apiKey === "your_tmdb_v3_api_key_here") {
    throw new Error("TMDB_API_KEY is missing. Copy .env.example to .env and add your TMDB v3 API key.");
  }

  const items = parseArgs(process.argv.slice(2));
  const directories = {
    covers: path.join(OUTPUT_DIR, "Covers"),
    thumbnails: path.join(OUTPUT_DIR, "Thumbnails"),
  };

  await fs.mkdir(directories.covers, { recursive: true });
  await fs.mkdir(directories.thumbnails, { recursive: true });

  const failures = [];
  let successCount = 0;

  console.log(`Starting artwork download for ${items.length} title(s).`);

  for (const item of items) {
    try {
      await processTitle(item, apiKey, directories);
      successCount += 1;
    } catch (error) {
      console.error(`  ✗ ${error.message}`);
      failures.push(`${item.title} (${item.year})`);
    }
  }

  await createZip(OUTPUT_DIR, ZIP_PATH);

  console.log("\n==================================");
  console.log(`Processed successfully: ${successCount}/${items.length}`);
  console.log(`Artwork directory: ${OUTPUT_DIR}`);
  console.log(`ZIP archive: ${ZIP_PATH}`);

  if (failures.length > 0) {
    console.log("\nFailed titles:");
    for (const title of failures) console.log(`  - ${title}`);
  }

  console.log("\nThis product uses the TMDB API but is not endorsed or certified by TMDB.");
}

main().catch((error) => {
  console.error(`\nError: ${error.message}`);
  process.exitCode = 1;
});
