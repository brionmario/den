"""Gets films that are free to share, with Torrentio and torrent-api-py combined.

Both sources are searched: Torrentio by IMDb ID (exact film match), torrent-api-py by
title (Pirate Bay + others). Candidates from both merge into one pool so the picker
shows the best from each source side by side — a small 1080p can rank above a 4K remux.
Each choice carries `source`, `source_label`, `seeders`, `leechers`, `resolution` and
`quality` for the picker line.
Tries Seedr first (set SEEDR_EMAIL and SEEDR_PASSWORD); falls back to transmission-cli.
Needs: transmission-cli (brew install transmission-cli) and torrent-api-py (see requirements.txt).
"""
import base64
import json
import os
import pty
import re
import shutil
import signal
import socket
import subprocess
import threading
import time
import unicodedata
import urllib.parse
import urllib.request
from pathlib import Path

from den_provider import progress, orders

IMDB_SUGGEST = "https://v2.sg.media-imdb.com/suggestion/t/{id}.json"
TORRENTIO_BASE = "https://torrentio.strem.fun"
SEEDR_API = "https://www.seedr.cc/rest"

LARGEST = 6 * 1000 ** 3
LONGEST = 3 * 3600
UPLOAD = 50

STRONG_MATCH = 82
WEAK_MATCH = 55
MIN_SEEDERS = 1
MAX_CHOICES = 20

SEEDR_LOCK = threading.Lock()
SEEDR_POLL_INTERVAL = 5
SEEDR_TIMEOUT = 600

GENERIC_SUFFIXES = (
    "web series", "the series", "series", "collection", "the movie",
    "movie", "film", "complete", "full movie", "official",
)

STOPWORDS = {
    "the", "a", "an", "of", "and", "or", "in", "on", "at", "to", "for",
    "web", "series", "movie", "film", "collection", "complete", "full",
    "official", "part", "vol", "volume",
}

UA = {"User-Agent": "Mozilla/5.0 (compatible; PirateSearch/1.0)"}

SITES = "piratebay,yts,therarbg,tgx,kickass,limetorrent,bitsearch"

TRACKERS = [
    "udp://tracker.opentrackr.org:1337/announce",
    "udp://open.tracker.cl:1337/announce",
    "udp://tracker.openbittorrent.com:6969/announce",
    "udp://tracker.torrent.eu.org:451/announce",
    "udp://exodus.desync.com:6969/announce",
    "udp://open.stealth.si:80/announce",
]

SOURCE_LABELS = {
    "torrentio": "Torrentio",
    "piratebay": "The Pirate Bay",
    "yts": "YTS",
    "therarbg": "TheRARBG",
    "tgx": "TorrentGalaxy",
    "kickass": "KickAss",
    "limetorrent": "LimeTorrents",
    "bitsearch": "Bitsearch",
    "eztv": "EZTV",
    "1337x": "1337x",
    "torrent9": "Torrent9",
    "torrentproject": "TorrentProject",
    "yggtorrent": "YggTorrent",
    "torrentz2": "Torrentz2",
}


def build_magnet(info_hash, name):
    base = f"magnet:?xt=urn:btih:{info_hash}&dn={urllib.parse.quote(name)}"
    return base + "".join(f"&tr={urllib.parse.quote(t)}" for t in TRACKERS)


def run(ask, save):
    found = process(ask)
    if isinstance(found, list):
        return found
    if found:
        print("Saving it in the shared folder.")
        save(found)


def process(ask):
    print("Starting multi-source provider (Torrentio + torrent-api-py combined, Seedr first).")
    print(f"Ask: kind={ask.get('kind')!r} title={ask.get('title')!r} year={ask.get('year')!r} "
          f"id={ask.get('id')!r} choice={ask.get('choice')!r}")
    print(f"Preferences: format={ask.get('format')!r} size_max={ask.get('size_max')!r} "
          f"size_from={ask.get('size_from')!r} size_to={ask.get('size_to')!r} "
          f"season={ask.get('season')!r} episode={ask.get('episode')!r} have={ask.get('have')!r}")

    started = _started(ask)
    if started:
        print("Den was restarted, so this download carries on.")
        return download(started, ask)

    if ask.get("kind") not in (None, "movie", "tv"):
        print(f"Not a movie or TV show (kind={ask.get('kind')!r}), so nothing to offer here.")
        return None

    if not ask.get("title") and ask.get("id"):
        print(f"No title given, resolving id={ask['id']!r}.")
        resolved = resolve_id(ask["id"])
        if resolved:
            ask = dict(ask)
            ask["title"] = resolved.get("title") or ask.get("title")
            ask["year"] = resolved.get("year") or ask.get("year")
            if resolved.get("director"):
                ask["director"] = resolved["director"]
            if ask.get("kind") is None and resolved.get("kind"):
                ask["kind"] = resolved["kind"]
            print(f"Resolved: title={ask['title']!r} year={ask['year']!r} "
                  f"kind={ask.get('kind')!r} director={ask.get('director')!r}")
        else:
            print("Could not resolve the id to a title.")

    if ask.get("choice"):
        print("Owner picked choice; fetching that one.")
        torrent = fetch_by_choice(ask["choice"])
        if torrent:
            return _fetch(torrent, Path(ask["work"]), ask)
        print("That choice could not be decoded; searching again.")

    result = combined_search(ask)
    if result is None:
        print("No matching torrent found from any source.")
        return None
    if isinstance(result, list):
        print(f"Returning {len(result)} choices for the user to pick from.")
        return result
    return _fetch(result, Path(ask["work"]), ask)


