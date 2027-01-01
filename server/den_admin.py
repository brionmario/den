"""Den's admin side: sign-in, paired devices, service keys, and passing the apps' requests on.

The service keys (TMDB, a debrid account, OpenSubtitles) are kept on this computer only.
An app asks this server, the server adds the key and asks the service, so no key is ever
on a phone, a tablet or a TV. Used by den_server.py; standard library only.
"""
import hashlib
import hmac
import http.client
import ipaddress
import json
import os
import re
import secrets
import threading
import time
import urllib.error
import urllib.request
from pathlib import Path, PurePosixPath
from urllib.parse import parse_qsl, quote, urlencode, urlsplit

import den_provider
from den_find import drives

ADMIN_COOKIE = "den_admin"
DEFAULT_USER = DEFAULT_PASSWORD = "admin"
MIN_PASSWORD = 8
SESSION_SECONDS = 12 * 3600
PRIVATE_SECONDS = 12 * 60 * 60  # How long a private account stays open in an app, at most.
ITERATIONS = 310_000
MAX_REPLY = 8 * 1024 * 1024
MAX_TIMES = 64 * 1024
DEBRID = ("real_debrid", "all_debrid", "torbox")
LOCAL = "local"  # Play from the shared folders only.
FIND = "find"  # What runs for a request, instead of a script's path: Den's own den_find.py.
ID = r"[A-Za-z0-9_-]{1,64}"
DRIVES = ":drives"  # What the folder picker asks for above every drive on Windows. No folder can have this name there.


def digest(token):
    return hashlib.sha256(token.encode("utf-8", "replace")).hexdigest()


def text(value, limit=80):
    """One line of plain text from a request, or an empty string."""
    return re.sub(r"[\x00-\x1f\x7f]+", " ", value).strip()[:limit] if isinstance(value, str) else ""


def adult_query(rest, query, adult):
    """A TMDB call with `include_adult` as this computer says, whatever the app sent. Only lists and searches take it."""
    pairs = [(k, v) for k, v in parse_qsl(query, keep_blank_values=True) if k.lower() != "include_adult"]
    if rest.lstrip("/").startswith(("search/", "discover/")):
        pairs.append(("include_adult", "true" if adult else "false"))
    return urlencode(pairs, quote_via=quote)


def words(message):
    """An answer to an app in this computer's own words, marked so it isn't taken for the service's."""
    return json.dumps({"error": message, "from": "den"}).encode()


class Devices:
    """Who may watch. Each device has its own token, kept only as a hash, so one can be removed."""

    SAVE_EVERY = 600
    WATCHING = 60

    def __init__(self, rows, save, old_token=None):
        self.rows, self.save, self.lock = [dict(r) for r in rows], save, threading.Lock()
        self.live = {}  # id -> [last file request (monotonic), open streams]
        # Before each device had its own token they all shared one. Those stay paired.
        if old_token and not self.rows:
            self.rows.append({"id": secrets.token_hex(6), "name": "Paired earlier", "app": "", "hash": digest(old_token), "last": 0})

    def add(self, name, app):
        token = secrets.token_urlsafe(32)
        with self.lock:
            self.rows.append({"id": secrets.token_hex(6), "name": text(name) or "Device", "app": text(app),
                              "hash": digest(token), "last": int(time.time())})
        self.save()
        return token

    def find(self, token):
        """The device with this token, noting that it was here."""
        wanted, now, stale = digest(token), int(time.time()), False
        with self.lock:
            found = next((r for r in self.rows if hmac.compare_digest(r["hash"], wanted)), None)
            if found and now - found["last"] > self.SAVE_EVERY:
                found["last"], stale = now, True
        if stale:
            self.save()
        return found

    def remove(self, device_id):
        with self.lock:
            before = len(self.rows)
            self.rows = [r for r in self.rows if r["id"] != device_id]
            gone = len(self.rows) != before
        if gone:
            self.save()
        return gone

    def clear(self):
        with self.lock:
            self.rows = []

    def watching(self, device, change):
        """A file was asked for (+1) or finished (-1)."""
        with self.lock:
            row = self.live.setdefault(device["id"], [0.0, 0])
            row[0], row[1] = time.monotonic(), max(0, row[1] + change)

    def list(self):
        now = time.monotonic()
        with self.lock:
            out = []
            for r in self.rows:
                last, streams = self.live.get(r["id"], (None, 0))
                out.append({"id": r["id"], "name": r["name"], "app": r["app"], "last": r["last"],
                            "watching": streams > 0 or (last is not None and now - last < self.WATCHING)})
            return out


