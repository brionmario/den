#!/usr/bin/env python3
"""What Den runs for a request unless another script is chosen: finds the title among the videos
already on this computer and copies it into the shared folder.

It looks in Downloads, Movies (Videos) and connected drives, or only in DEN_LOOK_IN. It never goes
online, and never moves, changes or deletes what it finds. den_worker.py runs it with DEN_ variables.
Ends with 0 once the title is copied, NOT_YET when it isn't here, UNFINISHED when it is still being
written, 1 when something went wrong.
"""
import ctypes
import os
import re
import shutil
import signal
import sys
import time
import unicodedata
from collections import namedtuple
from pathlib import Path

NOT_YET, UNFINISHED = 75, 76  # den_worker.py looks again later. After the first it also asks the provider.
VIDEO = {".mkv", ".mp4", ".m4v", ".mov", ".avi", ".webm", ".ts", ".m2ts", ".mpg", ".mpeg", ".wmv", ".flv"}
SUBTITLE = {".srt", ".vtt", ".ass", ".ssa"}
EXTRA = re.compile(r"(?:^|[ ._-])(?:sample|trailer|teaser|featurette)(?:[ ._-]|$)", re.I)
# Backups, apps and photo libraries: large, and never where a film is kept.
SKIP = (".app", ".backup", ".backupdb", ".previous", ".photoslibrary", ".fcpbundle", ".bundle", ".framework",
        "$recycle.bin", "system volume information")
SPARE = 1 << 30  # Left free on the disk.
SETTLED = 60  # Seconds a file has to have been left alone: it may still be downloading.

Name = namedtuple("Name", "kind title year season episode imdb")

# The rules of web/lib/names.ts, FolderName.swift and FolderName.kt.
IMDB = re.compile(r"\b(tt\d{7,})\b")
IMDB_TAG = re.compile(r"[\[{(]?(?:imdb(?:id)?[-=:])?tt\d{7,}[\]})]?", re.I)
SEASON = re.compile(r"^(?:season|series|s)[ ._\-]*(\d{1,2})$|^specials$", re.I)
EPISODES = (re.compile(r"(?:^|[ ._\-\[(])S(\d{1,2})[ ._\-]?E(\d{1,3})(?!\d)", re.I), re.compile(r"(?:^|[ ._\-\[(])(\d{1,2})x(\d{2,3})(?!\d)", re.I))
IN_SEASON = re.compile(r"^(?:episode|ep|e)?[ ._\-]*(\d{1,3})(?:[ ._\-]|$)", re.I)
TAGS = re.compile(r"[ ._\-\[(](?:2160p|1080[pi]|720p|576p|480p|4k|uhd|hdr(?:10)?|blu-?ray|b[dr]rip|web-?dl|web-?rip|hdtv|dvd-?rip|dvd|remux|"
                  r"x26[45]|h[ .]?26[45]|hevc|extended|unrated|remastered)(?=[ ._\-\])]|$)", re.I)

# What a disc's name or a ripping tool puts after the show's: "THE_WIRE_S1_D2_t03", "The Wire Season 1 Disc 2".
RIPPED = re.compile(r"(?:[ ._\-]+(?:(?:season|series|s)[ ._\-]*\d{1,2}|(?:disc|disk|dvd|d)[ ._\-]*\d{1,2}|(?:title|t)[ ._\-]*\d{1,3}))+$", re.I)


def clean(text):
    spaced = text if re.search(r"\s", text.strip()) else text.replace(".", " ")
    spaced = re.sub(r"^\s*\[[^\]]*\]", "", spaced.replace("_", " "))
    return re.sub(r"\s+", " ", spaced).lstrip(" -–([{").rstrip(" -–([{")


def titled(text):
    name = IMDB_TAG.sub(" ", text)
    m = re.search(r"[(\[]((?:19|20)\d{2})[)\]]", name)
    if m and clean(name[:m.start()]):
        return clean(name[:m.start()]), int(m[1])
    years = list(re.finditer(r"[ ._\-]((?:19|20)\d{2})(?=[ ._\-]|$)", name))
    if years and clean(name[:years[-1].start()]):
        return clean(name[:years[-1].start()]), int(years[-1][1])
    tag = TAGS.search(name)
    return clean(name[:tag.start()] if tag else name), None