def combined_search(ask):
    """Search Torrentio (if IMDb ID) and torrent-api-py into one pool.
    Return a strong-match torrent, a list of choices, or None."""
    pool = {}

    imdb_id = ask.get("id")
    if imdb_id and re.fullmatch(r"tt\d+", str(imdb_id)):
        strong = torrentio_search(ask, imdb_id, pool)
        if strong:
            return finalize(strong)

    strong = title_search(ask, pool)
    if strong:
        return finalize(strong)

    if not pool:
        print("No candidates from any source; trying permissive fallback.")
        return permissive_choices(ask, plain(ask["title"]))

    return choose_from_pool(pool, ask)


def _fetch(torrent, work, ask):
    local = seedr_download(torrent, work)
    if local:
        return local
    print("Seedr failed; falling back to transmission-cli.")
    return download(torrent, ask)


def _started(ask):
    """The torrent this request was getting when Den was restarted, so it isn't searched for again and another one chosen."""
    try:
        torrent = json.loads(Path(ask["keep"], "torrent.json").read_text("utf-8"))
        return torrent if torrent["magnet"] else None
    except (OSError, ValueError, KeyError, TypeError):
        return None


# ---------------------------------------------------------------------------
# Torrentio (by IMDb ID) — fills the shared pool
# ---------------------------------------------------------------------------

def _torrentio_url(media_type, imdb_id, season=None, episode=None):
    if media_type == "movie":
        return f"{TORRENTIO_BASE}/stream/movie/{imdb_id}.json"
    if season is not None and episode is not None:
        return f"{TORRENTIO_BASE}/stream/series/{imdb_id}:{season}:{episode}.json"
    return None


def _torrentio_streams(media_type, imdb_id, season=None, episode=None):
    url = _torrentio_url(media_type, imdb_id, season, episode)
    if not url:
        return []
    try:
        req = urllib.request.Request(url, headers=UA)
        with urllib.request.urlopen(req, timeout=20) as resp:
            data = json.load(resp)
    except Exception as e:
        print(f"  [torrentio] request failed: {type(e).__name__}: {e}")
        return []
    return data.get("streams") or []


def _parse_torrentio_title(title):
    seeders = 0
    size_bytes = 0
    resolution = ""
    if not title:
        return seeders, size_bytes, resolution
    m = re.search(r"👤\s*(\d+)", title)
    if m:
        seeders = int(m.group(1))
    m = re.search(r"💾\s*([\d.]+)\s*(GB|MB|KB)", title, re.IGNORECASE)
    if m:
        num = float(m.group(1))
        unit = m.group(2).upper()
        mult = {"GB": 1000 ** 3, "MB": 1000 ** 2, "KB": 1000}.get(unit, 0)
        size_bytes = int(num * mult)
    m = re.search(r"\b(4K|2160p|1080p|720p|480p)\b", title, re.IGNORECASE)
    if m:
        resolution = m.group(1).lower()
    return seeders, size_bytes, resolution


def _torrentio_stream_to_candidate(stream, ask):
    info_hash = (stream.get("infoHash") or "").upper()
    if not info_hash:
        return None
    name = stream.get("title") or stream.get("name") or ""
    filename = name.split("\n")[0].strip() if name else ""
    if not filename:
        filename = stream.get("name") or info_hash[:12]

    want_words = set(plain(ask["title"]).split())
    cand_words = set(plain(filename).split())
    if not want_words:
        return None
    if len(want_words & cand_words) / len(want_words) < 0.6:
        return None

    seeders, size_bytes, resolution = _parse_torrentio_title(name)
    if seeders < MIN_SEEDERS:
        return None
    size_max = ask.get("size_max")
    if size_max is not None and size_bytes and size_bytes > size_max:
        return None

    fl = filename.lower()

    res_score = 0
    if "2160p" in fl or "4k" in fl:
        res_score = 40
    elif "1080p" in fl:
        res_score = 35
    elif "720p" in fl:
        res_score = 20
    elif "480p" in fl:
        res_score = 5

    source_score = 0
    if "bluray" in fl or "blu-ray" in fl or "bdrip" in fl:
        source_score = 12
    elif "brrip" in fl:
        source_score = 10
    elif "web-dl" in fl or "webdl" in fl:
        source_score = 8
    elif "dvdrip" in fl or "dvd" in fl:
        source_score = 5
    elif "hdtv" in fl:
        source_score = 3

    gb = size_bytes / (1000 ** 3) if size_bytes else 0
    if gb == 0:
        size_score = 0
    elif gb < 0.7:
        size_score = 1
    elif gb <= 4:
        size_score = 10
    elif gb <= 8:
        size_score = 6
    elif gb <= 15:
        size_score = 2
    else:
        size_score = -5   # remuxes and huge untouched go down

    codec_score = 1 if ("x265" in fl or "hevc" in fl) else 0

    lang_penalty = 0
    if re.search(r"\bvo\b", fl) or "schemer" in fl:
        lang_penalty = -8
    if "hindi" in fl and "english" not in fl:
        lang_penalty -= 5
    if "rus" in fl and "eng" not in fl and "english" not in fl:
        lang_penalty -= 5

    quality_score = res_score + source_score + size_score + codec_score + lang_penalty

    seeders_bonus = min(seeders / 100, 1) * 8
    final = max(0, quality_score) * 1.1 + seeders_bonus

    return {
        "name": filename,
        "info_hash": info_hash,
        "seeders": seeders,
        "leechers": 0,
        "size_bytes": size_bytes,
        "category": 201,
        "source": "torrentio",
        "ext": ext_of(filename),
        "resolution": resolution,
        "_fuzzy": round(final, 1),
        "_final": round(final, 2),
        "magnet": build_magnet(info_hash, filename),
    }


