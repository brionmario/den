import http.client
import json
import os
import signal
import socket
import subprocess
import sys
import tempfile
import threading
import unittest
from pathlib import Path
from unittest import mock

import den_server as fs


class ConfigPathTest(unittest.TestCase):
    def test_settings_under_the_old_name_move_across(self):
        with tempfile.TemporaryDirectory() as base:
            old = Path(base) / "filora-server"
            old.mkdir()
            (old / "config.json").write_text('{"name": "Kept"}')
            saved = os.environ.get("XDG_CONFIG_HOME")
            os.environ["XDG_CONFIG_HOME"] = base
            try:
                path = fs.default_config_path()
            finally:
                if saved is None:
                    os.environ.pop("XDG_CONFIG_HOME")
                else:
                    os.environ["XDG_CONFIG_HOME"] = saved
            self.assertEqual(path, Path(base) / "den-server" / "config.json")
            self.assertEqual(json.loads(path.read_text())["name"], "Kept")
            self.assertFalse(old.exists())


class AwakeTest(unittest.TestCase):
    def test_windows_is_kept_awake_until_told_otherwise(self):
        asked, ready = [], threading.Event()

        def ask(state):
            asked.append((state.value, threading.get_ident()))
            ready.set()

        windll = mock.Mock()
        windll.kernel32.SetThreadExecutionState = ask
        with mock.patch.object(fs.sys, "platform", "win32"), mock.patch.object(fs.ctypes, "windll", windll, create=True):
            awake = fs.keep_awake()
            self.assertTrue(ready.wait(5))
            self.assertEqual([state for state, _ in asked], [0x80000001])
            fs.stop(awake)
        self.assertEqual([state for state, _ in asked], [0x80000001, 0x80000000])
        self.assertEqual(len({thread for _, thread in asked}), 1)  # It counts for the thread that asked.


class ReportTest(unittest.TestCase):
    """What the Mac app hears, from the server run as the app runs it."""

    def setUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.base = Path(tmp.name)
        self.media = self.base / "media"
        self.media.mkdir()
        (self.media / "Film (2010).mp4").write_bytes(b"x")
        with socket.socket() as s:
            s.bind(("", 0))
            self.port = s.getsockname()[1]

    def start(self, *options):
        # An empty PATH, so a test is never on the network's list.
        env = {"PATH": "", "HOME": str(self.base), "PYTHONDONTWRITEBYTECODE": "1",
               **{k: v for k, v in os.environ.items() if k.upper() == "SYSTEMROOT"}}  # Windows opens no socket without it.
        p = subprocess.Popen([sys.executable, fs.__file__, "--report", "--on-request", "off", "--config", str(self.base / "config.json"),
                              "--port", str(self.port), *options], env=env, stdin=subprocess.PIPE, stdout=subprocess.PIPE, text=True)
        self.addCleanup(p.stdout.close)
        self.addCleanup(p.wait)
        self.addCleanup(p.kill)
        self.addCleanup(p.stdin.close)
        return p, json.loads(p.stdout.readline())

    def test_says_what_is_shared_and_stops_with_the_app(self):
        p, said = self.start("--folder", str(self.media), "--name", "Test")
        self.assertEqual((said["state"], said["name"], said["port"], said["videos"]), ("sharing", "Test", self.port, 1))
        self.assertEqual((said["watching"], said["mustChange"], said["restart"]), (0, True, False))
        self.assertRegex(said["code"], r"^\d{6}$")
        # A second one sees that Den already has the port.
        other, why = self.start()
        self.assertEqual((why["state"], why["port"], other.wait(10)), ("running", self.port, 1))
        p.stdin.close()
        self.assertEqual(p.wait(10), signal.SIGTERM if sys.platform == "win32" else 0)

    def test_says_why_it_did_not_start(self):
        self.assertEqual(self.start()[1]["state"], "folder")
        gone = self.start("--folder", str(self.base / "gone"))[1]
        self.assertEqual((gone["state"], gone["only"], Path(gone["folder"]).name), ("missing", True, "gone"))
        with socket.socket() as s:
            s.bind(("", self.port))
            s.listen()
            self.assertEqual(self.start("--folder", str(self.media))[1]["state"], "port")


