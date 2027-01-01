"""Runs a provider: the part of Den that gets a title from somewhere else, such as the owner's movie store.

Each provider is a folder with a provider.py that has run(ask, save). The one that comes with Den is
store/providers/default/, and the owner's own are in store/providers/custom/. default/provider.py says what it is given. An image.png beside that is shown on its card. den_worker.py
runs this file with the provider's name when a title isn't on this computer, in a process of its own, with the same
DEN_ variables and endings as den_find.py: 0 once the title is saved, NOT_YET when the provider has none, 1 when
something went wrong. The admin page chooses a provider by name and can never add one: a provider is a program, and that
page is open to the home network. Standard library only.

A provider can use other packages: it lists them in a requirements.txt in its folder. `python3 den_provider.py --install
my_store` puts them in a packages folder beside that, for this provider only. Den never installs anything by itself.

What the owner's providers sign in with can be in store/.env, a NAME=value on each line. They find it in os.environ.
"""
import hashlib
import json
import math
import os
import re
import shutil
import signal
import subprocess
import sys
import tempfile
import time
import traceback
from datetime import date
from pathlib import Path

from den_find import EXTRA, IMDB, NOT_YET, VIDEO, Problem, held, key, parse, part, place, target, titled, within, words

FOLDER = Path(__file__).resolve().parent / "store" / "providers"
SECRETS = FOLDER.parent / ".env"  # Out of git. Read for each run, so a change needs no restart.
CODE = "provider.py"
DEFAULT, CUSTOM = "default", "custom"
NEEDS, PACKAGES = "requirements.txt", "packages"
IMAGES = {".png": "image/png", ".jpg": "image/jpeg", ".jpeg": "image/jpeg", ".webp": "image/webp"}
FORMATS = ("mkv", "mp4", "webm", "mov", "avi")  # To choose from on the admin page.
GB = 10 ** 9
KINDS = ("movie", "series")
SOURCES = {"archive": "Internet Archive", "commons": "Wikimedia Commons"}  # The sections of a list to choose from. In Den's own words, like details().
# What makes a choice's name that of a show: "S01", "S01E02", "1x02", "Season 1", "Complete series".
OF_A_SHOW = re.compile(r"(?:^|[ ._\-\[(,])(?:S\d{1,2}(?:[ ._\-]?E\d{1,3})?|\d{1,2}x\d{2,3}|seasons?[ ._\-]*\d{1,2}|(?:the[ ._\-])?complete[ ._\-]series)(?![a-z0-9])", re.I)
# What a choice's name says of the file, in the order it is shown. The first that fits in each group counts.
IN_NAME = [[(re.compile(rf"(?<![a-z0-9])(?:{found})(?![a-z0-9])", re.I), words) for found, words in group] for group in (
    (("(?:u?hd)?2160[pi]|4k", "4K"), ("(?:hd)?1080[pi]", "1080p"), ("(?:hd)?720[pi]", "720p"), ("(?:sd)?(?:576|480)[pi]", "SD")),
    (("(?:bd|blu-?ray)?[ ._-]?remux", "Remux"), ("blu-?ray|b[rd]-?rip", "Blu-ray"), ("web-?dl", "WEB-DL"), ("web-?rip", "WEBRip"), ("hdtv(?:rip)?", "HDTV"),
     ("dvd(?:-?rip|5|9|scr)?", "DVD"), ("(?:hd)?(?:cam|ts)(?:-?rip)|hdcam|telesync", "Camera")),
    (("hevc|[xh][ .]?265", "HEVC"), ("avc|[xh][ .]?264", "H.264"), ("av1", "AV1"), ("xvid|divx", "XviD")),
    (("dolby[ .]?vision|dovi", "Dolby Vision"), ("hdr(?:10)?(?:\\+|plus)?", "HDR")))]
