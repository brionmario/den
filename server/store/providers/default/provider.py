"""The default provider: gets films that are free to download, from the Internet Archive and Wikimedia Commons.

From the Archive it takes only the curated feature films that say they are in the public domain or have a Creative Commons
license. Commons holds nothing else. It has no shows.

For a store of your own, copy this folder into custom/, beside it, under a new name, replace process() and download(), and choose it on the admin page under Library, Movie store.
An image.png (or .jpg, .webp) in the folder is shown on its card. Your copy stays out of git, so your endpoint and its
key can be in it.
"""

# HOW TO WRITE A PROVIDER, for a person or a coding agent
#
# Know these about the store first, and ask the owner for what is missing:
#   - its address, and how to search it: the method, the parameters, an example request and its response
#   - how to download a result: which field has the link, and any headers
#   - its key, if it has one. Never print it or put it in an error.
#
# Work in a copy of this folder, server/store/providers/custom/<my_store>/, and change nothing outside it.
# server/den_provider.py is what runs it.
#
#   1. Keep run() as it is. Replace process(), which finds the title, and download(), which gets it. process() gives back:
#        a dict          the one that clearly matches. download() gets it, and Den saves it.
#        a list of them  several match, and it isn't clear which to take: see CHOICES below. Nothing is downloaded.
#        None            the store doesn't have it. Den looks again later.
#      What `ask` holds is described there.
#   2. Search the store, page by page, until a result matches: on the ID if the store has it, otherwise on the title and
#      the year. Never guess. Return None when nothing matches.
#   3. When several match, follow what the owner chose on the admin page. For each film or episode: leave out any larger
#      than ask["size_max"], then prefer a size from ask["size_from"] to ask["size_to"], then ask["format"]. Those last
#      three are only preferences, so take the closest rather than nothing. Check the size before downloading: Den won't
#      save one over the maximum. Each is None when the owner has no preference. Sizes are in bytes.
#   4. In download(), save into ask["work"], in chunks rather than all in memory, and return the path of the file or folder. Den
#      names it after the title and saves it in the shared folder, so don't write there.
#   5. For a series, get what was asked for: the whole show when ask["season"] is None, that season when only it is set, or
#      the one episode when ask["episode"] is too. Put the episodes in one folder, named like S01E02, and return the folder.
#      Den leaves out what wasn't asked for and what the shared folder has (ask["have"]), so don't download those.
#   6. Keep the video's real extension, such as .mkv or .mp4. Subtitles go beside the video, with the same name.
#   7. Print each step, and call progress() with how far the download is. See LOGS and DOWNLOADS PAGE below.
#   8. Give every request a timeout. Let errors raise: Den shows their type and line, and asks again later.
#      To carry on after Den was restarted, save into ask["keep"] instead: a folder like ask["work"], but one that still has what
#      an earlier run of this request put there. Look at what is in it first, and never take half a file for a whole one. Den
#      deletes it when the title is saved, when it fails before any came, and when it is stopped or removed.
#   9. Several of these can run at once, each for another title. Keep every temporary file in ask["work"] or ask["keep"], which
#      are this one's own, and use no fixed port, session or settings file that two would share.
#  10. Keep it working on Python 3.9, and use Python's standard library where it is enough. For anything else, see below.
#
# CHOICES
#
# When several fit equally well, or none fits what the owner prefers, let whoever asked decide. Return a list from
# process(), best first and 20 at most, without downloading anything:
#
#   return [{"id": "8841", "name": "Metropolis, restored, 1080p, MKV", "size": 4200000000,
#            "seeders": 54, "leechers": 3, "added": "2024-05-01"}, ...]
#
#   - "name" is what they see. Say what sets it apart, in plain words, without the store's address. "size" is in bytes;
#     leave it out if the store doesn't say. Den leaves out those over the maximum.
#   - "seeders", "leechers" and "added" (the date, as above) are shown under the name, to help them pick. Give those the
#     store has, as whole numbers, and leave out the rest. Den adds the quality, such as 1080p, Blu-ray or HEVC, from the name.
#   - When nothing matches exactly, the list can have what comes closest: another movie, or a show. What is picked is
#     then saved under its own name, not that of the title asked for. Say so with "exact": False, and what it is with "title",
#     "year" and "category" ("movie" or "series"). "exact": True says it is the title asked for. Without "exact", Den
#     goes by the name: "Dune (2021), 1080p" is Dune, and "Dune Part Two (2024)" and "Dune S01" aren't.
#     A name with no year, such as "Large" or "Arrival, 1080p", says too little: then the downloaded file's name decides.
#   - For several episodes, "episodes" is how many: the maximum size is for each. Whatever is picked, its files settle
#     whether it is a movie or a show.
#   - Den asks them, or the owner on the admin page, and then runs this again with ask["choice"] set to the "id" they
#     picked. Look at it first: return that one's dict, without asking again. Only when the store no longer has it, search
#     afresh. It stays set when a download fails, so the same one is tried again. "id" isn't shown, so it can be whatever
#     finds the file again.
#   - Ask only when it matters: a clear best match shouldn't need an answer.
#   - "source" puts the list in sections, one for each place it came from. Den knows "archive" and "commons", which this one
#     uses, and has the words for them in SOURCES in den_provider.py. Any other is left out, and the list stays in one piece.
#
# MAGNET LINKS
#
# If download() can get any magnet link, put this line in the file, at the start of a line: MAGNETS = True
# Switch source on the admin page then also takes a link the owner pastes, and this runs with it as ask["choice"]. Look for one that
# starts with "magnet:" before anything else, and get it without searching. It can have no name, size or trackers. Never print it.
#
# SIGNING IN
#
# An email, password or key can be in server/store/.env, a NAME=value on each line. Den puts them in the environment for
# each run, so read them with os.environ["MY_STORE_PASSWORD"]. Git ignores that file. Never print what is in it.
#
# LOGS
#
# What a provider prints is shown on the admin page under Logs, beside the title, as it happens. Use print(), not a file:
#
#   print("Asking the store.")                 a step, in plain words
#   print("Page 2: 20 results, none match.")   what came back
#   print("Downloading, 1.4 GB.")              what it chose
#   print("42%")                               how far it is: moves the progress bar, and takes the last percentage's place
#   progress(42, size=5e9, speed=3e6)          the same, and shows the size and speed on the admin page under Downloads
#
#   - Prefer progress() for a download, after `from den_provider import progress`. All of it is optional: the percentage, then
#     size= in bytes, speed= and upload= in bytes a second, peers= for how many it is connected to, seeders= for how
#     many have all of it, doing= (see DOWNLOADS PAGE), and using= for the program that downloads it: once is enough.
#     Leave the percentage out until the download has begun. Call it as often as you like: Den lets one through each second,
#     and prints the line for Logs itself.
#
#   - Say why before returning None. The last line printed is also shown beside the title under Requests.
#   - Print a percentage only for how far the download is, and at most once a second. Any "%" in a line moves the bar.
#   - Leave out the title: the page shows it already, and one can have a "%" in it.
#   - Print less than 300 lines for a title, percentages aside: past that, the oldest are cleared. Each is cut at 300
#     characters. One line for how many results came back says more than a line for each.
#   - Never print the key, a header, a whole address or a whole response. Den takes out the keys and addresses it
#     recognises, but not all of them, and the page is open to the home network.
#   - Den adds when it starts, when it is done and what went wrong, so there is no need to print those.
#
# DOWNLOADS PAGE
#
# The admin page has a Downloads page, like that of a torrent client: a bar, the size, speed, upload, seeders, peers and time left for
# each title. It shows only what the provider gives to progress(), and Den works out the time left. So:
#
#   - An ordinary download gives percent, size and speed. A torrent gives upload, peers and seeders too.
#   - doing= says what holds it up: "queued", "checking" (what it has already), "finding" (others to get it from), "stalled"
#     (nothing is coming) or "paused". Leave it out while it downloads. Anything else is ignored.
#   - using= is the name of the program: 30 letters, numbers and spaces at most, and never an address. With "Transmission",
#     the page links to its own page on the computer Den runs on.
#   - can= says which buttons the page shows for it: "pause", "check" (its files again), "peers" (find more) and "limits". Once
#     is enough. Leave out what the program can't do.
#   - orders(), after `from den_provider import orders`, gives what was pressed since the last time, oldest first. Look about
#     once a second. Each is a dict: {"do": "pause"}, "resume", "check", "peers", or {"do": "limits", "down": 2000000, "up": None}
#     in bytes a second, None for no limit. Give the limits back as down= and up= in progress(), so the page shows them.
#   - Say doing="paused" while it is: Den leaves that time out of the 6 hours a run may take. Leave it out of your own limits too.
#   - Stop on that page ends the provider with SystemExit, and gives it 5 seconds. Clean up in a `finally`, as below, so
#     nothing is left running.
#   - When there can be one program or another, look for each in turn, and say in the error what to install or start.
#
# With Transmission: transmission-daemon has to run on this computer, and requirements.txt has transmission-rpc==7.0.13.
# process() gives back "link", a magnet link or the address of a .torrent file. Get only what the owner may download.
#
#   --- example
#   import os
#   import time
#
#   from den_provider import orders, progress
#   from transmission_rpc import Client
#
#   QUIET = 30 * 60  # Seconds without anything new before it gives up.
#
#   def download(ask, found):
#       client = Client(host="localhost", port=9091)
#       before = {t.id for t in client.get_torrents(arguments=["id"])}
#       torrent = client.add_torrent(found["link"], download_dir=ask["keep"])  # It checks what is there, and gets the rest.
#       if torrent.id in before:  # The owner's own: never touch it.
#           print("Transmission has this one already. Remove it there first.")
#           raise RuntimeError
#       done, left, since, limits = False, None, time.monotonic(), {}
#       try:
#           while not done:
#               for order in orders():
#                   if order["do"] == "pause":
#                       client.stop_torrent(torrent.id)
#                   elif order["do"] == "resume":
#                       client.start_torrent(torrent.id)
#                   elif order["do"] == "check":
#                       client.verify_torrent(torrent.id)
#                   elif order["do"] == "peers":
#                       client.reannounce_torrent(torrent.id)
#                   elif order["do"] == "limits":
#                       limits = {"down": order["down"], "up": order["up"]}  # Transmission counts in KB.
#                       client.change_torrent(torrent.id, download_limited=bool(limits["down"]), download_limit=(limits["down"] or 0) // 1000,
#                                             upload_limited=bool(limits["up"]), upload_limit=(limits["up"] or 0) // 1000)
#               t = client.get_torrent(torrent.id)
#               if t.error == 3:  # 1 and 2 are only a tracker's, and it can go on without.
#                   print("Transmission had a problem saving it.")
#                   raise RuntimeError
#               ready = t.metadata_percent_complete == 1  # Before that, a magnet link has no size yet.
#               path = os.path.join(ask["keep"], t.name)
#               done = ready and "check" not in t.status and t.left_until_done == 0 and os.path.exists(path)
#               doing = ("checking" if "check" in t.status else "paused" if t.status == "stopped" else "queued" if t.status == "download pending" else "finding" if not ready
#                        else "stalled" if not t.rate_download and not done else None)
#               seeders = max((s.seeder_count for s in t.tracker_stats), default=-1)  # -1 when no tracker says: Den leaves it out.
#               progress(t.progress if ready else None, size=t.size_when_done if ready else None, speed=t.rate_download,
#                        upload=t.rate_upload, peers=t.peers_connected, seeders=seeders, doing=doing, using="Transmission",
#                        can=("pause", "check", "peers", "limits"), **limits)
#               if (ready, t.left_until_done) != left or doing in ("paused", "checking"):
#                   left, since = (ready, t.left_until_done), time.monotonic()
#               elif time.monotonic() - since > QUIET:
#                   print("Nothing came for 30 minutes, so it was stopped.")
#                   raise RuntimeError
#               time.sleep(1)
#           return path
#       finally:  # Also when Stop is pressed in Den.
#           client.remove_torrent(torrent.id, delete_data=False)  # Den deletes the files, unless it is only being restarted.
#   --- end
#
# If it needs packages, list them in the requirements.txt beside this file, one a line, with a version. Then install them:
#
#   python3 server/den_provider.py --install <my_store>
#
# They go in a packages folder in the provider's own, so `import` finds them and other providers aren't affected. Run it
# again after changing the list, or after a new version of Python. Share the list with the provider, not the packages.
# A program, such as ffmpeg, can't be listed: say at the top of the file how to get it, and look for it with shutil.which().
#
# Try it from the project's folder, with a title the store has:
#
#   mkdir -p /tmp/den-test
#   DEN_TITLE="Metropolis" DEN_YEAR=1927 DEN_KIND=movie DEN_ID=tt0017136 DEN_FOLDER=/tmp/den-test python3 server/den_provider.py <my_store>
#   echo $?
#
# For part of a show, add DEN_KIND=series DEN_SEASON=4, and DEN_EPISODE=1 for one episode.
# To try the owner's choices too, add DEN_FORMAT=mkv, and DEN_SIZE_FROM, DEN_SIZE_TO and DEN_SIZE_MOST in bytes.
#
# 0: saved, so check that the file in /tmp/den-test plays. 75: the store doesn't have it. 1: it failed, and says why.
# Try a title the store doesn't have too: that has to end with 75. What it prints is what Logs will show, so read that too.

