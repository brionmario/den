#!/usr/bin/env python3
"""Den's folder server: shares the videos in your folders with Den on your home network.

Run it with no options the first time. It asks which folder to share, remembers it,
and shows a code to type in Den. It needs only Python 3.9 or later. Den in a browser and
the admin pages are built first, with Node.js: ./setup.sh computer does both.

    python3 server/den_server.py                        # set up, then share
    python3 server/den_server.py --folder ~/Movies      # choose the folder here instead
    python3 server/den_server.py --on-request ~/get.sh  # run this for each title asked for
    python3 server/den_server.py --reset                # forget every paired device
    python3 server/den_server.py --reset-password       # admin page back to admin/admin

The server only reads files, never changes them. Only devices on your own network that were paired
with the code can see the list or play anything.
"""
import argparse
import base64
import ctypes
import errno
import hashlib
import hmac
import ipaddress
import json
import mimetypes
import os
import re
import secrets
import shutil
import signal
import socket
import subprocess
import sys
import threading
import time
import urllib.request
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path
from urllib.parse import parse_qsl, unquote, urlsplit

from den_admin import FIND, LOCAL, DEFAULT_USER, PRIVATE_SECONDS, Account, Accounts, Admin, Devices, Requests, ServiceError, Services, adult_query, title_of, words
from den_convert import Busy, Converter
from den_provider import DEFAULT, wanted_files
from den_find import parse
from den_kept import Kept
from den_log import Log
from den_worker import Worker

VERSION = "1.1.0"
SERVICE = "_den._tcp"
REPORT_SECONDS = 2
NAME_SECONDS = 60  # The Mac's name can be changed in System Settings.
DEFAULT_PORT = 8642
VIDEO = {".mkv", ".mp4", ".m4v", ".mov", ".avi", ".webm", ".ts", ".m2ts", ".mpg", ".mpeg", ".wmv", ".flv"}
SUBTITLE = {".srt", ".vtt", ".ass", ".ssa"}
SAMPLE = re.compile(r"(^|[ ._-])sample([ ._-]|$)", re.I)
RESCAN_SECONDS = 15
CHUNK = 256 * 1024
OPEN = "X-Den-Open"  # What a private account's password gave. In a header, never in a link.
COOKIE = "den"
# Den in a browser and its admin pages, once built: `npm run build` in web/ writes it here.
APP = Path(__file__).resolve().parent.parent / "web" / "out"
# Scripts from here only; posters from anywhere over HTTPS; names to Cinemeta.
PAGE_POLICY = ("default-src 'none'; script-src 'self'; style-src 'self' 'unsafe-inline'; img-src 'self' https:; "
               "media-src 'self' blob:; connect-src 'self' "
               "https://v3-cinemeta.strem.io https://cinemeta-catalogs.strem.io https://cinemeta-live.strem.io; base-uri 'none'; "
               "form-action 'self'; frame-ancestors 'none'")


APP_KINDS = {
    ".html": "text/html; charset=utf-8", ".js": "text/javascript; charset=utf-8", ".css": "text/css; charset=utf-8",
    ".txt": "text/plain; charset=utf-8", ".json": "application/json", ".svg": "image/svg+xml", ".png": "image/png",
    ".ico": "image/x-icon", ".woff2": "font/woff2",
}


def app_file(path):
    """The built file a page's address stands for, or None. Never one outside the build."""
    name = unquote(path).lstrip("/") or "index"
    for found in (APP / name, APP / (name + ".html")):
        try:
            real = found.resolve(strict=True)
        except (OSError, ValueError):
            continue
        if real.is_file() and APP.resolve() in real.parents and real.suffix in APP_KINDS:
            return real
    return None


def app_policy(html):
    """PAGE_POLICY, and the scripts the build wrote into this very page: each by its hash."""
    scripts = re.findall(rb"<script(?![^>]*\ssrc=)[^>]*>(.*?)</script>", html, re.S)
    hashes = sorted({"'sha256-" + base64.b64encode(hashlib.sha256(s).digest()).decode() + "'" for s in scripts if s})
    return PAGE_POLICY.replace("script-src 'self'", " ".join(["script-src 'self'", *hashes]))


def default_config_path():
    base = Path(os.environ.get("XDG_CONFIG_HOME") or os.path.join(Path.home(), ".config"))
    new, old = base / "den-server", base / "filora-server"
    # Settings kept under the server's earlier name move across once.
    if not new.exists() and (old / "config.json").exists():
        try:
            old.rename(new)
        except OSError:
            return old / "config.json"
    return new / "config.json"


class CantStart(SystemExit):
    """Why the server didn't start: words for a Terminal window, and a short name for it for the Mac app."""

    def __init__(self, words, why, **more):
        super().__init__(words)
        self.why, self.more = why, more