WORK = ".den-work-"  # Each run has its own, in the shared folder so saving is only a rename. The library leaves out names with a dot first.
KEEP = ".den-keep-"  # What a request has so far, beside those. It outlives a restart of the server, so its download carries on.


FIGURES = ("percent", "size", "speed", "upload", "peers", "seeders", "down", "up")  # What a provider can say of a download, for the admin's Downloads page.


DOING = ("queued", "checking", "finding", "stalled", "paused")  # What it is doing when it isn't simply downloading. lib/downloads.ts has the words.
CAN = {"pause": "pause", "resume": "pause", "check": "check", "peers": "peers", "limits": "limits"}  # Each order, and what a provider says it can do for it.
USING = re.compile(r"[A-Za-z0-9][A-Za-z0-9 ._+-]{0,29}")  # A program's name, such as "Transmission". Never an address.


def figures(given):
    """Only the numbers that make sense, what it is doing and the name of what downloads it, so nothing else a provider says gets to the page."""
    given = given if isinstance(given, dict) else {}
    good = {k: given[k] for k in FIGURES if type(given.get(k)) in (int, float) and math.isfinite(given[k]) and 0 <= given[k] < 1e15}
    using, doing, can = given.get("using"), given.get("doing"), given.get("can")
    can = [c for c in dict.fromkeys(CAN.values()) if c in can] if isinstance(can, (list, tuple)) else []
    return {**{k: min(int(v), 100) if k == "percent" else int(v) for k, v in good.items()},
            **({"doing": doing} if doing in DOING else {}), **({"can": can} if can else {}),
            **({"using": using} if isinstance(using, str) and USING.fullmatch(using) else {})}


def order(given):
    """What the owner wants done with a download, or None when it makes no sense. Limits are in bytes a second, None for no limit."""
    do = given.get("do") if isinstance(given, dict) else None
    if not isinstance(do, str) or do not in CAN:
        return None
    if do != "limits":
        return {"do": do}
    limits = {k: given.get(k) for k in ("down", "up")}
    good = all(v is None or type(v) is int and 1000 <= v < 1e12 for v in limits.values())
    return {"do": do, **limits} if good else None


def listener(path=None):
    """Makes orders(): what was pressed on the Downloads page since the last time, oldest first. den_worker.py adds a line to `path` for each."""
    at = [0]

    def orders():
        try:
            with open(path or os.devnull, "rb") as f:
                f.seek(at[0])
                new = f.read()
        except OSError:
            return []
        new = new[:new.rfind(b"\n") + 1]  # The last one may not be whole yet.
        at[0] += len(new)
        return [o for o in (order(json.loads(line)) for line in new.splitlines()) if o]

    return orders


def reporter(path=None, clock=time.monotonic):
    """Makes progress(): it prints how far a download is, for Logs and the apps, and leaves the numbers in `path` for den_worker.py.
    A provider can call it as often as it likes: once a second gets through, and 100 always does."""
    last, name, able = [None], [None], [()]

    def progress(percent=None, size=None, speed=None, upload=None, peers=None, using=None, seeders=None, doing=None, down=None, up=None, can=None):
        name[0], able[0] = using or name[0], can or able[0]  # Saying these once is enough.
        now = figures({"percent": percent, "size": size, "speed": speed, "upload": upload, "peers": peers, "seeders": seeders, "doing": doing, "down": down, "up": up, "can": able[0], "using": name[0]})
        if last[0] is not None and clock() - last[0] < 1 and now.get("percent") != 100:
            return
        last[0] = clock()
        if path:
            part = Path(f"{path}.part")
            part.write_text(json.dumps(now), "utf-8")
            os.replace(part, path)
        if "percent" in now:
            words = [f"{now['percent']}%"]
            if "speed" in now:
                words.append(f"{now['speed'] / 1e6:.1f} MB/s")
            if "peers" in now:
                words.append(f"{now['peers']} peer{'' if now['peers'] == 1 else 's'}")
            print(", ".join(words), flush=True)

    return progress