def parse(path):
    """The movie or episode a path names."""
    *folders, file = [p for p in path.split("/") if p]
    stem = Path(file).stem
    imdb = next((m[1] for m in map(IMDB.search, [stem, *reversed(folders)]) if m), None)
    named = next((f for f in reversed(folders) if not SEASON.match(f)), None)

    def made(who, season=None, episode=None):
        return Name("movie" if episode is None else "series", who[0] or clean(stem), who[1], season, episode, imdb)

    for pattern in EPISODES:
        m = pattern.search(stem)
        if m:
            show = titled(stem[:m.start()])
            return made(titled(named) if not show[0] and named else show, int(m[1]), int(m[2]))
    season, episode = folders and SEASON.match(folders[-1]), IN_SEASON.match(stem)
    if season and named and episode:
        return made(titled(named), int(season[1] or 0), int(episode[1]))
    own = titled(stem)
    if own[1] is None and folders:
        folder = titled(folders[-1])
        if folder[0] and folder[1]:
            return made(folder)
    return made(own)


def key(name):
    """Case, accents, punctuation and "&" or "and" don't count."""
    plain = unicodedata.normalize("NFKD", name.replace("&", " and "))
    plain = "".join(c for c in plain if not "\u0300" <= c <= "\u036f" and c not in "'’`")
    return " ".join(re.split(r"[\W_]+", plain.lower())).strip()


def drives():
    """The drives of a Windows computer, such as D:\\. None anywhere else."""
    if sys.platform != "win32":
        return []
    there = ctypes.windll.kernel32.GetLogicalDrives()  # A bit for each letter.
    return [f"{chr(65 + n)}:\\" for n in range(26) if there >> n & 1]


def places(env):
    """Where to look: (folders, whether they were chosen)."""
    chosen = [p for p in env.get("DEN_LOOK_IN", "").split(os.pathsep) if p]
    if chosen:
        return [Path(p).expanduser() for p in chosen], True
    home = Path.home()
    found = [home / "Downloads", home / "Movies", home / "Videos"]
    for mounts in (Path("/Volumes"), Path("/media") / home.name, Path("/run/media") / home.name, Path("/mnt")):
        try:
            found += sorted(d for d in mounts.iterdir() if d.is_dir() and not d.is_symlink())
        except OSError:
            pass
    # Not the one Windows is on: the folders above are where its films are.
    own = env.get("SystemDrive", "C:").upper()
    found += [Path(d) for d in drives() if d[:2] != own]
    return [p for p in found if p.is_dir()], False


def videos(roots, shared, closed):
    """(path, root) of each video, leaving out the shared folders. Those that can't be read go in `closed`."""
    seen = set()
    for root in roots:
        root = Path(os.path.realpath(root))
        try:
            os.scandir(root).close()
        except OSError:
            closed.append(root.name or str(root))
            continue
        for folder, dirs, names in os.walk(root):
            if folder in shared or folder in seen:
                dirs[:] = []
                continue
            seen.add(folder)
            dirs[:] = [d for d in dirs if not d.startswith(".") and not d.lower().endswith(SKIP)]
            for name in names:
                path = Path(folder, name)
                if path.suffix.lower() in VIDEO and not name.startswith(".") and not path.is_symlink():
                    yield path, root


def choose(found, kind, title, year, wanted):
    """The files to copy, by (season, episode), and one with the right title but no year. Never a guess."""
    best, unsure = {}, None
    for path, root in found:
        name = parse(path.relative_to(root).as_posix())
        if name.kind != kind or EXTRA.search(path.stem) and not EXTRA.search(title):
            continue
        sure = name.imdb is not None and IMDB.fullmatch(wanted) is not None
        if sure:
            if name.imdb != wanted:
                continue
        elif not key(title) or key(name.title) != key(title):
            continue
        elif year and name.year and abs(name.year - year) > 1:
            continue
        elif kind == "movie" and year and not name.year:
            unsure = path  # Dune, but which one?
            continue
        try:
            stat = path.stat()
        except OSError:
            continue
        if not stat.st_size:
            continue
        rank = (sure, name.year == year, stat.st_size)
        at = (name.season, name.episode)
        if at not in best or rank > best[at][0]:
            best[at] = (rank, path, stat)
    return {at: (path, stat) for at, (_, path, stat) in best.items()}, unsure