class Accounts:
    """Everyone's profiles, the same on every device, and what the owner lets each one do.

    There is always a Guest. A profile has no password: a switch says what Den keeps and shows, and keeps nothing
    from someone who picks another profile. What a profile keeps is in den_kept.py.

    A private account has a password of its own. What it asked for is on nobody else's list, nor on its own until
    that password is typed; the app hides the rest it keeps in the same way.

    Profiles were on each device before. The ones a device still has join these once: its first one is the Guest,
    unless it was private or has a name, and others join by name.
    """

    SWITCHES = ("history", "share", "searches")
    NEW = {**{s: True for s in SWITCHES}, "adult": False}  # As an account starts. The apps aren't told of `adult`.
    GUEST, UNNAMED = "main", ("me", "guest")  # The first profile was "Me" on every device.
    MOST, MOST_TITLES = 50, 2000
    ID = re.compile(r"[A-Za-z0-9_-]{1,64}")

    def __init__(self, raw, save, forgotten=lambda profile: None):
        raw = raw if isinstance(raw, dict) else {}
        # Who asked for each title that was fetched, by key; "" is someone without an account. Oldest first.
        self.asked = {k: list(v) for k, v in raw.get("asked", {}).items() if isinstance(v, list)}
        # Of those, the ones a private account has that the owner lets everyone see.
        self.shared = {k for k in raw.get("shared", []) if isinstance(k, str) and k in self.asked}
        # The titles the owner chose people for on the Library page, each with those: it is for them, whoever asked or shares.
        only = raw.get("only")
        self.only = {k: [w for w in v if isinstance(w, str)] for k, v in only.items() if isinstance(v, list)} if isinstance(only, dict) else {}
        self.save, self.lock, self.forgotten = save, threading.Lock(), forgotten
        # The private accounts, each with its password and what that opened. One whose profile is removed
        # stays here, so that doesn't put its titles on everyone's list.
        private = raw.get("private")
        if not isinstance(private, dict):  # There was one "super admin" before.
            private = {raw["super"]: raw.get("password")} if raw.get("super") else {}
        self.private = {k: Account(v, save) for k, v in private.items() if isinstance(v, dict) and v.get("hash")}
        # Which of these a device's own profile became, by "<device ID>/<its ID there>", and the devices that use these now.
        self.became = {k: v for k, v in (raw.get("became") or {}).items() if isinstance(v, str)}
        self.joined = {d for d in raw.get("joined") or [] if isinstance(d, str)}
        rows = [r for r in raw.get("list", []) if isinstance(r, dict) and "id" in r]
        self.rows = [{**self.NEW, **r} for r in rows if "device" not in r]
        if not self._find(self.GUEST):
            self.rows.insert(0, {**self.NEW, "id": self.GUEST, "name": "Guest", "avatar": "Bear", "theme": "Ink"})
        for r in rows:
            if "device" in r:
                self._gather({**self.NEW, **r})

    def data(self):
        with self.lock:
            return {"list": [dict(r) for r in self.rows], "private": {k: v.data() for k, v in self.private.items()}, "asked": {k: list(v) for k, v in self.asked.items()},
                    "shared": sorted(self.shared), "only": {k: list(v) for k, v in self.only.items()}, "became": dict(self.became), "joined": sorted(self.joined)}

    def _find(self, key):
        return next((r for r in self.rows if r["id"] == key), None)

    def _place(self, device_id, theirs, name, private=False):
        """The profile that one of a device's own is, or None when it is new here."""
        if theirs == self.GUEST and name.lower() in self.UNNAMED and not private:
            return self._find(self.GUEST)
        others = {v for k, v in self.became.items() if k.startswith(device_id + "/")}  # Two on one device are two people.
        if theirs != self.GUEST and theirs not in others and self._find(theirs):
            return self._find(theirs)
        return next((r for r in self.rows if r["name"].lower() == name.lower() and r["id"] not in others
                     and not (private and r["id"] == self.GUEST)), None)

    def _new(self, theirs, **about):
        free = theirs != self.GUEST and not self._find(theirs) and theirs not in self.private
        row = {**self.NEW, **about, "id": theirs if free else secrets.token_hex(6)}
        self.rows.append(row)
        return row

    def _gather(self, r):
        """One profile of one device, from when each device had its own. Nothing that was hidden shows because of it."""
        old = f"{r['device']}/{r['id']}"
        lock = self.private.pop(old, None)
        row = self._place(r["device"], r["id"], r["name"], bool(lock))
        if row and lock and row["id"] in self.private:
            row = None  # Two passwords are two accounts.
        about = {k: v for k, v in r.items() if k not in ("device", "id")}
        if row is None:
            row = self._new(r["id"], **about)
        elif row["id"] == self.GUEST and not any(v == self.GUEST for v in self.became.values()):
            row.update({k: v for k, v in about.items() if k != "name"})
        else:
            hers = bool(lock)  # The private one's choice counts, else the one that shows less.
            for key, side, locked in ((row["id"], row, row["id"] in self.private), (old, r, hers)):
                if side["share"] and not locked:  # What one of the two shared was everyone's, and stays so.
                    self.shared |= {t for t, who in self.asked.items() if key in who}
            if hers or row["id"] not in self.private:
                row.update({s: r[s] if hers else row[s] and r[s] for s in self.SWITCHES})
                row["adult"] = r["adult"] if hers else row["adult"] or r["adult"]
        if lock:
            self.private[row["id"]] = lock
        self.became[old] = row["id"]
        self.asked = {t: list(dict.fromkeys(row["id"] if k == old else k for k in who)) for t, who in self.asked.items()}

    def join(self, data, device):
        """The profiles a device had of its own, all of them. Gives which of these each one is, and what each may do.

        A device that hasn't been updated sends them again and again, and goes on using its own IDs."""
        given = data.get("profiles")
        if not isinstance(given, list) or len(given) > self.MOST:
            raise ServiceError(f"Send up to {self.MOST} profiles.")
        with self.lock:
            good = []
            for p in given:
                p = p if isinstance(p, dict) else {}
                theirs, name = p.get("id"), text(p.get("name"), 40)
                if not (isinstance(theirs, str) and self.ID.fullmatch(theirs) and name) or any(theirs == g[0] for g in good):
                    raise ServiceError("Send each profile's ID and name.")
                good.append((theirs, name, p))
            ids, changed = {}, False
            for theirs, name, p in good:
                key = f"{device['id']}/{theirs}"
                if key not in self.became:
                    # One that was private there never becomes the Guest.
                    row = self._place(device["id"], theirs, name, p.get("private") is True) or self._new(theirs, name=name, avatar=text(p.get("avatar"), 20), theme=text(p.get("theme"), 20))
                    self.became[key], changed = row["id"], True
                if self._find(self.became[key]):  # Else it was removed since.
                    ids[theirs] = self.became[key]
            told = {theirs: self._rules(self._find(row)) for theirs, row in ids.items()}
        if changed:
            self.save()
        return {"accounts": told, "ids": ids}

    def moved(self, device):
        """The device has these profiles now, so its own IDs mean nothing any more."""
        with self.lock:
            new = device["id"] not in self.joined
            self.joined.add(device["id"])
        if new:
            self.save()

    def _rules(self, row):
        return {**{s: row[s] for s in self.SWITCHES}, "private": row["id"] in self.private}

    def everyone(self):
        """For the apps: the profiles, and what each may do."""
        with self.lock:
            return {"profiles": [{k: r[k] for k in ("id", "name", "avatar", "theme")} for r in self.rows], "accounts": {r["id"]: self._rules(r) for r in self.rows}}

    def rules(self, key):
        with self.lock:
            row = self._find(key)
            return row and self._rules(row)

    def keep(self, data):
        """Adds a profile, or changes the name, animal and theme of one."""
        wanted, name = data.get("id"), text(data.get("name"), 20)
        if not (isinstance(wanted, str) and self.ID.fullmatch(wanted) and name):
            raise ServiceError("Type a name.")
        about = {"name": name, "avatar": text(data.get("avatar"), 20), "theme": text(data.get("theme"), 20)}
        with self.lock:
            row = self._find(wanted)
            if row:
                row.update(about)
            elif wanted in self.private:
                raise ServiceError("That profile can't be added.")
            elif len(self.rows) >= self.MOST:
                raise ServiceError(f"There can be up to {self.MOST} profiles.")
            else:
                self.rows.append({**self.NEW, **about, "id": wanted})
        self.save()

    def remove(self, key, owner=False):
        """Takes a profile away with what it kept. The Guest stays, and only the owner may remove a private account."""
        with self.lock:
            row = self._find(key)
            if row and (key == self.GUEST or key in self.private and not owner):
                raise ServiceError("That profile can't be removed.")
            self.rows = [r for r in self.rows if r is not row]
        if row:
            self.forgotten(key)
            self.save()

    def forget(self, device_id):
        """The device was removed. The profiles aren't its own, so they stay."""
        with self.lock:
            self.became = {k: v for k, v in self.became.items() if not k.startswith(device_id + "/")}
            self.joined.discard(device_id)
        self.save()

    def switch(self, data):
        with self.lock:
            row = self._find(data.get("key"))
            changes = {s: data[s] for s in self.NEW if s in data}
            if not row or not changes or not all(type(v) is bool for v in changes.values()):
                raise ServiceError("That account isn't there any more.")
            row.update(changes)
        self.save()

    def guard(self, key, password, requests=()):
        """Makes an account private, or changes its password. None makes it an ordinary one again."""
        with self.lock:
            if not (self._find(key) or password is None and key in self.private):
                raise ServiceError("That account isn't there any more.")
            if password is not None and not (isinstance(password, str) and MIN_PASSWORD <= len(password) <= 256):
                raise ServiceError(f"Use a password of at least {MIN_PASSWORD} characters.")
            if password is None:
                self.private.pop(key, None)
                self.shared = {t for t in self.shared if any(self._keeps(k) for k in self.asked.get(t, []))}
                if not self._find(key):  # Removed, and nobody is left to choose: what was only for it is everyone's.
                    left = {t for t, who in self.only.items() if all(k == key for k in who)}
                    self.only = {t: who for t, who in self.only.items() if t not in left}
                    self.shared |= {t for t in left if t in self.asked}
            else:
                self._settle(requests)
                lock = self.private.setdefault(key, Account({}, lambda: None))
        if password is not None:
            lock.change(password)  # Closes what the last password opened.
        self.save()

    def unlocked(self, key, token):
        """Whether what `key` keeps may be shown: it isn't private, or `token` came from its password."""
        lock = self.private.get(key)
        return lock is None or lock.signed_in(str(token or ""))

    def adult(self, token):
        """Whether `token` opened a private account that is marked as an adult's."""
        with self.lock:
            locks = [self.private.get(r["id"]) for r in self.rows if r["adult"]]
        return bool(token) and any(lock and lock.signed_in(token) for lock in locks)

    def give(self, title, key, share):
        """Whether everyone sees a title this private account has. One that was here already becomes its own when they don't."""
        with self.lock:
            if not (isinstance(title, str) and (re.fullmatch(r"tt\d{7,10}", title) or title in self.asked or title in self.only)) or key not in self.private or type(share) is not bool:
                raise ServiceError("That can't be changed any more.")
            who = self.asked.pop(title, [])
            self.only.pop(title, None)
            if share:
                self.shared.add(title)
            else:
                self.shared.discard(title)
                who = [k for k in who if k in self.private]  # Nobody else's any more.
            self.asked[title] = who if key in who else [*who, key]
        self.save()

    def allow(self, files, who, items):
        """The owner says who sees these files of `items`: everyone (None), or only the profiles in `who`."""
        chosen = [i for i in items if isinstance(files, list) and i["id"] in files]
        if not chosen:
            raise ServiceError("That title isn't in your folders any more.")
        with self.lock:
            if who is not None and not (isinstance(who, list) and who and all(isinstance(k, str) and self._find(k) for k in who)):
                raise ServiceError("Choose at least one person who is still there.")
            for key in {self._kept(i) or self._place_of(i, chosen, items) for i in chosen}:
                if who is not None:
                    self.only[key] = list(dict.fromkeys(who))
                    self.shared.discard(key)
                else:
                    self.only.pop(key, None)
                    if key in self.asked:
                        self.shared.add(key)
        self.save()

    @staticmethod
    def _place_of(item, chosen, items):
        """The key for a file with no catalog ID: a show's own folder, so that new episodes are in it too, else the file."""
        path = PurePosixPath(item["path"])
        folder = path.parent.parent if re.fullmatch(r"(?i)(season|series|s)[ ._-]*\d+|specials", path.parent.name) else path.parent
        inside = [i for i in items if folder in PurePosixPath(i["path"]).parents]
        alone = len(inside) > 1 and folder.name and {i["id"] for i in inside} <= {i["id"] for i in chosen}
        return f"in:{folder if alone else path}"

    def follow(self, before, items):
        """Files were matched to another title. The people chosen for them stay chosen. `before`: the key each had."""
        with self.lock:
            for i in items:
                old = before.get(i["id"])
                if old in self.only:
                    self.only.setdefault(self._kept(i) or f"in:{i['path']}", list(self.only[old]))

    def keys(self, items):
        with self.lock:
            return {i["id"]: self._kept(i) for i in items}

    def barred(self, item, viewer):
        """The owner chose who sees this one, and `viewer` isn't among them."""
        with self.lock:
            key = self._kept(item)
            return key in self.only and viewer not in self.only[key]

    def _who(self, title):
        """Who asked for a title. One whose profile was removed counts only when nobody else is left, or it was private."""
        who = self.asked.get(title, [])
        return [k for k in who if not k or k in self.private or self._find(k)] or who

    def viewer(self, device, profile):
        """The key of the profile a device says is watching, or "" when it isn't known."""
        with self.lock:
            key = profile if device["id"] in self.joined else self.became.get(f"{device['id']}/{profile}", profile)
            return key if self._find(key) else ""

    def _settle(self, requests):
        """Fills in who asked for what is on the request list from before that was kept here."""
        for r in requests:
            known = self.asked.get(title_of(r), [""])
            if "" in known:
                who = [self._asker(w) for w in r["who"]]
                self.asked[title_of(r)] = list(dict.fromkeys([*(k for k in known if k), *who])) or [""]

    def _asker(self, who):
        if who.get("account"):
            return who["account"]
        theirs = {v for k, v in self.became.items() if k.startswith(who["device"] + "/")}
        if not who["profile"]:  # The apps leave out the name of their first one.
            return self.became.get(f"{who['device']}/{self.GUEST}", "")
        return next((r["id"] for r in self.rows if r["id"] in theirs and r["name"] == who["profile"]), "")

    def asks(self, title, viewer, anew, requests=()):
        """Someone asked for a title. `anew` when it isn't here and nobody else waits for it."""
        with self.lock:
            self._settle(r for r in requests if title_of(r) == title)
            others = [] if anew else self.asked.get(title, [""])  # Here or asked for with nothing kept: everyone's.
            if anew:
                self.shared.discard(title)
                self.only.pop(title, None)
            self.asked.pop(title, None)
            self.asked[title] = others if viewer in others else [*others, viewer]
            for old in list(self.asked)[:-self.MOST_TITLES]:
                del self.asked[old]
                self.shared.discard(old)
        self.save()

    def secret(self, title, viewer):
        """Only private accounts asked for this one, and `viewer` isn't one of them."""
        with self.lock:
            if title in self.only:
                return viewer not in self.only[title]
            who = self._who(title)
            return bool(who) and viewer not in who and all(k in self.private for k in who)

    @staticmethod
    def title(item):
        """The catalog ID of a file, when the admin page or its folder's name gives one."""
        return item.get("match") or (re.findall(r"\{imdb-(tt\d+)\}", item["path"]) or [None])[-1]

    def _kept(self, item):
        """The key in `asked` for a file: its folder when that was chosen in place of another title, else its catalog ID.

        One without an ID is known by its folder, or by itself, once the owner chose who sees it."""
        path = PurePosixPath(item["path"])
        return next((k for p in (path, *path.parents) if (k := f"in:{p}") in self.asked or k in self.only), None) or self.title(item)

    def passes(self, title, folder, here):
        """What was chosen for a title is another one, saved in `folder`, so whoever asked for the title has that. `here`: some of it was there."""
        with self.lock:
            tagged = self.title({"path": folder})
            key = tagged or f"in:{folder}"
            others = self.asked.get(key, [""]) if here else []
            who = list(dict.fromkeys([*others, *self.asked.get(title, [""])]))
            chosen = self.only.get(title)
            if not here:
                self.shared.discard(key)
                self.only.pop(key, None)
                if chosen:
                    self.only[key] = list(chosen)
            if not (here and key not in self.asked):  # It was everyone's already.
                self.asked.pop(key, None)
                self.asked[key] = who
        self.save()

    def hidden(self, item, viewer, token=""):
        """Whether `viewer` doesn't see this one: the owner chose others for it, or those who asked for it are private or keep
        their downloads to themselves."""
        with self.lock:
            title = self._kept(item)
            if title in self.only:
                return not (viewer in self.only[title] and self.unlocked(viewer, token))
            who = self._who(title)
            if not who or title in self.shared or viewer in who and self.unlocked(viewer, token):
                return False
            return all(self._keeps(k) for k in who)

    def _keeps(self, key):
        row = self._find(key)
        return key in self.private or bool(row) and not row["share"]

    def titles(self, items):
        """For the admin page: each title in the folder with its files, who asked for it, who sees it (None is everyone), and which
        private accounts have it."""
        found, files = {}, {}
        with self.lock:
            for item in items:
                wanted = self._kept(item)
                if not wanted:
                    continue
                files.setdefault(wanted, []).append(item["id"])
                if wanted not in found:
                    folder = next((p for p in reversed(item["path"].split("/")) if wanted in p), "") or wanted.rpartition("/")[2].replace("in:", "")
                    found[wanted] = item.get("matchName") or re.sub(r"\s*\{imdb-tt\d+\}.*", "", folder) or wanted
            out = []
            for k, name in found.items():
                asked = self._who(k)
                sees = self.only.get(k)
                if sees is None and asked and k not in self.shared and all(self._keeps(w) for w in asked):
                    sees = asked
                out.append({"id": k, "name": name, "files": files[k], "asked": [w for w in asked if w], "access": sees and list(sees),
                            "by": [w for w in self.only.get(k, asked) if w in self.private], "shared": sees is None})
            return out

    def shown(self):
        """For the admin page. A private account that was removed is listed while it has titles."""
        with self.lock:
            rows = [{**{k: r[k] for k in ("name", "avatar", "theme", *self.NEW)}, "key": r["id"], "guest": r["id"] == self.GUEST, "private": r["id"] in self.private} for r in self.rows]
            lost = [k for k in self.private if not self._find(k) and any(k in who for who in (*self.asked.values(), *self.only.values()))]
            return rows + [{"name": "Removed account", "avatar": "", "theme": "", "history": False, "share": False, "searches": False, "adult": False,
                            "key": k, "guest": False, "private": True, "gone": True} for k in lost]