import hashlib
import json
import os
import re
import time
import urllib.parse
import urllib.request

from den_find import VIDEO, key, titled
from den_provider import progress


def run(ask, save):
    found = process(ask)
    if isinstance(found, list):
        return found  # Den asks which one, and runs this again.
    if found:
        path = download(ask, found)
        print("Saving it in the shared folder.")
        save(path)  # Names it after the title and puts it in the shared folder.


def process(ask):
    """Finds the title, without downloading it. Gives back a dict for the one that matches, a list of them to choose from
    (see CHOICES above), or None when there is none. Each is like this, with anything else download() needs:

    {"id": "8841", "name": "Metropolis, restored, 1080p, MKV", "size": 4200000000}

    ask["query"]     the title, such as "Metropolis"
    ask["category"]  "movie" or "series"
    ask["page"]      1, the page of results to start at
    ask["year"]      1927, or None
    ask["id"]        the catalog's ID, such as "tt0017136"
    ask["season"]    for a show, the season that was asked for (0 for specials), or None for all of them
    ask["episode"]   the one episode of it, or None for the whole season
    ask["have"]      the episodes that are in the shared folder already, as a list of (season, episode)
    ask["format"]    the file format to prefer: "mkv", "mp4", "webm", "mov", "avi", or None for any
    ask["size_from"], ask["size_to"]  the sizes to prefer for each film or episode, in bytes, or None
    ask["size_max"]  the largest one may be, in bytes, or None. Den doesn't save a larger one
    ask["choice"]    the "id" of the one that was picked from your list, or None. Return that one's dict
    ask["work"]      an empty folder to put files in; it is deleted afterwards
    ask["keep"]      the same, but it has what this request had so far when Den was restarted

    print() what it does: the admin page shows it under Logs. print("42%") moves the progress bar.
    """
    if ask["category"] != "movie":
        print("The default store has only movies.")
        return None
    found, failed = [], 0
    for name, search in (("the Internet Archive", archive), ("Wikimedia Commons", commons)):
        try:
            films = search(ask)
        except (OSError, ValueError, KeyError) as e:  # The other one may still have it.
            failed += 1
            print(f"Couldn't search {name} ({type(e).__name__}).")
            continue
        fits = [f for f in films if not (ask["size_max"] and f["size"] > ask["size_max"])]
        larger = f", {len(films) - len(fits)} over the maximum size" if len(fits) < len(films) else ""
        print(f"Asked {name}: {len(films)} match{'' if len(films) == 1 else 'es'}{larger}.")
        found += sorted(fits, key=lambda f: closeness(ask, f))[:EACH]
    if failed == 2:
        raise OSError
    if ask["choice"]:
        picked = next((f for f in found if f["id"] == ask["choice"]), None)
        if picked:
            return picked
    if not found:
        print("No film that is free to download matches.")
        return None
    return found[0] if len(found) == 1 else found