progress = reporter(os.environ.get("DEN_GOING"))  # For a provider: `from den_provider import progress`.
orders = listener(os.environ.get("DEN_ORDERS"))  # The same way.


def home(name, folder=None):
    """The folder a provider is in."""
    return Path(folder or FOLDER) / (name if name == DEFAULT else Path(CUSTOM, name))


def names(folder=None):
    """Den's own first, then the owner's. One of theirs can't take its name."""
    try:
        own = sorted(f.name for f in home("", folder).iterdir() if f.name[0] not in "._" and f.name != DEFAULT and (f / CODE).is_file())
    except OSError:
        own = []
    return [DEFAULT] * (home(DEFAULT, folder) / CODE).is_file() + own


def sign_ins(path=SECRETS, env=os.environ):
    """Puts the owner's NAME=value lines in the environment. What is already set there stays."""
    try:
        lines = Path(path).read_text("utf-8-sig").splitlines()
    except FileNotFoundError:
        return
    except (OSError, UnicodeError):
        raise Problem("server/store/.env can't be read.") from None
    for line in lines:
        name, given, value = line.strip().partition("=")
        name, value = name.strip(), value.strip()
        if not given or name.startswith("#"):
            continue
        if len(value) > 1 and value[0] == value[-1] and value[0] in "'\"":
            value = value[1:-1]
        if not re.fullmatch(r"[A-Za-z_][A-Za-z0-9_]*", name) or "\0" in value:
            raise Problem("server/store/.env has a line that isn't NAME=value.")  # Never the line itself.
        env.setdefault(name, value)


def image(name, folder=None):
    """The picture in a provider's folder, or None."""
    if name not in names(folder):
        return None
    return next((f for f in (home(name, folder) / ("image" + end) for end in IMAGES) if f.is_file()), None)


TAKES_MAGNETS = re.compile(rb"^MAGNETS\s*=\s*True\b", re.M)
MAGNET = re.compile(r"magnet:\?[!-~]{1,8000}", re.I)
OF_A_TORRENT = re.compile(r"[?&]xt(?:\.\d+)?=urn(?::|%3a)btih(?::|%3a)(?:[0-9a-f]{40}|[a-z2-7]{32})(?=&|$)", re.I)


def magnets(name, folder=None):
    """Whether a provider can get a magnet link: its file says MAGNETS = True. It is only read, as a provider runs in a process of its own."""
    try:
        return name in names(folder) and bool(TAKES_MAGNETS.search((home(name, folder) / CODE).read_bytes()))
    except OSError:
        return False


def magnet(given):
    """A magnet link the owner pasted, or None when it isn't one."""
    given = given.strip() if isinstance(given, str) else ""
    return given if MAGNET.fullmatch(given) and OF_A_TORRENT.search(given) else None


def shown(folder=None):
    """For the admin page. The picture's age is in its address, so a new one shows."""
    pictures = [(n, image(n, folder)) for n in names(folder)]
    return [{"name": n, "image": int(p.stat().st_mtime) if p else None, "magnets": magnets(n, folder)} for n, p in pictures]


def wanted_files(given):
    """What the owner wants each film or episode to be like, or None when that makes no sense. Sizes are in GB.

    `format` and `from`-`to` are what is preferred; nothing larger than `most` is saved. None is for any.
    """
    given = given if isinstance(given, dict) else {}
    want = {k: given.get(k) or None for k in ("format", "from", "to", "most")}
    sizes = [want[k] for k in ("from", "to", "most") if want[k] is not None]
    if want["format"] not in (None, *FORMATS) or not all(type(s) in (int, float) and 0.01 <= s <= 1000 for s in sizes) or sizes != sorted(sizes):
        return None
    return want


def in_env(want):
    """For main(), in bytes. Always all of them, so none is left from the server's own environment."""
    sizes = {f"DEN_SIZE_{k.upper()}": str(round(want[k] * GB)) if want[k] else "" for k in ("from", "to", "most")}
    return {"DEN_FORMAT": want["format"] or "", **sizes}