class Config:
    """What is kept between runs: folders, name, port, paired devices, the admin password and the service keys."""

    MOST_AT_ONCE = 10

    def __init__(self, path):
        self.path, self.log = Path(path), Log()
        try:
            raw = json.loads(self.path.read_text("utf-8"))
        except FileNotFoundError:
            raw = {}
        except ValueError as e:
            raise SystemExit(f"{self.path} isn't valid JSON ({e}). Fix it, or delete it to start again.")
        self.folders = [str(f) for f in raw.get("folders", [])]
        self.name = raw.get("name") or socket.gethostname().split(".")[0]
        self.port = int(raw.get("port") or DEFAULT_PORT)
        self.id = raw.get("id") or secrets.token_hex(8)
        self.awake = raw.get("awake", True) is True
        # What runs for each request: den_find.py, the path of the owner's script, or "" for nothing. No page can set it.
        script = str(raw.get("onRequest") or FIND)
        self.on_request = "" if script == "off" else script
        self.matches = {k: v for k, v in raw.get("matches", {}).items() if isinstance(v, dict) and "match" in v}
        self.devices = Devices(raw.get("devices", []), self.save, raw.get("token"))
        self.kept = Kept(self.path.parent / "profiles")
        self.accounts = Accounts(raw.get("accounts"), self.save, self.kept.forget)
        self.requests = Requests(raw.get("requests", []), self.save, self.log)
        self.provider = str(raw.get("provider") or DEFAULT)  # "default", or the name of a folder in store/providers/custom/.
        self.want = wanted_files(raw.get("want")) or wanted_files({})  # What a store's files should be like.
        # How many requests are worked on at a time. Two, so a long one doesn't hold up the rest or fill the connection.
        many = raw.get("atOnce")
        self.at_once = many if type(many) is int and 1 <= many <= self.MOST_AT_ONCE else 2
        self.account = Account(raw.get("admin", {}), self.save)
        # "Show only my folder", from before there was a choice of source, is the same as playing from the folder.
        self.services = Services(raw.get("keys", {}), self.save, source=raw.get("source") or (LOCAL if raw.get("folderOnly") is True else None))
        self.lock = threading.Lock()
        if any("device" in r for r in (raw.get("accounts") or {}).get("list", []) if isinstance(r, dict)):
            self.put_aside()
            self.save()

    def put_aside(self):
        """A copy of the settings from when each device had its own profiles, as putting them together can't be undone."""
        copy = self.path.with_name("config.before-shared-profiles.json")
        try:
            with os.fdopen(os.open(copy, os.O_WRONLY | os.O_CREAT | os.O_EXCL, 0o600), "wb") as f:
                f.write(self.path.read_bytes())
        except FileExistsError:
            pass

    def save(self):
        with self.lock:
            self.path.parent.mkdir(parents=True, exist_ok=True)
            data = {"folders": self.folders, "name": self.name, "port": self.port, "id": self.id,
                    "source": self.services.source, "awake": self.awake, "onRequest": self.on_request or "off", "provider": self.provider, "want": self.want, "atOnce": self.at_once, "matches": dict(self.matches),
                    "devices": list(self.devices.rows), "accounts": self.accounts.data(), "requests": self.requests.list()[::-1],
                    "admin": self.account.data(), "keys": dict(self.services.keys)}
            tmp = self.path.with_suffix(".tmp")
            # It holds the service keys: readable by this user only.
            fd = os.open(tmp, os.O_WRONLY | os.O_CREAT | os.O_TRUNC, 0o600)
            with os.fdopen(fd, "w", encoding="utf-8") as f:
                json.dump(data, f, indent=2)
            os.replace(tmp, self.path)


class Library:
    """The videos in the shared folders. Clients ask for files by ID, never by path."""

    def __init__(self, folders):
        self.roots = [Path(f).expanduser().resolve() for f in folders]
        self.lock = threading.Lock()
        self.items, self.files, self.scanned = [], {}, None

    def list(self):
        with self.lock:
            if self.scanned is None or time.monotonic() - self.scanned > RESCAN_SECONDS:
                self._scan()
            return self.items

    def age(self):
        """Seconds since the folders were read."""
        return None if self.scanned is None else int(time.monotonic() - self.scanned)

    def path(self, file_id):
        with self.lock:
            if self.scanned is None:
                self._scan()
            found = self.files.get(file_id)
        if found is None:
            return None
        path, root = found
        # Checked again when opened: a file may have become a link to somewhere else since the scan.
        return path if self._inside(path, root) else None

    @staticmethod
    def _inside(path, root):
        try:
            real = path.resolve(strict=True)
        except OSError:
            return False
        return real.is_file() and (real == root or root in real.parents)

    def _scan(self):
        items, files = [], {}
        for number, root in enumerate(self.roots):
            for folder, dirs, names in os.walk(root):
                dirs[:] = sorted(d for d in dirs if not d.startswith("."))
                here = Path(folder)
                subtitles = [n for n in names if Path(n).suffix.lower() in SUBTITLE and not n.startswith(".")]
                for name in sorted(names):
                    path = here / name
                    if name.startswith(".") or path.suffix.lower() not in VIDEO or SAMPLE.search(path.stem):
                        continue
                    if not self._inside(path, root):
                        continue
                    try:
                        stat = path.stat()
                    except OSError:
                        continue
                    subs = []
                    for sub in sorted(subtitles):
                        # "Film.srt" and "Film.en.srt" go with "Film.mkv".
                        stem = Path(sub).stem
                        if stem != path.stem and not stem.startswith(path.stem + "."):
                            continue
                        if not self._inside(here / sub, root):
                            continue
                        sub_id = self._id(root, here / sub)
                        files[sub_id] = (here / sub, root)
                        subs.append({"id": sub_id, "name": sub, "tag": stem[len(path.stem):].strip(".")})
                    file_id = self._id(root, path)
                    files[file_id] = (path, root)
                    items.append({
                        "id": file_id, "path": path.relative_to(root).as_posix(),
                        "size": stat.st_size, "modified": int(stat.st_mtime), "subtitles": subs, "root": number,
                    })
        self.items, self.files, self.scanned = items, files, time.monotonic()

    @staticmethod
    def _id(root, path):
        text = f"{root}\0{path.relative_to(root).as_posix()}"
        return hashlib.sha256(text.encode("utf-8", "surrogateescape")).hexdigest()[:24]


