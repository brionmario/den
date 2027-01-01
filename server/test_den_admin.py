import http.client
import json
import os
import shutil
import subprocess
import sys
import tempfile
import threading
import time
import unittest
from http.server import BaseHTTPRequestHandler, HTTPServer, ThreadingHTTPServer
from pathlib import Path
from unittest import mock
from urllib.parse import parse_qs, quote, urlsplit

import den_admin
import den_log
import den_provider
import den_server as fs
import den_worker
from den_worker import Worker

KEY = "made-up-key-for-tests"
den_admin.ITERATIONS = 1000  # Quick tests; the real number is checked below.
REAL_ITERATIONS = 310_000


WINDOWS = sys.platform == "win32"
OWN = 0o666 if WINDOWS else 0o600  # Windows has no such modes: there a file is as private as the folder it is in.


def shell():
    """What runs the tests' scripts on Windows: the one that comes with Git."""
    git = shutil.which("git")
    beside = [p / "bin" / "sh.exe" for p in Path(git).resolve().parents] if git else []
    return next((str(p) for p in beside if p.is_file()), None) or shutil.which("sh")


class Service(BaseHTTPRequestHandler):
    """Stands in for TMDB, a debrid service and OpenSubtitles, and notes what it was sent."""

    def log_message(self, *args):
        pass

    def do_GET(self):
        self.answer(None)

    def do_POST(self):
        self.answer(self.rfile.read(int(self.headers.get("Content-Length", 0))))

    def answer(self, body):
        url = urlsplit(self.path)
        self.server.seen.append({"method": self.command, "path": url.path, "query": parse_qs(url.query), "headers": dict(self.headers), "body": body})
        code, reply, extra = 200, {"ok": True}, {}
        sent = self.headers.get("Authorization", "") + self.headers.get("Api-Key", "") + url.query
        if "refused" in sent:
            code, reply = 401, {}
        elif url.path.endswith("/login"):
            reply = {"token": "session", "base_url": "vip-api.opensubtitles.com", "user": {"allowed_downloads": 20}}
        elif url.path.endswith("/moved"):
            code, extra = 302, {"Location": "/tmdb/elsewhere"}
        data = json.dumps(reply).encode()
        self.send_response(code)
        for k, v in {"Content-Length": str(len(data)), "Content-Type": "application/json", **extra}.items():
            self.send_header(k, v)
        self.end_headers()
        self.wfile.write(data)


