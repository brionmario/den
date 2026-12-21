import http.client
import json
import tempfile
import threading
import unittest
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path
from urllib.parse import parse_qs, urlsplit

import den_admin
import den_server as fs

KEY = "made-up-key-for-tests"
den_admin.ITERATIONS = 1000  # Quick tests; the real number is checked below.
REAL_ITERATIONS = 310_000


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

    def via(self, path, method="GET", body=None, headers=None):
        return self.ask(method, "/via/" + path, body, {"Authorization": "Bearer " + self.device, **(headers or {})})

    # ---- Sign-in

    def test_real_password_hashing_is_slow(self):
        self.assertIn(f"ITERATIONS = {REAL_ITERATIONS:_}", Path(den_admin.__file__).read_text())

    def test_nothing_without_signing_in(self):
        self.assertEqual(self.state()[0], 401)
        for name in ("key-save", "folder-add", "settings", "source", "password", "device-remove", "match", "request-remove"):
            self.assertEqual(self.admin(name)[0], 401, name)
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
        self.assertEqual(self.state()[1]["requests"], [])

    def test_the_request_list_has_an_end(self):
        for n in range(den_admin.Requests.MOST):
            self.config.requests.rows.append({"id": f"tt{n}", "kind": "movie", "name": "x", "year": None, "by": ["a"], "at": 0})
        with self.assertRaises(den_admin.ServiceError):
            self.config.requests.add({"id": "new", "kind": "movie", "name": "x"}, "a")

    # ---- Keys

    def test_a_key_is_checked_kept_and_never_shown(self):
        self.sign_in()
        status, body = self.admin("key-save", {"service": "tmdb", "key": "refused"})
        self.assertEqual(status, 400)
        self.assertIn("TMDB refused this key", body["error"])
        self.assertEqual(self.config.services.keys, {})
        self.assertEqual(self.admin("key-save", {"service": "tmdb", "key": KEY})[0], 200)
        self.assertNotIn(KEY, json.dumps(self.state()[1]))
        self.assertEqual(self.config.path.stat().st_mode & 0o777, 0o600)
        self.assertEqual(fs.Config(self.config.path).services.keys["tmdb"]["key"], KEY)
        self.admin("key-remove", {"service": "tmdb"})
        self.assertNotIn(KEY, self.config.path.read_text())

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

    def test_short_tmdb_keys_go_in_the_query(self):
        self.config.services.keys["tmdb"] = {"key": "0123456789abcdef" * 2}
        self.via("tmdb/movie/popular")
        self.assertEqual(self.service.seen[-1]["query"]["api_key"], ["0123456789abcdef" * 2])
        self.assertNotIn("Authorization", self.service.seen[-1]["headers"])

    def test_only_the_calls_the_apps_make(self):
        self.config.services.keys.update(tmdb={"key": KEY}, torbox={"key": KEY}, real_debrid={"key": KEY})
        before = len(self.service.seen)
        for method, path in (("GET", "nowhere/user"), ("POST", "tmdb/list"), ("GET", "tmdb/../torbox/user/me"), ("GET", "real_debrid/settings"),
                             ("POST", "torbox/torrents/controltorrent"), ("GET", "opensubtitles_vip/subtitles"), ("GET", "tmdb/%2e%2e/x")):
            self.assertEqual(self.via(path, method, "{}" if method == "POST" else None)[0].status, 404, path)
        self.assertEqual(len(self.service.seen), before)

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


if __name__ == "__main__":
    unittest.main()