class Pairing:
    """The six-digit code, new every ten minutes. Five wrong tries close pairing for a minute."""

    TRIES, WAIT, PERIOD, GRACE = 5, 60, 600, 60

    def __init__(self, code=None):
        self.code, self.old = code or self._new(), None
        self.lock = threading.Lock()
        self.since = time.monotonic()
        self.wrong, self.closed_until = 0, 0.0

    @staticmethod
    def _new():
        return f"{secrets.randbelow(10**6):06d}"

    def _turn(self):
        now = time.monotonic()
        if now - self.since >= self.PERIOD:
            # Typed just as it changed: the last one still counts for a minute.
            self.old = self.code if now - self.since < self.PERIOD + self.GRACE else None
            self.code, self.since = self._new(), now
        elif now - self.since >= self.GRACE:
            self.old = None

    def current(self):
        """The code, and the seconds until the next one."""
        with self.lock:
            self._turn()
            return self.code, max(1, int(self.PERIOD - (time.monotonic() - self.since)))

    def check(self, code):
        """True or False, or None while closed."""
        with self.lock:
            self._turn()
            now = time.monotonic()
            if now < self.closed_until:
                return None
            given = re.sub(r"\D", "", str(code)).encode()
            if any(c and hmac.compare_digest(given, c.encode()) for c in (self.code, self.old)):
                self.wrong = 0
                return True
            self.wrong += 1
            if self.wrong >= self.TRIES:
                self.wrong, self.closed_until = 0, now + self.WAIT
            return False


def on_home_network(address):
    """Private, link-local and loopback addresses only, so a forwarded port shares nothing."""
    try:
        ip = ipaddress.ip_address(address.split("%")[0])
    except ValueError:
        return False
    if getattr(ip, "ipv4_mapped", None):
        ip = ip.ipv4_mapped
    return ip.is_loopback or ip.is_link_local or ip.is_private


def parse_range(header, size):
    """(start, end) inclusive, None for the whole file, or False when it can't be served."""
    if not header:
        return None
    m = re.fullmatch(r"bytes=(\d*)-(\d*)", header.strip())
    if not m or (not m[1] and not m[2]):
        return None  # Not one plain range: the whole file is a correct answer.
    if not m[1]:
        length = int(m[2])
        return (max(0, size - length), size - 1) if length and size else False
    start = int(m[1])
    end = min(int(m[2]), size - 1) if m[2] else size - 1
    return (start, end) if start <= end and start < size else False