class AdminTest(unittest.TestCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.base = Path(tmp.name).resolve()
        (self.base / "media").mkdir()
        (self.base / "more").mkdir()
        (self.base / "media" / "Film (2010).mp4").write_bytes(b"x")
        (self.base / "more" / "Other.mkv").write_bytes(b"x")
        self.config = fs.configure(fs.parse_args(["--folder", str(self.base / "media"), "--config", str(self.base / "c.json"), "--name", "Test"]), {})
        self.config.port = 0
        self.service = self.run_server(ThreadingHTTPServer(("127.0.0.1", 0), Service))
        self.service.seen = []
        at = f"http://127.0.0.1:{self.service.server_port}/"
        self.config.services.bases = {k: at + k + "/" for k in den_admin.Services.BASES}
        self.device = self.config.devices.add("Phone", "Den")
        self.server = self.run_server(fs.Server(self.config, fs.Pairing("123456"), "127.0.0.1"))
        self.cookie = None

    def run_server(self, server):
        threading.Thread(target=server.serve_forever, kwargs={"poll_interval": 0.02}, daemon=True).start()
        self.addCleanup(server.server_close)
        self.addCleanup(server.shutdown)
        return server

    def ask(self, method, path, body=None, headers=None):
        c = http.client.HTTPConnection("127.0.0.1", self.server.server_port, timeout=5)
        c.request(method, path, body=body, headers=headers or {})
        r = c.getresponse()
        data = r.read()
        c.close()
        return r, data

    def admin(self, name, data=None, headers=None, method="POST"):
        h = {"Content-Type": "application/json", **({"Cookie": self.cookie} if self.cookie else {}), **(headers or {})}
        r, raw = self.ask(method, "/admin/api/" + name, json.dumps(data or {}) if method == "POST" else None, h)
        if r.getheader("Set-Cookie"):
            self.cookie = r.getheader("Set-Cookie").split(";")[0]
        return r.status, json.loads(raw)

    def state(self):
        return self.admin("state", method="GET")

    def sign_in(self):
        self.admin("login", {"user": "admin", "password": "admin"})
        self.assertEqual(self.admin("password", {"new": "long enough"})[0], 200)

    def picture(self, name, signed_in=True):
        return self.ask("GET", "/admin/api/provider-image?name=" + quote(name), None, {"Cookie": self.cookie} if signed_in else {})

    def via(self, path, method="GET", body=None, headers=None):
        return self.ask(method, "/via/" + path, body, {"Authorization": "Bearer " + self.device, **(headers or {})})

    # ---- Sign-in

    def test_real_password_hashing_is_slow(self):
        self.assertIn(f"ITERATIONS = {REAL_ITERATIONS:_}", Path(den_admin.__file__).read_text("utf-8"))

    def test_nothing_without_signing_in(self):
        self.assertEqual(self.state()[0], 401)
        for name in ("key-save", "folder-add", "settings", "source", "password", "device-remove", "match", "request-remove"):
            self.assertEqual(self.admin(name)[0], 401, name)
        self.assertEqual(self.admin("log", method="GET")[0], 401)
        self.assertEqual(self.admin("downloads", method="GET")[0], 401)
        # A paired device isn't an admin.
        self.assertEqual(self.admin("state", headers={"Authorization": "Bearer " + self.device, "Cookie": "den=" + self.device}, method="GET")[0], 401)

    def test_admin_admin_only_lets_you_choose_a_password(self):
        status, body = self.admin("login", {"user": "admin", "password": "admin"})
        self.assertEqual((status, body), (200, {"mustChange": True}))
        self.assertEqual(self.state(), (200, {"mustChange": True}))
        self.assertEqual(self.admin("key-save", {"service": "tmdb", "key": KEY})[0], 403)
        self.assertEqual(self.admin("password", {"new": "short"})[0], 400)
        first = self.cookie
        self.assertEqual(self.admin("password", {"new": "long enough"})[0], 200)
        self.assertEqual(self.state()[1]["name"], "Test")
        self.cookie = first
        self.assertEqual(self.state()[0], 401)
        self.assertEqual(self.admin("login", {"user": "admin", "password": "admin"})[0], 403)
        self.assertNotIn("long enough", self.config.path.read_text())

    def test_wrong_passwords_close_sign_in(self):
        for _ in range(5):
            self.assertEqual(self.admin("login", {"user": "admin", "password": "no"})[0], 403)
        self.assertEqual(self.admin("login", {"user": "admin", "password": "admin"})[0], 429)

    def test_changing_needs_the_current_password(self):
        self.sign_in()
        self.assertEqual(self.admin("password", {"current": "nope", "new": "another one"})[0], 403)
        self.assertEqual(self.admin("password", {"current": "long enough", "new": "another one"})[0], 200)

    def test_signing_out_and_resetting(self):
        self.sign_in()
        kept = self.cookie
        self.admin("logout")
        self.cookie = kept
        self.assertEqual(self.state()[0], 401)
        again = fs.configure(fs.parse_args(["--config", str(self.config.path), "--reset-password"]), {})
        self.assertTrue(again.account.must_change)
        self.assertEqual(len(again.devices.rows), 1)

    def test_other_pages_cannot_use_the_admin_session(self):
        self.sign_in()
        self.assertEqual(self.admin("rescan", headers={"Origin": "http://evil.example"})[0], 403)
        self.assertEqual(self.admin("rescan", headers={"Host": "evil.example"})[0], 403)
        self.assertEqual(self.admin("state", headers={"Host": "evil.example"}, method="GET")[0], 403)
        self.assertEqual(self.admin("rescan", headers={"Content-Type": "text/plain"})[0], 415)
        self.assertEqual(self.admin("rescan", headers={"Origin": f"http://127.0.0.1:{self.server.server_port}", "Host": f"127.0.0.1:{self.server.server_port}"})[0], 200)
        for ok in ("192.168.1.4:8642", "localhost", "my-mac.local:8642", "[fe80::1]:8642", "my-mac"):
            self.assertTrue(den_admin.local_host(ok), ok)
        for no in ("8.8.8.8", "evil.example", "", "local.evil.com"):
            self.assertFalse(den_admin.local_host(no), no)

    # ---- Devices

    def test_removing_a_device_stops_it(self):
        self.sign_in()
        self.config.devices.add("Tablet", "Den")
        row = next(d for d in self.state()[1]["devices"] if d["name"] == "Phone")
        self.assertNotIn("hash", row)
        self.admin("device-remove", {"id": row["id"]})
        self.assertEqual(self.ask("GET", "/api/library", headers={"Authorization": "Bearer " + self.device})[0].status, 401)
        self.assertEqual([d["name"] for d in self.state()[1]["devices"]], ["Tablet"])

    def test_devices_paired_before_this_version_stay(self):
        path = self.base / "old.json"
        path.write_text(json.dumps({"folders": [str(self.base / "media")], "name": "Old", "port": 8642, "id": "a", "token": "old-token"}))
        config = fs.configure(fs.parse_args(["--config", str(path)]), {})
        self.assertEqual(config.devices.find("old-token")["name"], "Paired earlier")
        self.assertNotIn("old-token", path.read_text())
        self.assertIsNotNone(fs.Config(path).devices.find("old-token"))

    def test_the_code_changes(self):
        p = fs.Pairing("123456")
        p.since -= p.PERIOD + 1
        new, left = p.current()
        self.assertNotEqual(new, "123456")
        self.assertTrue(0 < left <= p.PERIOD)
        self.assertTrue(p.check("123456"))
        p.since -= p.GRACE + 1
        self.assertFalse(p.check("123456"))

    # ---- Folders and titles

    def test_folders(self):
        self.sign_in()
        more = str(self.base / "more")
        self.assertEqual(self.admin("folder-add", {"path": more})[0], 200)
        self.assertEqual(self.admin("folder-add", {"path": more})[0], 400)
        self.assertEqual(self.admin("folder-add", {"path": str(self.base)})[0], 400)
        self.assertEqual(self.admin("folder-add", {"path": more + "/Other.mkv"})[0], 400)
        self.assertEqual([f["videos"] for f in self.state()[1]["folders"]], [1, 1])
        self.admin("folder-remove", {"path": more})
        self.assertEqual([i["path"] for i in self.state()[1]["items"]], ["Film (2010).mp4"])
        self.assertTrue((self.base / "more" / "Other.mkv").exists())
        self.assertEqual(self.admin("browse?path=" + str(self.base), method="GET")[1]["folders"], ["media", "more"])

    def test_the_folder_picker_reaches_every_drive_on_windows(self):
        self.sign_in()
        look = lambda path: self.admin("browse?path=" + quote(path), method="GET")[1]
        top = Path(self.base.anchor)
        with mock.patch.object(den_admin, "drives", lambda: []):
            self.assertIsNone(look(str(top))["parent"])
            self.assertIn("error", look(den_admin.DRIVES))  # Only a folder that isn't there.
        with mock.patch.object(den_admin, "drives", lambda: ["C:\\", "D:\\"]):
            self.assertEqual(look(str(self.base))["parent"], str(self.base.parent))
            self.assertEqual(look(look(str(top))["parent"]), {"path": "This computer", "parent": None, "folders": ["C:\\", "D:\\"], "drives": True})

    def test_a_chosen_title_reaches_the_apps(self):
        self.sign_in()
        film = self.state()[1]["items"][0]["id"]

        def match():
            return json.loads(self.ask("GET", "/api/library", headers={"Authorization": "Bearer " + self.device})[1])["items"][0].get("match")

        self.assertIsNone(match())
        self.assertEqual(self.admin("match", {"ids": [film], "imdb": "nope"})[0], 400)
        self.admin("match", {"ids": [film], "imdb": "tt0000001", "name": "Chosen", "year": 1999})
        self.assertEqual(match(), "tt0000001")
        item = self.state()[1]["items"][0]  # And the page's own list.
        self.assertEqual((item["match"], item["matchName"], item["matchYear"]), ("tt0000001", "Chosen", 1999))
        self.admin("match", {"ids": [film], "imdb": None})
        self.assertIsNone(match())

    def test_settings_reach_the_apps(self):
        self.sign_in()
        def only():
            return json.loads(self.ask("GET", "/api/settings", headers={"Authorization": "Bearer " + self.device})[1])["folderOnly"]

        self.assertTrue(only())
        self.config.services.keys["torbox"] = {"key": KEY}
        self.assertFalse(only())
        self.admin("source", {"source": "local"})
        self.assertTrue(only())
        self.admin("source", {"source": "torbox"})
        self.admin("settings", {"name": "Den"})
        body = json.loads(self.ask("GET", "/api/settings", headers={"Authorization": "Bearer " + self.device})[1])
        self.assertFalse(body["folderOnly"])
        self.assertEqual(self.ask("GET", "/api/settings")[0].status, 401)
        self.assertEqual(self.admin("settings", {"port": 80})[0], 400)
        self.assertEqual(json.loads(self.ask("GET", "/api/info")[1])["name"], "Den")

    # ---- Requests

    def test_requests_are_listed_once_and_cleared(self):
        self.sign_in()
        def ask(path, data, headers=None):
            r, raw = self.ask("POST", path, json.dumps(data), headers or {"Authorization": "Bearer " + self.device})
            return r.status, json.loads(raw)

        dune = {"id": "tt1160419", "kind": "movie", "name": "Dune\n", "year": 2021}
        self.assertEqual(ask("/api/requests", dune, {"X": "y"})[0], 401)
        self.assertEqual(ask("/api/requests", dune), (200, {"added": True}))
        self.assertEqual(ask("/api/requests", dune), (200, {"added": False}))
        other = {"Authorization": "Bearer " + self.config.devices.add("TV", "Den")}
        self.assertEqual(ask("/api/requests", dune, other), (200, {"added": False}))
        row = self.state()[1]["requests"][0]
        self.assertEqual((row["name"], row["year"], row["by"]), ("Dune", 2021, ["Phone", "TV"]))
        self.assertEqual(fs.Config(self.config.path).requests.list(), self.config.requests.list())
        for bad in ({}, {**dune, "id": "../x"}, {**dune, "kind": "song"}, {**dune, "name": " "}, {**dune, "id": ["tt1"]}):
            self.assertEqual(ask("/api/requests", bad)[0], 400, bad)
        self.assertEqual(ask("/api/requests", [1])[0], 400)
        ask("/api/requests", {**dune, "id": "tt2", "year": "2021"})
        self.assertEqual([r["id"] for r in self.state()[1]["requests"]], ["tt2", "tt1160419"])
        self.assertEqual(ask("/api/requests/ready", {"ids": ["tt1160419", 5]})[0], 200)
        self.admin("request-remove", {"ids": ["tt2"]})
        self.assertEqual([r["by"] for r in self.state()[1]["requests"]], [["TV"]])  # The TV hasn't seen it yet.
        self.admin("request-remove", {"ids": ["tt1160419"]})
        self.assertEqual(self.state()[1]["requests"], [])

    def test_a_show_is_asked_for_whole_or_in_part(self):
        self.sign_in()
        def ask(**more):
            r, raw = self.ask("POST", "/api/requests", json.dumps({"id": "tt0306414", "kind": "series", "name": "The Wire", "year": 2002, **more}), {"Authorization": "Bearer " + self.device})
            return r.status, json.loads(raw)
        for part in ({}, {"season": 4}, {"season": 4, "episode": 1}, {"season": 0}):
            self.assertEqual(ask(**part), (200, {"added": True}), part)
        self.assertEqual(ask(season=4), (200, {"added": False}))
        for bad in ({"episode": 1}, {"season": -1}, {"season": "4"}, {"season": True}, {"season": 4, "episode": 0}, {"kind": "movie", "season": 1}):
            self.assertEqual(ask(**bad)[0], 400, bad)
        rows = self.state()[1]["requests"][::-1]
        self.assertEqual([(r["id"], r.get("title"), r.get("season"), r.get("episode")) for r in rows],
                         [("tt0306414", None, None, None), ("tt0306414:4", "tt0306414", 4, None), ("tt0306414:4:1", "tt0306414", 4, 1), ("tt0306414:0", "tt0306414", 0, None)])
        self.assertEqual([den_admin.named(r) for r in rows], ["The Wire", "The Wire S04", "The Wire S04E01", "The Wire S00"])
        # One part of a show at a time: the next may be here once the first is.
        first = self.config.requests.take()[0]
        self.assertIsNone(self.config.requests.take()[0])
        self.config.requests.mark(first, "done")
        self.config.requests.over(first)
        self.assertEqual(self.config.requests.take()[0]["id"], "tt0306414:4")
        # An episode that is here isn't asked for; the rest of its show can be.
        file = self.base / "media/The Wire {imdb-tt0306414}/Season 04/The Wire S04E02.mkv"
        file.parent.mkdir(parents=True)
        file.write_bytes(b"video")
        self.server.library.scanned = None
        self.assertEqual(ask(season=4, episode=2), (200, {"added": False, "here": True}))
        self.assertEqual(ask(season=4, episode=3), (200, {"added": True}))

    def test_the_request_list_has_an_end(self):
        for n in range(den_admin.Requests.MOST):
            self.config.requests.rows.append({"id": f"tt{n}", "kind": "movie", "name": "x", "year": None, "who": [], "at": 0, "state": "waiting"})
        with self.assertRaises(den_admin.ServiceError):
            self.config.requests.add({"id": "new", "kind": "movie", "name": "x"}, {"id": "a", "name": "a"})

    # ---- Keys

    def test_a_key_is_checked_kept_and_never_shown(self):
        self.sign_in()
        status, body = self.admin("key-save", {"service": "tmdb", "key": "refused"})
        self.assertEqual(status, 400)
        self.assertIn("TMDB refused this key", body["error"])
        self.assertEqual(self.config.services.keys, {})
        self.assertEqual(self.admin("key-save", {"service": "tmdb", "key": KEY})[0], 200)
        self.assertNotIn(KEY, json.dumps(self.state()[1]))
        self.assertEqual(self.config.path.stat().st_mode & 0o777, OWN)
        self.assertEqual(fs.Config(self.config.path).services.keys["tmdb"]["key"], KEY)
        self.admin("key-remove", {"service": "tmdb"})
        self.assertNotIn(KEY, self.config.path.read_text())

    def test_requests_show_how_the_script_went(self):
        self.sign_in()
        self.config.requests.add({"id": "tt1", "kind": "movie", "name": "Film"}, {"id": "Phone", "name": "Phone"})
        self.assertEqual([self.state()[1][k] for k in ("worker", "finds")], [True, True])  # Den's own, until another is chosen.
        self.config.on_request = ""
        self.assertFalse(self.state()[1]["worker"])
        self.config.on_request = "/made/up"
        self.assertFalse(self.state()[1]["finds"])
        self.config.requests.mark(self.config.requests.take()[0], "failed", tries=3, note="No such title")
        state = self.state()[1]
        self.assertEqual((state["worker"], state["requests"][0]["state"], state["requests"][0]["note"]), (True, "failed", "No such title"))
        self.assertNotIn("/made/up", json.dumps(state))
        self.assertEqual(self.admin("request-retry", {"id": "tt1"})[0], 200)
        self.assertEqual(self.state()[1]["requests"][0]["state"], "waiting")
        self.admin("settings", {"onRequest": "/bin/ls", "on_request": "/bin/ls"})
        self.assertEqual(self.config.on_request, "/made/up")

    def test_each_one_who_asked_is_tracked_apart(self):
        self.sign_in()
        other = self.config.devices.add("Phone", "Den")  # The same name on another device.
        def call(token, path, body=None):
            head = {"Authorization": "Bearer " + token, "Content-Type": "application/json"}
            return json.loads(self.ask("POST" if body else "GET", path, body and json.dumps(body), head)[1])
        film = {"id": "tt1", "kind": "movie", "name": "Film"}
        self.assertTrue(call(self.device, "/api/requests", film)["added"])
        mine = lambda token: [q["mine"] for q in call(token, "/api/requests")["requests"]]
        self.assertEqual((mine(self.device), mine(other)), ([True], [False]))
        # Someone else's request isn't theirs to clear.
        call(other, "/api/requests/ready", {"ids": ["tt1"]})
        self.assertEqual(mine(self.device), [True])
        self.assertFalse(call(other, "/api/requests", film)["added"])
        call(other, "/api/requests", {**film, "profile": "Kamal"})
        self.assertEqual(self.state()[1]["requests"][0]["by"], ["Phone", "Phone", "Kamal on Phone"])
        self.assertEqual(fs.Config(self.config.path).requests.shown()[0]["by"], ["Phone", "Phone", "Kamal on Phone"])
        # One has seen it arrive: the others still have it, and nothing runs for it again.
        call(self.device, "/api/requests/ready", {"ids": ["tt1"]})
        self.assertEqual((mine(self.device), mine(other)), ([False], [True]))
        self.assertIsNone(self.config.requests.take()[0])
        call(other, "/api/requests/ready", {"ids": ["tt1"]})
        call(other, "/api/requests/ready", {"ids": ["tt1"], "profile": "Kamal"})
        self.assertEqual(call(other, "/api/requests")["requests"], [])

    def test_accounts_and_their_switches(self):
        self.sign_in()
        other = self.config.devices.add("Tablet", "Den")
        def call(token, path, body=None):
            r, raw = self.ask("POST" if body else "GET", path, body and json.dumps(body), {"Authorization": "Bearer " + token})
            return r.status, json.loads(raw)
        me, sam = {"id": "main", "name": "Me", "avatar": "Bear", "theme": "Ink"}, {"id": "s1", "name": "Sam"}
        on = {"history": True, "share": True, "searches": True, "private": False}
        self.assertEqual(call(self.device, "/api/profiles", {"profiles": [me, sam]}), (200, {"accounts": {"main": on, "s1": on}, "ids": {"main": "main", "s1": "s1"}}))
        self.assertEqual(call(other, "/api/profiles", {"profiles": [me, {"id": "t9", "name": "sam"}]})[1]["ids"], {"main": "main", "t9": "s1"})
        self.assertEqual(call(other, "/api/profiles", {"profiles": [{"id": "../x", "name": "No"}]})[0], 400)
        self.assertEqual([(a["name"], a["guest"]) for a in self.state()[1]["accounts"]], [("Guest", True), ("Sam", False)])
        key = next(a["key"] for a in self.state()[1]["accounts"] if a["name"] == "Sam")
        self.assertEqual(self.admin("account", {"key": key, "history": "no"})[0], 400)
        self.assertEqual(self.admin("account", {"key": key, "history": False, "share": False})[0], 200)
        self.assertEqual(call(self.device, "/api/profiles", {"profiles": [me, {**sam, "name": "Samu"}]})[1]["accounts"]["s1"], {**on, "history": False, "share": False})
        # Nobody is marked as an adult at first. The mark stays when a profile is changed, and the apps aren't told.
        adults = lambda: [a["name"] for a in self.state()[1]["accounts"] if a["adult"]]
        self.assertEqual(adults(), [])
        self.assertEqual(self.admin("account", {"key": key, "adult": "yes"})[0], 400)
        self.assertEqual(self.admin("account", {"key": key, "adult": True})[0], 200)
        told = call(self.device, "/api/profile", {**sam, "name": "Samuel", "adult": False})[1]["accounts"]["s1"]
        self.assertEqual((adults(), "adult" in told), (["Samuel"], False))
        # What Sam asked for is on Sam's list only, until someone else asks for it too.
        film = {"id": "tt0000001", "kind": "movie", "name": "New", "account": "s1"}
        self.assertTrue(call(self.device, "/api/requests", film)[1]["added"])
        (self.base / "media" / "New {imdb-tt0000001}").mkdir()
        (self.base / "media" / "New {imdb-tt0000001}" / "New.mp4").write_bytes(b"x")
        self.server.share(self.config.folders)
        seen = lambda token, who="": len(call(token, "/api/library" + (f"?profile={who}" if who else ""))[1]["items"])
        self.assertEqual((seen(self.device, "s1"), seen(self.device, "main"), seen(self.device), seen(other, "s1"), seen(other, "main")), (2, 1, 1, 2, 1))
        self.assertEqual(len(self.state()[1]["items"]), 2)
        self.assertEqual(fs.Config(self.config.path).accounts.data(), self.config.accounts.data())
        self.admin("account", {"key": key, "share": True})
        self.assertEqual(seen(other, "main"), 2)
        self.admin("account", {"key": key, "share": False})
        self.assertEqual(call(other, "/api/requests", {**film, "account": "main"})[1], {"added": False, "here": True})
        self.assertEqual((seen(other, "main"), seen(self.device, "main")), (2, 2))
        # The profiles stay when a device is removed. The owner can remove any but the Guest.
        self.admin("device-remove", {"id": self.config.devices.rows[0]["id"]})
        self.assertEqual([a["name"] for a in self.state()[1]["accounts"]], ["Guest", "Samuel"])
        self.assertEqual(self.admin("account-remove", {"key": "main"})[0], 400)
        self.assertEqual(self.admin("account-remove", {"key": key})[0], 200)
        self.assertEqual([a["name"] for a in self.state()[1]["accounts"]], ["Guest"])

    def test_a_private_account_keeps_its_downloads_hidden_until_its_password(self):
        self.sign_in()
        other = self.config.devices.add("Tablet", "Den")
        def call(path, body=None, token="", device=None):
            headers = {"Authorization": "Bearer " + (device or self.device), "X-Den-Open": token}
            r, raw = self.ask("POST" if body else "GET", path, body and json.dumps(body), headers)
            return r.status, json.loads(raw)
        def film(n):
            folder = self.base / "media" / f"New {n} {{imdb-tt000000{n}}}"
            folder.mkdir()
            (folder / "New.mp4").write_bytes(b"x")
            self.server.share(self.config.folders)
        seen = lambda who, token="", device=None: len(call("/api/library?profile=" + who, token=token, device=device)[1]["items"])
        ask = lambda n, who, name="", token="": call("/api/requests", {"id": f"tt000000{n}", "kind": "movie", "name": "New", "profile": name, "account": who}, token)[1]
        # Asked for before the server knew of accounts, and again since.
        self.config.requests.add({"id": "tt0000003", "kind": "movie", "name": "New"}, self.config.devices.list()[0] | {"id": self.config.devices.rows[0]["id"]})
        call("/api/profiles", {"profiles": [{"id": "main", "name": "Me"}, {"id": "s1", "name": "Sam"}]})
        me, sam = [a["key"] for a in self.state()[1]["accounts"]]
        ask(3, "main")
        self.assertTrue(ask(1, "main")["added"])
        film(1), film(3)
        self.assertEqual((seen("main"), seen("s1")), (3, 3))  # Shared, as it isn't private yet.
        self.assertEqual(call("/api/private/open", {"profile": "main", "password": "admin"})[0], 403)
        self.assertEqual(self.admin("private", {"key": me, "password": "short"})[0], 400)
        self.assertEqual(self.admin("private", {"key": "x/y", "password": "long enough"})[0], 400)
        self.assertEqual(self.admin("private", {"key": me, "password": "open sesame"})[0], 200)
        self.assertNotIn("hash", json.dumps(self.state()[1]["accounts"]))
        self.assertTrue(call("/api/profiles", {"profiles": [{"id": "main", "name": "Me"}, {"id": "s1", "name": "Sam"}]})[1]["accounts"]["main"]["private"])
        self.assertEqual((seen("main"), seen("s1"), seen("main", device=other), seen("")), (1, 1, 1, 1))
        self.assertEqual(call("/api/profile/remove", {"id": "main"})[0], 400)
        # Its own password, in its own profile only.
        self.assertEqual(call("/api/private/open", {"profile": "main", "password": "wrong"})[0], 403)
        self.assertEqual(call("/api/private/open", {"profile": "s1", "password": "open sesame"})[0], 403)
        token = call("/api/private/open", {"profile": "main", "password": "open sesame"})[1]["token"]
        self.assertEqual((seen("main", token), seen("s1", token), seen("main", "made up")), (3, 1, 1))
        self.assertEqual(seen("main", token, device=other), 3)  # The same profile on another device.
        self.assertEqual(call("/api/library?profile=main", token=token)[1]["open"], True)
        self.assertEqual(call("/api/library?profile=main")[1]["open"], False)
        # Neither the closed account nor anyone else learns what it has or waits for.
        self.assertEqual(ask(1, "main"), {"added": True})
        self.assertEqual(ask(1, "main", token=token), {"added": False})
        self.assertTrue(ask(2, "main")["added"])
        self.assertEqual([q["id"] for q in call("/api/requests", device=other)[1]["requests"]], [""] * 3)
        self.assertEqual(ask(2, "s1", "Sam"), {"added": True})
        film(2)
        self.assertEqual((seen("s1"), seen("main")), (2, 2))  # Sam shares it.
        # The owner can keep a title for it, share it with everyone, and take that back.
        titles = lambda: {t["id"]: (t["by"], t["shared"]) for t in self.state()[1]["titles"]}
        self.assertEqual((titles()["tt0000001"], titles()["tt0000002"]), (([me], False), ([me], True)))  # Sam has the second one too.
        self.assertEqual(self.admin("private-title", {"id": "tt0000001", "key": me, "share": True})[0], 200)
        self.assertEqual((seen("s1"), seen("main"), titles()["tt0000001"]), (3, 3, ([me], True)))
        self.assertEqual(self.admin("private-title", {"id": "tt0000001", "key": me, "share": False})[0], 200)
        self.assertEqual((seen("s1"), seen("main")), (2, 2))
        self.assertEqual(self.admin("private-title", {"id": "tt0000001", "key": me})[0], 400)
        self.assertEqual(self.admin("private-title", {"id": "tt0000002", "key": me, "share": False})[0], 200)
        self.assertEqual((seen("s1"), seen("main", token)), (1, 4))
        self.assertEqual(titles()["tt0000002"], ([me], False))
        self.assertEqual(self.admin("private-title", {"id": "tt0000002", "key": sam, "share": False})[0], 400)
        self.assertEqual(self.admin("private-title", {"id": "tt0000002", "key": me, "share": True})[0], 200)
        self.assertEqual(seen("s1"), 2)
        self.assertEqual(fs.Config(self.config.path).accounts.data(), self.config.accounts.data())
        call("/api/private/close", {"profile": "main", "token": token})
        self.assertEqual(seen("main", token), 2)
        # Another password closes what the last one opened.
        token = call("/api/private/open", {"profile": "main", "password": "open sesame"})[1]["token"]
        self.admin("private", {"key": me, "password": "another one"})
        self.assertEqual(seen("main", token), 2)
        for _ in range(5):
            call("/api/private/open", {"profile": "main", "password": "wrong"})
        self.assertEqual(call("/api/private/open", {"profile": "main", "password": "another one"})[0], 429)
        self.admin("private", {"key": me, "password": None})
        self.assertEqual(seen("", device=other), 4)
        # Only the owner may remove a private profile, and that shows nothing it had.
        self.admin("private", {"key": sam, "password": "open sesame"})
        ask(4, "s1", "Sam"), film(4)
        self.assertEqual((seen("main"), call("/api/profile/remove", {"id": "s1"})[0]), (4, 400))
        self.assertEqual(self.admin("account-remove", {"key": sam})[0], 200)
        self.assertEqual(seen("main"), 4)
        gone = self.state()[1]["accounts"][-1]
        self.assertEqual((gone["key"], gone["gone"]), (sam, True))
        self.assertEqual(call("/api/profile", {"id": "s1", "name": "Not Sam"})[0], 400)

    def test_the_owner_chooses_who_sees_a_title(self):
        self.sign_in()
        def call(path, body=None):
            r, raw = self.ask("POST" if body else "GET", path, body and json.dumps(body), {"Authorization": "Bearer " + self.device})
            return r.status, json.loads(raw)
        call("/api/profiles", {"profiles": [{"id": "main", "name": "Me"}, {"id": "b", "name": "Brion"}, {"id": "s", "name": "Sam"}]})
        ask = lambda who, **more: call("/api/requests", {"id": "tt0000001", "kind": "movie", "name": "New", "account": who, **more})[1]
        ask("b")
        for path in ("New {imdb-tt0000001}/New.mp4", "Plain/Season 1/Plain S01E01.mp4", "Plain/Season 1/Plain S01E02.mp4", "Loose.mp4"):
            (self.base / "media" / path).parent.mkdir(parents=True, exist_ok=True)
            (self.base / "media" / path).write_bytes(b"x")
        self.server.share(self.config.folders)
        ids = lambda word: [i["id"] for i in self.state()[1]["items"] if word in i["path"]]
        sees = lambda who, word="New": sum(word in i["path"] for i in call("/api/library?profile=" + who)[1]["items"])
        row = lambda: next(t for t in self.state()[1]["titles"] if t["id"] == "tt0000001")
        self.assertEqual((sees("b"), sees("s"), row()["asked"], row()["access"]), (1, 1, ["b"], None))
        # Taken from the one who asked and given to others, though he shares what he asks for.
        self.assertEqual(self.admin("access", {"ids": ids("New"), "who": ["s", "main"]})[0], 200)
        self.assertEqual((sees("b"), sees("s"), sees("main"), sees("")), (0, 1, 1, 0))
        self.assertEqual((row()["asked"], row()["access"], row()["shared"]), (["b"], ["s", "main"], False))
        # Asking again gives nothing back, and doesn't say that it is here.
        self.assertEqual((ask("b"), sees("b")), ({"added": True}, 0))
        self.assertEqual(fs.Config(self.config.path).accounts.data(), self.config.accounts.data())
        # Another match keeps the choice.
        self.admin("match", {"ids": ids("New"), "imdb": "tt0000009", "name": "Other"})
        self.assertEqual((sees("b"), sees("s")), (0, 1))
        self.admin("match", {"ids": ids("New"), "imdb": None})
        # What only he could see is made everyone's, and stays so when another account stops being private.
        self.admin("account", {"key": "b", "share": False})
        self.admin("access", {"ids": ids("New"), "who": ["b"]})
        self.assertEqual((sees("b"), sees("s")), (1, 0))
        self.assertEqual(self.admin("access", {"ids": ids("New"), "who": None})[0], 200)
        self.assertEqual((sees("b"), sees("s"), row()["access"]), (1, 1, None))
        self.admin("private", {"key": "s", "password": "open sesame"})
        self.admin("private", {"key": "s", "password": None})
        self.assertEqual(sees("main"), 1)
        # A private account that was chosen still needs its password.
        self.admin("private", {"key": "s", "password": "open sesame"})
        self.admin("access", {"ids": ids("New"), "who": ["s"]})
        self.assertEqual((sees("s"), sees("b")), (0, 0))
        # Removing the only one who had it shows it to nobody else.
        self.admin("account-remove", {"key": "s"})
        self.assertEqual((sees("main"), self.state()[1]["accounts"][-1]["gone"]), (0, True))
        self.admin("private", {"key": "s", "password": None})
        self.assertEqual(sees("main"), 1)
        # Without a catalog ID: a show by its folder, so new episodes too, and a loose file by itself.
        self.admin("access", {"ids": ids("Plain"), "who": ["b"]})
        self.admin("access", {"ids": ids("Loose"), "who": ["b"]})
        (self.base / "media" / "Plain" / "Season 2").mkdir()
        (self.base / "media" / "Plain" / "Season 2" / "Plain S02E01.mp4").write_bytes(b"x")
        self.server.share(self.config.folders)
        self.assertEqual((sees("b", "Plain"), sees("main", "Plain"), sees("b", "Loose"), sees("main", "Loose")), (3, 0, 1, 0))
        self.assertGreater(len(call("/api/library?profile=main")[1]["items"]), 0)
        self.admin("access", {"ids": ids("Plain"), "who": None})
        self.assertEqual(sees("main", "Plain"), 3)
        for bad in ({"ids": ids("New")}, {"ids": ids("New"), "who": []}, {"ids": ids("New"), "who": ["nobody"]}, {"ids": ids("New"), "who": "b"}, {"ids": ["x"], "who": None}, {"who": None}):
            self.assertEqual(self.admin("access", bad)[0], 400)

    def test_a_private_title_stays_private_when_the_other_who_asked_was_removed(self):
        accounts = den_admin.Accounts({"list": [{"id": i, "name": i} for i in ("old", "mac", "tab")],
                                       "asked": {"tt0000001": ["old", "mac"], "tt0000002": ["old"], "tt0000003": ["", "mac"]}}, lambda: None)
        accounts.private["mac"] = den_admin.Account({}, lambda: None)
        hidden = lambda n: accounts.hidden({"path": f"New {{imdb-tt000000{n}}}/New.mp4"}, "tab")
        self.assertFalse(hidden(1))
        accounts.remove("old")
        self.assertEqual([hidden(n) for n in (1, 2, 3)], [True, False, False])  # The third was asked for on a phone or TV too.
        accounts.give("tt0000001", "mac", True)
        self.assertFalse(hidden(1))
        accounts.asks("tt0000001", "mac", True)  # Fetched again, so it is private again.
        self.assertTrue(hidden(1))

    def locked(self):
        lock = den_admin.Account({}, lambda: None)
        lock.change("open sesame")
        return lock.data()

    def test_the_super_admin_of_before_is_private(self):
        accounts = den_admin.Accounts({"list": [{"device": "d", "id": "main", "name": "Me"}], "super": "d/main", "password": self.locked()}, lambda: None)
        mine = accounts.viewer({"id": "d"}, "main")
        self.assertNotEqual(mine, "main")
        self.assertTrue(accounts.private[mine].check("admin", "open sesame"))

    def test_profiles_of_each_device_become_one_list(self):
        row = lambda device, id, name, **more: {"device": device, "id": id, "name": name, "avatar": "Cat", "theme": "Dusk", **more}
        raw = {"list": [row("mac", "main", "Me", history=False), row("mac", "s1", "Sam"), row("tab", "main", "Me"), row("tab", "x", "Sam"), row("tab", "y", "Ana"),
                        row("pad", "main", "Kim"), row("pad", "k", "Me"), row("pc", "main", "Me", share=False), row("pc", "s2", "Sam", share=False)],
               "private": {"tab/main": self.locked(), "tab/x": self.locked(), "gone/z": self.locked()},
               "asked": {"tt0000001": ["mac/main", "pc/main"], "tt0000002": ["tab/main"], "tt0000003": ["mac/s1"], "tt0000004": ["tab/x"], "tt0000005": ["pc/s2"], "tt0000006": ["gone/z"]}}
        accounts = den_admin.Accounts(raw, lambda: None)
        ids = lambda device, *theirs: [accounts.viewer({"id": device}, t) for t in theirs]
        names = {p["id"]: p["name"] for p in accounts.everyone()["profiles"]}
        # The first one of each is the Guest, unless it was private or somebody's. Same names are the same person.
        self.assertEqual(ids("mac", "main", "s1") + ids("pc", "main", "s2"), ["main", "s1", "main", "s1"])
        me, sam, ana = ids("tab", "main", "x", "y")
        self.assertEqual((names[me], sam, ana), ("Me", "s1", "y"))
        self.assertNotEqual(me, "main")
        kim, other = ids("pad", "main", "k")
        self.assertEqual((names["main"], names[kim]), ("Guest", "Kim"))
        self.assertEqual(sorted(names.values()), ["Ana", "Guest", "Kim", "Me", "Sam"])
        self.assertEqual(set(accounts.private), {me, sam, "gone/z"})
        self.assertEqual(accounts.rules("main"), {"history": False, "share": False, "searches": True, "private": False})
        # Nothing that was hidden shows, and nothing that everyone had is hidden.
        hidden = lambda n, who: accounts.hidden({"path": f"New {{imdb-tt000000{n}}}/New.mp4"}, who)
        self.assertEqual([hidden(n, "y") for n in range(1, 7)], [False, True, False, True, True, True])
        self.assertEqual(hidden(2, "main"), True)
        # It is the same when it is read again.
        again = den_admin.Accounts(json.loads(json.dumps(accounts.data())), lambda: None)
        self.assertEqual(again.data(), accounts.data())
        # Once a device has moved over, "main" is the Guest there too. What it sent before still finds its place.
        accounts.moved({"id": "tab"})
        self.assertEqual(ids("tab", "main"), ["main"])
        self.assertEqual(accounts.join({"profiles": [{"id": "main", "name": "Me"}]}, {"id": "tab"})["ids"], {"main": me})
        # A device nobody knows: what was private there doesn't become the Guest's.
        new = accounts.join({"profiles": [{"id": "main", "name": "Guest", "private": True}, {"id": "q", "name": "Ana"}, {"id": "r", "name": "Ana"}]}, {"id": "new"})["ids"]
        self.assertEqual((new["main"] == "main", new["q"], new["r"]), (False, "y", "r"))

    def test_settings_are_put_aside_before_profiles_are_shared(self):
        path = self.base / "older" / "config.json"
        path.parent.mkdir()
        old = json.dumps({"accounts": {"list": [{"device": "mac", "id": "main", "name": "Me"}], "private": {"mac/main": self.locked()}}})
        path.write_text(old)
        first = fs.Config(path)
        self.assertEqual((path.parent / "config.before-shared-profiles.json").read_text(), old)
        self.assertEqual(fs.Config(path).accounts.data(), first.accounts.data())  # The new IDs were saved.

    def test_what_a_profile_keeps_is_the_same_on_every_device(self):
        self.sign_in()
        other = self.config.devices.add("Tablet", "Den")
        def sync(cursor="", records=(), who="main", token="", device=None):
            r, raw = self.ask("POST", "/api/sync", json.dumps({"profile": who, "cursor": cursor, "records": list(records)}), {"Authorization": "Bearer " + (device or self.device), "X-Den-Open": token})
            body = json.loads(raw)
            return body["cursor"], {k["key"]: k["value"] for k in body["records"]}, body
        film = {"title": {"id": "tt1", "kind": "movie", "name": "Film"}}
        self.assertEqual(self.ask("POST", "/api/sync", "{}")[0].status, 401)
        phone, new, _ = sync(records=[{"key": "list:tt1", "at": 5, "value": film}, {"key": "place:tt1", "at": 5, "value": {"ms": 9}}, {"key": "junk:1", "at": 5, "value": {}},
                                      {"key": "list:tt2", "at": "5", "value": film}, {"key": "list:tt3", "at": 5, "value": {"x": "y" * 5000}}])
        self.assertEqual(new, {})  # It isn't told what it just said.
        tablet, new, body = sync(device=other)
        self.assertEqual(new, {"list:tt1": film, "place:tt1": {"ms": 9}})
        self.assertEqual([p["name"] for p in body["profiles"]], ["Guest"])
        self.assertEqual(sync(tablet, device=other)[1], {})
        # The latest wins, whoever sends it when. One taken away stays away.
        tablet, new, _ = sync(tablet, [{"key": "list:tt1", "at": 7, "value": None}, {"key": "place:tt1", "at": 4, "value": {"ms": 1}}], device=other)
        self.assertEqual(new, {"place:tt1": {"ms": 9}})
        phone, new, _ = sync(phone, [{"key": "list:tt1", "at": 6, "value": {"title": {"id": "tt1", "name": "Older"}}}])
        self.assertEqual(new, {"list:tt1": None})
        self.assertEqual(sync(phone)[1], {})
        # A clock that is ahead doesn't win for ever.
        sync(records=[{"key": "place:tt9", "at": 9 * 10 ** 15, "value": {"ms": 1}}])
        self.assertLess(self.config.kept.open["main"]["records"]["place:tt9"]["at"], 9 * 10 ** 15)
        # It is kept when the server ends, for this user only.
        path = self.config.path.parent / "profiles" / "main.json"
        self.assertEqual(path.stat().st_mode & 0o777, OWN)
        self.config.kept.open.clear()
        self.assertEqual(sync(phone)[1], {"place:tt9": {"ms": 1}})
        # The owner's switches hold on every device, and what was kept comes back.
        self.admin("account", {"key": "main", "history": False})
        phone, new, _ = sync(phone)
        self.assertEqual(new, {"list:tt1": None})
        self.admin("account", {"key": "main", "history": True})
        self.assertEqual(set(sync(phone)[1]), {"list:tt1", "place:tt1", "place:tt9"})
        self.assertEqual(sync(who="nobody")[:2], ("", {}))
        self.assertEqual(sync(who="../config")[:2], ("", {}))

    def test_a_locked_private_profile_gives_its_watchlist_only(self):
        self.sign_in()
        def call(path, body, token=""):
            return json.loads(self.ask("POST", path, json.dumps(body), {"Authorization": "Bearer " + self.device, "X-Den-Open": token})[1])
        call("/api/profile", {"id": "s1", "name": "Sam", "avatar": "Fox", "theme": "Pine"})
        self.admin("private", {"key": "s1", "password": "open sesame"})
        title = lambda n, **more: {"title": {"id": f"tt{n}", "kind": "movie", "name": "Film", **more}}
        everything = {"list:tt1": title(1), "list:tt2": title(2, tmdb=4), "list:tt3": title(3, adult=True), "place:tt1": {"ms": 1}, "seen:tt1": title(1),
                      "hidden:tt1": {}, "searches": {"list": ["heat"]}, "asked:tt4": title(4), "news:tt5": title(5)}
        sync = lambda cursor="", token="", records=(): call("/api/sync", {"profile": "s1", "cursor": cursor, "records": list(records)}, token)
        first = sync(records=[{"key": k, "at": 1, "value": v} for k, v in everything.items()])  # What is watched while it is locked is kept.
        given = lambda answer: {r["key"] for r in answer["records"]}
        self.assertEqual(given(sync()), {"list:tt1"})
        self.assertEqual(given(sync(token="made up")), {"list:tt1"})
        token = call("/api/private/open", {"profile": "s1", "password": "open sesame"})["token"]
        opened = sync(first["cursor"], token)
        self.assertEqual(given(opened), set(everything))
        self.assertEqual(given(sync(opened["cursor"], token)), set())
        self.assertEqual(given(sync(opened["cursor"])), {"list:tt1"})
        # A newer one that it may not see isn't given either.
        self.assertEqual(given(sync(first["cursor"], records=[{"key": "place:tt1", "at": 1, "value": {"ms": 7}}])), set())
        self.admin("account-remove", {"key": "s1"})
        self.assertFalse((self.config.path.parent / "profiles" / "s1.json").exists())

    def test_what_a_profile_asked_for_is_its_own_on_every_device(self):
        requests = den_admin.Requests([], lambda: None)
        phone, tablet = ({"id": n, "name": n} for n in ("Phone", "Tablet"))
        requests.add({"id": "tt1", "kind": "movie", "name": "Film", "profile": "Sam"}, phone, "s1")
        self.assertFalse(requests.add({"id": "tt1", "kind": "movie", "name": "Film", "profile": "Samuel"}, tablet, "s1"))
        self.assertEqual([requests.queue(tablet, who)[0]["mine"] for who in ("", "main", "s1")], [False, False, True])
        requests.arrived({"ids": ["tt1"], "profile": "Samuel"}, tablet, "s1")
        self.assertEqual(requests.list(), [])

    def test_requests_kept_by_name_still_belong_to_that_device(self):
        requests = den_admin.Requests([{"id": "tt1", "kind": "movie", "name": "Film", "year": None, "by": ["Phone"], "at": 1}], lambda: None)
        phone = {"id": "abc", "name": "Phone"}
        self.assertTrue(requests.queue(phone)[0]["mine"])
        requests.arrived({"ids": ["tt1"]}, phone)
        self.assertEqual(requests.list(), [])

    def test_a_paired_device_can_follow_the_queue(self):
        self.config.requests.add({"id": "tt1", "kind": "movie", "name": "Film"}, {"id": "Phone", "name": "Phone"})
        self.config.requests.mark(self.config.requests.take()[0], "failed", note="/private/path is missing")
        self.assertEqual(self.ask("GET", "/api/requests")[0].status, 401)
        r, data = self.ask("GET", "/api/requests", headers={"Authorization": "Bearer " + self.device})
        self.assertEqual((r.status, json.loads(data)), (200, {"worker": True, "requests": [{"id": "", "state": "failed", "progress": None, "mine": False}]}))

    def told(self):
        body = json.loads(self.ask("GET", "/api/settings", headers={"Authorization": "Bearer " + self.device})[1])
        return body["keys"]["debrid"], body["folderOnly"]

    def test_switching_where_to_play_from(self):
        self.sign_in()
        self.assertEqual((self.state()[1]["source"], self.told()), ("local", (None, True)))
        self.assertEqual(self.admin("source", {"source": "torbox"})[0], 400)  # No key yet.
        self.assertEqual(self.admin("source", {"source": "elsewhere"})[0], 400)
        self.assertEqual(self.admin("source", {"source": ["torbox"]})[0], 400)
        self.admin("key-save", {"service": "torbox", "key": KEY, "use": True})
        self.assertEqual(self.told(), ("torbox", False))
        # Another account's key is kept beside it and changes nothing until it is chosen.
        self.admin("key-save", {"service": "real_debrid", "key": KEY})
        self.assertEqual(self.told(), ("torbox", False))
        self.assertEqual(self.via("real_debrid/user")[0].status, 409)
        self.admin("source", {"source": "real_debrid"})
        self.assertEqual(self.told(), ("real_debrid", False))
        self.assertEqual((self.via("real_debrid/user")[0].status, self.via("torbox/user/me")[0].status), (200, 409))
        # Back to the folder: the keys stay, and no app can use them.
        self.admin("source", {"source": "local"})
        self.assertEqual(self.told(), (None, True))
        self.assertEqual(self.via("torbox/user/me")[0].status, 409)
        self.assertEqual(sorted(self.state()[1]["keys"]), ["real_debrid", "torbox"])
        self.assertEqual(fs.Config(self.config.path).services.playing_from(), "local")
        # Removing the key in use goes back to the folder.
        self.admin("source", {"source": "torbox"})
        self.admin("key-remove", {"service": "torbox"})
        self.assertEqual(self.told(), (None, True))

    def test_older_settings_keep_their_meaning(self):
        for saved, wanted in (({}, "torbox"), ({"folderOnly": True}, "local"), ({"folderOnly": False}, "torbox"), ({"source": "nowhere"}, "torbox")):
            self.config.path.write_text(json.dumps({"keys": {"torbox": {"key": KEY}}, **saved}))
            self.assertEqual(fs.Config(self.config.path).services.playing_from(), wanted, saved)

    def test_apps_ask_through_the_server(self):
        self.assertEqual(self.via("tmdb/movie/popular")[0].status, 409)
        self.config.services.keys["tmdb"] = {"key": KEY}
        r, data = self.via("tmdb/movie/popular?page=2&api_key=theirs")
        self.assertEqual((r.status, json.loads(data)), (200, {"ok": True}))
        seen = self.service.seen[-1]
        self.assertEqual((seen["path"], seen["query"]), ("/tmdb/movie/popular", {"page": ["2"]}))
        self.assertEqual(seen["headers"]["Authorization"], "Bearer " + KEY)
        self.assertNotIn(self.device, json.dumps(seen["headers"]))
        self.assertEqual(self.ask("GET", "/via/tmdb/movie/popular")[0].status, 401)

    def test_adult_titles_need_an_open_private_account_marked_as_an_adults(self):
        self.sign_in()
        self.config.services.keys["tmdb"] = {"key": KEY}
        def post(path, body, device=self.device):
            return json.loads(self.ask("POST", path, json.dumps(body), {"Authorization": "Bearer " + device})[1])
        def asked(token=None, path="search/movie", query="query=x&include_adult=true", device=None):
            headers = {**({"X-Den-Open": token} if token else {}), **({"Authorization": "Bearer " + device} if device else {})}
            self.assertEqual(self.via(f"tmdb/{path}?{query}", headers=headers)[0].status, 200)
            return self.service.seen[-1]["query"].get("include_adult")
        post("/api/profiles", {"profiles": [{"id": "main", "name": "Me"}, {"id": "s1", "name": "Sam"}]})
        key = {a["name"]: a["key"] for a in self.state()[1]["accounts"]}
        for name in key:
            self.admin("private", {"key": key[name], "password": "open sesame"})
        mine, sams = (post("/api/private/open", {"profile": p, "password": "open sesame"})["token"] for p in ("main", "s1"))
        self.assertEqual(asked(mine), ["false"])  # Open, but not marked. What the app sends doesn't count.
        self.admin("account", {"key": key["Guest"], "adult": True})
        self.assertEqual((asked(mine), asked(mine, "discover/tv", "page=2&INCLUDE_ADULT=false")), (["true"], ["true"]))
        self.assertEqual(asked(mine, "movie/popular"), None)  # TMDB has no such choice there.
        self.assertEqual((asked(), asked("wrong"), asked(sams)), (["false"],) * 3)
        # Only the open account's app is told, and only while there is a TMDB key to ask with.
        def told(token):
            return json.loads(self.ask("GET", "/api/settings", None, {"Authorization": "Bearer " + self.device, "X-Den-Open": token})[1]).get("adult")
        self.assertEqual((told(mine), told(sams), told("")), (True, None, None))
        kept = self.config.services.keys.pop("tmdb")
        self.assertIsNone(told(mine))
        self.config.services.keys["tmdb"] = kept
        self.assertEqual(asked(mine, device=self.config.devices.add("Tablet", "Den")), ["true"])  # The same account on another device.
        post("/api/private/close", {"profile": "main", "token": mine})
        self.assertEqual(asked(mine), ["false"])
        # An account that isn't private has nothing to open.
        self.admin("private", {"key": key["Guest"], "password": None})
        self.assertEqual(asked(mine), ["false"])

    def test_short_tmdb_keys_go_in_the_query(self):
        self.config.services.keys["tmdb"] = {"key": "0123456789abcdef" * 2}
        self.via("tmdb/movie/popular")
        self.assertEqual(self.service.seen[-1]["query"]["api_key"], ["0123456789abcdef" * 2])
        self.assertNotIn("Authorization", self.service.seen[-1]["headers"])

    def test_a_browser_gets_skip_times_without_a_key(self):
        r, data = self.via("introdb/segments?imdb_id=tt0903747&season=1&episode=2&profile=main&api_key=theirs", headers={"X-Den-Open": "secret"})
        self.assertEqual((r.status, json.loads(data)), (200, {"ok": True}))
        seen = self.service.seen[-1]
        self.assertEqual((seen["path"], seen["query"]), ("/introdb/segments", {"imdb_id": ["tt0903747"], "season": ["1"], "episode": ["2"]}))
        self.assertNotIn("Authorization", seen["headers"])
        self.assertNotIn("secret", json.dumps(seen["headers"]))
        self.via("introdb/segments?imdb_id=tt0133093&is_movie=true&season=4")
        self.assertEqual(self.service.seen[-1]["query"], {"imdb_id": ["tt0133093"], "is_movie": ["true"]})
        before = len(self.service.seen)
        for bad in ("", "imdb_id=folder|movie|x&is_movie=true", "imdb_id=tt1", "imdb_id=tt1&season=1&episode=x", "imdb_id=tt1&season=1"):
            self.assertEqual(self.via("introdb/segments?" + quote(bad, safe="=&"))[0].status, 400, bad)
        self.assertEqual((self.via("introdb/submit")[0].status, self.via("introdb/segments", "POST", "{}")[0].status), (404, 404))
        self.assertEqual(self.ask("GET", "/via/introdb/segments?imdb_id=tt1&is_movie=true")[0].status, 401)
        self.assertEqual(len(self.service.seen), before)
        # It can't be given a key, so it is never listed with the services that have one.
        self.assertRaises(den_admin.ServiceError, self.config.services.set, "introdb", KEY)

    def test_only_the_calls_the_apps_make(self):
        self.config.services.keys.update(tmdb={"key": KEY}, torbox={"key": KEY}, real_debrid={"key": KEY})
        before = len(self.service.seen)
        for method, path in (("GET", "nowhere/user"), ("POST", "tmdb/list"), ("GET", "tmdb/../torbox/user/me"), ("GET", "real_debrid/settings"),
                             ("POST", "torbox/torrents/controltorrent"), ("GET", "opensubtitles_vip/subtitles"), ("GET", "tmdb/%2e%2e/x")):
            self.assertEqual(self.via(path, method, "{}" if method == "POST" else None)[0].status, 404, path)
        self.assertEqual(len(self.service.seen), before)

    def test_a_store_is_chosen_by_name(self):
        self.assertEqual(self.admin("provider", {"name": "mine"})[0], 401)
        self.sign_in()
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        folder = Path(tmp.name) / "providers"
        folder.mkdir()
        for name in ("default/provider.py", "custom/mine/provider.py", "custom/_part/provider.py", "custom/empty/notes.txt", "custom/mine/image.png", "outside/provider.py", "outside/image.png"):
            (folder / name).parent.mkdir(parents=True, exist_ok=True)
            (folder / name).write_bytes(b"made up")
        with mock.patch.object(den_provider, "FOLDER", folder):
            state = self.state()[1]
            self.assertEqual(state["provider"], "default")
            self.assertEqual([(p["name"], p["image"] is None) for p in state["providers"]["list"]], [("default", True), ("mine", False)])
            for bad in ("gone", "custom", "outside", "_part", "empty", "../outside", ".", "..", "", None, 5):
                self.assertEqual(self.admin("provider", {"name": bad})[0], 400, bad)
            self.config.requests.add({"id": "tt1", "kind": "movie", "name": "Film"}, {"id": "Phone", "name": "Phone"})
            row = self.config.requests.take()[0]
            self.config.requests.mark(row, "missing", next=time.time() + 999)
            self.config.requests.over(row)
            self.assertIsNone(self.config.requests.take()[0])
            self.assertEqual(self.admin("provider", {"name": "mine"})[0], 200)
            self.assertEqual(fs.Config(self.config.path).provider, "mine")
            self.assertIsNotNone(self.config.requests.take()[0])  # A new store is asked at once.
            r, data = self.picture("mine")
            self.assertEqual((r.status, r.headers["Content-Type"], data), (200, "image/png", b"made up"))
            for bad in ("default", "../outside", "gone", ""):
                self.assertEqual(self.picture(bad)[0].status, 404, bad)
            self.assertEqual(self.picture("mine", signed_in=False)[0].status, 401)

    def test_what_a_store_should_give(self):
        self.assertEqual(self.admin("want", {"format": "mkv"})[0], 401)
        self.sign_in()
        nothing = {"format": None, "from": None, "to": None, "most": None}
        self.assertEqual(self.state()[1]["want"], nothing)
        want = {"format": "mkv", "from": 1, "to": 4.5, "most": 10}
        self.config.requests.add({"id": "tt1", "kind": "movie", "name": "Film"}, {"id": "Phone", "name": "Phone"})
        row = self.config.requests.take()[0]
        self.config.requests.mark(row, "missing", next=time.time() + 999)
        self.config.requests.over(row)
        self.assertEqual(self.admin("want", want)[0], 200)
        self.assertIsNotNone(self.config.requests.take()[0])  # The store may have one that fits now.
        self.assertEqual((self.state()[1]["want"], fs.Config(self.config.path).want), (want, want))
        for bad in ({"format": "exe"}, {"format": ["mkv"]}, {"from": 5, "to": 4}, {"to": 5, "most": 4}, {"from": 5, "most": 4}, {"most": -1}, {"most": 1001},
                    {"most": "5"}, {"most": True}, {"most": float("nan")}):
            self.assertEqual(self.admin("want", bad)[0], 400, bad)
        self.assertEqual(self.state()[1]["want"], want)
        self.assertEqual(self.admin("want", {**want, "atOnce": 4})[0], 200)
        self.assertEqual((self.state()[1]["atOnce"], fs.Config(self.config.path).at_once), (4, 4))
        for bad in (0, 11, "3", 2.5, True, None):
            self.assertEqual(self.admin("want", {**want, "atOnce": bad})[0], 400, bad)
        self.assertEqual(self.admin("want", {})[0], 200)
        self.assertEqual(self.state()[1]["atOnce"], 4)
        self.assertEqual(self.state()[1]["want"], nothing)

    def test_a_key_does_not_follow_a_redirect(self):
        self.config.services.keys["tmdb"] = {"key": KEY}
        self.assertEqual(self.via("tmdb/moved")[0].status, 302)
        self.assertEqual([s["path"] for s in self.service.seen], ["/tmdb/moved"])

    def test_torbox_links_get_the_key_as_a_parameter_too(self):
        self.config.services.keys["torbox"] = {"key": KEY}
        self.via("torbox/torrents/requestdl?torrent_id=1&file_id=2&token=theirs")
        self.assertEqual(self.service.seen[-1]["query"], {"torrent_id": ["1"], "file_id": ["2"], "token": [KEY]})

    def test_a_refused_key_shows_until_it_works(self):
        self.sign_in()
        self.config.services.keys["tmdb"] = {"key": "refused"}
        self.assertEqual(self.via("tmdb/movie/popular")[0].status, 401)
        self.assertTrue(self.state()[1]["keys"]["tmdb"]["refused"])
        self.config.services.keys["tmdb"]["key"] = KEY
        self.via("tmdb/movie/popular")
        self.assertFalse(self.state()[1]["keys"]["tmdb"]["refused"])

    def test_opensubtitles_login_stays_here(self):
        self.sign_in()
        self.assertEqual(self.admin("key-save", {"service": "opensubtitles", "key": KEY, "user": "someone", "password": "made-up"})[0], 200)
        self.assertEqual(self.via("opensubtitles/login", "POST", "{}", {"Content-Type": "application/json"})[0].status, 404)
        self.via("opensubtitles/download", "POST", '{"file_id": 1}', {"Content-Type": "application/json"})
        seen = self.service.seen[-1]
        self.assertEqual((seen["path"], seen["headers"]["Authorization"], seen["headers"]["Api-Key"]), ("/opensubtitles_vip/download", "Bearer session", KEY))
        self.assertEqual(seen["body"], b'{"file_id": 1}')
        self.assertEqual(sum(s["path"].endswith("login") for s in self.service.seen), 1)
        self.assertNotIn("someone", json.dumps(self.state()[1]["keys"]))

    def test_an_unreachable_service_says_so_without_the_key(self):
        self.config.services.keys["torbox"] = {"key": KEY}
        self.config.services.bases["torbox"] = "http://127.0.0.1:1/"
        r, data = self.via("torbox/torrents/requestdl?torrent_id=1&file_id=2")
        self.assertEqual(r.status, 502)
        self.assertNotIn(KEY.encode(), data)


class WorkerTest(unittest.TestCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.base = Path(tmp.name).resolve()
        (self.base / "media").mkdir()

    def begin(self, script, titles=("Film",), at_once=1, **options):
        path = self.base / "get.sh"
        path.write_bytes(b"#!/bin/sh\n" + script.encode())
        path.chmod(0o755)
        if WINDOWS:  # It can't run one itself.
            if not shell():
                self.skipTest("needs the sh that comes with Git")
            path = path.with_suffix(".bat")
            path.write_text(f'@"{shell()}" "%~dp0get.sh"\n')
        self.script = path
        self.config = fs.configure(fs.parse_args(["--folder", str(self.base / "media"), "--config", str(self.base / "c.json"), "--on-request", str(path)]), {})
        for n, name in enumerate(titles):
            self.config.requests.add({"id": f"tt{n}", "kind": "movie", "name": name, "year": 2010}, {"id": "Phone", "name": "Phone"})
        self.config.at_once = at_once
        self.worker = Worker(self.config, lambda words: None, **options)
        self.addCleanup(self.worker.stop)
        self.worker.start()

    def until(self, *states):
        """The requests, oldest first, once they are in these states."""
        end = time.monotonic() + 10
        while time.monotonic() < end:
            rows = self.config.requests.list()[::-1]
            if [r["state"] for r in rows] == list(states):
                return rows
            time.sleep(0.01)
        self.fail(f"Still {rows}")

    def test_each_request_runs_once_with_its_title(self):
        name = 'Film "$(touch hacked)"; `x`'
        self.begin(f'echo "$DEN_ID|$DEN_KIND|$DEN_TITLE|$DEN_YEAR|$DEN_FOLDER" >> "{self.base}/log"', [name, "Other"])
        self.until("done", "done")
        self.config.requests.add({"id": "tt9", "kind": "series", "name": "Later"}, {"id": "TV", "name": "TV"})  # Asked for while it runs.
        self.until("done", "done", "done")
        media = self.base / "media"
        self.assertEqual((self.base / "log").read_text().splitlines(),
                         [f"tt0|movie|{name}|2010|{media}", f"tt1|movie|Other|2010|{media}", f"tt9|series|Later||{media}"])

    def log(self):
        return [(r["kind"], r["text"]) for r in self.config.log.list()]

    def test_the_log_has_each_step_and_what_the_script_printed(self):
        self.begin("printf 'Looking\\n10%%\\r20%%\\r30%%\\nGot https://me:pw@store.example/film?key=abc123\\nAuthorization: Bearer abc123\\napi_key=abc123 end'")
        self.until("done")
        time.sleep(0.05)
        self.assertEqual(self.log(), [
            ("", "Phone asked for it."), ("", "Running your script."), ("output", "Looking"), ("output", "30%"),
            ("output", "Got https://store.example/…"), ("output", "Authorization: Bearer …"), ("output", "api_key=… end"), ("ok", "Your script finished.")])
        self.assertEqual({r["title"] for r in self.config.log.list()}, {"Film"})
        self.assertFalse(self.config.requests.add({"id": "tt0", "kind": "movie", "name": "Film"}, {"id": "Phone", "name": "Phone"}))
        self.assertEqual(self.log()[-1], ("", "Phone asked for it again. It is on the list already."))

    def test_a_long_run_does_not_fill_the_log(self):
        self.begin('i=0; while [ $i -lt 700 ]; do echo "line $i"; i=$((i+1)); done; exit 3', pauses=())
        self.until("failed")
        time.sleep(0.05)
        lines = self.log()
        output = [words for kind, words in lines if kind == "output"]
        self.assertEqual(output, ["Older lines were cleared to make room.", *(f"line {n}" for n in range(401, 700))])  # The newest stay.
        self.assertEqual(lines[-1], ("error", "line 699 Den stopped trying."))

    def test_a_percentage_still_shows_after_its_line_was_cleared(self):
        log = den_log.Log()
        out = den_log.Output(log, "tt1", "Film")
        out.write(b"1%\n2%\n")
        self.assertEqual([r["text"] for r in log.list()], ["2%"])
        for n in range(den_log.Output.MOST + 5):
            out.write(b"line\n")
        out.write(b"3%\n4%\n")
        rows = log.list()
        self.assertEqual((len(rows), rows[-1]["text"]), (den_log.Output.MOST, "4%"))

    def test_a_failure_is_tried_again_then_shown(self):
        self.begin(f'echo x >> "{self.base}/log"; echo "No such title"; exit 3', pauses=(0.05, 0.05))
        self.assertEqual(self.until("failed")[0]["note"], "No such title")
        self.assertEqual((self.base / "log").read_text().count("x"), 3)
        self.wait(lambda: fs.Config(self.config.path).requests.list()[0]["state"] == "failed")  # Saved a moment later.
        (self.base / "get.sh").write_text("#!/bin/sh\n")
        self.config.requests.retry("tt0")
        self.assertNotIn("note", self.until("done")[0])

    def test_den_looks_on_this_computer_unless_told_otherwise(self):
        base = ["--folder", str(self.base / "media"), "--config", str(self.base / "c.json")]
        run = lambda *more: fs.configure(fs.parse_args([*base, *more]), {}).on_request
        self.assertEqual(run(), "find")
        self.assertEqual((run("--on-request", "off"), run()), ("", ""))
        self.assertEqual((run("--on-request", "find"), run()), ("find", "find"))
        self.config = fs.configure(fs.parse_args(base), {})
        self.config.requests.add({"id": "tt0000001", "kind": "movie", "name": "Film", "year": 2010}, {"id": "Phone", "name": "Phone"})
        look = self.base / "look"
        look.mkdir()
        (look / "Film.2010.1080p.mkv").write_bytes(b"video")
        os.utime(look / "Film.2010.1080p.mkv", (1, 1))
        with mock.patch.dict(os.environ, {"DEN_LOOK_IN": str(look)}):
            self.worker = Worker(self.config, lambda words: None)
            self.addCleanup(self.worker.stop)
            self.worker.start()
            self.until("done")
        self.assertTrue((self.base / "media/Film (2010) {imdb-tt0000001}/Film (2010) {imdb-tt0000001}.mkv").exists())

    def wait(self, true):
        end = time.monotonic() + 10
        while not true():
            self.assertLess(time.monotonic(), end, self.config.requests.list())
            time.sleep(0.01)

    def provider(self, code):
        """Has the worker run den_provider.py with this provider instead of the ones in server/store/providers."""
        folder = self.base / "server"
        (folder / "store" / "providers" / "custom" / "mine").mkdir(parents=True)
        for name in ("den_find.py", "den_provider.py"):
            shutil.copy(Path(fs.__file__).with_name(name), folder)
        (folder / "store" / "providers" / "custom" / "mine" / "provider.py").write_text(code)
        change = mock.patch.object(den_worker, "HERE", folder)
        change.start()
        self.addCleanup(change.stop)

    def test_a_provider_gets_what_is_not_here(self):
        self.provider(
            "import json, pathlib\n"
            "def run(ask, save):\n"
            f"    pathlib.Path({str(self.base / 'asked')!r}).write_text(json.dumps(ask))\n"
            "    f = pathlib.Path(ask['work'], 'x.mkv'); f.write_bytes(b'x' * 9); save(f)\n")
        self.begin("echo Nowhere.; exit 75", titles=())
        self.config.provider, self.config.want = "mine", {"format": "mkv", "from": None, "to": 2, "most": 4.5}
        self.config.requests.add({"id": "tt0017136", "kind": "movie", "name": "Film", "year": 2010}, {"id": "Phone", "name": "Phone", "profile": "Kamal"})
        self.until("done")
        media = self.base / "media"
        self.assertEqual((media / "Film (2010) {imdb-tt0017136}/Film (2010) {imdb-tt0017136}.mkv").read_bytes(), b"x" * 9)
        self.assertEqual(list(media.glob(".den-work*")), [])
        self.assertEqual(json.loads((self.base / "asked").read_text()), {
            "query": "Film", "category": "movie", "page": 1, "year": 2010, "id": "tt0017136", "work": mock.ANY, "keep": mock.ANY,
            "format": "mkv", "size_from": None, "size_to": 2 * 10 ** 9, "size_max": 4500 * 10 ** 6, "choice": None,
            "season": None, "episode": None, "have": []})  # Never who asked.

    def test_whoever_asked_chooses_when_a_provider_cannot(self):
        self.provider(
            "import pathlib\n"
            "def run(ask, save):\n"
            "    if not ask['choice']:\n"
            "        return [{'id': 'https://store.example/' + n, 'name': n, 'size': s, 'seeders': s} for n, s in (('Small', 5), ('Large', 9), ('Huge', 10 ** 10))]\n"
            "    f = pathlib.Path(ask['work'], 'x.mkv'); f.write_text(ask['choice']); save(f)\n")
        self.begin("echo Nowhere.; exit 75", titles=())
        self.config.provider, self.config.want = "mine", {"format": None, "from": None, "to": None, "most": 9}
        phone, tv = ({"id": n, "name": n} for n in ("Phone", "TV"))
        self.config.requests.add({"id": "tt0000001", "kind": "movie", "name": "Film", "year": 2010}, phone)
        self.until("choose")
        row = self.config.requests.queue(phone)[0]
        self.assertEqual([(c["name"], c["size"]) for c in row["choices"]], [("Small", 5), ("Large", 9)])  # Never one over the maximum.
        self.assertEqual([c["about"] for c in row["choices"]], ["5 seeders", "9 seeders"])
        self.assertNotIn("store.example", json.dumps([row, self.config.requests.shown()]))
        self.assertNotIn("choices", self.config.requests.queue(tv)[0])
        self.wait(lambda: not self.worker.runs)  # Saved a moment after it shows.
        self.assertEqual(fs.Config(self.config.path).requests.queue(phone)[0], row)  # Still asked after a restart.
        large = {"id": "tt0000001", "key": row["choices"][1]["key"]}
        for data, device in ((large, tv), ({**large, "key": "gone"}, phone), ({}, phone)):
            with self.assertRaises(den_admin.ServiceError):
                self.config.requests.choose(data, device)
        self.assertEqual(self.config.requests.shown()[0]["choices"], row["choices"])  # The admin page can answer too.
        self.config.requests.choose(large, phone)
        self.until("done")
        self.assertEqual((self.base / "media/Film (2010) {imdb-tt0000001}/Film (2010) {imdb-tt0000001}.mkv").read_text(), "https://store.example/Large")

    def test_the_owner_can_choose_and_it_is_kept_until_it_is_here(self):
        self.provider(
            "import pathlib\n"
            "def run(ask, save):\n"
            "    print('Picked', ask['choice'])\n"
            "    if not ask['choice']:\n"
            "        return [{'id': 'one', 'name': 'One'}, {'id': 'two', 'name': 'Two', 'size': 5}]\n"
            f"    if not pathlib.Path({str(self.base / 'up')!r}).exists():\n"
            "        raise ValueError\n"
            "    f = pathlib.Path(ask['work'], 'x.mkv'); f.write_text(ask['choice']); save(f)\n")
        self.begin("echo Nowhere.; exit 75", titles=())
        self.config.provider = "mine"
        self.config.requests.add({"id": "tt1", "kind": "movie", "name": "Film"}, {"id": "TV", "name": "TV"})
        self.until("choose")
        one, two = self.config.requests.shown()[0]["choices"]
        self.assertEqual((one["size"], two["size"]), (None, 5))
        self.config.requests.choose({"id": "tt1", "key": two["key"]})
        self.until("missing")
        self.config.requests.retry("tt1")  # The store was down: the same one again.
        self.until("missing")
        self.assertEqual([w for _, w in self.log() if w.startswith("Picked")], ["Picked None", "Picked two", "Picked two"])
        (self.base / "up").touch()
        self.config.requests.retry("tt1")
        self.until("done")
        self.assertEqual(next((self.base / "media").rglob("*.mkv")).read_text(), "two")
        self.config.requests.retry("tt1")
        self.until("choose")

    def switching(self):
        """Film, with the first of three picked and its download stuck."""
        self.provider(
            "import pathlib, time\n"
            "def run(ask, save):\n"
            "    if not ask['choice']:\n"
            "        return [{'id': 'https://store.example/' + n, 'name': n} for n in ('Stuck', 'Good', 'Other')]\n"
            "    pathlib.Path(ask['keep'], 'part').write_text('x')\n"
            "    if ask['choice'].endswith('Stuck'):\n"
            "        print('7%')\n"
            "        time.sleep(60)\n"
            "    f = pathlib.Path(ask['work'], 'x.mkv'); f.write_text(ask['choice']); save(f)\n")
        self.begin("echo Nowhere.; exit 75", titles=())
        self.config.provider = "mine"
        self.config.requests.add({"id": "tt1", "kind": "movie", "name": "Film"}, {"id": "TV", "name": "TV"})
        self.until("choose")
        self.config.requests.choose({"id": "tt1", "key": self.config.requests.shown()[0]["choices"][0]["key"]})
        self.wait(lambda: self.config.requests.list()[0].get("progress") == 7)

    def test_the_owner_can_switch_a_stuck_download_to_another(self):
        self.switching()
        row = self.config.requests.shown()[0]
        self.assertEqual([c["name"] for c in row["others"]], ["Good", "Other"])  # Not the one it is getting.
        self.assertNotIn("store.example", json.dumps(row))
        self.assertNotIn("others", self.config.requests.queue({"id": "TV", "name": "TV"})[0])
        for data in ({"id": "tt1", "key": "gone"}, {"id": "tt2", "key": row["others"][0]["key"]}, {}):
            with self.assertRaises(den_admin.ServiceError):
                self.config.requests.switch(data)
        self.assertEqual(self.config.requests.list()[0]["state"], "working")  # Nothing was stopped for those.
        self.config.requests.switch({"id": "tt1", "key": row["others"][0]["key"]})
        self.until("done")
        self.wait(lambda: not self.worker.runs)
        self.assertEqual([p.read_text() for p in (self.base / "media").rglob("*.mkv")], ["https://store.example/Good"])
        self.assertEqual(list((self.base / "media").glob(".den-*")), [])
        words = [w for _, w in self.log()]
        self.assertIn("The admin page chose Good instead.", words)
        self.assertNotIn("It was removed, so Den stopped getting it.", words)
        self.assertNotIn("others", self.config.requests.shown()[0])

    def test_without_its_list_the_store_is_asked_again_to_switch(self):
        self.switching()
        self.config.requests.look_again()  # As after another store was chosen: the old list is of no use.
        self.assertEqual(self.config.requests.shown()[0]["others"], [])
        self.config.requests.switch({"id": "tt1"})
        self.until("choose")
        self.assertEqual([c["name"] for c in self.config.requests.shown()[0]["choices"]], ["Stuck", "Good", "Other"])

    LINK = "magnet:?xt=urn:btih:" + "a1" * 20 + "&dn=Film"

    def test_the_owner_can_give_a_magnet_link_instead(self):
        self.switching()
        switch = self.config.requests.switch
        for bad in ("", "https://store.example/film", "magnet:?dn=Film", self.LINK + " x", "magnet:?xt=urn:btih:abc", 7):
            with self.assertRaises(den_admin.ServiceError):
                switch({"id": "tt1", "magnet": bad})
        self.assertEqual(self.config.requests.list()[0]["state"], "working")  # Nothing was stopped for those.
        switch({"id": "tt1", "magnet": f" {self.LINK}\n"})
        row = self.config.requests.shown()[0]
        self.assertEqual([c["name"] for c in row["others"]], ["Stuck", "Good", "Other"])  # To go back to.
        self.assertNotIn("magnet:", json.dumps([row, self.config.requests.queue({"id": "TV", "name": "TV"})]))
        self.until("done")
        self.assertEqual([p.read_text() for p in (self.base / "media").rglob("*.mkv")], [self.LINK])
        self.assertIn("The admin page gave a magnet link to get instead.", [w for _, w in self.log()])
        self.assertNotIn("btih", json.dumps(self.log()))

    def test_a_magnet_link_needs_nothing_picked_before(self):
        self.provider("import pathlib\n"
                      "def run(ask, save):\n"
                      "    if ask['choice']:\n"
                      "        f = pathlib.Path(ask['work'], 'x.mkv'); f.write_text(ask['choice']); save(f)\n")
        self.begin("echo Nowhere.; exit 75", titles=())
        self.config.provider = "mine"
        self.config.requests.add({"id": "tt1", "kind": "movie", "name": "Film"}, {"id": "TV", "name": "TV"})
        self.until("missing")
        with self.assertRaises(den_admin.ServiceError):
            self.config.requests.switch({"id": "tt1"})
        self.config.requests.switch({"id": "tt1", "magnet": self.LINK})
        self.until("done")
        self.assertEqual([p.read_text() for p in (self.base / "media").rglob("*.mkv")], [self.LINK])

    PACK = ("import pathlib\n"
            "def run(ask, save):\n"
            "    if not ask['choice']:\n"
            "        return [{'id': 'pack', 'name': 'Other Show S01'}, {'id': 'bad', 'name': 'Film, no numbers', 'category': 'series'}]\n"
            "    for n in (1, 2):\n"
            "        pathlib.Path(ask['work'], f'S01E0{n}.mkv' if ask['choice'] == 'pack' else f'{\"ab\"[n - 1]}.mkv').write_bytes(b'x')\n"
            "    save(ask['work'])\n")

    def test_another_title_that_was_chosen_is_its_own_and_private_when_the_asker_is(self):
        self.provider(self.PACK)
        self.begin("echo Nowhere.; exit 75", titles=())
        self.config.provider = "mine"
        accounts, phone, tv = self.config.accounts, *({"id": n, "name": n} for n in ("Phone", "TV"))
        accounts.join({"profiles": [{"id": "me", "name": "Kim"}, {"id": "you", "name": "Ana"}]}, phone)
        accounts.guard("me", "long enough password")
        accounts.asks("tt0000001", "me", True)
        self.config.requests.add({"id": "tt0000001", "kind": "movie", "name": "Film", "year": 2010, "profile": "Kim"}, phone)
        self.until("choose")
        choices = self.config.requests.queue(phone)[0]["choices"]
        self.assertEqual([c["other"] for c in choices], ["series", "series"])
        self.config.requests.choose({"id": "tt0000001", "key": choices[0]["key"]}, phone)
        self.until("done")
        path = "Other Show/Season 01/Other Show S01E01.mkv"
        self.assertTrue((self.base / "media" / path).exists())
        self.assertEqual(self.config.requests.queue(phone)[0]["became"], path)
        self.assertNotIn("became", self.config.requests.queue(tv)[0])
        self.assertIn(path, self.config.requests.shown()[0]["note"])
        for item in ({"path": path}, {"path": path, "match": "tt0000009"}):  # Matched on the admin page later, too.
            self.assertTrue(accounts.hidden(item, "you"))
            self.assertTrue(accounts.hidden(item, "me"))  # Until its password is typed.
        self.assertFalse(accounts.hidden({"path": "Else/Else.mkv"}, "you"))
        self.config.requests.add({"id": "tt0000001", "kind": "movie", "name": "Film", "year": 2010}, tv)  # Someone new wants the film itself.
        self.assertNotIn("became", self.config.requests.queue(phone)[0])
        self.until("choose")

    def test_a_folder_everyone_had_stays_everyones(self):
        self.begin("exit 75", titles=())
        accounts, phone = self.config.accounts, {"id": "Phone", "name": "Phone"}
        accounts.join({"profiles": [{"id": "me", "name": "Kim"}]}, phone)
        accounts.guard("me", "long enough password")
        accounts.asks("tt0000001", "me", True)
        accounts.passes("tt0000001", "Other Show", True)
        self.assertFalse(accounts.hidden({"path": "Other Show/a.mkv"}, ""))

    def test_one_that_can_not_be_used_is_not_downloaded_again(self):
        self.provider(self.PACK)
        self.begin("echo Nowhere.; exit 75", titles=())
        self.config.provider = "mine"
        self.config.requests.add({"id": "tt1", "kind": "movie", "name": "Film", "year": 2010}, {"id": "TV", "name": "TV"})
        self.until("choose")
        old = self.config.requests.shown()[0]["choices"]
        self.config.requests.choose({"id": "tt1", "key": old[1]["key"]})
        self.wait(lambda: self.config.requests.shown()[0].get("choices", old) != old)  # Asked anew at once.
        self.assertNotIn("choice", self.config.requests.list()[0])
        self.assertEqual(list((self.base / "media").rglob("*.mkv")), [])

    def test_a_provider_that_fails_is_asked_again_later(self):
        self.provider("def run(ask, save):\n    raise ValueError('https://example.com/?key=s3cret')\n")
        self.begin("echo Nowhere.; exit 75", titles=())
        self.config.provider = "mine"
        self.config.requests.add({"id": "tt1", "kind": "movie", "name": "Film"}, {"id": "Phone", "name": "Phone"})
        row = self.until("missing")[0]
        self.assertEqual(row["note"], "Nowhere. The provider mine failed (ValueError, line 2).")
        self.assertTrue(500 < row["next"] - time.time() <= 600)

    def test_a_provider_is_not_asked_for_one_that_is_still_downloading(self):
        self.provider("def run(ask, save):\n    raise ValueError\n")
        self.begin("echo Changing.; exit 76", titles=())
        self.config.provider = "mine"
        self.config.requests.add({"id": "tt1", "kind": "movie", "name": "Film"}, {"id": "Phone", "name": "Phone"})
        self.assertEqual(self.until("missing")[0]["note"], "Changing.")

    def test_what_a_provider_says_before_it_finds_nothing_is_the_note(self):
        said = "No film that is free to download matches."
        self.provider(f"def run(ask, save):\n    print({said!r})\n")
        self.begin("echo Nowhere.; exit 75", titles=())
        self.config.provider = "mine"
        self.config.requests.add({"id": "tt0", "kind": "movie", "name": "Film"}, {"id": "Phone", "name": "Phone"})
        self.assertEqual(self.until("missing")[0]["note"], f"Nowhere. {said}")
        self.assertIn(("output", said), [(r["kind"], r["text"]) for r in self.config.log.list()])

    def test_the_percentage_a_script_prints_is_its_progress(self):
        self.begin(f'printf "Copying 7%%\\r"; printf " 1.2GB  42.5%% 80MB/s\\r"; while [ ! -f "{self.base}/go" ]; do sleep 0.05; done')
        end = time.monotonic() + 10
        while self.config.requests.queue({"id": "Phone", "name": "Phone"})[0]["progress"] != 42 and time.monotonic() < end:
            time.sleep(0.01)
        self.assertEqual(self.config.requests.queue({"id": "Phone", "name": "Phone"}), [{"id": "tt0", "state": "working", "progress": 42, "mine": True}])
        (self.base / "go").touch()
        self.assertNotIn("progress", self.until("done")[0])

    def test_how_a_download_is_doing_is_for_the_admin_page_only(self):
        go = self.base / "go"
        self.provider(f"""import os, time
from den_provider import progress
def run(ask, save):
    progress(42.5, size=5000, speed=300, peers=7, seeders=3, doing="stalled", using="Transmission")
    while not os.path.exists({str(go)!r}):
        time.sleep(0.02)
""")
        self.begin("echo Nowhere.; exit 75", titles=())
        self.config.provider = "mine"
        phone = {"id": "Phone", "name": "Phone"}
        self.config.requests.add({"id": "tt1", "kind": "movie", "name": "Film"}, phone)
        self.wait(lambda: self.config.requests.shown()[0].get("going") and self.config.requests.shown()[0].get("progress") == 42)
        self.assertEqual(self.config.requests.shown()[0]["going"], {"percent": 42, "size": 5000, "speed": 300, "peers": 7, "seeders": 3, "doing": "stalled", "using": "Transmission"})
        self.assertEqual(self.config.requests.queue(phone), [{"id": "tt1", "state": "working", "progress": 42, "mine": True}])
        go.touch()
        self.assertNotIn("going", self.until("missing")[0])

    def test_a_download_is_paused_and_limited_from_the_admin_page(self):
        self.provider("""import time
from den_provider import orders, progress
def run(ask, save):
    doing, limits = None, {}
    while True:
        for order in orders():
            if order["do"] == "limits":
                limits = {"down": order["down"], "up": order["up"]}
            elif order["do"] == "peers":
                return
            else:
                doing = "paused" if order["do"] == "pause" else None
        progress(5, doing=doing, can=("pause", "limits") if ask["query"] == "Film" else ("peers",), **limits)
        time.sleep(0.02)
""")
        self.begin("echo Nowhere.; exit 75", titles=())
        self.config.provider = "mine"
        requests, phone = self.config.requests, {"id": "Phone", "name": "Phone"}
        requests.add({"id": "tt1", "kind": "movie", "name": "Film"}, phone)
        going = lambda: requests.shown()[0].get("going", {})
        self.wait(lambda: going().get("can") == ["pause", "limits"])
        requests.control({"id": "tt1", "do": "pause"})
        self.wait(lambda: going().get("doing") == "paused")
        requests.control({"id": "tt1", "do": "limits", "down": 2000000, "up": None})
        self.wait(lambda: going().get("down") == 2000000)
        requests.control({"id": "tt1", "do": "resume"})
        self.wait(lambda: "doing" not in going())
        for bad in ({"id": "tt1", "do": "check"}, {"id": "tt2", "do": "pause"}, {"id": "tt1", "do": "delete"}, {"id": "tt1", "do": "limits", "down": 5}):
            with self.assertRaises(den_admin.ServiceError):
                requests.control(bad)
        self.assertIn("The admin page paused it.", [r["text"] for r in self.config.log.list()])
        requests.remove(["tt1"])

    def test_time_paused_does_not_count(self):
        go = self.base / "go"
        self.provider(f"""import os, time
from den_provider import progress
def run(ask, save):
    progress(5, doing="paused")
    while not os.path.exists({str(go)!r}):
        time.sleep(0.02)
""")
        self.begin("echo Nowhere.; exit 75", titles=())
        self.config.provider, self.worker.limit = "mine", 2
        self.config.requests.add({"id": "tt1", "kind": "movie", "name": "Film"}, {"id": "Phone", "name": "Phone"})
        self.wait(lambda: self.config.requests.shown()[0].get("going"))
        time.sleep(2.5)
        self.assertEqual(self.config.requests.shown()[0]["state"], "working")
        go.touch()
        self.assertNotIn("too long", self.until("missing")[0]["note"])

    def test_one_waiting_to_be_tried_again_does_not_hold_up_the_rest(self):
        self.begin('[ "$DEN_ID" = tt1 ]', ["Bad", "Good"], pauses=(60,))
        self.until("waiting", "done")

    def test_a_run_that_takes_too_long_is_stopped(self):
        self.begin("sleep 30", limit=0.1, pauses=())
        self.assertEqual(self.until("failed")[0]["note"], "It took too long and was stopped.")

    def test_a_script_that_is_gone_fails(self):
        self.begin("", titles=(), pauses=())
        self.script.unlink()
        self.config.requests.add({"id": "tt1", "kind": "movie", "name": "Film"}, {"id": "Phone", "name": "Phone"})
        self.assertIn("couldn't start", self.until("failed")[0]["note"])

    def test_several_run_at_once_up_to_the_number_chosen(self):
        self.assertEqual(fs.Config(self.base / "new.json").at_once, 2)
        self.begin(f'touch "{self.base}/ran-$DEN_ID"; while [ ! -e "{self.base}/go-$DEN_ID" ]; do sleep 0.02; done', ["A", "B", "C", "D"], at_once=2)
        self.until("working", "working", "waiting", "waiting")
        (self.base / "go-tt1").touch()  # The second ends first, and makes room.
        self.until("working", "done", "working", "waiting")
        self.config.at_once = 3
        self.config.requests.changed.set()
        self.until("working", "done", "working", "working")
        (self.base / "go-tt0").touch()
        (self.base / "go-tt2").touch()
        (self.base / "go-tt3").touch()
        self.until("done", "done", "done", "done")

    @unittest.skipIf(WINDOWS, "a script isn't asked to stop there")
    def test_removing_a_request_ends_its_run_and_no_other(self):
        self.begin(f'trap "touch {self.base}/ended-$DEN_ID; exit 1" TERM; echo $$ > "{self.base}/ran-$DEN_ID"; sleep 30 & wait', ["A", "B"], at_once=2)
        self.until("working", "working")
        end = time.monotonic() + 10
        while time.monotonic() < end and not all((self.base / f"ran-tt{n}").exists() for n in (0, 1)):
            time.sleep(0.01)
        (self.base / "ran-tt0").unlink()
        self.config.requests.remove(["tt0"])
        self.config.requests.add({"id": "tt0", "kind": "movie", "name": "A"}, {"id": "Phone", "name": "Phone"})  # Asked for anew: it runs again.
        while time.monotonic() < end and not (self.base / "ran-tt0").exists():
            time.sleep(0.01)
        self.assertEqual([(self.base / f"{what}-tt{n}").exists() for what, n in (("ended", 0), ("ran", 0), ("ended", 1))], [True, True, False])
        self.assertIn("It was removed, so Den stopped getting it.", [text for _, text in self.log()])
        self.until("working", "working")

    def test_removing_a_request_ends_its_download_and_clears_what_it_had(self):
        # One that won't stop when asked is made to.
        self.provider("import pathlib, signal, time\ndef run(ask, save):\n    signal.signal(signal.SIGTERM, signal.SIG_IGN)\n    pathlib.Path(ask['work'], 'half.mkv').write_bytes(b'x')\n    time.sleep(60)\n")
        self.begin("echo Nowhere.; exit 75", titles=())
        self.config.provider = "mine"
        self.config.requests.add({"id": "tt1", "kind": "movie", "name": "Film", "year": 2010}, {"id": "TV", "name": "TV"})
        media, end = self.base / "media", time.monotonic() + 20
        while time.monotonic() < end and not list(media.glob(".den-work*/half.mkv")):
            time.sleep(0.01)
        self.assertTrue(list(media.glob(".den-work*/half.mkv")))
        self.config.requests.remove(["tt1"])
        while time.monotonic() < end and (self.worker.processes or list(media.iterdir())):
            time.sleep(0.05)
        self.assertEqual((self.worker.processes, list(media.iterdir()), self.config.requests.list()), ({}, [], []))

    # Saves once a second run finds what the first one left.
    CARRIES_ON = ("import pathlib, time\ndef run(ask, save):\n    f = pathlib.Path(ask['keep'], 'half.mkv')\n    if f.exists():\n        f.write_text(f.read_text() + 'rest')\n        return save(f)\n"
                  "    f.write_text('half, ')\n    time.sleep(60)\n")

    def half(self, titles=1):
        """Has the store get these, each stopped halfway. Gives the folder."""
        self.provider(self.CARRIES_ON)
        self.begin("exit 75", titles=(), at_once=titles)
        self.config.provider = "mine"
        for n in range(titles):
            self.config.requests.add({"id": f"tt000000{n}", "kind": "movie", "name": f"Film {n}", "year": 2010}, {"id": "Phone", "name": "Phone"})
        media, end = self.base / "media", time.monotonic() + 20
        while time.monotonic() < end and len(list(media.glob(".den-keep*/*/half.mkv"))) < titles:
            time.sleep(0.01)
        self.assertEqual(len(list(media.glob(".den-keep*/*/half.mkv"))), titles)
        return media

    def restart(self):
        self.worker.stop()
        self.config = fs.Config(self.config.path)
        self.config.folders, self.config.on_request, self.config.provider = [str(self.base / "media")], str(self.script), "mine"
        self.worker = Worker(self.config, lambda words: None)
        self.addCleanup(self.worker.stop)

    def test_a_download_carries_on_after_a_restart(self):
        media = self.half()
        (media / ".den-keep-gone").mkdir()
        self.restart()
        self.assertEqual(len(list(media.glob(".den-keep*/*/half.mkv"))), 1)
        self.worker.start()
        self.until("done")
        name = "Film 0 (2010) {imdb-tt0000000}"
        self.assertEqual((media / name / f"{name}.mkv").read_text(), "half, rest")
        self.wait_for_none(media)

    def wait_for_none(self, media):
        end = time.monotonic() + 10
        while time.monotonic() < end and list(media.glob(".den-*")):
            time.sleep(0.01)
        self.assertEqual(list(media.glob(".den-*")), [])

    def test_removing_a_request_deletes_what_was_kept(self):
        media = self.half(2)
        self.config.requests.remove(["tt0000000"])  # While it runs.
        end = time.monotonic() + 15
        while time.monotonic() < end and len(list(media.glob(".den-keep*"))) > 1:
            time.sleep(0.01)
        self.assertEqual(len(list(media.glob(".den-keep*"))), 1)
        self.restart()
        self.config.requests.remove(["tt0000001"])  # Before it carries on.
        self.wait_for_none(media)

    def test_a_download_that_fails_partway_carries_on(self):
        self.provider(
            "import pathlib\n"
            "def run(ask, save):\n"
            "    f, go = pathlib.Path(ask['keep'], 'half.mkv'), pathlib.Path(__file__).parent / 'go'\n"
            "    if go.exists():\n"
            "        f.write_text(f.read_text() + 'rest')\n"
            "        return save(f)\n"
            "    if f.exists():\n"
            "        raise OSError\n"  # The store is down, before anything more comes.
            "    f.write_text('half, ')\n"
            "    print('80%')\n"
            "    raise TimeoutError\n")
        self.begin("exit 75", titles=())
        self.config.provider = "mine"
        self.config.requests.add({"id": "tt1", "kind": "movie", "name": "Film", "year": 2010}, {"id": "TV", "name": "TV"})
        media = self.base / "media"
        for _ in range(2):
            self.until("missing")
            self.wait(lambda: not self.worker.runs)
            self.assertEqual([f.read_text() for f in media.glob(".den-keep*/*/half.mkv")], ["half, "])
            self.assertNotIn("kept", self.config.requests.shown()[0])
            self.config.requests.retry("tt1")
        self.until("missing")
        self.wait(lambda: not self.worker.runs)
        self.restart()
        self.worker.start()
        self.until("missing")
        self.wait(lambda: not self.worker.runs)
        self.assertEqual(len(list(media.glob(".den-keep*/*/half.mkv"))), 1)  # After a restart too.
        next(self.base.rglob("mine/provider.py")).with_name("go").touch()
        self.config.requests.retry("tt1")
        self.until("done")
        self.assertEqual(next(media.glob("Film*/*.mkv")).read_text(), "half, rest")
        self.wait_for_none(media)

    def test_a_download_that_fails_before_any_came_leaves_nothing(self):
        self.provider("import pathlib\ndef run(ask, save):\n    pathlib.Path(ask['keep'], 'half.mkv').write_text('x')\n    raise OSError\n")
        self.begin("exit 75", titles=(), pauses=())
        self.config.provider = "mine"
        self.config.requests.add({"id": "tt1", "kind": "movie", "name": "Film", "year": 2010}, {"id": "TV", "name": "TV"})
        self.until("missing")
        self.wait_for_none(self.base / "media")

    def test_two_from_the_store_at_once_keep_out_of_each_others_way(self):
        self.provider(
            "import pathlib, time\n"
            "def run(ask, save):\n"
            "    f = pathlib.Path(ask['work'], 'x.mkv'); f.write_text(ask['query'])\n"
            "    here = pathlib.Path(__file__).parent; (here / ask['id']).touch()\n"
            "    while len(list(here.glob('tt*'))) < 2: time.sleep(0.02)\n"
            "    save(f)\n")
        (self.base / "media/.den-work-old").mkdir()
        self.begin("exit 75", titles=(), at_once=2)
        self.config.provider = "mine"
        for n in (1, 2):
            self.config.requests.add({"id": f"tt000000{n}", "kind": "movie", "name": f"Film {n}", "year": 2010}, {"id": "Phone", "name": "Phone"})
        self.until("done", "done")
        for n in (1, 2):
            name = f"Film {n} (2010) {{imdb-tt000000{n}}}"
            self.assertEqual((self.base / "media" / name / f"{name}.mkv").read_text(), f"Film {n}")
        self.assertEqual(list((self.base / "media").glob(".den-work*")), [])

    def test_stopping_the_server_ends_the_run_and_keeps_the_request(self):
        self.begin(f'echo $$ > "{self.base}/pid"; sleep 30')
        self.until("working")
        while not (self.base / "pid").exists():
            time.sleep(0.01)
        began = time.monotonic()
        self.worker.stop()
        self.assertLess(time.monotonic() - began, 5)
        self.until("waiting")
        self.assertEqual(fs.Config(self.config.path).requests.list()[0]["state"], "waiting")

    def test_what_a_script_started_ends_with_it(self):
        beat = self.base / "beat"
        child = f"import pathlib, time\nwhile True:\n    pathlib.Path({str(beat)!r}).write_text(str(time.time()))\n    time.sleep(0.02)"
        parent = subprocess.Popen([sys.executable, "-c", f"import subprocess, sys\nsubprocess.run([sys.executable, '-c', {child!r}])"], start_new_session=True)
        self.addCleanup(parent.kill)
        end = time.monotonic() + 10
        while time.monotonic() < end and not beat.exists():
            time.sleep(0.01)
        self.assertTrue(beat.exists())
        Worker._end(parent)
        time.sleep(0.3)
        last = beat.read_text()
        time.sleep(0.3)
        self.assertEqual(beat.read_text(), last)

    def test_a_script_can_print_any_title(self):
        # What Windows would use for a program whose output isn't a window can't write most alphabets.
        with mock.patch.dict(os.environ, PYTHONIOENCODING="ascii"):
            self.begin(f'"{sys.executable}" -c "print(chr(0x5343)); print(chr(0x2019))"')
            self.until("done")
        time.sleep(0.05)
        self.assertEqual([words for kind, words in self.log() if kind == "output"], ["\u5343", "\u2019"])

    def test_only_this_computer_chooses_the_script(self):
        args = ["--folder", str(self.base / "media"), "--config", str(self.base / "c.json")]
        plain = self.base / "plain.txt"
        plain.write_text("x")
        if not WINDOWS:  # Any file may run there.
            with self.assertRaises(SystemExit):
                fs.configure(fs.parse_args([*args, "--on-request", str(plain)]), {})
        plain.chmod(0o755)
        fs.configure(fs.parse_args([*args, "--on-request", str(plain)]), {})
        self.assertEqual(fs.configure(fs.parse_args(args), {}).on_request, str(plain))  # Remembered.
        self.assertEqual(fs.configure(fs.parse_args([*args, "--on-request", ""]), {}).on_request, "")


if __name__ == "__main__":
    unittest.main()