class ServerTest(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        self.addCleanup(self.tmp.cleanup)
        base = Path(self.tmp.name)
        self.media = base / "media"
        (self.media / "Show" / "Season 1").mkdir(parents=True)
        (self.media / "Film (2010).mp4").write_bytes(bytes(range(100)))
        (self.media / "Film (2010).en.srt").write_text("1")
        (self.media / "Film (2010) 2.srt").write_text("not this film's")
        (self.media / "Show" / "Season 1" / "S01E01.mkv").write_bytes(b"x")
        (self.media / "notes.txt").write_text("no")
        (self.media / ".hidden.mp4").write_bytes(b"no")
        (self.media / "film-sample.mkv").write_bytes(b"no")
        (base / "secret.mp4").write_bytes(b"outside")
        os.symlink(base / "secret.mp4", self.media / "link.mp4")
        args = fs.parse_args(["--folder", str(self.media), "--config", str(base / "c" / "config.json"), "--name", "Test"])
        self.config = fs.configure(args, {})
        self.config.port = 0
        # A build on this computer doesn't change what is tested.
        was, fs.APP = fs.APP, base / "none"
        self.addCleanup(setattr, fs, "APP", was)
        self.token = self.config.devices.add("Test", "Test app")
        self.server = fs.Server(self.config, fs.Pairing("123456"), "127.0.0.1")
        threading.Thread(target=self.server.serve_forever, daemon=True).start()
        self.addCleanup(self.server.server_close)
        self.addCleanup(self.server.shutdown)

    def ask(self, method, path, headers=None, body=None, token=True):
        c = http.client.HTTPConnection("127.0.0.1", self.server.server_port, timeout=5)
        h = {"Authorization": f"Bearer {self.token}"} if token else {}
        c.request(method, path, body=body, headers={**h, **(headers or {})})
        r = c.getresponse()
        data = r.read()
        c.close()
        return r, data

    def items(self):
        return json.loads(self.ask("GET", "/api/library")[1])["items"]

    def film(self):
        return next(i for i in self.items() if i["path"].startswith("Film"))

    def test_lists_only_videos_inside_the_folder(self):
        self.assertEqual({i["path"] for i in self.items()}, {"Film (2010).mp4", "Show/Season 1/S01E01.mkv"})
        self.assertEqual([(s["name"], s["tag"]) for s in self.film()["subtitles"]], [("Film (2010).en.srt", "en")])

    def test_needs_the_token(self):
        film = self.film()["id"]
        for path in ("/api/library", f"/file/{film}"):
            self.assertEqual(self.ask("GET", path, token=False)[0].status, 401)
        r, data = self.ask("GET", "/api/info", token=False)
        self.assertEqual(r.status, 200)
        self.assertNotIn(self.token.encode(), data)
        self.assertTrue(json.loads(data)["address"])

    def test_serves_ranges(self):
        path = f"/file/{self.film()['id']}/film.mp4"
        r, data = self.ask("GET", path)
        self.assertEqual((r.status, len(data)), (200, 100))
        r, data = self.ask("GET", path, {"Range": "bytes=10-19"})
        self.assertEqual((r.status, data, r.getheader("Content-Range")), (206, bytes(range(10, 20)), "bytes 10-19/100"))
        self.assertEqual(self.ask("GET", path, {"Range": "bytes=-5"})[1], bytes(range(95, 100)))
        self.assertEqual(self.ask("GET", path, {"Range": "bytes=90-"})[1], bytes(range(90, 100)))
        self.assertEqual(self.ask("GET", path, {"Range": "bytes=100-"})[0].status, 416)
        r, data = self.ask("HEAD", path)
        self.assertEqual((r.status, r.getheader("Content-Length"), data), (200, "100", b""))

    def test_paths_are_never_followed(self):
        for path in ("/file/../secret.mp4", "/file/%2e%2e%2fsecret.mp4", "/secret.mp4", "/file/" + "0" * 24):
            self.assertEqual(self.ask("GET", path)[0].status, 404)

    def test_a_file_swapped_for_an_outside_link_is_refused(self):
        film = self.film()["id"]
        (self.media / "Film (2010).mp4").unlink()
        os.symlink(Path(self.tmp.name) / "secret.mp4", self.media / "Film (2010).mp4")
        self.assertEqual(self.ask("GET", f"/file/{film}")[0].status, 404)

    def pair(self, code):
        return self.ask("POST", "/api/pair", {"Content-Type": "application/json"}, json.dumps({"code": code}), token=False)

    def test_pairs_with_the_code(self):
        r, data = self.pair("123 456")
        self.assertEqual(r.status, 200)
        own = {"Authorization": "Bearer " + json.loads(data)["token"]}
        self.assertEqual(self.ask("GET", "/api/library", own, token=False)[0].status, 200)

    def test_a_browser_pairs_with_a_cookie(self):
        r, data = self.ask("POST", "/api/pair", {"Content-Type": "application/json"}, json.dumps({"code": "123456", "browser": True}), token=False)
        self.assertNotIn("token", json.loads(data))
        cookie = r.getheader("Set-Cookie")
        self.assertTrue("HttpOnly" in cookie and "SameSite=Strict" in cookie)
        self.assertEqual(self.ask("GET", "/api/library", {"Cookie": "a=b; " + cookie.split(";")[0]}, token=False)[0].status, 200)
        for wrong in ("den=", "den=nope", "den", "xden=" + self.token):
            self.assertEqual(self.ask("GET", "/api/library", {"Cookie": wrong}, token=False)[0].status, 401)

    def test_says_so_when_the_browser_pages_are_not_built(self):
        for path in ("/", "/admin", "/admin/"):
            r, data = self.ask("GET", path, token=False)
            self.assertEqual(r.status, 404, path)
            self.assertIn(b"isn't available", data)
        self.assertEqual(self.ask("GET", "/api/info", token=False)[0].status, 200)

    def test_serves_the_built_app(self):
        out = Path(self.tmp.name) / "out"
        (out / "_next" / "static").mkdir(parents=True)
        (out / "index.html").write_text('<script src="/_next/static/a.js"></script><script>go()</script>New Den')
        (out / "movies.html").write_text("Movies")
        (out / "movies.txt").write_text("data")
        (out / "_next" / "static" / "a.js").write_text("a")
        (Path(self.tmp.name) / "outside.html").write_text("no")
        os.symlink(Path(self.tmp.name) / "outside.html", out / "link.html")
        was, fs.APP = fs.APP, out
        self.addCleanup(setattr, fs, "APP", was)
        r, data = self.ask("GET", "/", token=False)
        self.assertIn(b"New Den", data)
        policy = r.getheader("Content-Security-Policy")
        self.assertEqual(policy.count("'sha256-"), 1)
        self.assertNotIn("script-src 'self' 'unsafe-inline'", policy)
        self.assertEqual(self.ask("GET", "/movies?genre=Action", token=False)[1], b"Movies")
        self.assertEqual(self.ask("GET", "/movies.txt", token=False)[1], b"data")
        self.assertIn("immutable", self.ask("GET", "/_next/static/a.js", token=False)[0].getheader("Cache-Control"))
        for path in ("/../outside.html", "/%2e%2e/outside.html", "/link", "/nothing", "/_next", "/%00"):
            self.assertEqual(self.ask("GET", path)[0].status, 404, path)
        (out / "admin").mkdir()
        (out / "admin.html").write_text("Overview")
        (out / "admin" / "library.html").write_text("Library")
        (out / "admin" / "api").mkdir()
        (out / "admin" / "api" / "state.html").write_text("no")
        for path, page in (("/admin", b"Overview"), ("/admin/", b"Overview"), ("/admin/library", b"Library")):
            self.assertEqual(self.ask("GET", path, token=False)[1], page)
        self.assertEqual(self.ask("GET", "/admin/api/state", token=False)[0].status, 401)
        self.assertEqual(self.ask("GET", "/api/library", token=False)[0].status, 401)

    def test_wrong_codes_close_pairing(self):
        for _ in range(5):
            self.assertEqual(self.pair("000000")[0].status, 403)
        self.assertEqual(self.pair("123456")[0].status, 429)

    def test_settings_are_kept_and_private(self):
        again = fs.configure(fs.parse_args(["--config", str(self.config.path)]), {}, ask=lambda: self.fail("asked again"))
        self.assertEqual((len(again.devices.rows), again.folders, again.name), (1, self.config.folders, "Test"))
        self.assertEqual(self.config.path.stat().st_mode & 0o777, 0o666 if sys.platform == "win32" else 0o600)
        reset = fs.configure(fs.parse_args(["--config", str(self.config.path), "--reset"]), {})
        self.assertEqual(reset.devices.rows, [])
        self.assertNotIn(self.token, self.config.path.read_text())

    def test_environment_variables(self):
        with tempfile.TemporaryDirectory() as d:
            c = fs.configure(fs.parse_args(["--config", d + "/c.json"]), {"DEN_MEDIA_DIR": d, "DEN_PORT": "9000", "DEN_NAME": "Den"})
            self.assertEqual((c.port, c.name, c.folders), (9000, "Den", [str(Path(d).resolve())]))

    def test_only_the_home_network(self):
        for ok in ("192.168.1.4", "10.0.0.2", "127.0.0.1", "::ffff:192.168.1.4", "fe80::1%en0"):
            self.assertTrue(fs.on_home_network(ok), ok)
        for no in ("8.8.8.8", "::ffff:8.8.8.8", "2606:4700::1", "nonsense"):
            self.assertFalse(fs.on_home_network(no), no)


if __name__ == "__main__":
    unittest.main()