def title_of(row):
    """The catalog ID of what a request is for. Its own ID can also say which season or episode."""
    return row.get("title") or row["id"]


def named(row):
    """What was asked for, for the logs: "Show S04E01"."""
    season, episode = row.get("season"), row.get("episode")
    return row["name"] + ("" if season is None else f" S{season:02}" + ("" if episode is None else f"E{episode:02}"))


class Requests:
    """Titles someone tried to play that aren't in the folder: a list for the admin page, and for den_worker.py.

    A row is waiting, working, done, failed, choose: the movie store has several and someone who asked, or
    the owner on the admin page, has to say which, or missing: not here yet, and looked for again later.
    Only the worker moves it on; without one it just waits.
    What was chosen can be another title. It is saved as that, and `became` is its path in the folder.
    A show can be asked for whole, or by the season or the episode, each a row of its own: "tt1", "tt1:4" and "tt1:4:2".
    Each row keeps who asked: the device's own ID, as two can share a name, and the profile if it sent one. What a
    profile asked for is its own on every device.
    """

    MOST = 200
    ID = re.compile(r"[A-Za-z0-9:_-]{1,64}")

    def __init__(self, rows, save, log=None):
        self.rows, self.save, self.lock = [dict(r) for r in rows if isinstance(r, dict) and "id" in r], save, threading.Lock()
        self.log = log
        self.changed = threading.Event()  # Wakes the worker.
        self.dropped = lambda row: None  # The worker ends the run of one that is removed.
        self.ordered = lambda row, order: False  # The worker passes it on to what downloads it.
        self.busy = set()  # The titles that run now, so one removed and asked for anew meanwhile waits for the first run to
        # end, and so does another part of the same show: it may be here by then.
        for r in self.rows:
            r.pop("progress", None)
            r.pop("going", None)
            if "who" not in r:  # Kept by name only before.
                r["who"] = [{"device": "", "name": n, "profile": ""} for n in r.get("by", [])]
            r.pop("by", None)
            if r.get("state") not in ("done", "failed") and not (r.get("state") == "choose" and r.get("choices")):
                if r.get("state") == "missing":
                    r.pop("next", None)  # Looked for again at once: a drive may be there now.
                    r.pop("looks", None)
                r["state"] = "waiting"  # Kept before there was a worker, or cut short when the server ended.

    @staticmethod
    def _asker(data, device, account):
        return {"device": device["id"], "name": device["name"], "profile": text(data.get("profile"), 40), **({"account": account} if account else {})}

    @staticmethod
    def part(data):
        """The season and episode that were asked for, each None for all of them. Older apps send neither."""
        season, episode = data.get("season"), data.get("episode")
        good = all(n is None or type(n) is int and 0 <= n < 1000 for n in (season, episode)) and episode != 0
        if not good or season is None and episode is not None or season is not None and data.get("kind") != "series":
            raise ServiceError("Send the season, and the episode.")
        return season, episode

    def add(self, data, device, account=""):
        """True when it is new. Someone else asking for it only adds them."""
        wanted, kind, name, year = data.get("id"), data.get("kind"), text(data.get("name"), 200), data.get("year")
        if not (isinstance(wanted, str) and self.ID.fullmatch(wanted) and kind in ("movie", "series") and name):
            raise ServiceError("Send the title.")
        year = year if type(year) is int and 1800 < year < 2200 else None
        season, episode = self.part(data)
        scope = {k: n for k, n in (("season", season), ("episode", episode)) if n is not None}
        title, wanted = wanted, ":".join([wanted, *map(str, scope.values())])
        asker = self._asker(data, device, account)
        with self.lock:
            row = next((r for r in self.rows if r["id"] == wanted), None)
            again = bool(row) and any(self._same(w, asker) for w in row["who"])
            if again:
                pass
            elif row:
                row["who"] = [*row["who"], asker][-50:]
                if row["state"] == "done" and row.get("became"):  # The others settled for something else. Someone new wants the title itself.
                    self._forget(row)
                    row["state"] = "waiting"
            elif len(self.rows) >= self.MOST:
                raise ServiceError("The request list is full. Remove some on the admin page.")
            else:
                self.rows.append({"id": wanted, **({"title": title, **scope} if scope else {}), "kind": kind, "name": name, "year": year, "who": [asker], "at": int(time.time()), "state": "waiting"})
        if self.log:
            self.log.add(f"{device['name']} asked for it again. It is on the list already." if row else f"{device['name']} asked for it.", "", wanted, named({"name": name, **scope}))
        if again:
            return False
        self.save()
        self.changed.set()
        return row is None

    def take(self):
        """The oldest one that is due, now being worked on, or None and the seconds until one is (None: nothing waits)."""
        now = time.time()
        with self.lock:
            waiting = [r for r in self.rows if r["state"] in ("waiting", "missing") and title_of(r) not in self.busy]
            row = next((r for r in waiting if r.get("next", 0) <= now), None)
            if row is None:
                return None, min((r["next"] - now for r in waiting), default=None)
            row["state"] = "working"
            self.busy.add(title_of(row))
            return row, None

    def over(self, row):
        """Its run has ended."""
        with self.lock:
            self.busy.discard(title_of(row))

    def progress(self, row, percent):
        """How far the script says it is. Kept in memory only: it is saved with the next change, and dropped on a restart."""
        with self.lock:
            if row["state"] == "working":
                row["progress"] = percent

    def going(self, row, figures):
        """Its size, speed and peers, for the admin page only. Kept like progress."""
        with self.lock:
            if row["state"] == "working":
                row["going"] = figures

    ORDERS = {"pause": "paused it", "resume": "resumed it", "check": "asked to check its files", "peers": "asked for more peers", "limits": "changed its speed limits"}

    def control(self, data):
        """Pauses a download and the like, from the admin page: only what the provider says it can do."""
        order = den_provider.order(data)
        if not order:
            raise ServiceError("Use a speed of at least 1 KB a second, or leave it empty." if data.get("do") == "limits" else "Den can't do that.")
        with self.lock:
            row = next((r for r in self.rows if r["id"] == data.get("id") and r["state"] == "working"), None)
            able = bool(row) and den_provider.CAN[order["do"]] in row.get("going", {}).get("can", ())
        if not able or not self.ordered(row, order):
            raise ServiceError("That can't be done with this download now.")
        if self.log:
            self.log.add(f"The admin page {self.ORDERS[order['do']]}.", "", row["id"], named(row))

    @staticmethod
    def _same(who, asker):
        if who.get("account") and asker.get("account"):
            return who["account"] == asker["account"]
        return who["profile"] == asker["profile"] and (who["device"] == asker["device"] or not who["device"] and who["name"] == asker["name"])

    def queue(self, device, account=""):
        """What a paired device may see, oldest first: which are its own, or its profile's. Of the rest only how far they are, for its place in the queue: not the
        title, who asked or what the script printed."""
        with self.lock:
            rows = [(r, self._asked(r, device, account)) for r in self.rows]
            return [{"id": r["id"] if mine else "", "state": r["state"], "progress": r.get("progress"), "mine": mine,
                     **({**self._choices(r), **({"became": r["became"]} if r["state"] == "done" and r.get("became") else {})} if mine else {})}
                    for r, mine in rows]

    @staticmethod
    def _choices(row):
        """To pick from, by key: what the store calls each stays here, as it can be an address. `other` is for one that isn't the
        title asked for: "movie", "series", or "title" when only its files will say."""
        return {"choices": [Requests._choice(c) for c in row["choices"]]} if row["state"] == "choose" else {}

    @staticmethod
    def _choice(c):
        return {**{k: c[k] for k in ("key", "name", "size")}, "about": c.get("about") or None, **({"source": c["source"]} if c.get("source") else {}), "other": (c["own"]["kind"] or "title") if c.get("own") and not c["own"].get("unsure") else None}

    @staticmethod
    def _others(row):
        """What else the store had when one was picked, for the admin page only. Empty when that isn't known any more: then the store
        can be asked anew."""
        return {"others": [Requests._choice(c) for c in row.get("offers", []) if c["id"] != row["choice"]]} if row.get("choice") and row["state"] in Requests.SWITCH else {}

    @staticmethod
    def _forget(row):
        """What was picked, and what came of it."""
        for k in ("choice", "own", "offers", "became", "choices", "note"):
            row.pop(k, None)

    def kept(self, row, came, useless=False):
        """Whether what was downloaded stays for the next try. Once some came it does, also when a later try fails before it starts."""
        with self.lock:
            if came:
                row["kept"] = True
            elif useless:
                row.pop("kept", None)

    def unpick(self, row):
        """What was picked is of no use, so the store is asked anew."""
        with self.lock:
            self._forget(row)

    def became(self, row, path):
        """What was picked is another title, and this is its first file in the folder. Saved with the row's next change."""
        with self.lock:
            row["became"] = path

    @staticmethod
    def _asked(row, device, account=""):
        """Without a device it is the owner, who may answer for anyone."""
        return device is None or any(account and w.get("account") == account or w["device"] == device["id"] or not w["device"] and w["name"] == device["name"] for w in row["who"])

    def choose(self, data, device=None, account=""):
        """Someone who asked picked one of the store's, or the owner did on the admin page."""
        with self.lock:
            row = next((r for r in self.rows if r["id"] == data.get("id") and r["state"] == "choose" and self._asked(r, device, account)), None)
            one = next((c for c in row["choices"] if c["key"] == data.get("key")), None) if row else None
            if not one:
                raise ServiceError("That can't be chosen any more.")
            row.update(state="waiting", choice=one["id"], own=one.get("own"), offers=row.pop("choices"))  # Kept for switch().
        if self.log:
            self.log.add(f"{device['name'] if device else 'The admin page'} chose {one['name']}.", "", row["id"], named(row))
        self.save()
        self.changed.set()

    SWITCH = ("working", "waiting", "failed", "missing")

    def switch(self, data):
        """Another one instead of what was picked, from the admin page: the one with this key, or what a magnet link the owner has gives.
        Without either the store is asked anew. A link also works when nothing was picked."""
        wanted, link = data.get("key"), None
        if data.get("magnet") is not None:
            link = den_provider.magnet(data["magnet"])
            if not link:
                raise ServiceError("That isn't a magnet link. It starts with magnet:?xt=urn:btih:")
        with self.lock:
            at, row = next(((n, r) for n, r in enumerate(self.rows) if r["id"] == data.get("id") and r["state"] in self.SWITCH and (link or r.get("choice"))), (0, None))
            one = {"id": link} if link else next((c for c in row.get("offers", []) if c["key"] == wanted and c["id"] != row["choice"]), None) if row else None
            if not row or wanted is not None and not one:
                raise ServiceError("That can't be chosen any more.")
            new = {k: v for k, v in row.items() if k not in ("next", "note", "tries", "looks", "progress", "going", "became", "kept", "choice", "own", *(() if one else ("offers",)))}
            new.update(state="waiting", **({"choice": one["id"], "own": one.get("own")} if one else {}))
            running = row["state"] == "working"
            if running:
                row["switched"] = True
            self.rows[at] = new  # In place of the old one, so nothing its run still says counts. It starts once that has ended.
        if self.log:
            self.log.add("The admin page gave a magnet link to get instead." if link else f"The admin page chose {one['name']} instead." if one else "The admin page asked the movie store again, to choose another.", "", new["id"], named(new))
        self.save()
        if running:
            self.dropped(row)
        self.changed.set()

    def arrived(self, data, device, account=""):
        """This profile has them in its folder now. The others who asked still have to hear, so only its own part goes."""
        ids = data.get("ids")
        ids = [i for i in ids if isinstance(i, str)] if isinstance(ids, list) else []
        asker = self._asker(data, device, account)
        with self.lock:
            for r in self.rows:
                left = [w for w in r["who"] if not self._same(w, asker)]
                if r["id"] in ids and len(left) != len(r["who"]):
                    r["who"] = left
                    if r["state"] != "working":
                        r.pop("choices", None)
                        r.pop("offers", None)
                        r["state"] = "done"  # The file is there: nothing more to run.
            self.rows = [r for r in self.rows if r["who"]]
        self.save()

    def shown(self):
        """For the admin page: who asked, in words."""
        return [{**{k: v for k, v in r.items() if k not in ("who", "choice", "choices", "own", "offers", "kept")}, **self._choices(r), **self._others(r),
                 "by": [f"{w['profile']} on {w['name']}" if w["profile"] else w["name"] for w in r["who"]]} for r in self.list()]

    def mark(self, row, state, **more):
        """How a run went. One removed meanwhile, or asked for anew since, is left alone."""
        with self.lock:
            if not any(r is row for r in self.rows):
                return
            for k in ("next", "note", "progress", "going", "choices", *(["offers", "kept"] if state in ("done", "choose") else [])):
                row.pop(k, None)
            row.update(state=state, **more)
        self.save()

    def retry(self, wanted):
        with self.lock:
            row = next((r for r in self.rows if r["id"] == wanted and r["state"] != "working"), None)
            if row:
                # What was picked is still wanted after a failure. Once it is here, or when nothing is, ask the store anew.
                for k in ("next", "note", "tries", "looks", "choices", "became", *(["choice", "own"] if row["state"] in ("done", "choose") else [])):
                    row.pop(k, None)
                row["state"] = "waiting"
        if row:
            self.save()
            self.changed.set()

    def look_again(self):
        """Another provider hasn't looked for any of them. Those that aren't here are due at once, and nothing is chosen."""
        with self.lock:
            for r in self.rows:
                if r["state"] in ("missing", "choose"):
                    r.update(state="missing", next=0)
                if r["state"] != "working":
                    for k in ("choice", "own", "choices"):
                        r.pop(k, None)
                r.pop("offers", None)  # One that runs goes on, but these were the other store's.
        self.save()
        self.changed.set()

    def remove(self, ids):
        ids = [i for i in ids if isinstance(i, str)] if isinstance(ids, list) else []
        with self.lock:
            gone = [r for r in self.rows if r["id"] in ids]
            self.rows = [r for r in self.rows if r["id"] not in ids]
        if gone:
            self.save()
        for row in gone:
            self.dropped(row)

    def wanted(self, row):
        """Whether it is still on the list, and wasn't removed or asked for anew since."""
        with self.lock:
            return any(r is row for r in self.rows)

    def list(self):
        with self.lock:
            return [dict(r) for r in reversed(self.rows)]


