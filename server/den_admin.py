"""Den's admin side: sign-in, paired devices, service keys, and passing the apps' requests on.

The service keys (TMDB, a debrid account, OpenSubtitles) are kept on this computer only.
An app asks this server, the server adds the key and asks the service, so no key is ever
on a phone, a tablet or a TV. Used by den_server.py; standard library only.
"""
import hashlib
import hmac
import ipaddress
import json
import os
import re
import secrets
import threading
import time
import urllib.error
import urllib.request
from pathlib import Path
from urllib.parse import parse_qsl, quote, urlencode, urlsplit

ADMIN_COOKIE = "den_admin"
DEFAULT_USER = DEFAULT_PASSWORD = "admin"
MIN_PASSWORD = 8
SESSION_SECONDS = 12 * 3600
ITERATIONS = 310_000
MAX_REPLY = 8 * 1024 * 1024
DEBRID = ("real_debrid", "all_debrid", "torbox")
LOCAL = "local"  # Play from the shared folders only.
ID = r"[A-Za-z0-9_-]{1,64}"


def digest(token):
    return hashlib.sha256(token.encode("utf-8", "replace")).hexdigest()


def text(value, limit=80):
    """One line of plain text from a request, or an empty string."""
    return re.sub(r"[\x00-\x1f\x7f]+", " ", value).strip()[:limit] if isinstance(value, str) else ""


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


class Requests:
    """Titles someone tried to play that aren't in the folder: a list for the admin page, and nothing more."""

    MOST = 200
    ID = re.compile(r"[A-Za-z0-9:_-]{1,64}")

    def __init__(self, rows, save):
        self.rows, self.save, self.lock = [dict(r) for r in rows if isinstance(r, dict) and "id" in r], save, threading.Lock()

    def add(self, data, device):
        """True when it is new. Asking again only adds who asked."""
        wanted, kind, name, year = data.get("id"), data.get("kind"), text(data.get("name"), 200), data.get("year")
        if not (isinstance(wanted, str) and self.ID.fullmatch(wanted) and kind in ("movie", "series") and name):
            raise ServiceError("Send the title.")
        year = year if type(year) is int and 1800 < year < 2200 else None
        with self.lock:
            row = next((r for r in self.rows if r["id"] == wanted), None)
            if row and device in row["by"]:
                return False
            if row:
                row["by"] = [*row["by"], device][-20:]
            elif len(self.rows) >= self.MOST:
                raise ServiceError("The request list is full. Remove some on the admin page.")
            else:
                self.rows.append({"id": wanted, "kind": kind, "name": name, "year": year, "by": [device], "at": int(time.time())})
        self.save()
        return row is None

    def remove(self, ids):
        ids = [i for i in ids if isinstance(i, str)] if isinstance(ids, list) else []
        with self.lock:
            before = len(self.rows)
            self.rows = [r for r in self.rows if r["id"] not in ids]
            gone = len(self.rows) != before
        if gone:
            self.save()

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
        self.salt = self.hash = None

    def start(self):
        token = secrets.token_urlsafe(32)
        with self.lock:
            now = time.monotonic()
            self.sessions = {k: v for k, v in self.sessions.items() if v > now}
            self.sessions[digest(token)] = now + SESSION_SECONDS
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
    }
    # What an app may ask for: nothing that changes an account beyond playing a title.
    CALLS = {
        "tmdb": {"GET": r"[a-z0-9_/]+"},
        "real_debrid": {"GET": rf"user|torrents|torrents/info/{ID}", "POST": rf"torrents/addMagnet|torrents/selectFiles/{ID}|unrestrict/link"},
        "all_debrid": {"GET": r"v4/user", "POST": r"v4\.1/magnet/status|v4/magnet/files|v4/magnet/upload|v4/link/unlock|v4/link/delayed"},
        "torbox": {"GET": r"user/me|torrents/mylist|torrents/myitem|torrents/requestdl", "POST": r"torrents/createtorrent"},
        "opensubtitles": {"GET": r"subtitles", "POST": r"download"},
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
        entry = self.keys.get(service)
        if entry is None:
            return 409, words(f"{self.NAMES[service]} has no key yet. Add one on your computer's admin page."), "application/json"
        if service in DEBRID and service != self.playing_from():
            return 409, words(f"{self.NAMES[service]} is turned off. Choose it under Play from on your computer's admin page."), "application/json"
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
        if name == "browse":
            return h.json(self.browse(dict(parse_qsl(query)).get("path", "")), body=body)
        return h.error(404, "Not found.", body=body)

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
            "requests": c.requests.list(), "now": int(time.time()),
        }

    def browse(self, path):
        """The folders inside one folder, to pick from. Names only."""
        here = Path(path).expanduser() if path else Path.home()
        try:
            here = here.resolve(strict=True)
            with os.scandir(here) as found:
                names = sorted((e.name for e in found if not e.name.startswith(".") and e.is_dir()), key=str.lower)
        except (OSError, ValueError, RuntimeError):
            return {"path": str(here), "parent": str(here.parent), "folders": [], "error": "This computer can't open that folder."}
        return {"path": str(here), "parent": str(here.parent) if here.parent != here else None, "folders": names[:2000]}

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
        for i in ids:
            if imdb:
                self.config.matches[i] = chosen
            else:
                self.config.matches.pop(i, None)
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

    def do_device_remove(self, h, data):
        self.config.devices.remove(data.get("id"))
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