def torrentio_search(ask, imdb_id, pool):
    """Add Torrentio candidates to `pool`. Return the strongest candidate if it's a
    clear strong match, otherwise None (the picker will show everything)."""
    kind = (ask.get("kind") or "movie").lower()
    print(f"Torrentio: looking up {kind} {imdb_id}")

    if kind == "tv":
        season = ask.get("season") or 1
        episode = ask.get("episode") or 1
        streams = _torrentio_streams("tv", imdb_id, season=season, episode=episode)
    else:
        streams = _torrentio_streams("movie", imdb_id)

    if not streams:
        print("  [torrentio] no streams.")
        return None
    print(f"  [torrentio] {len(streams)} streams.")

    added = []
    for s in streams:
        c = _torrentio_stream_to_candidate(s, ask)
        if not c:
            continue
        h = c["info_hash"]
        if h in pool:
            if c["_final"] > pool[h]["_final"]:
                pool[h] = c
            continue
        pool[h] = c
        added.append(c)

    if not added:
        print("  [torrentio] no candidates after filtering.")
        return None
    print(f"  [torrentio] {len(added)} candidates added to pool.")
    added.sort(key=lambda c: c["_final"], reverse=True)
    best = added[0]
    print(f"  [torrentio] best: {best['name']!r} (seeders={best['seeders']}, "
          f"size={best['size_bytes']}, final={best['_final']})")

    if best["_final"] >= STRONG_MATCH and best["seeders"] >= 5:
        close = [c for c in added if best["_final"] - c["_final"] < 10]
        if len(close) == 1:
            print(f"  [torrentio] strong clear match; auto-picking.")
            return best
    return None


# ---------------------------------------------------------------------------
# Title-based fallback (torrent-api-py) — fills the same pool
# ---------------------------------------------------------------------------

def _sdk_search(query):
    try:
        import torrent_api
    except ImportError:
        print("  [torrent-api] not installed. Run: python3 server/den_provider.py --install torrents")
        return []

    try:
        result = torrent_api.search(query, site=SITES, limit=50)
    except Exception as e:
        print(f"  [torrent-api] error: {type(e).__name__}: {e}")
        return []

    out = []
    for t in result.data:
        info_hash = (getattr(t, "hash", None) or "").upper()
        if not info_hash:
            continue
        found_on = getattr(t, "found_on", None) or []
        source = found_on[0] if found_on else "?"
        out.append({
            "name": getattr(t, "name", "") or "",
            "info_hash": info_hash,
            "seeders": getattr(t, "seeders", 0) or 0,
            "leechers": getattr(t, "leechers", 0) or 0,
            "size_bytes": getattr(t, "size_bytes", 0) or 0,
            "category": 201,
            "source": source,
        })
    return out


def title_search(ask, pool):
    """Search torrent-api-py and add candidates to `pool`. Return the strongest
    candidate if clear, otherwise None."""
    title = ask["title"]
    year = str(ask["year"]) if ask.get("year") else None
    director = ask.get("director") or ask.get("artist") or ask.get("creator")
    words = plain(title)
    kind = ask.get("kind") or "movie"

    queries = build_queries(title, year, director, words, kind=kind)

    for label, query in queries:
        print(f"Query [{label}]: {query!r}")
        raw = _sdk_search(query)
        if not raw:
            print(f"  [torrent-api] no results")
            continue
        print(f"  [torrent-api] {len(raw)} raw results")

        hits = score_results(raw, ask, pool)
        if hits:
            print(f"    {len(hits)} scored above threshold")
            best = max(hits, key=lambda c: c["_final"])
            if best["_fuzzy"] >= STRONG_MATCH and best["seeders"] >= 5:
                close = [c for c in hits if best["_final"] - c["_final"] < 10]
                if len(close) == 1:
                    print(f"  [torrent-api] strong clear match; auto-picking.")
                    return best
        else:
            print(f"    none above threshold")

    return None


