#!/usr/bin/env python3
"""The Den's folder server: shares the videos in your folders with The Den on your home network.

Run it with no options the first time. It asks which folder to share, remembers it,
and shows a code to type in The Den. It needs only Python 3.9 or later.

    python3 server/filora_server.py                        # set up, then share
    python3 server/filora_server.py --folder ~/Movies      # choose the folder here instead
    python3 server/filora_server.py --reset                # forget every paired device

Files are only read, never changed. Only devices on your own network that were paired
with the code can see the list or play anything.
"""
import argparse
import hashlib
import hmac
import ipaddress
import json
import mimetypes
import os
import re
import secrets
import shutil
import socket
import subprocess
import sys
import threading
import time
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path
from urllib.parse import unquote, urlsplit

VERSION = "1.0.0"
SERVICE = "_filora._tcp"
DEFAULT_PORT = 8642
VIDEO = {".mkv", ".mp4", ".m4v", ".mov", ".avi", ".webm", ".ts", ".m2ts", ".mpg", ".mpeg", ".wmv", ".flv"}
SUBTITLE = {".srt", ".vtt", ".ass", ".ssa"}
SAMPLE = re.compile(r"(^|[ ._-])sample([ ._-]|$)", re.I)
RESCAN_SECONDS = 15
CHUNK = 256 * 1024
COOKIE = "den"
WEB = Path(__file__).resolve().parent / "web"
PAGES = {
    "/": ("index.html", "text/html; charset=utf-8"),
    "/web/app.js": ("app.js", "text/javascript; charset=utf-8"),
    "/web/names.js": ("names.js", "text/javascript; charset=utf-8"),
    "/web/style.css": ("style.css", "text/css; charset=utf-8"),
    "/web/icon.png": ("icon.png", "image/png"),
    "/web/favicon.svg": ("favicon.svg", "image/svg+xml"),
}
# Scripts from here only; posters from anywhere over HTTPS; names to Cinemeta.
PAGE_POLICY = ("default-src 'none'; script-src 'self'; style-src 'self' 'unsafe-inline'; img-src 'self' https:; "
               "media-src 'self' blob:; connect-src 'self' https://v3-cinemeta.strem.io; base-uri 'none'; "
               "form-action 'self'; frame-ancestors 'none'")


def default_config_path():
    base = os.environ.get("XDG_CONFIG_HOME") or os.path.join(Path.home(), ".config")
    return Path(base) / "filora-server" / "config.json"


class Config:
    """What is kept between runs: the folders, the name, the port and the device token."""

    def __init__(self, path):
        self.path = Path(path)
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
        self.token = raw.get("token") or secrets.token_urlsafe(32)

    def save(self):
        self.path.parent.mkdir(parents=True, exist_ok=True)
        data = {"folders": self.folders, "name": self.name, "port": self.port, "id": self.id, "token": self.token}
        tmp = self.path.with_suffix(".tmp")
        # The token is a key to the folder: readable by this user only.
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
        for root in self.roots:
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
                        "size": stat.st_size, "modified": int(stat.st_mtime), "subtitles": subs,
                    })
        self.items, self.files, self.scanned = items, files, time.monotonic()

    @staticmethod
    def _id(root, path):
        text = f"{root}\0{path.relative_to(root).as_posix()}"
        return hashlib.sha256(text.encode("utf-8", "surrogateescape")).hexdigest()[:24]