class Handler(BaseHTTPRequestHandler):
    protocol_version = "HTTP/1.1"
    server_version = "DenServer/" + VERSION
    sys_version = ""
    timeout = 60

    def do_GET(self):
        self.route(body=True)

    def do_HEAD(self):
        self.route(body=False)

    def do_POST(self):
        if not self.allowed():
            return
        path = urlsplit(self.path).path
        if path.startswith("/admin/api/"):
            return self.server.admin.post(self, path[len("/admin/api/"):])
        if path.startswith("/via/"):
            return self.via("POST")
        if path in ("/api/requests", "/api/requests/ready", "/api/requests/choose", "/api/profiles", "/api/profiles/moved", "/api/profile", "/api/profile/remove", "/api/sync", "/api/private/open", "/api/private/close"):
            return self.requested(path)
        if path != "/api/pair":
            self.close_connection = True
            return self.error(404, "Not found.")
        raw = self.read_body(1024)
        if raw is None:
            return self.error(413, "Too long.")
        try:
            data = json.loads(raw)
            code = data["code"]
        except (ValueError, KeyError, TypeError):
            return self.error(400, "Send the code.")
        result = self.server.pairing.check(code)
        if result is None:
            return self.error(429, "Too many wrong codes. Wait a minute, then try again.")
        if not result:
            return self.error(403, "That isn't the code shown on the computer.")
        name = data.get("name") or self.client_address[0]
        token = self.server.config.devices.add(name, data.get("app") or ("Browser" if data.get("browser") else ""))
        self.server.config.log.add(f"{name} was paired.", "ok")
        self.server.say(f"Paired with {re.sub(r'[^ -~]', '?', str(name))[:80]}")
        if data.get("browser"):
            # A browser's token goes in a cookie its scripts can't read, not in the answer.
            return self.json(self.info(), headers={"Set-Cookie": f"{COOKIE}={token}; Path=/; Max-Age=31536000; HttpOnly; SameSite=Strict"})
        self.json({**self.info(), "token": token})

    def requested(self, path):
        """A title that isn't in the folder was asked for, one asked for earlier has arrived, or one of several was chosen."""
        raw = self.read_body((4 * 1024 if path == "/api/sync" else 16) * 1024)
        if raw is None:
            return self.error(413, "Too long.")
        device = self.authorised()
        if not device:
            return self.error(401, "Pair this device again.")
        try:
            data = json.loads(raw)
            if not isinstance(data, dict):
                raise ValueError
        except ValueError:
            return self.error(400, "Send JSON.")
        requests, accounts = self.server.config.requests, self.server.config.accounts
        viewer = accounts.viewer(device, data.get("account"))
        if path.endswith("/ready"):
            requests.arrived(data, device, viewer)
            return self.json({})
        try:
            if path.endswith("/choose"):
                requests.choose(data, device, viewer if accounts.unlocked(viewer, self.headers.get(OPEN)) else "")
                return self.json({})
            if path.startswith("/api/private/"):
                return self.private(path.rpartition("/")[2], data, device)
            if path == "/api/profiles":
                return self.json(accounts.join(data, device))
            if path == "/api/profiles/moved":
                accounts.moved(device)
                return self.json(accounts.everyone())
            if path == "/api/profile":
                accounts.keep(data)
                return self.json(accounts.everyone())
            if path == "/api/profile/remove":
                accounts.remove(data.get("id"))
                return self.json(accounts.everyone())
            if path == "/api/sync":
                return self.json(self.sync(data))
            self.json(self.ask(data, device))
        except ServiceError as e:
            self.error(400, str(e))

    def sync(self, data):
        """What a profile keeps, both ways, and the profiles there are. One that isn't known any more was removed."""
        config, profile = self.server.config, data.get("profile")
        rules = config.accounts.rules(profile) if isinstance(profile, str) else None
        kept = {"cursor": "", "records": []} if not rules else config.kept.sync(
            profile, data.get("cursor"), data.get("records"), rules, config.accounts.unlocked(profile, self.headers.get(OPEN)))
        return {**kept, **config.accounts.everyone()}

    def private(self, what, data, device):
        """Opens a private account in an app, or closes it. The profile only says whose it is; the password opens it."""
        accounts = self.server.config.accounts
        lock = accounts.private.get(accounts.viewer(device, data.get("profile")))
        if what == "close":
            if lock:
                lock.end(str(data.get("token", "")))
            return self.json({})
        right = lock.check(DEFAULT_USER, data.get("password", "")) if lock else False
        if right is None:
            return self.error(429, "Too many wrong tries. Wait a minute, then try again.")
        if not right:
            return self.error(403, "That password is wrong.")
        self.json({"token": lock.start(PRIVATE_SECONDS)})

    def ask(self, data, device):
        config, wanted = self.server.config, data.get("id")
        accounts, token = config.accounts, self.headers.get(OPEN)
        viewer = accounts.viewer(device, data.get("account"))
        season, episode = config.requests.part(data)
        files = [i for i in self.server.items() if Accounts.title(i) == wanted]
        if any(accounts.barred(i, viewer) for i in files):
            # The owner chose who sees it. Asking doesn't change that, fetches nothing and sounds as for any other title.
            accounts.asks(wanted, viewer, False)
            return {"added": True}
        here = files
        if season is not None:
            here = [i for i in files if (n := parse(i["path"])).season == season and episode in (None, n.episode)]
        if here and all(accounts.hidden(i, viewer, token) for i in files):
            # Someone's, who keeps their downloads to themselves. It is here, so nothing is fetched again.
            accounts.asks(wanted, viewer, False)
            # A private account that isn't open hears what it would for any other title: its list doesn't show this one.
            return {"added": False, "here": True} if accounts.unlocked(viewer, token) else {"added": True}
        if here and episode is not None:
            return {"added": False, "here": True}
        before = config.requests.list()
        added = config.requests.add(data, device, viewer)
        secret = accounts.secret(wanted, viewer)
        accounts.asks(wanted, viewer, added and not files and not any(title_of(r) == wanted for r in before), before)
        return {"added": added or secret}  # That a private account waits for it too is nobody's business.

    def read_body(self, limit):
        """The body, or None when it is longer than that or its length isn't given."""
        try:
            length = int(self.headers.get("Content-Length", 0))
        except ValueError:
            length = -1
        if not 0 <= length <= limit:
            self.close_connection = True
            return None
        return self.rfile.read(length)

    def via(self, method):
        """An app's call to a service, sent on with the key this computer holds."""
        url = urlsplit(self.path)
        service, _, rest = url.path[len("/via/"):].partition("/")
        raw = self.read_body(64 * 1024) if method == "POST" else None
        if method == "POST" and raw is None:
            return self.error(413, "Too long.")
        device = self.authorised()
        if not device:
            return self.error(401, "Pair this device again.")
        services, query = self.server.config.services, url.query
        if not services.passes(service, method, rest):
            return self.error(404, "Not found.")
        if service == "tmdb":
            query = adult_query(rest, query, self.server.config.accounts.adult(self.headers.get(OPEN)))
        try:
            code, data, kind = services.ask(service, method, rest, query, raw, self.headers.get("Content-Type"),
                                            self.headers.get("User-Agent"))
        except ServiceError as e:
            code, data, kind = 502, words(str(e)), "application/json"
        self.send_response(code)
        self.send_header("Content-Type", kind)
        self.send_header("Content-Length", str(len(data)))
        self.send_header("Cache-Control", "no-store")
        self.end_headers()
        self.wfile.write(data)

    def route(self, body):
        if not self.allowed():
            return
        path, query = urlsplit(self.path).path, urlsplit(self.path).query
        if path == "/admin/":
            path = "/admin"
        if path.startswith("/admin/api/"):
            return self.server.admin.get(self, path[len("/admin/api/"):], query, body)
        if path.startswith("/via/"):
            return self.via("GET") if body else self.error(404, "Not found.", body=False)
        if path == "/api/info":
            return self.json(self.info(), body=body)
        built = None if path.startswith(("/api/", "/file/")) else app_file(path)
        if built:
            return self.app(built, body)
        if path in ("/", "/admin"):  # Not built. The Terminal window says how.
            return self.error(404, "Den in a browser isn't available on this computer.", body=body)
        device = self.authorised()
        if not device:
            return self.error(401, "Pair this device again.", body=body)
        if path == "/api/library":
            accounts = self.server.config.accounts
            viewer = accounts.viewer(device, dict(parse_qsl(query)).get("profile"))
            token = self.headers.get(OPEN)
            return self.json({"items": [i for i in self.server.items() if not accounts.hidden(i, viewer, token)],
                              "open": accounts.unlocked(viewer, token)}, body=body)
        if path == "/api/requests":
            config = self.server.config
            viewer = config.accounts.viewer(device, dict(parse_qsl(query)).get("profile"))
            mine = viewer if config.accounts.unlocked(viewer, self.headers.get(OPEN)) else ""
            return self.json({"worker": bool(config.on_request), "requests": config.requests.queue(device, mine)}, body=body)
        if path == "/api/profiles":
            return self.json(self.server.config.accounts.everyone(), body=body)
        if path == "/api/settings":
            config = self.server.config
            keys = config.services.status()
            # Only an account that is open hears of this, so a locked one looks like any other.
            adult = keys["tmdb"] and config.accounts.adult(self.headers.get(OPEN))
            return self.json({"keys": keys, "folderOnly": config.services.playing_from() == LOCAL, **({"adult": True} if adult else {})}, body=body)
        m = re.fullmatch(r"/file/([0-9a-f]{24})/play/(about|(?:\d{1,4}/)?(?:index\.m3u8|\d{1,6}\.ts)|subtitles\.vtt|\d{1,4}\.vtt)", path)
        if m:
            return self.converted(device, self.server.library.path(m[1]), m[2], body)
        m = re.fullmatch(r"/file/([0-9a-f]{24})(?:/[^/]*)?", unquote(path))
        found = m and self.server.library.path(m[1])
        if not found:
            return self.error(404, "That file isn't in the folder any more.", body=body)
        self.server.config.devices.watching(device, 1)
        try:
            self.file(found, body)
        finally:
            self.server.config.devices.watching(device, -1)

    def allowed(self):
        if on_home_network(self.client_address[0]):
            return True
        self.close_connection = True
        self.error(403, "Only devices on this network can connect.")
        return False

    def authorised(self):
        """The paired device that is asking, or None."""
        given = self.headers.get("Authorization", "")
        if given:
            token = given[len("Bearer "):] if given.startswith("Bearer ") else ""
        else:
            cookie = re.search(rf"(?:^|;\s*){COOKIE}=([^;]*)", self.headers.get("Cookie", ""))
            token = cookie[1] if cookie else ""
        return self.server.config.devices.find(token) if token else None

    def app(self, path, body):
        """One file of the built Den in a browser."""
        try:
            data = path.read_bytes()
        except OSError:
            return self.error(404, "Not found.", body=body)
        # The build puts a hash of the contents in the name of everything under _next/static.
        lasting = "_next/static" in path.as_posix()
        self.send_page(data, APP_KINDS[path.suffix], body, app_policy(data) if path.suffix == ".html" else PAGE_POLICY,
                       "public, max-age=31536000, immutable" if lasting else "no-cache")

    def send_page(self, data, kind, body, policy=PAGE_POLICY, keep="no-cache"):
        self.send_response(200)
        self.send_header("Content-Type", kind)
        self.send_header("Content-Length", str(len(data)))
        self.send_header("Cache-Control", keep)
        self.send_header("X-Content-Type-Options", "nosniff")
        self.send_header("Referrer-Policy", "no-referrer")
        self.send_header("Content-Security-Policy", policy)
        self.end_headers()
        if body:
            self.wfile.write(data)

    def info(self):
        c = self.server.config
        return {"app": "den-server", "version": VERSION, "id": c.id, "name": c.name,
                "address": local_address()}

    def json(self, value, code=200, body=True, headers=None):
        data = json.dumps(value).encode()
        self.send_response(code)
        self.send_header("Content-Type", "application/json")
        self.send_header("Content-Length", str(len(data)))
        self.send_header("Cache-Control", "no-store")
        for name, value in (headers or {}).items():
            self.send_header(name, value)
        self.end_headers()
        if body:
            self.wfile.write(data)

    def error(self, code, message, body=True):
        self.json({"error": message}, code, body)

    def file(self, path, body):
        try:
            f = open(path, "rb")
        except OSError:
            return self.error(404, "That file can't be read.", body=body)
        with f:
            size = os.fstat(f.fileno()).st_size
            span = parse_range(self.headers.get("Range"), size)
            if span is False:
                self.send_response(416)
                self.send_header("Content-Range", f"bytes */{size}")
                self.send_header("Content-Length", "0")
                self.end_headers()
                return
            start, end = span or (0, size - 1)
            self.send_response(206 if span else 200)
            kind = {".mkv": "video/x-matroska"}.get(path.suffix.lower()) or mimetypes.guess_type(path.name)[0]
            self.send_header("Content-Type", kind or "application/octet-stream")
            self.send_header("Accept-Ranges", "bytes")
            self.send_header("Content-Length", str(end - start + 1))
            if span:
                self.send_header("Content-Range", f"bytes {start}-{end}/{size}")
            self.end_headers()
            if not body:
                return
            f.seek(start)
            left = end - start + 1
            while left > 0:
                data = f.read(min(CHUNK, left))
                if not data:
                    self.close_connection = True
                    return
                self.wfile.write(data)
                left -= len(data)

    def converted(self, device, found, what, body):
        """A video for a browser that can't play the file: what is in it, the list of its pieces, one of them, or subtitles."""
        if not found:
            return self.error(404, "That file isn't in the folder any more.", body=body)
        converter = self.server.converter
        if what == "subtitles.vtt":  # A file of them, beside a video.
            return self.words(converter, found, None, body) if found.suffix.lower() in SUBTITLE else self.error(404, "Those aren't subtitles.", body=body)
        about = converter.about(found)
        if what == "about":
            return self.json({"convert": bool(about), **({k: about[k] for k in ("video", "audio", "sounds", "subtitles")} if about else {})}, body=body)
        if not about:
            return self.error(404, "This file can't be converted.", body=body)
        if what.endswith(".vtt"):
            track = int(what[:-4])
            if not any(s["track"] == track for s in about["subtitles"]):
                return self.error(404, "There are no such subtitles.", body=body)
            return self.words(converter, found, track, body)
        if "/" in what:  # With another of its sounds than the one that plays by itself.
            sound, what = what.split("/")
            about = converter.hearing(about, int(sound))
            if not about:
                return self.error(404, "There is no such sound.", body=body)
        if what == "index.m3u8":
            return self.send_piece(converter.playlist(about).encode(), "application/vnd.apple.mpegurl", body)
        try:
            data = converter.piece(device["id"], found, about, int(what[:-3])) if body else b""
        except Busy:
            return self.error(503, "The computer is converting as many videos as it can. Try again soon.", body=body)
        except OSError:
            data = None
        if data is None:
            return self.error(404, "There is no such piece.", body=body)
        self.send_piece(data, "video/mp2t", body)

    def words(self, converter, found, track, body):
        data = converter.subtitles(found, track) if body else b""
        if data is None:
            return self.error(404, "Those subtitles can't be read.", body=body)
        self.send_piece(data, "text/vtt; charset=utf-8", body)

    def send_piece(self, data, kind, body):
        self.send_response(200)
        self.send_header("Content-Type", kind)
        self.send_header("Content-Length", str(len(data)))
        self.send_header("Cache-Control", "no-store")
        self.end_headers()
        if body:
            self.wfile.write(data)

    def handle_one_request(self):
        # A player drops its connection on every seek; that isn't an error.
        try:
            super().handle_one_request()
        except (ConnectionError, TimeoutError):
            self.close_connection = True

    def log_message(self, *args):
        pass