def permissive_choices(ask, words):
    candidates_words = [w for w in words.split() if w not in STOPWORDS and len(w) > 2]
    if not candidates_words:
        candidates_words = words.split()
    if not candidates_words:
        print("  No usable words.")
        return None
    query = max(candidates_words, key=len)
    print(f"  Permissive query: {query!r}")

    size_max = ask.get("size_max")
    raw = _sdk_search(query)
    if not raw:
        print("  [torrent-api] permissive returned nothing.")
        return None
    print(f"  [torrent-api] {len(raw)} raw results")

    all_candidates = []
    for item in raw:
        if not item.get("name") or not item.get("info_hash"):
            continue
        size = item.get("size_bytes", 0)
        if not (0 < size <= LARGEST):
            continue
        if size_max is not None and size > size_max:
            continue
        if item.get("seeders", 0) < MIN_SEEDERS:
            continue
        availability = min(item.get("seeders", 0) / 100, 1) * 5
        all_candidates.append({
            "name": item["name"],
            "info_hash": item["info_hash"],
            "seeders": item.get("seeders", 0),
            "leechers": item.get("leechers", 0),
            "size_bytes": size,
            "category": item.get("category", 0),
            "source": item.get("source", "?"),
            "ext": ext_of(item["name"]),
            "resolution": _resolution_of(item["name"]),
            "_fuzzy": 50.0,
            "_final": round(50 + availability, 2),
            "magnet": build_magnet(item["info_hash"], item["name"]),
        })

    if not all_candidates:
        print("  No permissive candidates after filtering.")
        return None

    deduped = {}
    for c in all_candidates:
        deduped.setdefault(c["info_hash"], c)
    merged = sorted(deduped.values(), key=lambda c: (c["_final"], c["seeders"]), reverse=True)
    print(f"  Permissive fallback found {len(merged)} candidates; returning choices.")
    return make_choices(merged, ask)


def choose_from_pool(pool, ask):
    all_candidates = list(pool.values())
    all_candidates.sort(key=lambda c: (c["_final"], c["seeders"]), reverse=True)
    best = all_candidates[0]
    print(f"Best across all sources: {best['name']!r} (src={best.get('source')}, "
          f"fuzzy={best['_fuzzy']}, final={best['_final']}, seeders={best['seeders']})")

    if best["_fuzzy"] < WEAK_MATCH:
        print(f"Best fuzzy {best['_fuzzy']} below weak threshold {WEAK_MATCH}.")
        return None

    close = [c for c in all_candidates if best["_final"] - c["_final"] < 10]
    if best["_fuzzy"] < STRONG_MATCH or len(close) > 1:
        print(f"Not a clear strong match (fuzzy={best['_fuzzy']}, close={len(close)}); "
              f"returning choices from the combined pool.")
        return make_choices(all_candidates, ask)

    return finalize(best)


def _resolution_of(name):
    """Extract 4K/1080p/720p/480p from a filename, or None."""
    fl = name.lower()
    if "2160p" in fl or "4k" in fl:
        return "4K"
    if "1080p" in fl:
        return "1080p"
    if "720p" in fl:
        return "720p"
    if "480p" in fl:
        return "480p"
    return None


def _quality_of(name):
    """Extract the release quality word from a filename, or None."""
    fl = name.lower()
    if "remux" in fl:
        return "Remux"
    if "bluray" in fl or "blu-ray" in fl or "bdrip" in fl:
        return "Blu-ray"
    if "brrip" in fl:
        return "BRRip"
    if "web-dl" in fl or "webdl" in fl or "webrip" in fl:
        return "WEB-DL"
    if "dvdrip" in fl or "dvd" in fl:
        return "DVDRip"
    if "hdtv" in fl:
        return "HDTV"
    return None


def make_choices(candidates, ask):
    choices = []
    seen = set()
    for c in candidates:
        if c["info_hash"] in seen:
            continue
        seen.add(c["info_hash"])
        payload = json.dumps({
            "h": c["info_hash"],
            "n": c["name"],
            "s": c["size_bytes"],
            "sd": c["seeders"],
        }, separators=(",", ":")).encode("utf-8")
        choice_id = base64.urlsafe_b64encode(payload).decode("ascii")
        src = c.get("source", "?")
        choices.append({
            "id": choice_id,
            "name": c["name"],
            "size": c["size_bytes"],
            "seeders": c["seeders"],
            "leechers": c.get("leechers") or None,  # 0 is also what a source that doesn't say gives.
            "resolution": c.get("resolution") or _resolution_of(c["name"]),
            "quality": _quality_of(c["name"]),
            "source": src,
            "source_label": SOURCE_LABELS.get(src, src.title() if src else "Other"),
        })
        if len(choices) >= MAX_CHOICES:
            break
    return choices


def build_queries(title, year, director, words, kind="movie"):
    variants = title_variants(title)
    queries = []

    if kind == "tv":
        tv_suffixes = ["S01", "Season 1", "Complete Series"]
        if year:
            for v in variants:
                for sfx in tv_suffixes:
                    queries.append((f"tv+year+{sfx}[{v}]", f"{v} {year} {sfx}"))
            for v in variants:
                for sfx in tv_suffixes:
                    queries.append((f"tv+{sfx}[{v}]", f"{v} {sfx}"))
        else:
            for v in variants:
                for sfx in tv_suffixes:
                    queries.append((f"tv+{sfx}[{v}]", f"{v} {sfx}"))
        for v in variants:
            queries.append((f"variant[{v}]", v))
    else:
        if year:
            for v in variants:
                queries.append((f"variant+year[{v}]", f"{v} {year}"))
        for v in variants:
            queries.append((f"variant[{v}]", v))
        if director:
            if year:
                queries.append(("director+year", f"{director} {year}"))
            queries.append(("director", director))
        if words:
            wl = words.split()
            if len(wl) > 2:
                queries.append(("title-words-2", " ".join(wl[:2])))
            if len(wl) > 4:
                queries.append(("title-words-4", " ".join(wl[:4])))

    seen = set()
    ordered = []
    for label, q in queries:
        q = q.strip()
        if q and q not in seen:
            seen.add(q)
            ordered.append((label, q))
    return ordered