class Account:
    """The one admin account. It starts as admin/admin and can do nothing else until that changes."""

    TRIES, WAIT = 5, 60

    def __init__(self, raw, save):
        self.salt, self.hash, self.save = raw.get("salt"), raw.get("hash"), save
        self.lock, self.sessions = threading.Lock(), {}
        self.wrong, self.closed_until = 0, 0.0

    @property
    def must_change(self):
        return not self.hash

    def data(self):
        return {"salt": self.salt, "hash": self.hash} if self.hash else {}

    @staticmethod
    def _hash(password, salt):
        return hashlib.pbkdf2_hmac("sha256", password.encode("utf-8", "replace"), bytes.fromhex(salt), ITERATIONS).hex()

    def _right(self, password):
        if self.hash:
            return hmac.compare_digest(self._hash(password, self.salt), self.hash)
        return hmac.compare_digest(password.encode("utf-8", "replace"), DEFAULT_PASSWORD.encode())

    def check(self, user, password):
        """True or False, or None while too many wrong tries have closed it for a minute."""
        with self.lock:
            if time.monotonic() < self.closed_until:
                return None
            if self._right(str(password)[:256]) and str(user).strip().lower() == DEFAULT_USER:
                self.wrong = 0
                return True
            self.wrong += 1
            if self.wrong >= self.TRIES:
                self.wrong, self.closed_until = 0, time.monotonic() + self.WAIT
            return False

    def change(self, password):
        """Signs every browser out, so a session from before the change is worth nothing."""
        with self.lock:
            self.salt = secrets.token_hex(16)
            self.hash = self._hash(password, self.salt)
            self.sessions.clear()
        self.save()

    def reset(self):
        with self.lock:
            self.salt = self.hash = None
            self.sessions.clear()

    def start(self, seconds=SESSION_SECONDS):
        token = secrets.token_urlsafe(32)
        with self.lock:
            now = time.monotonic()
            self.sessions = {k: v for k, v in self.sessions.items() if v > now}
            self.sessions[digest(token)] = now + seconds
        return token

    def signed_in(self, token):
        with self.lock:
            return self.sessions.get(digest(token), 0) > time.monotonic()

    def end(self, token):
        with self.lock:
            self.sessions.pop(digest(token), None)