class Server(ThreadingHTTPServer):
    daemon_threads = True
    allow_reuse_address = sys.platform != "win32"  # There it would let two servers have the same port.

    def __init__(self, config, pairing, host=""):
        self.config, self.pairing = config, pairing
        self.library = Library(config.folders)
        self.admin = Admin(self)
        self.worker = Worker(config, self.say)
        self.converter = Converter(lambda who, change: config.devices.watching({"id": who}, change))
        self.announcer = self.awake = None
        self.host = ""
        self.helping = self.live_code = self.reports = False
        super().__init__((host, config.port), Handler)

    def share(self, folders):
        """Other folders, or the same ones read again."""
        self.library = Library(folders)

    def items(self):
        """The videos, with the titles chosen on the admin page."""
        matches = self.config.matches
        return [{**i, **matches.get(i["id"], {})} for i in self.library.list()]

    @staticmethod
    def address():
        return local_address()

    @staticmethod
    def can_stay_awake():
        return sys.platform in ("darwin", "win32")

    def start_helpers(self):
        self.helping = True
        self.config.log.add("Den started.")
        self.settings_changed(True, True)
        self.converter.tidy()
        self.worker.start()

    def settings_changed(self, name, awake):
        """The network list and the sleep setting follow the admin page at once. The port waits for a restart."""
        if not self.helping:
            return
        if name:
            stop(self.announcer)
            self.announcer = announce(self.config, self.server_port)
        if awake:
            stop(self.awake)
            self.awake = keep_awake() if self.config.awake else None

    def stop_helpers(self):
        self.helping = False
        stop(self.announcer)
        stop(self.awake)
        self.worker.stop()
        self.converter.stop()

    def report(self):
        """What the Mac app shows. Only it gets this, over its own pipe: the code is never on the network."""
        code, left = self.pairing.current()
        rows = self.config.devices.list()
        if self.library.scanned is None:
            self.library.list()
        # The count is from the last time the folders were read, so a drive can rest.
        return {"state": "sharing", "name": self.config.name, "address": local_address(), "host": self.host, "port": self.server_port,
                "videos": len(self.library.items), "watching": sum(r["watching"] for r in rows),
                "mustChange": self.config.account.must_change, "restart": self.config.port != self.server_port,
                "code": code, "codeUntil": int(time.time()) + left}

    def keep_reporting(self):
        last, asked = None, None
        while self.reports:
            if asked is None or time.monotonic() - asked > NAME_SECONDS:
                self.host, asked = local_name(), time.monotonic()
            now = self.report()
            same = {k: v for k, v in now.items() if k != "codeUntil"}  # It moves by a second now and then.
            if same != last:
                last = same
                tell(now)
            time.sleep(REPORT_SECONDS)

    def say(self, words):
        if self.reports:
            return
        print(f"\r{words:<60}" if self.live_code else words, flush=True)
        self.show_code()

    def show_code(self):
        """The pairing code on the last line of the window, kept up to date."""
        if self.live_code:
            code, _ = self.pairing.current()
            print(f"\r    Code      {code[:3]} {code[3:]}   (a new one every 10 minutes)", end="", flush=True)

    def keep_showing_code(self):
        while self.live_code:
            self.show_code()
            time.sleep(min(self.pairing.current()[1], 15))