def title_variants(title):
    out = [title.strip()]
    low = title.lower()
    for suffix in GENERIC_SUFFIXES:
        if low.endswith(suffix):
            stripped = title[: -len(suffix)].strip(" -:.,")
            if stripped and stripped.lower() != low:
                out.append(stripped)
    no_paren = re.sub(r"\s*\([^)]*\)\s*", " ", title).strip()
    if no_paren and no_paren != title.strip():
        out.append(no_paren)
    seen = set()
    result = []
    for v in out:
        if v and v.lower() not in seen:
            seen.add(v.lower())
            result.append(v)
    return result


def score_results(raw_items, ask, pool):
    want_title = plain(ask["title"])
    want_words = set(want_title.split())
    variant_words = set()
    for v in title_variants(ask["title"]):
        variant_words |= set(plain(v).split())
    year = str(ask.get("year")) if ask.get("year") else None
    director = ask.get("director") or ask.get("artist") or ask.get("creator")
    want_director = plain(director) if director else ""
    size_max = ask.get("size_max")
    size_from = ask.get("size_from")
    size_to = ask.get("size_to")
    want_format = (ask.get("format") or "").lower().lstrip(".")
    kind = (ask.get("kind") or "movie").lower()

    hits = []
    for item in raw_items:
        name = item.get("name", "")
        info_hash = item.get("info_hash", "")
        if not name or not info_hash:
            continue
        if info_hash in pool:
            continue
        size = item.get("size_bytes", 0)
        seeders = item.get("seeders", 0)
        if size_max is not None and size > size_max:
            continue
        if seeders < MIN_SEEDERS:
            continue

        cand_title = plain(name)
        cand_words = set(cand_title.split())
        if not want_words:
            continue

        overlap_full = len(want_words & cand_words) / len(want_words) if want_words else 0
        overlap_var = len(variant_words & cand_words) / len(variant_words) if variant_words else 0
        recall = max(overlap_full, overlap_var)
        precision = len(want_words & cand_words) / len(cand_words) if cand_words else 0
        overlap = recall * 0.7 + precision * 0.3

        seq_ratio = sequence_ratio(want_title, cand_title)
        fuzzy = overlap * 60 + seq_ratio * 40

        year_bonus = 0
        if year:
            year_bonus = 8 if year in name else -4
        dir_bonus = 10 if (want_director and want_director in cand_title) else 0

        tv_bonus = 0
        if kind == "tv":
            name_l = name.lower()
            if any(tag in name_l for tag in ("s01", "season 1", "season1",
                                              "complete series", "complete s01")):
                tv_bonus = 12
            elif any(tag in name_l for tag in ("s01e", "season 1 ep", "e01", "episode 1")):
                tv_bonus = 3

        combined = fuzzy + year_bonus + dir_bonus + tv_bonus
        if combined < WEAK_MATCH:
            continue

        pref = 0
        if want_format and ext_of(name) == want_format:
            pref += 1
        if size_from is not None and size_to is not None and size_from <= size <= size_to:
            pref += 1
        availability = min(seeders / 100, 1) * 5
        final = combined * 0.9 + availability + pref * 3

        cand = {
            "name": name,
            "info_hash": info_hash,
            "seeders": seeders,
            "leechers": item.get("leechers", 0),
            "size_bytes": size,
            "category": item.get("category", 0),
            "source": item.get("source", "?"),
            "ext": ext_of(name),
            "resolution": _resolution_of(name),
            "_fuzzy": round(combined, 1),
            "_final": round(final, 2),
            "magnet": build_magnet(info_hash, name),
        }
        pool[info_hash] = cand
        hits.append(cand)
    return hits


def sequence_ratio(a, b):
    if not a or not b:
        return 0.0
    la, lb = len(a), len(b)
    prev = [0] * (lb + 1)
    for i in range(1, la + 1):
        curr = [0] * (lb + 1)
        ai = a[i - 1]
        for j in range(1, lb + 1):
            if ai == b[j - 1]:
                curr[j] = prev[j - 1] + 1
            else:
                curr[j] = prev[j] if prev[j] >= curr[j - 1] else curr[j - 1]
        prev = curr
    lcs = prev[lb]
    return (2.0 * lcs) / (la + lb)


def finalize(cand):
    return {k: v for k, v in cand.items() if not k.startswith("_")}


def ext_of(name):
    m = re.search(r"\.([A-Za-z0-9]{2,4})$", name)
    if m:
        return m.group(1).lower()
    for v in (".mp4", ".m4v", ".mkv", ".avi", ".mov", ".webm"):
        if v in name.lower():
            return v.lstrip(".")
    return ""