class ServiceError(Exception):
    """Words for the admin page. Never holds a key or a link."""


class _NoRedirect(urllib.request.HTTPRedirectHandler):
    def redirect_request(self, *args):
        return None  # A key never follows a redirect.


class Services:
    """The outside services, their keys, and the few calls the apps may make with them."""

    NAMES = {"tmdb": "TMDB", "real_debrid": "Real-Debrid", "all_debrid": "AllDebrid", "torbox": "TorBox", "opensubtitles": "OpenSubtitles"}
    BASES = {
        "tmdb": "https://api.themoviedb.org/3/",
        "real_debrid": "https://api.real-debrid.com/rest/1.0/",
        "all_debrid": "https://api.alldebrid.com/",
        "torbox": "https://api.torbox.app/v1/api/",
        "opensubtitles": "https://api.opensubtitles.com/api/v1/",
        "opensubtitles_vip": "https://vip-api.opensubtitles.com/api/v1/",
        "introdb": "https://api.introdb.app/",
    }
    # What an app may ask for: nothing that changes an account beyond playing a title.
    CALLS = {
        "tmdb": {"GET": r"[a-z0-9_/]+"},
        "real_debrid": {"GET": rf"user|torrents|torrents/info/{ID}", "POST": rf"torrents/addMagnet|torrents/selectFiles/{ID}|unrestrict/link"},
        "all_debrid": {"GET": r"v4/user", "POST": r"v4\.1/magnet/status|v4/magnet/files|v4/magnet/upload|v4/link/unlock|v4/link/delayed"},
        "torbox": {"GET": r"user/me|torrents/mylist|torrents/myitem|torrents/requestdl", "POST": r"torrents/createtorrent"},
        "opensubtitles": {"GET": r"subtitles", "POST": r"download"},
        "introdb": {"GET": r"segments"},
    }
    CHECKS = {"tmdb": "authentication", "real_debrid": "user", "all_debrid": "v4/user", "torbox": "user/me",
              "opensubtitles": "subtitles?imdb_id=133093&languages=en"}

    def __init__(self, keys, save, bases=None, source=None):
        self.keys, self.save = {k: dict(v) for k, v in keys.items() if k in self.NAMES}, save
        self.source = source if source == LOCAL or source in DEBRID else None  # None until it is chosen.
        self.bases = {**self.BASES, **(bases or {})}
        self.lock = threading.Lock()
        self.opener = urllib.request.build_opener(_NoRedirect)
        self.login = None  # OpenSubtitles: (token, vip, ends at)

    def playing_from(self):
        """LOCAL, or the online account in use. Until one is chosen: an account that has a key, else the folder."""
        if self.source is None:
            return next((d for d in DEBRID if d in self.keys), LOCAL)
        return self.source if self.source in self.keys else LOCAL

    def choose(self, source):
        if source != LOCAL and source not in DEBRID:
            raise ServiceError("Choose where to play from.")
        if source != LOCAL and source not in self.keys:
            raise ServiceError(f"Add a {self.NAMES[source]} key first.")
        self.source = source
        self.save()

    def status(self):
        """For the apps: what works, never a key."""
        source = self.playing_from()
        return {"tmdb": "tmdb" in self.keys, "debrid": None if source == LOCAL else source, "opensubtitles": "opensubtitles" in self.keys}

    def admin(self):
        return {k: {"saved": v.get("saved"), "refused": bool(v.get("refused")), "login": bool(v.get("user"))} for k, v in self.keys.items()}

    def _send(self, service, method, rest, query="", body=None, headers=None, key=None, token=None, vip=False):
        base = self.bases["opensubtitles_vip" if vip else service]
        # An app has no key to send; anything that looks like one is dropped.
        pairs = [(k, v) for k, v in parse_qsl(query, keep_blank_values=True) if k not in ("api_key", "token")]
        h = {"Accept": "application/json", "User-Agent": "Den/1.0", **(headers or {})}
        if service == "opensubtitles":
            h["Api-Key"] = key
            if token:
                h["Authorization"] = f"Bearer {token}"
        elif service == "tmdb" and re.fullmatch(r"[0-9a-fA-F]{32}", key):
            pairs.append(("api_key", key))
        else:
            h["Authorization"] = f"Bearer {key}"
            if rest == "torrents/requestdl":
                pairs.append(("token", key))
        url = base + quote(rest, safe="/._-") + ("?" + urlencode(pairs, quote_via=quote) if pairs else "")
        request = urllib.request.Request(url, data=body, method=method, headers=h)
        try:
            try:
                reply = self.opener.open(request, timeout=20)
            except urllib.error.HTTPError as e:
                reply = e
            with reply:
                data = reply.read(MAX_REPLY + 1)
                if len(data) > MAX_REPLY:
                    raise ServiceError(f"{self.NAMES[service]} sent too much data.")
                return reply.status, data, reply.headers.get("Content-Type", "application/json")
        except (OSError, ValueError):  # The reason can quote the link, so it isn't passed on.
            raise ServiceError(f"This computer couldn't reach {self.NAMES[service]}. Check its internet connection.") from None

    def _times(self, query):
        """When intros and credits start, for a browser: IntroDB answers no website but its own. It needs no key, and gets
        the IMDb ID, season and episode, whatever else was sent."""
        given = dict(parse_qsl(query))
        wanted = {"imdb_id": given.get("imdb_id", "")}
        if given.get("is_movie") == "true":
            wanted["is_movie"] = "true"
        else:
            wanted.update(season=given.get("season", ""), episode=given.get("episode", ""))
        if not re.fullmatch(r"tt[0-9]{1,12}", wanted["imdb_id"]) or not all(re.fullmatch(r"[0-9]{1,5}", wanted.get(k, "0")) for k in ("season", "episode")):
            return 400, words("Say which film or episode."), "application/json"
        request = urllib.request.Request(self.bases["introdb"] + "segments?" + urlencode(wanted),
                                         headers={"Accept": "application/json", "User-Agent": "Den/1.0"})
        try:
            try:
                reply = self.opener.open(request, timeout=4)
            except urllib.error.HTTPError as e:
                reply = e
            with reply:
                data = reply.read(MAX_TIMES + 1)
                if len(data) > MAX_TIMES:
                    raise ServiceError("IntroDB sent too much data.")
                return reply.status, data, "application/json"
        except (OSError, ValueError):
            raise ServiceError("This computer couldn't reach IntroDB.") from None

    def check(self, service, entry):
        """Raises ServiceError unless the service takes the key, and the login when there is one."""
        key, name = entry["key"], self.NAMES[service]
        rest, _, query = self.CHECKS[service].partition("?")
        code, data, _ = self._send(service, "GET", rest, query, key=key)
        try:
            answer = json.loads(data)
        except ValueError:
            answer = {}
        refused = isinstance(answer, dict) and (answer.get("status") == "error" or answer.get("success") is False)
        if code in (401, 403) or (code < 300 and refused):
            raise ServiceError(f"{name} refused this key. Check that you copied all of it.")
        if not 200 <= code < 300:
            raise ServiceError(f"{name} answered with error {code}. Try again in a minute.")
        if entry.get("user"):
            self._sign_in(entry)

    def set(self, service, key, user="", password="", use=False):
        """Keeps a key the service takes. With `use`, everything plays from that account from now on."""
        if service not in self.NAMES:
            raise ServiceError("Choose a service.")
        key = key.strip() if isinstance(key, str) else ""
        if not re.fullmatch(r"[!-~]{4,2048}", key):
            raise ServiceError("Paste the key, without spaces.")
        entry = {"key": key, "saved": int(time.time())}
        if service == "opensubtitles" and (user or password):
            if not (isinstance(user, str) and isinstance(password, str) and user.strip() and password):
                raise ServiceError("Type both the user name and the password, or neither.")
            entry.update(user=user.strip()[:256], password=password[:256])
        self.check(service, entry)
        with self.lock:
            now = self.playing_from()
            self.keys[service] = entry
            if service in DEBRID:
                # Another account's key changes nothing until it is chosen.
                self.source = service if use else now
            if service == "opensubtitles" and not entry.get("user"):
                self.login = None
        self.save()

    def remove(self, service):
        with self.lock:
            if service in DEBRID and self.playing_from() == service:
                self.source = LOCAL
            gone = self.keys.pop(service, None)
            if service == "opensubtitles":
                self.login = None
        if gone:
            self.save()

    def _sign_in(self, entry):
        body = json.dumps({"username": entry["user"], "password": entry["password"]}).encode()
        code, data, _ = self._send("opensubtitles", "POST", "login", body=body, headers={"Content-Type": "application/json"}, key=entry["key"])
        if code in (400, 401, 403):
            raise ServiceError("OpenSubtitles refused the user name or password.")
        try:
            answer = json.loads(data)
            token = answer["token"]
        except (ValueError, KeyError, TypeError):
            raise ServiceError(f"OpenSubtitles answered with error {code}. Try again in a minute.") from None
        vip = "vip-api" in str(answer.get("base_url", ""))
        self.login = (token, vip, time.monotonic() + SESSION_SECONDS)
        return self.login

    def _session(self, entry):
        login = self.login
        return login if login and login[2] > time.monotonic() else self._sign_in(entry)

    def passes(self, service, method, rest):
        rule = self.CALLS.get(service, {}).get(method)
        return bool(rule and re.fullmatch(rule, rest))

    def ask(self, service, method, rest, query, body, kind, agent):
        """One call for an app: (status, body, content type)."""
        if service == "introdb":
            return self._times(query)
        entry = self.keys.get(service)
        if entry is None:
            return 409, words(f"{self.NAMES[service]} isn't set up."), "application/json"
        if service in DEBRID and service != self.playing_from():
            return 409, words(f"{self.NAMES[service]} is turned off."), "application/json"
        headers = {"Content-Type": kind} if body is not None and kind else {}
        token = vip = None
        if service == "opensubtitles":
            if agent:
                headers["User-Agent"] = agent
            if entry.get("user"):
                token, vip, _ = self._session(entry)
        code, data, reply_kind = self._send(service, method, rest, query, body, headers, entry["key"], token, vip)
        if code == 401 and token:
            # The session ended early: once more with a new one.
            token, vip, _ = self._sign_in(entry)
            code, data, reply_kind = self._send(service, method, rest, query, body, headers, entry["key"], token, vip)
        # The admin page says so until the key is replaced or works again.
        if not token and (code == 401 or code < 300) and bool(entry.get("refused")) != (code == 401):
            entry["refused"] = code == 401
            self.save()
        return code, data, reply_kind