def clear(shared, run=None):
    """Work folders left when the computer went off, only while no provider runs. Or those of one run that has ended, by its process ID."""
    for left in Path(shared).glob(".den-work*" if run is None else f"{WORK}{run}-*"):
        shutil.rmtree(left, ignore_errors=True)


def keep(shared, wanted):
    """Where the download of a request is kept until it ends. Its ID comes from a device, so the name is only made from it."""
    return Path(shared, KEEP + hashlib.sha256(wanted.encode("utf-8", "replace")).hexdigest()[:16])


def forget(shared, wanted):
    shutil.rmtree(keep(shared, wanted), ignore_errors=True)


def tidy(shared, wanted=()):
    """When the server starts: what was kept for a request that is gone or over goes, and what the `wanted` ones have so far stays."""
    good = {keep(shared, w).name for w in wanted}
    for left in Path(shared).glob(f"{KEEP}*"):
        if left.name not in good:
            shutil.rmtree(left, ignore_errors=True)


def kept(folder, name, choice):
    """Its part for this provider and what was picked. What another one left there is of no use to it, so that goes."""
    own = Path(folder, hashlib.sha256(json.dumps([name, choice]).encode()).hexdigest()[:16])
    own.mkdir(parents=True, exist_ok=True)
    for left in Path(folder).iterdir():
        if left != own:
            shutil.rmtree(left, ignore_errors=True)
    return own


def another(choice, title, kind, year, wanted):
    """What a choice is when it isn't the title that was asked for, or None when it is. The provider can say so with
    `exact`, `title`, `category` and `year`; otherwise its name does. A kind of None is for the files to settle, and so
    is `unsure`: "Large" or "Arrival, 1080p" may be the one asked for or not."""
    name = choice["name"].strip()
    if Path(name).suffix.lower() in VIDEO:
        name = Path(name).stem
    show, imdb = OF_A_SHOW.search(name), IMDB.search(name)
    called, made = titled(name[:show.start()] if show and show.start() else name)
    called = called.strip(" ,")
    own = {"title": choice["title"].strip() if isinstance(choice.get("title"), str) and choice["title"].strip() else called or name,
           "kind": choice["category"] if choice.get("category") in KINDS else "series" if show else None,
           "year": choice["year"] if type(choice.get("year")) is int else made, "imdb": imdb[1] if imdb else ""}
    if type(choice.get("exact")) is bool:
        return None if choice["exact"] else own
    if imdb and IMDB.fullmatch(wanted):
        return None if imdb[1] == wanted else own
    # "Metropolis, restored" is Metropolis; "Dune Part Two" isn't Dune.
    if key(title) not in (key(own["title"]), key(re.split(r"[,(\[]", own["title"])[0])) or own["kind"] not in (None, kind):
        clear = own["year"] or own["kind"] or isinstance(choice.get("title"), str)
        return own if clear else {**own, "unsure": True}
    # A season can be from years after its show began, never from before.
    apart = own["year"] - year if own["year"] and year else 0
    return own if apart < -1 or apart > 1 and kind == "movie" else None


def details(choice):
    """One line about a choice, to tell it from the others: what the provider says of it, then what its name does. Only
    numbers, a date and Den's own words, so nothing else a provider says gets to the apps."""
    def count(k, one):
        n = choice.get(k)
        return [f"{n:,} {one}{'' if n == 1 else 's'}"] if type(n) is int and 0 <= n < 10 ** 9 else []

    said = count("seeders", "seeder") + count("leechers", "leecher") + (count("episodes", "episode") if choice.get("episodes") else [])
    named = [words for group in IN_NAME for words in [next((w for found, w in group if found.search(choice["name"])), None)] if words]
    if said or choice.get("added") or any(w.lower() not in choice["name"].lower() for w in named):  # Else the line would only repeat the name.
        said += named
    try:
        day = date.fromisoformat(choice["added"][:10])
        said.append(f"Added {day.day} {day:%b} {day.year}")
    except (KeyError, TypeError, ValueError):
        pass
    return " · ".join(said)