def part(env):
    """How much of a show was asked for: (season, episode), each None for all of them."""
    season, episode = (int(env[k]) if env.get(k, "").isdecimal() else None for k in ("DEN_SEASON", "DEN_EPISODE"))
    return season, episode if season is not None else None


def within(best, season, episode):
    """Of the episodes found, those that were asked for."""
    return {at: v for at, v in best.items() if season in (None, at[0]) and episode in (None, at[1])}


def words(season, episode):
    """What part() gives, for a sentence."""
    return "the show" if season is None else ("the specials" if season == 0 else f"season {season}") + (f", episode {episode}" if episode is not None else "")


def held(env, title, year, wanted):
    """The episodes of a show that are in the shared folders already, by (season, episode)."""
    shared = [f for f in [env.get("DEN_FOLDER", ""), *env.get("DEN_FOLDERS", "").split(os.pathsep)] if f]
    return set(choose(videos(shared, set(), []), "series", title, year, wanted)[0])


def unnumbered(found, title, year):
    """Videos of a show, as their name or folder says, that don't say which episode they are: often from a disc."""
    out = []
    for path, root in found:
        inside = path.relative_to(root)
        if parse(inside.as_posix()).kind == "series" or EXTRA.search(path.stem):
            continue
        for part in (path.stem, *inside.parts[:-1]):
            name, made = titled(RIPPED.sub("", part))
            if key(title) and key(name) == key(title) and (part != path.stem or RIPPED.search(part)) and not (year and made and abs(made - year) > 1):
                out.append(path)
                break
    return out


def file_name(text):
    """A title as a file name any disk takes."""
    text = re.sub(r"\s+", " ", re.sub(r'[\\/:*?"<>|\x00-\x1f]', " ", text)).strip(" .")
    while len(text.encode("utf-8", "replace")) > 150:
        text = text[:-1]
    return text.strip(" .") or "Untitled"


def target(folder, kind, title, year, wanted, at, suffix):
    """Where a file goes, named so that Den knows it for this title."""
    tag = f" {{imdb-{wanted}}}" if IMDB.fullmatch(wanted) else ""
    name = file_name(title) + (f" ({year})" if year else "")
    base = folder / ("Movies" if kind == "movie" else "Shows")
    base = (base if base.is_dir() else folder) / (name + tag)
    if kind == "movie":
        return base / f"{name}{tag}{suffix}"
    return base / f"Season {at[0]:02}" / f"{file_name(title)} S{at[0]:02}E{at[1]:02}{suffix}"


def clone(source, part):
    """On a Mac, a copy on the same disk that takes no time and no space."""
    if sys.platform != "darwin":
        return False
    try:
        return ctypes.CDLL(None).clonefile(os.fsencode(source), os.fsencode(part), 0) == 0
    except (OSError, AttributeError):
        return False


def copy(source, to, moved):
    """Under a name that isn't a video's until it is whole, so nobody plays half of it."""
    if to.exists():
        return moved(source.stat().st_size)
    to.parent.mkdir(parents=True, exist_ok=True)
    part = to.with_name(to.name + ".part")
    before = source.stat()
    try:
        part.unlink(missing_ok=True)
        if clone(source, part):
            os.utime(part)
            moved(before.st_size)
        else:
            if shutil.disk_usage(to.parent).free < before.st_size + SPARE:
                raise Problem("There isn't enough space in your folder.")
            with open(source, "rb") as a, open(part, "wb") as b:
                while True:
                    some = a.read(4 << 20)
                    if not some:
                        break
                    b.write(some)
                    moved(len(some))
        after = source.stat()
        if (after.st_size, after.st_mtime) != (before.st_size, before.st_mtime) or part.stat().st_size != before.st_size:
            raise Problem("The file changed while it was copied.")
        os.replace(part, to)
    finally:
        part.unlink(missing_ok=True)