def fetch_by_choice(choice_id):
    print("Decoding choice id.")
    try:
        raw = base64.urlsafe_b64decode(choice_id.encode("ascii"))
        data = json.loads(raw)
        info_hash = data["h"]
        name = data["n"]
        size = int(data["s"])
        seeders = int(data.get("sd", 0))
    except Exception as e:
        print(f"Choice decode failed: {type(e).__name__}: {e}")
        return None
    print(f"Choice: {name!r} (seeders={seeders}, size={size}).")
    return {
        "name": name,
        "info_hash": info_hash,
        "seeders": seeders,
        "size_bytes": size,
        "magnet": build_magnet(info_hash, name),
    }


def plain(title):
    title = unicodedata.normalize("NFKD", title).replace("&", " and ")
    title = "".join(c for c in title if not unicodedata.combining(c)).replace("'", "").replace("\u2019", "")
    return " ".join(re.findall(r"\w+", title.lower()))


def resolve_id(imdb_id):
    imdb_id = str(imdb_id).strip()
    if not re.fullmatch(r"tt\d+", imdb_id):
        print(f"  Not an IMDb id: {imdb_id!r}")
        return None
    url = IMDB_SUGGEST.format(id=imdb_id)
    try:
        req = urllib.request.Request(url, headers=UA)
        with urllib.request.urlopen(req, timeout=15) as resp:
            data = json.load(resp)
    except Exception as e:
        print(f"  Suggestion lookup failed: {type(e).__name__}: {e}")
        return None

    results = data.get("d") or []
    if not results:
        return None

    def _kind_of(entry):
        q = (entry.get("q") or "").lower()
        if "tv" in q or "series" in q:
            return "tv"
        if "video game" in q:
            return "game"
        return "movie"

    for entry in results:
        if entry.get("id") == imdb_id:
            return {
                "title": entry.get("l"),
                "year": entry.get("y"),
                "kind": _kind_of(entry),
            }

    first = results[0]
    return {
        "title": first.get("l"),
        "year": first.get("y"),
        "kind": _kind_of(first),
    }


# ---------------------------------------------------------------------------
# Seedr
# ---------------------------------------------------------------------------

def _seedr_auth():
    email = os.environ.get("SEEDR_EMAIL")
    password = os.environ.get("SEEDR_PASSWORD")
    if not email or not password:
        return None
    token = base64.b64encode(f"{email}:{password}".encode()).decode()
    return {"Authorization": f"Basic {token}"}


def _seedr_request(method, path, data=None, headers=None):
    auth = _seedr_auth()
    if not auth:
        return None
    h = dict(UA)
    h.update(auth)
    if headers:
        h.update(headers)
    req = urllib.request.Request(
        SEEDR_API + path,
        data=data.encode() if isinstance(data, str) else data,
        headers=h,
        method=method,
    )
    return urllib.request.urlopen(req, timeout=30)


def _seedr_quota_ok(size_bytes):
    try:
        with _seedr_request("GET", "/user") as resp:
            user = json.load(resp)
    except Exception as e:
        print(f"  [seedr] quota check failed: {type(e).__name__}: {e}")
        return False
    used = user.get("space_used", 0) or 0
    total = user.get("space_max", 0) or 0
    if total and used + size_bytes > total:
        print(f"  [seedr] quota exceeded: need {used + size_bytes}, have {total}")
        return False
    print(f"  [seedr] quota ok: {used + size_bytes} / {total}")
    return True


def _seedr_add_magnet(magnet):
    try:
        data = urllib.parse.urlencode({"magnet": magnet})
        with _seedr_request("POST", "/transfer/magnet", data=data) as resp:
            result = json.load(resp)
    except Exception as e:
        print(f"  [seedr] add magnet failed: {type(e).__name__}: {e}")
        return None
    transfer_id = result.get("id")
    print(f"  [seedr] transfer started: id={transfer_id}")
    return transfer_id


def _seedr_wait_for_file(transfer_id, timeout=SEEDR_TIMEOUT):
    deadline = time.monotonic() + timeout
    while time.monotonic() < deadline:
        try:
            with _seedr_request("GET", f"/transfer/{transfer_id}") as resp:
                status = json.load(resp)
        except Exception as e:
            print(f"  [seedr] status poll failed: {type(e).__name__}: {e}")
            time.sleep(SEEDR_POLL_INTERVAL)
            continue

        progress_val = status.get("progress", 0)
        if progress_val:
            progress(int(progress_val), using="Seedr",
                     can=("pause", "check", "peers", "limits"))
        if progress_val and int(progress_val) >= 100:
            break
        time.sleep(SEEDR_POLL_INTERVAL)

    try:
        with _seedr_request("GET", "/folder") as resp:
            root = json.load(resp)
    except Exception as e:
        print(f"  [seedr] folder list failed: {type(e).__name__}: {e}")
        return None

    for folder in root.get("folders", []):
        for f in folder.get("files", []):
            if f.get("size", 0) > 0:
                return f["id"], f.get("name", ""), f.get("size", 0)
    for f in root.get("files", []):
        if f.get("size", 0) > 0:
            return f["id"], f.get("name", ""), f.get("size", 0)
    return None