def tell(report):
    """One line of JSON for the Mac app."""
    try:
        print(json.dumps(report), flush=True)
    except OSError:
        pass  # The app is gone, and the server stops as soon as it notices.


def stop_with_app():
    """The app holds the other end of stdin. When it closes that, or is itself closed or crashes, the server stops."""
    try:
        while os.read(0, 1024):
            pass
    except OSError:
        pass
    os.kill(os.getpid(), signal.SIGTERM)


def den_on(port):
    """Whether what already uses this port here is a Den server."""
    try:
        with urllib.request.build_opener(urllib.request.ProxyHandler({})).open(f"http://127.0.0.1:{port}/api/info", timeout=2) as r:
            return json.loads(r.read(65536)).get("app") == "den-server"
    except (OSError, ValueError, AttributeError):
        return False


def stop(process):
    if process:
        process.terminate()
        process.wait()


def announce(config, port):
    """Puts the server on the network's Bonjour list, so Den finds it by itself."""
    if shutil.which("dns-sd"):
        command = ["dns-sd", "-R", config.name, SERVICE, "local", str(port), f"id={config.id}"]
    elif shutil.which("avahi-publish-service"):
        command = ["avahi-publish-service", config.name, SERVICE, str(port), f"id={config.id}"]
    else:
        return None
    return subprocess.Popen(command, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)