def local_host(header):
    """False for a web address, so a page on the internet can't point its own name at this server."""
    host = re.sub(r":\d+$", "", header or "").strip("[]").lower()
    try:
        ip = ipaddress.ip_address(host.split("%")[0])
        return ip.is_private or ip.is_loopback or ip.is_link_local
    except ValueError:
        return bool(re.fullmatch(r"[a-z0-9_-]+(\.local|\.lan|\.home|\.home\.arpa)?", host))


class Admin:
    """/admin: the pages' questions and changes. The handler has already kept it to the home network."""

    OPEN = {"login"}
    BEFORE_CHANGE = {"login", "logout", "password"}

    def __init__(self, server):
        self.server, self.config = server, server.config

    # ---- Requests

    def token(self, h):
        found = re.search(rf"(?:^|;\s*){ADMIN_COOKIE}=([^;]*)", h.headers.get("Cookie", ""))
        return found[1] if found else ""

    def signed_in(self, h):
        return self.config.account.signed_in(self.token(h))

    def get(self, h, name, query, body):
        if not local_host(h.headers.get("Host")):
            return h.error(403, "Open this page with the computer's own address.", body=body)
        if not self.signed_in(h):
            return h.error(401, "Sign in.", body=body)
        if self.config.account.must_change:
            return h.json({"mustChange": True}, body=body)
        if name == "state":
            return h.json(self.state(), body=body)
        if name == "log":
            return h.json({"lines": self.config.log.list()}, body=body)
        if name == "downloads":  # Asked for every other second, so without the rest of the state.
            return h.json({"rows": [r for r in self.config.requests.shown() if r["state"] in ("working", "waiting", "failed", "done", "choose")], "now": int(time.time())}, body=body)
        if name == "browse":
            return h.json(self.browse(dict(parse_qsl(query)).get("path", "")), body=body)
        if name == "provider-image":
            return self.provider_image(h, dict(parse_qsl(query)).get("name", ""), body)
        return h.error(404, "Not found.", body=body)

    def provider_image(self, h, name, body):
        picture = den_provider.image(name)
        try:
            data = picture.read_bytes() if picture and picture.stat().st_size <= MAX_REPLY else None
        except OSError:
            data = None
        if data is None:
            return h.error(404, "Not found.", body=body)
        h.send_page(data, den_provider.IMAGES[picture.suffix], body)

    def post(self, h, name):
        h.close_connection = True  # Until the body is read, the connection can't be used again.
        if not local_host(h.headers.get("Host")):
            return h.error(403, "Open this page with the computer's own address.")
        origin = h.headers.get("Origin")
        if origin and urlsplit(origin).netloc != h.headers.get("Host"):
            return h.error(403, "That came from another page.")
        if h.headers.get("Content-Type", "").split(";")[0].strip() != "application/json":
            return h.error(415, "Send JSON.")
        raw = h.read_body(16 * 1024)
        if raw is None:
            return h.error(413, "Too long.")
        h.close_connection = False
        try:
            data = json.loads(raw)
            if not isinstance(data, dict):
                raise ValueError
        except ValueError:
            return h.error(400, "Send JSON.")
        if name not in self.OPEN and not self.signed_in(h):
            return h.error(401, "Sign in.")
        if name not in self.BEFORE_CHANGE and self.config.account.must_change:
            return h.error(403, "Choose a new password first.")
        do = getattr(self, "do_" + name.replace("-", "_"), None) if re.fullmatch(r"[a-z-]+", name) else None
        if do is None:
            return h.error(404, "Not found.")
        try:
            done = do(h, data)
        except ServiceError as e:
            return h.error(400, str(e))
        if done is not None:
            h.json(done[0], headers=done[1])

    def cookie(self, token, age=SESSION_SECONDS):
        return {"Set-Cookie": f"{ADMIN_COOKIE}={token}; Path=/admin; Max-Age={age}; HttpOnly; SameSite=Strict"}

    # ---- Sign-in

    def do_login(self, h, data):
        right = self.config.account.check(data.get("user", ""), data.get("password", ""))
        if right is None:
            h.error(429, "Too many wrong tries. Wait a minute, then try again.")
        elif not right:
            h.error(403, "The user name or password is wrong.")
        else:
            return {"mustChange": self.config.account.must_change}, self.cookie(self.config.account.start())

    def do_logout(self, h, data):
        self.config.account.end(self.token(h))
        return {}, self.cookie("", 0)

    def do_password(self, h, data):
        account, new = self.config.account, data.get("new")
        if not account.must_change:
            right = account.check(DEFAULT_USER, data.get("current", ""))
            if right is None:
                return h.error(429, "Too many wrong tries. Wait a minute, then try again.")
            if not right:
                return h.error(403, "The current password is wrong.")
        if not isinstance(new, str) or not MIN_PASSWORD <= len(new) <= 256:
            return h.error(400, f"Use at least {MIN_PASSWORD} characters.")
        account.change(new)
        return {}, self.cookie(account.start())

    # ---- What the pages show

    def state(self):
        c, s = self.config, self.server
        code, left = s.pairing.current()
        items = s.items()
        counts = {}
        for item in items:
            counts[item["root"]] = counts.get(item["root"], 0) + 1
        return {
            "name": c.name, "address": s.address(), "port": s.server_port, "nextPort": c.port,
            "code": code, "codeSeconds": left, "source": c.services.playing_from(), "awake": c.awake, "canStayAwake": s.can_stay_awake(),
            "folders": [{"path": f, "videos": counts.get(i, 0), "found": Path(f).is_dir()} for i, f in enumerate(c.folders)],
            "checked": s.library.age(), "items": items, "devices": c.devices.list(), "keys": c.services.admin(),
            "requests": c.requests.shown(), "worker": bool(c.on_request), "finds": c.on_request == FIND, "provider": c.provider,
            "providers": {"list": den_provider.shown(), "folder": str(den_provider.home("")), "formats": den_provider.FORMATS}, "want": c.want, "atOnce": c.at_once, "now": int(time.time()),
            "accounts": c.accounts.shown(), "titles": c.accounts.titles(items),
        }

    def browse(self, path):
        """The folders inside one folder, to pick from. Names only. On Windows, the drives are above them all."""
        if path == DRIVES and drives():
            return {"path": "This computer", "parent": None, "folders": drives(), "drives": True}
        here = Path(path).expanduser() if path else Path.home()
        try:
            here = here.resolve(strict=True)
            with os.scandir(here) as found:
                names = sorted((e.name for e in found if not e.name.startswith(".") and e.is_dir()), key=str.lower)
        except (OSError, ValueError, RuntimeError):
            return {"path": str(here), "parent": self._above(here) or str(here), "folders": [], "error": "This computer can't open that folder."}
        return {"path": str(here), "parent": self._above(here), "folders": names[:2000]}

    @staticmethod
    def _above(here):
        return str(here.parent) if here.parent != here else DRIVES if drives() else None

    # ---- Changes

    def do_folder_add(self, h, data):
        path = data.get("path")
        try:
            folder = Path(path).expanduser().resolve(strict=True) if isinstance(path, str) and path.strip() else None
        except (OSError, ValueError, RuntimeError):
            folder = None
        if folder is None or not folder.is_dir():
            raise ServiceError("That isn't a folder on this computer.")
        for other in map(Path, self.config.folders):
            if other == folder or other in folder.parents:
                raise ServiceError("That folder is shared already.")
            if folder in other.parents:
                raise ServiceError(f"{other.name} inside it is shared already. Stop sharing that first.")
        self.config.folders.append(str(folder))
        return self.folders_changed()

    def do_folder_remove(self, h, data):
        self.config.folders = [f for f in self.config.folders if f != data.get("path")]
        return self.folders_changed()

    def folders_changed(self):
        self.config.save()
        self.server.share(self.config.folders)
        return {}, None

    def do_rescan(self, h, data):
        self.server.share(self.config.folders)
        return {}, None

    def do_match(self, h, data):
        ids, imdb = data.get("ids"), data.get("imdb")
        if not isinstance(ids, list) or not all(isinstance(i, str) and re.fullmatch(r"[0-9a-f]{24}", i) for i in ids):
            raise ServiceError("Choose a video.")
        if imdb is not None and not (isinstance(imdb, str) and re.fullmatch(r"tt\d{7,10}", imdb)):
            raise ServiceError("Choose a title.")
        name, year = data.get("name"), data.get("year")
        chosen = {"match": imdb, "matchName": name.strip()[:200] if isinstance(name, str) and name.strip() else None,
                  "matchYear": year if type(year) is int and 1800 < year < 2200 else None}
        accounts = self.config.accounts
        before = accounts.keys(i for i in self.server.items() if i["id"] in ids)
        for i in ids:
            if imdb:
                self.config.matches[i] = chosen
            else:
                self.config.matches.pop(i, None)
        accounts.follow(before, [i for i in self.server.items() if i["id"] in before])
        self.config.save()
        return {}, None

    def do_key_save(self, h, data):
        self.config.services.set(data.get("service"), data.get("key"), data.get("user") or "", data.get("password") or "", data.get("use") is True)
        return {}, None

    def do_source(self, h, data):
        self.config.services.choose(data.get("source"))
        return {}, None

    def do_key_remove(self, h, data):
        self.config.services.remove(data.get("service"))
        return {}, None

    def do_request_remove(self, h, data):
        self.config.requests.remove(data.get("ids"))
        return {}, None

    def do_provider(self, h, data):
        name = data.get("name")
        if name not in den_provider.names():
            raise ServiceError("That provider isn't on this computer.")
        self.config.provider = name
        self.config.log.add(f"The movie store is {name} now.")
        self.config.save()
        self.config.requests.look_again()
        return {}, None

    def do_want(self, h, data):
        want = den_provider.wanted_files(data)
        if want is None:
            raise ServiceError("Use sizes from 0.01 to 1000 GB, each no smaller than the one before.")
        at_once = data.get("atOnce", self.config.at_once)
        if type(at_once) is not int or not 1 <= at_once <= self.config.MOST_AT_ONCE:
            raise ServiceError(f"Choose from 1 to {self.config.MOST_AT_ONCE} at once.")
        other, self.config.want, self.config.at_once = want != self.config.want, want, at_once
        self.config.save()
        if other:
            self.config.requests.look_again()
        self.config.requests.changed.set()  # There may be room for more now.
        return {}, None

    def do_request_retry(self, h, data):
        self.config.requests.retry(data.get("id"))
        return {}, None

    def do_request_control(self, h, data):
        self.config.requests.control(data)
        return {}, None

    def do_request_choose(self, h, data):
        self.config.requests.choose(data)
        return {}, None

    def do_request_switch(self, h, data):
        if data.get("magnet") is not None and not den_provider.magnets(self.config.provider):
            raise ServiceError("This movie store can't get magnet links.")
        self.config.requests.switch(data)
        return {}, None

    def do_device_remove(self, h, data):
        self.config.devices.remove(data.get("id"))
        self.config.accounts.forget(data.get("id"))
        return {}, None

    def do_account(self, h, data):
        self.config.accounts.switch(data)
        return {}, None

    def do_account_remove(self, h, data):
        self.config.accounts.remove(data.get("key"), owner=True)
        return {}, None

    def do_private(self, h, data):
        self.config.accounts.guard(data.get("key"), data.get("password"), self.config.requests.list())
        return {}, None

    def do_private_title(self, h, data):
        self.config.accounts.give(data.get("id"), data.get("key"), data.get("share"))
        return {}, None

    def do_access(self, h, data):
        if "who" not in data:
            raise ServiceError("Choose who can see it.")
        self.config.accounts.allow(data.get("ids"), data["who"], self.server.items())
        return {}, None

    def do_settings(self, h, data):
        c = self.config
        if "name" in data:
            if not text(data["name"]):
                raise ServiceError("Type a name.")
            c.name = text(data["name"], 60)
        if "port" in data:
            port = data["port"]
            if not isinstance(port, int) or isinstance(port, bool) or not 1024 <= port <= 65535:
                raise ServiceError("Use a port from 1024 to 65535.")
            c.port = port
        if isinstance(data.get("awake"), bool):
            c.awake = data["awake"]
        c.save()
        self.server.settings_changed("name" in data, "awake" in data)
        return {}, None