def download(ask, found):
    """Gets the one process() found, or the one that was picked. Gives back the path of the file or folder in ask["keep"]."""
    # Named after where it is from and its size, so only the same file is carried on with.
    path = os.path.join(ask["keep"], hashlib.sha256(f"{found['link']} {found['size']}".encode()).hexdigest()[:16] + found["end"])
    had = os.path.getsize(path) if os.path.exists(path) else 0
    if had == found["size"]:
        return path
    answer = fetch(found["link"], had if had < found["size"] else 0)
    if had and not (answer.headers.get("Content-Range") or "").startswith(f"bytes {had}-"):  # It sends all of it.
        had = 0
    print(f"Carrying on from {had / 1e9:.1f} of {found['size'] / 1e9:.1f} GB." if had else f"Downloading, {found['size'] / 1e9:.1f} GB.")
    done, began = had, time.monotonic()
    with answer, open(path, "ab" if had else "wb") as f:
        while True:
            some = answer.read(1 << 20)
            if not some:
                break
            f.write(some)
            done += len(some)
            progress(done * 100 / found["size"], size=found["size"], speed=(done - had) / max(time.monotonic() - began, 0.1))
    if done < found["size"]:
        print("The download stopped early.")
        raise OSError
    return path


EACH = 10  # From each place, so both fit in the 20 Den shows.
NOT_THE_FILM = re.compile(r"\b(?:trailers?|teasers?|clips?|credits|scenes?|excerpts?|samples?|previews?)\b", re.I)