def offered(given, most, env, title, kind, year, wanted):
    """The provider can't decide between these. They go to den_worker.py in the file DEN_CHOICES names, for whoever asked."""
    rows = [{"id": c["id"], "name": c["name"], "size": c.get("size") if type(c.get("size")) is int and c["size"] > 0 else None,
             "own": another(c, title, kind, year, wanted), "episodes": c.get("episodes") if type(c.get("episodes")) is int and c["episodes"] > 0 else None,
             "about": details(c), "source": SOURCES.get(c["source"]) if isinstance(c.get("source"), str) else None}
            for c in given if isinstance(c, dict) and all(isinstance(c.get(k), str) and c[k].strip() for k in ("id", "name"))]
    if len(rows) != len(given):
        raise Problem("The provider gave a choice without an id and a name.")

    def over(c):
        """The maximum is for each episode. How large those are isn't known without their number: save() checks each."""
        show = (c["own"]["kind"] if c["own"] else kind) == "series"
        return bool(most and c["size"] and (c["episodes"] or not show) and c["size"] / (c["episodes"] or 1) > most)

    fits = [c for c in rows if not over(c)][:20]
    if rows and not fits:
        print(f"Every one it found is larger than your maximum of {most / GB:g} GB.")
    elif fits and env.get("DEN_CHOICES"):
        Path(env["DEN_CHOICES"]).write_text(json.dumps(fits), "utf-8")
    else:  # Tried by hand.
        for c in fits:
            print(f"To choose from: {c['name']}" + (f" ({c['about']})" if c["about"] else ""))


def install(name, folder=None):
    """Puts what its requirements.txt lists in its own folder. Installed afresh each time, so nothing old is left."""
    if name not in names(folder):
        raise Problem(f"The provider {name} isn't on this computer.")
    here = home(name, folder)
    needs, packages, fresh = here / NEEDS, here / PACKAGES, here / (PACKAGES + ".new")
    lines = needs.read_text("utf-8").splitlines() if needs.is_file() else []
    if not any(line.split("#")[0].strip() for line in lines):
        print(f"The provider {name} needs no packages.")
        return
    shutil.rmtree(fresh, ignore_errors=True)
    try:
        # From its folder, so a file it lists can be beside it.
        if subprocess.run([sys.executable, "-m", "pip", "install", "--target", str(fresh), "-r", NEEDS], cwd=here).returncode:
            raise Problem(f"The packages for {name} couldn't be installed. pip says why above.")
        shutil.rmtree(packages, ignore_errors=True)
        fresh.rename(packages)
    finally:
        shutil.rmtree(fresh, ignore_errors=True)
    print(f"The packages for {name} are installed.")


def pick(found, kind):
    """The videos to keep from a file or a folder, by (season, episode): the film, or every episode."""
    found = Path(found)
    if found.is_dir():
        files = [Path(at, n) for at, _, inside in os.walk(found) for n in inside if not n.startswith(".")]
        root = found.parent  # So the folder's own name counts too.
    else:
        files, root = [found], found.parent
    best = {}
    for path in files:
        if path.suffix.lower() not in VIDEO or path.is_symlink() or not path.is_file():
            continue
        name, stat = parse(path.relative_to(root).as_posix()), path.stat()
        if not stat.st_size or kind == "series" and name.episode is None:
            continue
        at = (name.season, name.episode) if kind == "series" else (None, None)
        rank = (not EXTRA.search(path.stem), stat.st_size)
        if at not in best or rank > best[at][0]:
            best[at] = (rank, path, stat)
    return {at: (path, stat) for at, (_, path, stat) in best.items()}