class Awake:
    """Keeps Windows from sleeping. It does so only while the thread that asked is running, so this has one of its own."""

    ON, SYSTEM = 0x80000000, 0x00000001  # ES_CONTINUOUS and ES_SYSTEM_REQUIRED.

    def __init__(self):
        self.over = threading.Event()
        self.thread = threading.Thread(target=self._hold, daemon=True)
        self.thread.start()

    def _hold(self):
        ask = ctypes.windll.kernel32.SetThreadExecutionState
        ask(ctypes.c_uint(self.ON | self.SYSTEM))
        self.over.wait()
        ask(ctypes.c_uint(self.ON))

    # Named as a process has them, for stop().
    def terminate(self):
        self.over.set()

    def wait(self):
        self.thread.join()


def keep_awake():
    """Stops a Mac or a Windows computer from sleeping by itself while the server runs. The display can still sleep."""
    if sys.platform == "win32":
        return Awake()
    if sys.platform == "darwin" and shutil.which("caffeinate"):
        return subprocess.Popen(["caffeinate", "-i", "-w", str(os.getpid())])
    return None


def local_address():
    s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
    try:
        s.connect(("192.0.2.1", 9))  # Picks the network card; a UDP connect sends nothing.
        return s.getsockname()[0]
    except OSError:
        return "127.0.0.1"
    finally:
        s.close()


def local_name():
    """What this Mac is called on the home network, such as "my-mac.local". It stays the same when the address changes."""
    if sys.platform != "darwin":
        return ""
    try:
        name = subprocess.run(["/usr/sbin/scutil", "--get", "LocalHostName"], capture_output=True, text=True, timeout=5).stdout.strip().lower()
    except (OSError, subprocess.TimeoutExpired):
        return ""
    return f"{name}.local" if re.fullmatch(r"[a-z0-9-]{1,63}", name) else ""


def ask_for_folder():
    if sys.platform == "darwin":
        script = 'POSIX path of (choose folder with prompt "Which folder of videos should Den play from?")'
        try:
            done = subprocess.run(["osascript", "-e", script], capture_output=True, text=True)
            if done.returncode == 0 and done.stdout.strip():
                return done.stdout.strip()
        except OSError:
            pass
    if sys.stdin.isatty():
        return input("Folder of videos to share: ").strip().strip("'\"")
    return ""


def parse_args(argv):
    p = argparse.ArgumentParser(description="Share a folder of videos with Den on your home network.")
    p.add_argument("--folder", action="append", metavar="PATH", help="folder to share; repeat for more (or DEN_MEDIA_DIR)")
    p.add_argument("--name", help="the name Den shows (or DEN_NAME)")
    p.add_argument("--port", type=int, help=f"port to listen on, {DEFAULT_PORT} unless set (or DEN_PORT)")
    p.add_argument("--config", help="where the settings are kept", default=None)
    p.add_argument("--on-request", metavar="SCRIPT", help="run this for each title asked for, instead of looking for it on this computer; "
                   '"off" for nothing, "find" to look again (or DEN_ON_REQUEST)')
    p.add_argument("--choose", action="store_true", help="choose the folder again")
    p.add_argument("--reset", action="store_true", help="forget every paired device")
    p.add_argument("--reset-password", action="store_true", help="set the admin page back to admin/admin")
    p.add_argument("--report", action="store_true", help="for the Mac app: say how it goes in lines of JSON, and stop when the app closes")
    p.add_argument("--allow-sleep", action="store_true", help="let this computer sleep while sharing (a Mac or Windows)")
    return p.parse_args(argv)