def _seedr_download_file(file_id, dest_path):
    try:
        with _seedr_request("GET", f"/file/{file_id}") as resp:
            total = int(resp.headers.get("Content-Length", 0) or 0)
            written = 0
            last_report = 0.0
            start = time.monotonic()
            with open(dest_path, "wb") as f:
                while True:
                    chunk = resp.read(1024 * 256)
                    if not chunk:
                        break
                    f.write(chunk)
                    written += len(chunk)
                    now = time.monotonic()
                    if now - last_report >= 1.0:
                        last_report = now
                        pct = int(written * 100 / total) if total else None
                        speed = int(written / (now - start)) if now > start else 0
                        progress(pct, size=total or written, speed=speed,
                                 upload=0, peers=0, seeders=0,
                                 doing="downloading", using="Seedr",
                                 can=("pause", "check", "peers", "limits"))
    except Exception as e:
        print(f"  [seedr] download failed: {type(e).__name__}: {e}")
        return False
    return True


def _seedr_delete_file(file_id):
    try:
        _seedr_request("POST", f"/file/{file_id}/delete")
        print(f"  [seedr] deleted file {file_id}")
    except Exception as e:
        print(f"  [seedr] delete failed: {type(e).__name__}: {e}")


def seedr_download(torrent, work):
    if not _seedr_auth():
        print("  [seedr] no credentials, skipping.")
        return None
    if not SEEDR_LOCK.acquire(blocking=False):
        print("  [seedr] busy with another transfer, skipping.")
        return None
    try:
        print(f"  [seedr] trying Seedr for {torrent['name']!r}")
        if not _seedr_quota_ok(torrent.get("size_bytes", 0)):
            return None
        transfer_id = _seedr_add_magnet(torrent["magnet"])
        if not transfer_id:
            return None
        found = _seedr_wait_for_file(transfer_id)
        if not found:
            print("  [seedr] transfer did not produce a file.")
            return None
        file_id, name, size = found
        print(f"  [seedr] ready: {name!r} ({size} bytes)")
        dest = work / name
        if not _seedr_download_file(file_id, dest):
            return None
        _seedr_delete_file(file_id)
        print(f"  [seedr] saved to {dest}")
        return dest
    finally:
        SEEDR_LOCK.release()


# ---------------------------------------------------------------------------
# transmission-cli fallback
# ---------------------------------------------------------------------------

def _free_port():
    with socket.socket(socket.AF_INET, socket.SOCK_STREAM) as s:
        s.bind(("127.0.0.1", 0))
        return s.getsockname()[1]


def _handle_orders(running, state):
    """Handle commands from Den's orders(). Each is a dict:
    {"do": "pause"|"resume"|"check"|"peers"} or {"do": "limits", "down": N, "up": M}."""
    try:
        pending = orders()
    except Exception as e:
        print(f"orders() failed: {type(e).__name__}: {e}")
        return

    for order in pending or []:
        do = order.get("do") if isinstance(order, dict) else None
        if do == "pause":
            try:
                running.send_signal(signal.SIGSTOP)
                state["paused"] = True
                print("Paused.")
            except Exception as e:
                print(f"Pause failed: {type(e).__name__}: {e}")
        elif do == "resume":
            try:
                running.send_signal(signal.SIGCONT)
                state["paused"] = False
                print("Resumed.")
            except Exception as e:
                print(f"Resume failed: {type(e).__name__}: {e}")
        elif do == "check":
            print("Check not available for transmission-cli; it re-checks on restart.")
        elif do == "peers":
            print("Peers come from the watch thread on the Downloads page.")
        elif do == "limits":
            state["down_limit"] = order.get("down")
            state["up_limit"] = order.get("up")
            print(f"Limits noted: down={order.get('down')} up={order.get('up')} "
                  f"(transmission-cli cannot change these live).")


def _is_paused(running):
    try:
        with open(f"/proc/{running.pid}/status") as f:
            for line in f:
                if line.startswith("State:"):
                    return "T" in line
    except OSError:
        return False
    return False


def _end_left(work):
    """Ends the transmission-cli of an earlier run that was cut off too hard to do so. It would keep this one from starting."""
    try:
        pid = int((work / "pid").read_text())
        command = subprocess.run(["ps", "-ww", "-o", "command=", "-p", str(pid)], capture_output=True, text=True, timeout=10).stdout
        if str(work / "settings") not in command:  # Long gone, and the number may be another program's by now.
            return
        for how in (signal.SIGINT, signal.SIGKILL):
            os.kill(pid, how)
            for _ in range(50):
                time.sleep(0.1)
                os.kill(pid, 0)
    except (OSError, ValueError, subprocess.TimeoutExpired):
        pass  # None, or it has ended.


def _details(work):
    """What an earlier run learned of the torrent, for the command line, or nothing. A magnet link alone needs a peer to give that
    again, and until one does, what is on disk already can't be checked or counted."""
    known, settings = work / "details.torrent", work / "settings"
    saved = max((settings / "Torrents").glob("*.torrent"), key=lambda f: f.stat().st_mtime, default=None)
    if saved:
        part = work / "details.torrent.part"
        shutil.copyfile(saved, part)
        os.replace(part, known)
    if not known.exists():
        return []
    print("It has the torrent's details already, so it checks its files first.")
    for old in ("Torrents", "Resume"):  # Its own notes of what it has can be from before it was cut short, and it believes them over the files.
        shutil.rmtree(settings / old, ignore_errors=True)
    return ["-v", str(known)]