class Pairing:
    """The six-digit code, new each run. Five wrong tries close pairing for a minute."""

    TRIES, WAIT = 5, 60

    def __init__(self, code=None):
        self.code = code or f"{secrets.randbelow(10**6):06d}"
        self.lock = threading.Lock()
        self.wrong, self.closed_until = 0, 0.0

    def check(self, code):
        """True or False, or None while closed."""
        with self.lock:
            now = time.monotonic()
            if now < self.closed_until:
                return None
            given = re.sub(r"\D", "", str(code))
            if hmac.compare_digest(given.encode(), self.code.encode()):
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
    server_version = "FiloraServer/" + VERSION
    sys_version = ""
    timeout = 60

    def do_GET(self):
        self.route(body=True)

    def do_HEAD(self):
        self.route(body=False)

    def do_POST(self):
        if not self.allowed():
            return
        if urlsplit(self.path).path != "/api/pair":
            return self.error(404, "Not found.")
        try:
            length = int(self.headers.get("Content-Length", 0))
        except ValueError:
            length = -1
        if not 0 <= length <= 1024:
            self.close_connection = True
            return self.error(413, "Too long.")
        try:
            data = json.loads(self.rfile.read(length))
            code = data["code"]
        except (ValueError, KeyError, TypeError):
            return self.error(400, "Send the code.")
        result = self.server.pairing.check(code)
        if result is None:
            return self.error(429, "Too many wrong codes. Wait a minute, then try again.")
        if not result:
            return self.error(403, "That isn't the code shown on the computer.")
        print(f"Paired with {self.client_address[0]}", flush=True)
        if data.get("browser"):
            # A browser's token goes in a cookie its scripts can't read, not in the answer.
            return self.json(self.info(), headers={"Set-Cookie": f"{COOKIE}={self.server.config.token}; Path=/; Max-Age=31536000; HttpOnly; SameSite=Strict"})
        self.json({**self.info(), "token": self.server.config.token})

    def route(self, body):
        if not self.allowed():
            return
        path = urlsplit(self.path).path
        if path == "/api/info":
            return self.json(self.info(), body=body)
        if path in PAGES:
            return self.page(*PAGES[path], body)
        if not self.authorised():
            return self.error(401, "Pair this device again.", body=body)
        if path == "/api/library":
            return self.json({"items": self.server.library.list()}, body=body)
        m = re.fullmatch(r"/file/([0-9a-f]{24})(?:/[^/]*)?", unquote(path))
        found = m and self.server.library.path(m[1])
        if not found:
            return self.error(404, "That file isn't in the folder any more.", body=body)
        self.file(found, body)

    def allowed(self):
        if on_home_network(self.client_address[0]):
            return True
        self.close_connection = True
        self.error(403, "Only devices on this network can connect.")
        return False

    def authorised(self):
        token = self.server.config.token.encode()
        given = self.headers.get("Authorization", "")
        if given:
            return hmac.compare_digest(given.encode(), b"Bearer " + token)
        cookie = re.search(rf"(?:^|;\s*){COOKIE}=([^;]*)", self.headers.get("Cookie", ""))
        return bool(cookie) and hmac.compare_digest(cookie[1].encode(), token)

    def page(self, name, kind, body):
        """One file of The Den in a browser, from web/ beside this file."""
        try:
            data = (WEB / name).read_bytes()
        except OSError:
            return self.error(404, "The browser pages aren't here. Keep the web folder beside the server.", body=body)
        self.send_response(200)
        self.send_header("Content-Type", kind)
        self.send_header("Content-Length", str(len(data)))
        self.send_header("Cache-Control", "no-cache")
        self.send_header("X-Content-Type-Options", "nosniff")
        self.send_header("Referrer-Policy", "no-referrer")
        self.send_header("Content-Security-Policy", PAGE_POLICY)
        self.end_headers()
        if body:
            self.wfile.write(data)

    def info(self):
        c = self.server.config
        return {"app": "filora-server", "version": VERSION, "id": c.id, "name": c.name,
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

    def __init__(self, config, pairing, host=""):
        self.config, self.pairing = config, pairing
        self.library = Library(config.folders)
        super().__init__((host, config.port), Handler)


def announce(config):
    """Puts the server on the network's Bonjour list, so The Den finds it by itself."""
    if shutil.which("dns-sd"):
        command = ["dns-sd", "-R", config.name, SERVICE, "local", str(config.port), f"id={config.id}"]
    elif shutil.which("avahi-publish-service"):
        command = ["avahi-publish-service", config.name, SERVICE, str(config.port), f"id={config.id}"]
    else:
        return None
    return subprocess.Popen(command, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)


def keep_awake():
    """Stops a Mac from sleeping by itself while the server runs. The display can still sleep."""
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


def ask_for_folder():
    if sys.platform == "darwin":
        script = 'POSIX path of (choose folder with prompt "Which folder of videos should The Den play from?")'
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
    p = argparse.ArgumentParser(description="Share a folder of videos with The Den on your home network.")
    p.add_argument("--folder", action="append", metavar="PATH", help="folder to share; repeat for more (or FILORA_MEDIA_DIR)")
    p.add_argument("--name", help="the name The Den shows (or FILORA_NAME)")
    p.add_argument("--port", type=int, help=f"port to listen on, {DEFAULT_PORT} unless set (or FILORA_PORT)")
    p.add_argument("--config", help="where the settings are kept", default=None)
    p.add_argument("--choose", action="store_true", help="choose the folder again")
    p.add_argument("--reset", action="store_true", help="forget every paired device")
    p.add_argument("--allow-sleep", action="store_true", help="let this Mac sleep while sharing")
    return p.parse_args(argv)


def configure(args, env, ask=ask_for_folder):
    config = Config(args.config or env.get("FILORA_CONFIG") or default_config_path())
    folders = args.folder or [f for f in env.get("FILORA_MEDIA_DIR", "").split(os.pathsep) if f]
    if folders:
        config.folders = folders
    elif args.choose or not config.folders:
        picked = ask()
        if not picked:
            raise SystemExit("No folder chosen. Run it again, or pass --folder /path/to/videos.")
        config.folders = [picked]
    config.folders = [str(Path(f).expanduser().resolve()) for f in config.folders]
    for folder in config.folders:
        if not Path(folder).is_dir():
            raise SystemExit(f"{folder} isn't a folder. Pass --folder with the right one.")
    config.name = args.name or env.get("FILORA_NAME") or config.name
    port = args.port or env.get("FILORA_PORT") or config.port
    try:
        config.port = int(port)
    except ValueError:
        raise SystemExit(f"{port} isn't a port number.")
    if args.reset:
        config.token = secrets.token_urlsafe(32)
    config.save()
    return config


def main(argv=None):
    args = parse_args(argv)
    config = configure(args, os.environ)
    pairing = Pairing()
    try:
        server = Server(config, pairing)
    except OSError as e:
        raise SystemExit(f"Couldn't use port {config.port} ({e.strerror}). Is it already running? Try --port {config.port + 1}.")
    count = len(server.library.list())
    helpers = [p for p in (announce(config), None if args.allow_sleep else keep_awake()) if p]
    code = f"{pairing.code[:3]} {pairing.code[3:]}"
    print(f"""
  The Den is sharing {count} video{'' if count == 1 else 's'} from:
    {(os.linesep + '    ').join(config.folders)}

  In The Den, open Settings > My folder and pick "{config.name}".

    Code      {code}
    Address   {local_address()}:{config.port}   (only if it isn't listed)

  On a device without the app, open http://{local_address()}:{config.port} in its browser.

  Keep this window open while you watch. Press Control-C to stop.
""", flush=True)
    try:
        server.serve_forever()
    except KeyboardInterrupt:
        print("\nStopped sharing.")
    finally:
        for p in helpers:
            p.terminate()
        server.server_close()


if __name__ == "__main__":
    main()