def videos(found):
    """How many videos are in a file or a folder, samples and trailers aside."""
    found = Path(found)
    files = [Path(at, n) for at, _, inside in os.walk(found) for n in inside] if found.is_dir() else [found]
    return sum(f.suffix.lower() in VIDEO and not f.name.startswith(".") and not f.is_symlink() and not EXTRA.search(f.stem) for f in files)


def really(found, kind, own, title):
    """What was picked from a list, going by its files: (kind, what it is when that isn't the title asked for)."""
    expected = own["kind"] if own else kind
    shows, film = pick(found, "series"), next(iter(pick(found, "movie").values()), None)
    if not film:
        return expected or "movie", None
    name = parse(film[0].relative_to(Path(found).parent).as_posix())
    if expected == "series":
        real = "series" if shows or videos(found) > 1 else "movie"
    else:  # A film can come with numbered extras, so the largest one counts.
        real = "series" if name.episode is not None else "movie"
    if own and own.get("unsure"):  # Only a file that says another title and its year, or its episode, is another one.
        named = name.title and key(name.title) != key(title) and (name.year or name.episode is not None)
        own = {"title": name.title, "year": name.year, "imdb": name.imdb or ""} if named else None
    if own is None and real != kind:  # Fargo the show was picked for Fargo the film.
        own = {"title": "", "year": name.year, "imdb": ""}
    return real, own