def configure(args, env, ask=ask_for_folder):
    config = Config(args.config or env.get("DEN_CONFIG") or default_config_path())
    folders = args.folder or [f for f in env.get("DEN_MEDIA_DIR", "").split(os.pathsep) if f]
    if folders:
        config.folders = folders
    elif args.choose or not config.folders:
        picked = ask()
        if not picked:
            raise CantStart("No folder chosen. Run it again, or pass --folder /path/to/videos.", "folder")
        config.folders = [picked]
    config.folders = [str(Path(f).expanduser().resolve()) for f in config.folders]
    for folder in config.folders:
        if not Path(folder).is_dir():
            raise CantStart(f"{folder} isn't a folder. Pass --folder with the right one.", "missing",
                            folder=folder, only=len(config.folders) == 1)
    config.name = args.name or env.get("DEN_NAME") or config.name
    port = args.port or env.get("DEN_PORT") or config.port
    try:
        config.port = int(port)
    except ValueError:
        raise SystemExit(f"{port} isn't a port number.")
    script = env.get("DEN_ON_REQUEST") if args.on_request is None else args.on_request
    if script is not None:
        script = "" if script == "off" else script
        if script and script != FIND:
            script = str(Path(script).expanduser().resolve())
        if script and script != FIND and not (Path(script).is_file() and os.access(script, os.X_OK)):
            raise SystemExit(f"{script} isn't a script that can run. Check the path, and make it executable with chmod +x.")
        config.on_request = script
    if args.reset:
        config.devices.clear()
    if args.reset_password:
        config.account.reset()
    if args.allow_sleep:
        config.awake = False
    config.save()
    return config


def main(argv=None):
    args = parse_args(argv)
    if not args.report:
        return run(args)
    try:
        run(args)
    except SystemExit as e:
        tell({"state": getattr(e, "why", "failed"), "words": str(e), **getattr(e, "more", {})})
        raise SystemExit(1)


def run(args):
    config = configure(args, os.environ, (lambda: "") if args.report else ask_for_folder)  # The app asks for it.
    pairing = Pairing()
    try:
        server = Server(config, pairing)
    except OSError as e:
        why = "failed" if e.errno != errno.EADDRINUSE else "running" if den_on(config.port) else "port"
        raise CantStart(f"Couldn't use port {config.port} ({e.strerror}). Is it already running? Try --port {config.port + 1}.",
                        why, port=config.port)
    count = len(server.library.list())
    server.reports = args.report
    server.start_helpers()
    if args.report:
        threading.Thread(target=server.keep_reporting, daemon=True).start()
    else:
        welcome(server, count)
    # A closed Terminal window or a logout stops it as Control-C does, so it leaves the network's list.
    for name in ("SIGTERM", "SIGHUP"):
        if hasattr(signal, name) and threading.current_thread() is threading.main_thread():
            signal.signal(getattr(signal, name), signal.default_int_handler)
    if args.report:
        threading.Thread(target=stop_with_app, daemon=True).start()
    try:
        server.serve_forever()
    except KeyboardInterrupt:
        if not args.report:
            print("\nStopped sharing.")
    finally:
        server.live_code = server.reports = False
        server.stop_helpers()
        server.server_close()


def welcome(server, count):
    """What the Terminal window shows."""
    config, pairing = server.config, server.pairing
    code, _ = pairing.current()
    page = f"http://{local_address()}:{config.port}"
    print(f"""
  Den is sharing {count} video{'' if count == 1 else 's'} from:
    {(os.linesep + '    ').join(config.folders)}

  In Den, open Settings > My folder, pick "{config.name}" and type the code.
  On a device without the app, open {page} in its browser.

    Admin     {page}/admin
    Address   {local_address()}:{config.port}   (only if it isn't listed)
""", flush=True)
    if not app_file("/"):
        print("  Den in a browser and the admin pages aren't built yet, so those addresses won't open.\n"
              "  Install Node.js 20.9 or later, run \"npm ci\" and \"npm run build\" in the web folder, then reload the page.\n")
    if config.on_request == FIND:
        print("  Titles asked for are looked for on this computer and its drives, and copied in.\n")
    elif config.on_request:
        print(f"  Each title asked for runs {config.on_request}\n")
    if config.account.must_change:
        print("  Open the admin page soon: until you choose a password there, it is admin / admin.\n")
    print("  Keep this window open while you watch. Press Control-C to stop.\n", flush=True)
    server.live_code = sys.stdout.isatty()
    if server.live_code:
        threading.Thread(target=server.keep_showing_code, daemon=True).start()
    else:
        print(f"    Code      {code[:3]} {code[3:]}   (a new one every 10 minutes, on the admin page)", flush=True)


if __name__ == "__main__":
    main()