def fetch(address, start=0, **more):
    if more:
        address += "?" + urllib.parse.urlencode(more, doseq=True)
    return urllib.request.urlopen(urllib.request.Request(address, headers={"User-Agent": "Den movie store", **({"Range": f"bytes={start}-"} if start else {})}), timeout=30)


def matches(ask, name, year=None):
    """The same title, and a year at most one off. Without a year it could be another film, so then it isn't taken."""
    called, made = titled(name)
    year = made or year
    return (key(called) == key(ask["query"]) and not NOT_THE_FILM.search(name[len(called):])
            and (not ask["year"] or bool(year) and abs(year - ask["year"]) <= 1))


def closeness(ask, film):
    """For sorting: a size the owner prefers first, then their format, then the largest."""
    off = max((ask["size_from"] or 0) - film["size"], film["size"] - (ask["size_to"] or film["size"]), 0)
    return off, bool(ask["format"]) and film["end"] != "." + ask["format"], -film["size"]


def film(source, id, name, year, height, size, link, end):
    name = " ".join(name.replace("_", " ").split())
    called = name if not year or str(year) in name else f"{name} ({year})"
    return {"id": f"{source}:{id}", "source": source, "exact": True, "size": size, "link": link, "end": end,
            "name": ", ".join([called] + [f"{height}p"] * bool(height) + [end[1:].upper()])}