class Problem(Exception):
    """Words for the Requests page."""


def place(best, folder, kind, title, year, wanted, work=None):
    """Puts the chosen files in the shared folder, saying how far it is. Those in `work` are moved, the rest copied."""
    total, done, said = sum(stat.st_size for _, stat in best.values()), 0, -1

    def moved(size):
        nonlocal done, said
        done += size
        percent = min(done * 100 // total, 100)
        if percent != said:
            said = percent
            print(f"{percent}%", flush=True)

    def put(source, to, moved):
        if work and Path(os.path.realpath(work)) in Path(os.path.realpath(source)).parents and not to.exists():
            to.parent.mkdir(parents=True, exist_ok=True)
            size = source.stat().st_size
            os.replace(source, to)
            moved(size)
        else:
            copy(source, to, moved)

    for at, (source, _) in sorted(best.items(), key=lambda b: str(b[0])):
        to = target(folder, kind, title, year, wanted, at, source.suffix.lower())
        for beside in list(source.parent.iterdir()):  # Subtitles first, so they are there when the video is.
            if beside.suffix.lower() in SUBTITLE and (beside.stem == source.stem or beside.stem.startswith(source.stem + ".")):
                put(beside, to.with_name(to.stem + beside.name[len(source.stem):]), lambda size: None)
        put(source, to, moved)


def main(env=os.environ):
    title, kind, wanted, folder = (env.get(f"DEN_{k}", "") for k in ("TITLE", "KIND", "ID", "FOLDER"))
    year = int(env.get("DEN_YEAR") or 0) or None
    if not title or not folder:
        raise Problem("Den runs this for each request. It needs DEN_TITLE and DEN_FOLDER.")
    folder = Path(folder)
    if not folder.is_dir():
        raise Problem("Your folder can't be found.")
    roots, chosen = places(env)
    shared = {os.path.realpath(f) for f in [str(folder), *env.get("DEN_FOLDERS", "").split(os.pathsep)] if f}
    closed = []
    found = list(videos(roots, shared, closed))
    best, unsure = choose(found, kind, title, year, wanted)
    if kind == "series":
        season, episode = part(env)
        have = held(env, title, year, wanted)
        if episode is not None and (season, episode) in have:
            print("It is in your folder already.")
            return 0
        asked = within(best, season, episode)
        best = {at: v for at, v in asked.items() if at not in have}
        if asked and not best:
            print("Every episode found on this computer is in your folder already.")
            return NOT_YET
    if not best:
        unclear = sorted(unnumbered(found, title, year)) if kind == "series" else []
        if unsure:
            print(f"Found {unsure.name}, but its name has no year. Name it like {file_name(title)} ({year}){unsure.suffix}.")
        elif unclear:
            print(f"Found {len(unclear)} video{'s' * (len(unclear) > 1)} of this show, such as {unclear[0].name}, but not which episode. "
                  f"Name each like {file_name(title)} S01E02{unclear[0].suffix}.")
        elif closed:
            print(f"Not found. Den couldn't read {', '.join(closed)}.")
        else:
            print("Not found in the folders Den looks in." if chosen else "Not found in Downloads, Movies or a connected drive.")
        return NOT_YET
    if any(time.time() - stat.st_mtime < SETTLED for _, stat in best.values()):
        print("Found it, but the file is still changing.")
        return UNFINISHED
    place(best, folder, kind, title, year, wanted)
    return 0


if __name__ == "__main__":
    signal.signal(signal.SIGTERM, lambda *_: sys.exit(1))  # So a copy cut short is cleared away.
    try:
        sys.exit(main())
    except Problem as e:
        sys.exit(str(e))
    except OSError as e:
        sys.exit(f"It couldn't be copied ({e.strerror or 'the disk gave an error'}).")