def download(torrent, ask):
    """In ask["keep"], which outlives a restart of Den: transmission-cli checks the files that are there and gets the rest."""
    work = Path(ask.get("keep") or ask["work"])
    print(f"Downloading: {torrent['name']!r} ({torrent['size_bytes']} bytes, "
          f"{torrent['seeders']} seeders).")
    films, done, script = work / "films", work / "done", work / "done.sh"
    films.mkdir(parents=True, exist_ok=True)
    done.unlink(missing_ok=True)
    part = work / "torrent.json.part"
    part.write_text(json.dumps(torrent), "utf-8")
    os.replace(part, work / "torrent.json")
    script.write_text('#!/bin/sh\n: > "$(dirname "$0")/done"\n')
    script.chmod(0o700)
    program = shutil.which(
        "transmission-cli",
        path=os.pathsep.join((os.environ.get("PATH", ""), "/opt/homebrew/bin", "/usr/local/bin")),
    )
    if not program:
        raise FileNotFoundError("transmission-cli")
    _end_left(work)
    port = _free_port()
    print(f"Starting transmission-cli on port {port}.")

    state = {"paused": False, "down_limit": None, "up_limit": None}

    progress(None, size=torrent.get("size_bytes"), using="Transmission",
             can=("pause", "resume", "check", "peers", "limits"))

    ours, its = pty.openpty()
    running = subprocess.Popen(
        [program, "-g", str(work / "settings"), "-w", str(films), "-f", str(script), "-M",
         "-p", str(port), "-u", str(UPLOAD), *(_details(work) or [torrent["magnet"]])],
        stdin=subprocess.DEVNULL, stdout=its, stderr=its,
        start_new_session=True,  # Den ends this program's whole group at once. Transmission is asked below, so it can save first.
    )
    os.close(its)
    (work / "pid").write_text(str(running.pid))
    seen = {"seeders": torrent.get("seeders")}
    threading.Thread(target=_watch, args=(ours, seen), daemon=True).start()
    try:
        end = time.monotonic() + LONGEST
        paused_started = None
        last_report = 0.0
        while not done.exists():
            if running.poll() is not None:
                raise ChildProcessError("transmission-cli stopped early")
            now = time.monotonic()

            _handle_orders(running, state)

            is_paused = state["paused"] or _is_paused(running)
            if is_paused:
                if paused_started is None:
                    paused_started = now
            else:
                if paused_started is not None:
                    end += (now - paused_started)
                    paused_started = None

            if now > end:
                raise TimeoutError("the download took too long")

            if now - last_report >= 1.0:
                last_report = now
                doing = "paused" if is_paused else seen.get("doing")
                extra = {k: v for k, v in seen.items() if k not in ("doing", "percent")}
                kwargs = dict(
                    size=torrent.get("size_bytes") or None,
                    using="Transmission",
                    doing=doing,
                    down=state["down_limit"],
                    up=state["up_limit"],
                    can=("pause", "resume", "check", "peers", "limits"),
                )
                kwargs.update(extra)
                progress(seen.get("percent"), **kwargs)
            time.sleep(1)
    finally:
        print("Stopping transmission-cli.")
        try:
            running.send_signal(signal.SIGCONT)
        except Exception:
            pass
        running.send_signal(signal.SIGINT)  # It writes what is still in memory. SIGTERM would end it at once.
        try:
            running.wait(3)  # Den gives this program 5 seconds.
        except subprocess.TimeoutExpired:
            running.kill()
            running.wait()
    print("Download complete.")
    return films


def _lines(terminal):
    with open(terminal, "rb", buffering=0) as out:
        rest = b""
        while True:
            try:
                some = out.read(4096)
            except OSError:
                some = b""
            if not some:
                return
            *lines, rest = re.split(rb"[\r\n]+", rest + some)
            for line in lines:
                yield line.decode("utf-8", "replace")


def _watch(terminal, seen):
    scale = {"": 1, "k": 1e3, "K": 1e3, "M": 1e6, "G": 1e9}
    for line in _lines(terminal):
        # Its own figure: the files can have their full size long before what is in them has come.
        m = re.search(r"Progress: ([\d.]+)%", line)
        if m:
            seen["percent"] = float(m[1])
        m = re.search(r"Verifying local files \([\d.]+%, ([\d.]+)% valid\)", line)
        if m:
            seen.update(percent=float(m[1]), speed=0, doing="checking")
        m = re.search(r"dl from \d+ of (\d+) peers \(([\d.]+) ([kKMG]?)B/s\)", line)
        if m:
            peers, speed = int(m[1]), float(m[2]) * scale[m[3]]
            seen.update(peers=peers, speed=speed, doing=None if speed else "stalled" if peers else "finding")
        elif line.strip() and "%" not in line and not line.lstrip().startswith("["):
            print(line.strip()[:300], flush=True)