def main(name, env=os.environ, folder=None):
    title, kind, wanted, shared = (env.get(f"DEN_{k}", "") for k in ("TITLE", "KIND", "ID", "FOLDER"))
    year = int(env.get("DEN_YEAR") or 0) or None
    if not title or not shared or not Path(shared).is_dir():
        raise Problem("Your folder can't be found.")
    if name not in names(folder):
        raise Problem(f"The provider {name} isn't on this computer.")
    low, high, most = (int(env.get(f"DEN_SIZE_{k}") or 0) or None for k in ("FROM", "TO", "MOST"))
    season, episode = part(env) if kind == "series" else (None, None)
    have = held(env, title, year, wanted) if kind == "series" else set()
    choice, own = env.get("DEN_CHOICE") or None, json.loads(env.get("DEN_OWN") or "null")
    file, work, saved = str(home(name, folder) / CODE), Path(tempfile.mkdtemp(prefix=f"{WORK}{os.getpid()}-", dir=shared)), []
    so_far = kept(env["DEN_KEEP"], name, choice) if env.get("DEN_KEEP") else work  # Run by hand, there is nothing to carry on.

    def tell(**more):
        """For den_worker.py, whole at once: it reads this while the provider runs."""
        if env.get("DEN_RESULT"):
            part = Path(env["DEN_RESULT"] + ".part")
            part.write_text(json.dumps(more), "utf-8")
            os.replace(part, env["DEN_RESULT"])

    def announce(path):
        """Says where another title goes, and waits until Den knows whose it is: a private account's is never on everyone's list."""
        top = next(p for p in [path, *path.parents] if p.parent.name in ("Movies", "Shows") and p.parent.parent == Path(shared) or p.parent == Path(shared))
        tell(became=path.relative_to(shared).as_posix(), top=top.relative_to(shared).as_posix(), here=top.exists())
        until = time.monotonic() + 30
        while env.get("DEN_RESULT") and not os.path.exists(env["DEN_RESULT"] + ".seen"):
            if time.monotonic() > until:
                raise Problem("Den didn't answer, so it wasn't saved.")
            time.sleep(0.05)

    def save(found):
        if not isinstance(found, (str, os.PathLike)) or not os.path.exists(found):
            raise Problem(f"The provider {name} gave a file that isn't there.")
        real, it = really(found, kind, own, title) if choice else (kind, None)
        best = pick(found, real)
        if not best:
            tell(useless=True)  # So that one isn't downloaded again.
            raise Problem(f"The provider {name} gave no {'video' if real == 'movie' else 'episodes named like S01E02'}.")
        if real == "movie" and really(found, "movie", None, title)[0] == "series" and len(pick(found, "series")) > 1:
            raise Problem(f"The provider {name} gave several episodes, not a movie.")
        if real == "series" and not it:  # Another title that was picked is kept whole.
            asked = within(best, season, episode)
            if not asked:
                tell(useless=True)
                raise Problem(f"The provider {name} gave other episodes, not {words(season, episode)}.")
            if len(asked) < len(best):
                print(f"Left out {len(best) - len(asked)} of {len(best)} episodes: only {words(season, episode)} was asked for.")
            new = {at: v for at, v in asked.items() if at not in have}
            if not new:
                print("Your folder has every episode of it already.")
                saved.append(found)
                return
            unnamed, best = videos(found) - len(best), new
        else:
            unnamed = videos(found) - len(best)
        if real == "series" and unnamed > 0:
            print(f"Left out {unnamed} of {videos(found)} videos: the same episode twice, or no number like S01E02.")
        fits = {at: v for at, v in best.items() if not most or v[1].st_size <= most}
        if not fits:
            tell(useless=True)
            raise Problem(f"What the provider {name} gave is larger than your maximum of {most / GB:g} GB, so it wasn't saved.")
        if len(fits) < len(best):
            print(f"Left out {len(best) - len(fits)} of {len(best)} episodes: larger than your maximum of {most / GB:g} GB.")
        to = (it["title"] or title, it["year"], it["imdb"]) if it else (title, year, wanted)
        first = min(fits, key=str)
        if it:
            announce(target(Path(shared), real, *to, first, fits[first][0].suffix.lower()))
        real_path = Path(os.path.realpath(found))
        place(fits, Path(shared), real, *to, so_far if Path(os.path.realpath(so_far)) in (real_path, *real_path.parents) else work)
        if it:
            print(f"Saved as {to[0]}{f' ({to[1]})' if to[1] else ''}, a {'movie' if real == 'movie' else 'show'} of its own.")
        saved.append(found)

    try:
        sys.path += [str(Path(file).parent / PACKAGES), str(Path(file).parent)]  # Its folder can hold more files to import.
        space = {"__name__": f"den_provider_{name}", "__file__": file}
        exec(compile(Path(file).read_bytes(), file, "exec"), space)
        if not callable(space.get("run")):
            raise Problem(f"The provider {name} has no run function.")
        given = space["run"]({"query": title, "category": kind, "page": 1, "year": year, "id": wanted, "work": str(work), "keep": str(so_far),
                      "format": env.get("DEN_FORMAT") or None, "size_from": low, "size_to": high, "size_max": most, "choice": choice,
                      "season": season, "episode": episode, "have": sorted(have)}, save)
        if isinstance(given, (list, tuple)) and not saved:
            offered(given, most, env, title, kind, year, wanted)
    except Problem:
        raise
    except ModuleNotFoundError as e:
        raise Problem(f"The provider {name} needs the package {e.name}. Add it to its {NEEDS}, then run: python3 server/den_provider.py --install {name}") from None
    except Exception as e:  # Its own words can quote an address with a key, so only where it went wrong.
        line = e.lineno if isinstance(e, SyntaxError) else next((f.lineno for f in reversed(traceback.extract_tb(e.__traceback__)) if f.filename == file), None)
        raise Problem(f"The provider {name} failed ({type(e).__name__}{f', line {line}' if line else ''}).") from None
    finally:
        shutil.rmtree(work, ignore_errors=True)
    return 0 if saved else NOT_YET


if __name__ == "__main__":
    signal.signal(signal.SIGTERM, lambda *_: sys.exit(1))  # So the work folder is cleared away.
    try:
        if len(sys.argv) == 3 and sys.argv[1] == "--install":
            sys.exit(install(sys.argv[2]))
        sign_ins()
        sys.exit(main(sys.argv[1]))
    except Problem as e:
        sys.exit(str(e))