def archive(ask):
    """One file from each item: the one closest to what the owner prefers. Anyone can upload to the Archive and pick a license, so only its curated films count."""
    with fetch("https://archive.org/advancedsearch.php", q=f"title:({key(ask['query'])}) AND mediatype:movies AND collection:feature_films AND licenseurl:*",
               rows=50, output="json", **{"fl[]": ["identifier", "title", "year", "licenseurl"]}) as answer:
        items = json.load(answer)["response"]["docs"]
    films = []
    for item in items:
        name, year = str(item.get("title") or ""), int(item["year"]) if str(item.get("year") or "").isdigit() else None
        if "creativecommons.org/" not in str(item.get("licenseurl")) or not matches(ask, name, year):
            continue
        with fetch(f"https://archive.org/metadata/{urllib.parse.quote(item['identifier'])}/files") as answer:
            files = json.load(answer).get("result") or []
        own = []
        for f in files:
            end, size = os.path.splitext(f["name"])[1].lower(), str(f.get("size") or "")
            if end in VIDEO and size.isdigit() and int(size) and f.get("private") != "true" and not NOT_THE_FILM.search(f["name"]):
                height = str(f.get("height") or "")
                own.append(film("archive", f"{item['identifier']}/{f['name']}", name, year, int(height) if height.isdigit() else None, int(size),
                                f"https://archive.org/download/{urllib.parse.quote(item['identifier'])}/{urllib.parse.quote(f['name'])}", end))
        fits = [f for f in own if not (ask["size_max"] and f["size"] > ask["size_max"])]
        films += sorted(fits or own, key=lambda f: closeness(ask, f))[:1]
        if len(films) == EACH:
            break
    return films


def commons(ask):
    with fetch("https://commons.wikimedia.org/w/api.php", action="query", format="json", generator="search", gsrnamespace=6, gsrlimit=50,
               gsrsearch=f'filetype:video intitle:"{key(ask["query"])}"', prop="imageinfo", iiprop="url|size") as answer:
        pages = json.load(answer).get("query", {}).get("pages", {})
    films = []
    for page in sorted(pages.values(), key=lambda p: p.get("index", 0)):
        name, end = os.path.splitext(page["title"].partition(":")[2])
        info = (page.get("imageinfo") or [{}])[0]
        if end.lower() in VIDEO and info.get("size") and info.get("url") and matches(ask, name):
            films.append(film("commons", page["title"], name, None, info.get("height"), info["size"], info["url"], end.lower()))
    return films
