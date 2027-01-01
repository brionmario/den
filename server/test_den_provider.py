"""Run from server/: python3 -m unittest"""
import importlib
import importlib.util
import io
import json
import subprocess
import tempfile
import unittest
import zipfile
from contextlib import redirect_stdout
from pathlib import Path
from types import SimpleNamespace
from unittest import mock

import den_provider
from den_find import NOT_YET, Problem


class ProviderTest(unittest.TestCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.base = Path(tmp.name).resolve()
        self.folder, self.providers = self.base / "Den", self.base / "providers"
        self.folder.mkdir()
        self.providers.mkdir()

    def run_one(self, body, kind="movie", title="Dune", year=2021, **more):
        (self.providers / "custom" / "mine").mkdir(parents=True, exist_ok=True)
        (self.providers / "custom" / "mine" / "provider.py").write_text("from pathlib import Path\n\ndef run(ask, save):\n    work = Path(ask['work'])\n" + "".join(f"    {line}\n" for line in body))
        with redirect_stdout(io.StringIO()):
            return den_provider.main("mine", {"DEN_TITLE": title, "DEN_YEAR": str(year), "DEN_KIND": kind, "DEN_ID": "tt1160419", "DEN_FOLDER": str(self.folder), **more}, self.providers)

    def files(self):
        return sorted(f.relative_to(self.folder).as_posix() for f in self.folder.rglob("*") if f.is_file())

    def default(self, items=(), pages=(), files=(), down=(), **more):
        """Runs the store that comes with Den without the internet. Gives how it ended, what it asked to choose from and what it printed."""
        def answer(request, timeout):
            address = request.full_url
            if any(d in address for d in down):
                raise OSError
            if "advancedsearch" in address:
                said = {"response": {"docs": list(items)}}
            elif "/metadata/" in address:
                said = {"result": list(files)}
            elif "api.php" in address:
                said = {"query": {"pages": {str(n): p for n, p in enumerate(pages)}}}
            else:
                return io.BytesIO(b"x" * 9)
            return io.BytesIO(json.dumps(said).encode())

        asked, said = self.base / "asked.json", io.StringIO()
        asked.unlink(missing_ok=True)
        with redirect_stdout(said), mock.patch("urllib.request.urlopen", answer):
            code = den_provider.main("default", {"DEN_TITLE": "Metropolis", "DEN_YEAR": "1927", "DEN_KIND": "movie", "DEN_ID": "tt1", "DEN_FOLDER": str(self.folder), "DEN_CHOICES": str(asked), **more})
        return code, json.loads(asked.read_text()) if asked.exists() else [], said.getvalue()

    FREE = "https://creativecommons.org/publicdomain/mark/1.0/"
    ITEM = {"identifier": "metro", "title": "Metropolis", "year": 1927, "licenseurl": FREE}
    FILES = [{"name": "metro.mp4", "size": "9", "height": "480"}, {"name": "metro.mkv", "size": "20", "height": "1080"}, {"name": "metro.txt", "size": "5"}]
    PAGE = {"title": "File:Metropolis (1927).webm", "imageinfo": [{"size": 9, "height": 720, "url": "https://upload.wikimedia.org/m.webm"}]}

    def test_the_one_that_comes_with_den_asks_about_films_by_source(self):
        self.assertEqual(den_provider.names()[0], "default")
        code, asked, _ = self.default([self.ITEM], [self.PAGE], self.FILES)
        self.assertEqual((code, self.files()), (NOT_YET, []))
        self.assertEqual([(c["id"], c["name"], c["source"], c["own"]) for c in asked], [
            ("archive:metro/metro.mkv", "Metropolis (1927), 1080p, MKV", "Internet Archive", None),
            ("commons:File:Metropolis (1927).webm", "Metropolis (1927), 720p, WEBM", "Wikimedia Commons", None)])
        self.assertEqual(self.default([self.ITEM], [self.PAGE], self.FILES, DEN_CHOICE=asked[1]["id"])[0], 0)
        self.assertEqual(len(self.files()), 1)

    def test_the_one_that_comes_with_den_saves_the_only_match(self):
        self.assertEqual(self.default([self.ITEM], [], self.FILES, DEN_SIZE_MOST="10")[0], 0)  # The smaller file fits.
        self.assertTrue(self.files()[0].endswith(".mp4"))

    def test_the_one_that_comes_with_den_carries_on(self):
        space, asked = {}, []
        exec((den_provider.home("default") / "provider.py").read_text("utf-8"), space)
        film, found = b"0123456789", {"link": "https://store.example/film", "size": 10, "end": ".mkv"}

        def get(whole=False, cut=None):
            def answer(request, timeout):
                start = int((request.get_header("Range") or "bytes=0-")[6:-1])
                asked.append(start)
                said = io.BytesIO(film[0 if whole else start:cut])
                said.headers = {"Content-Range": f"bytes {start}-9/10"} if start and not whole else {}
                return said
            with redirect_stdout(io.StringIO()), mock.patch("urllib.request.urlopen", answer):
                return Path(space["download"]({"keep": str(self.base)}, found)).read_bytes()

        for whole in (False, True):  # Some places can't send only the rest.
            with self.assertRaises(OSError):
                get(cut=4)
            self.assertEqual(get(whole), film)
            self.assertEqual(asked, [0, 4])
            self.assertEqual((get(), asked), (film, [0, 4]))  # It has all of it.
            next(self.base.glob("*.mkv")).unlink()
            asked.clear()

    def test_what_was_kept_is_only_for_the_same_store_and_choice(self):
        keep = self.folder / ".den-keep-1"
        body = ["kept = Path(ask['keep'], 'a.mkv')", "print(kept.exists())", "kept.write_bytes(b'x')", "if ask['format']: save(kept)"]
        def there(**more):
            before = {f for f in keep.rglob("a.mkv")}
            self.run_one(body, DEN_KEEP=str(keep), **more)
            return before == set(keep.rglob("a.mkv"))
        self.assertFalse(there())
        self.assertTrue(there())
        self.assertFalse(there(DEN_CHOICE="b"))
        self.assertEqual(len(list(keep.iterdir())), 1)
        self.run_one(body, DEN_KEEP=str(keep), DEN_FORMAT="mkv")
        self.assertEqual(list(keep.rglob("a.mkv")), [])  # Moved, not copied.

    def test_the_one_that_comes_with_den_never_guesses(self):
        wrong = [{**self.ITEM, **more} for more in ({"licenseurl": "https://example.com/mine"}, {"year": 2001}, {"year": None}, {"title": "Metropolis (1927) trailer"}, {"title": "Metropolis Now"})]
        clip = {**self.PAGE, "title": "File:Metropolis (1927) clip.webm"}
        self.assertEqual(self.default(wrong, [clip], self.FILES)[:2], (NOT_YET, []))
        self.assertIn("only movies", self.default([self.ITEM], [], self.FILES, DEN_KIND="series")[2])
        self.assertEqual(self.files(), [])

    def test_one_source_that_is_down_leaves_the_other(self):
        self.assertEqual(self.default([], [self.PAGE], down=("archive.org",))[0], 0)
        with self.assertRaises(Problem):
            self.default(down=("archive.org", "wikimedia"))

    def test_only_den_names_the_sections_of_a_list(self):
        asked = self.base / "choices.json"
        self.run_one(['return [{"id": str(n), "name": "Dune", "source": s, "source_label": "Mine"} for n, s in enumerate(("archive", "mine", None, []))]'], DEN_CHOICES=str(asked))
        self.assertEqual([c["source"] for c in json.loads(asked.read_text())], ["Internet Archive", None, None, None])

    def test_says_what_sets_each_choice_apart(self):
        for given, line in (
            ({"name": "Film.2005.HD720P.HEVC.DD2.0.English", "seeders": 54, "leechers": 1}, "54 seeders · 1 leecher · 720p · HEVC"),
            ({"name": "Film (2005) BRRip x264", "seeders": 0}, "0 seeders · Blu-ray · H.264"),
            ({"name": "Film.2160p.WEB-DL.DV.HDR10+.H.265", "added": "2024-05-01T10:00:00Z"}, "4K · WEB-DL · HEVC · HDR · Added 1 May 2024"),
            ({"name": "Show S01 1080p", "episodes": 8, "seeders": 1200}, "1,200 seeders · 8 episodes · 1080p"),
            ({"name": "Film (2005), 1080p, MKV"}, ""),  # It would only say that again.
            ({"name": "Film (2005), 480p, MP4"}, "SD"),
            ({"name": "The Remuxed Camera", "seeders": "9", "leechers": True, "added": "soon", "url": "https://store.example"}, ""),
            ({"name": "Film", "seeders": -1, "added": None}, "")):
            self.assertEqual(den_provider.details(given), line)

    def test_one_made_from_it_downloads_a_match_and_asks_about_several(self):
        mine = self.providers / "custom" / "mine"
        mine.mkdir(parents=True)
        (mine / "provider.py").write_text((den_provider.home("default") / "provider.py").read_text("utf-8") + """
def process(ask):
    store = [{"id": n, "name": "Dune " + n, "size": size} for n, size in (("a", 5), ("b", 6), ("c", 99))] + [{"id": "d", "name": "Dune d"}]
    if ask["query"] != "Dune":
        return None
    return next((f for f in store if f["id"] == ask["choice"]), store)

def download(ask, found):
    path = os.path.join(ask["work"], "a.mkv")
    with open(path, "w") as f:
        f.write(found["id"])
    return path

import os
""", "utf-8")
        asked = self.base / "choices.json"

        def run(**more):
            with redirect_stdout(io.StringIO()):
                return den_provider.main("mine", {"DEN_TITLE": "Dune", "DEN_KIND": "movie", "DEN_ID": "tt1", "DEN_FOLDER": str(self.folder), "DEN_SIZE_MOST": "50", "DEN_CHOICES": str(asked), **more}, self.providers)

        self.assertEqual((run(DEN_TITLE="Other"), asked.exists()), (NOT_YET, False))
        self.assertEqual((run(), self.files()), (NOT_YET, []))
        self.assertEqual([(c["id"], c["size"]) for c in json.loads(asked.read_text())], [("a", 5), ("b", 6), ("d", None)])  # Not the one over the maximum.
        self.assertEqual(run(DEN_CHOICE="b"), 0)
        self.assertEqual((self.folder / self.files()[0]).read_text(), "b")

    def test_how_a_download_is_doing(self):
        path, said, now = self.base / "going.json", io.StringIO(), [0.0]
        tell = den_provider.reporter(str(path), lambda: now[0])
        with redirect_stdout(said):
            tell(peers=2, using="Transmission")  # No percentage yet, so nothing that moves the bar.
            now[0] = 1
            tell(42.9, size=5e9, speed=3.14e6, upload=1000, peers=1, seeders=0, doing="stalled")
            now[0] = 1.5
            tell(43)  # Too soon.
            self.assertEqual(json.loads(path.read_text()), {"percent": 42, "size": 5 * 10 ** 9, "speed": 3140000, "upload": 1000, "peers": 1, "seeders": 0, "doing": "stalled", "using": "Transmission"})  # Said once.
            tell(100)  # Always.
        self.assertEqual(said.getvalue().splitlines(), ["42%, 3.1 MB/s, 1 peer", "100%"])
        self.assertEqual(json.loads(path.read_text()), {"percent": 100, "using": "Transmission"})
        for bad in ("http://me:key@host", "", " x", "a" * 31, "a\nb", 5):
            self.assertEqual(den_provider.figures({"using": bad}), {})
        self.assertEqual(den_provider.figures({"percent": 200, "size": "9", "speed": float("nan"), "upload": -1, "peers": True, "url": "x"}), {"percent": 100})
        for bad in ("http://me:key@host", "", 5, ["stalled"]):
            self.assertEqual(den_provider.figures({"doing": bad, "seeders": -1}), {})
        self.assertEqual(den_provider.figures(["no"]), {})

    def test_what_was_pressed_reaches_the_provider(self):
        path = self.base / "orders.json"
        orders = den_provider.listener(str(path))
        self.assertEqual(orders(), [])  # Nothing yet.
        path.write_text('{"do": "pause"}\n{"do": "limits", "down": 2000000, "up": null}\n{"do": "res')
        self.assertEqual(orders(), [{"do": "pause"}, {"do": "limits", "down": 2000000, "up": None}])
        with path.open("a") as f:
            f.write('ume"}\n')
        self.assertEqual((orders(), orders()), ([{"do": "resume"}], []))
        self.assertEqual(den_provider.listener()(), [])  # Tried by hand.
        for bad in (None, {}, {"do": "delete"}, {"do": ["pause"]}, {"do": "limits", "down": 5}, {"do": "limits", "up": True}, {"do": "limits", "down": "9000"}):
            self.assertIsNone(den_provider.order(bad))
        self.assertEqual(den_provider.figures({"can": ["limits", "pause", "delete", 5], "down": 1000}), {"down": 1000, "can": ["pause", "limits"]})
        self.assertEqual(den_provider.figures({"can": "pause"}), {})

    def test_the_example_with_transmission(self):
        sample = (den_provider.home("default") / "provider.py").read_text("utf-8")
        lines = sample.split("#   --- example\n")[1].split("#   --- end")[0].splitlines()
        example = "\n".join(line[4:] for line in lines)

        def run(own=(), steps=(), stops=False, pressed=()):
            calls, steps, sizes = [], list(steps), {"metadata_percent_complete": 1, "size_when_done": 100, "rate_download": 9, "rate_upload": 1, "peers_connected": 2, "name": "Film.mkv", "error": 0,
                                                   "status": "downloading", "tracker_stats": [SimpleNamespace(seeder_count=-1), SimpleNamespace(seeder_count=4)]}

            class Client:
                def __init__(self, **_):
                    pass

                def get_torrents(self, arguments):
                    return [SimpleNamespace(id=i) for i in own]

                def add_torrent(self, link, download_dir):
                    calls.append(link)
                    self.to = Path(download_dir, "Film.mkv")
                    return SimpleNamespace(id=1)

                def get_torrent(self, _):
                    now = {**sizes, **steps.pop(0)}
                    if not now["left_until_done"]:
                        self.to.write_text("film")
                    return SimpleNamespace(**now, progress=100 - now["left_until_done"])

                def __getattr__(self, name):
                    return lambda which, **more: calls.append((name, which, *([more] if more else [])))

                def remove_torrent(self, which, delete_data):
                    calls.append(("removed", which, delete_data))

            space, work = {}, tempfile.mkdtemp(dir=self.base)
            with mock.patch.dict("sys.modules", transmission_rpc=SimpleNamespace(Client=Client)), mock.patch("time.sleep", side_effect=SystemExit if stops else None), redirect_stdout(io.StringIO()), \
                    mock.patch.object(den_provider, "orders", mock.Mock(side_effect=[list(pressed), *[[]] * 9])):
                exec(example, space)
                try:
                    return Path(space["download"]({"keep": work}, {"link": "magnet:x"})).read_text(), calls
                except (RuntimeError, SystemExit) as e:
                    return type(e), calls

        pressed = [{"do": d} for d in ("pause", "resume", "check", "peers")] + [{"do": "limits", "down": 2000000, "up": None}]
        self.assertEqual(run(steps=[{"left_until_done": 0, "status": "checking"}, {"left_until_done": 9, "status": "stopped"}, {"left_until_done": 0}], pressed=pressed), ("film", [
            "magnet:x", ("stop_torrent", 1), ("start_torrent", 1), ("verify_torrent", 1), ("reannounce_torrent", 1),
            ("change_torrent", 1, {"download_limited": True, "download_limit": 2000, "upload_limited": False, "upload_limit": 0}), ("removed", 1, False)]))
        waiting = {"left_until_done": 50, "metadata_percent_complete": 0}
        self.assertEqual(run(steps=[waiting, {"left_until_done": 40, "error": 2}, {"left_until_done": 0}]), ("film", ["magnet:x", ("removed", 1, False)]))
        self.assertEqual(run(steps=[{"left_until_done": 40, "error": 3}]), (RuntimeError, ["magnet:x", ("removed", 1, False)]))
        self.assertEqual(run(steps=[waiting], stops=True), (SystemExit, ["magnet:x", ("removed", 1, False)]))
        self.assertEqual(run(own=[1]), (RuntimeError, ["magnet:x"]))  # The owner's own stays.

    def test_sign_ins(self):
        path, env = self.base / ".env", {"KEPT": "first"}
        den_provider.sign_ins(path, env)  # None is fine.
        path.write_text("# mine\n\nSTORE_EMAIL=me@example.com\nSTORE_PASSWORD='a#b = $c'\nKEPT=second\n", "utf-8")
        den_provider.sign_ins(path, env)
        self.assertEqual(env, {"KEPT": "first", "STORE_EMAIL": "me@example.com", "STORE_PASSWORD": "a#b = $c"})
        path.write_text("MY SECRET=hidden\n", "utf-8")
        with self.assertRaises(Problem) as e:
            den_provider.sign_ins(path, {})
        self.assertNotIn("hidden", str(e.exception))

    def test_the_film_in_a_folder(self):
        self.assertEqual(self.run_one([
            "d = work / 'got'; d.mkdir()", "(d / 'a.mkv').write_bytes(b'x' * 50)", "(d / 'a.en.srt').write_text('hi')",
            "(d / 'a-sample.mkv').write_bytes(b'x' * 99)", "(d / 'read me.txt').write_text('no')", "save(d)"]), 0)
        self.assertEqual(self.files(), ["Dune (2021) {imdb-tt1160419}/Dune (2021) {imdb-tt1160419}.en.srt", "Dune (2021) {imdb-tt1160419}/Dune (2021) {imdb-tt1160419}.mkv"])

    def test_every_episode_in_a_folder(self):
        self.run_one(["d = work / 'got'; d.mkdir()", "[(d / f'Other.Name.S01E0{n}.mkv').write_bytes(b'x') for n in (1, 2)]", "save(str(d))"], "series", "Show", 2010)
        self.assertEqual(self.files(), [f"Show (2010) {{imdb-tt1160419}}/Season 01/Show S01E0{n}.mkv" for n in (1, 2)])

    def test_only_the_part_of_a_show_that_was_asked_for(self):
        body = ["(Path(ask['work']).parent / 'asked').write_text(repr((ask['season'], ask['episode'], ask['have'])))",
                "[(work / f'S0{s}E0{n}.mkv').write_bytes(b'x') for s in (1, 4) for n in (1, 2)]", "save(work)"]
        show = lambda **env: self.run_one(body, "series", "Show", 2010, **env)
        def episodes():
            return [f[-10:-4] for f in self.files() if f.endswith(".mkv")]
        with self.assertRaisesRegex(Problem, "other episodes, not season 2"):
            show(DEN_SEASON="2")
        self.assertEqual(episodes(), [])
        self.assertEqual(show(DEN_SEASON="4", DEN_EPISODE="2"), 0)
        self.assertEqual(episodes(), ["S04E02"])
        self.assertEqual(show(DEN_SEASON="4"), 0)
        self.assertEqual((self.folder / "asked").read_text(), "(4, None, [(4, 2)])")
        self.assertEqual(episodes(), ["S04E01", "S04E02"])
        self.assertEqual(show(DEN_SEASON="4"), 0)  # Nothing new, so it isn't fetched again and again.
        self.assertEqual(show(), 0)
        self.assertEqual(episodes(), ["S01E01", "S01E02", "S04E01", "S04E02"])

    def test_one_over_the_maximum_is_not_saved(self):
        film = ["(work / 'a.mkv').write_bytes(b'x' * 50)", "(work / 'bonus.mkv').write_bytes(b'x')", "save(work)"]
        with self.assertRaisesRegex(Problem, "larger than your maximum"):  # Nor the bonus in its place.
            self.run_one(film, DEN_SIZE_MOST="49")
        self.assertEqual(self.files(), [])
        self.assertEqual(self.run_one(film, DEN_SIZE_MOST="50"), 0)
        self.run_one(["[(work / f'S01E0{n}.mkv').write_bytes(b'x' * n) for n in (1, 2, 3)]", "save(work)"], "series", "Show", 2010, DEN_SIZE_MOST="2")
        self.assertEqual([f[-10:] for f in self.files() if "Show" in f], ["S01E01.mkv", "S01E02.mkv"])

    def test_a_choice_is_the_title_asked_for_or_another(self):
        def other(name, asked="Dune", kind="movie", made=2021, **more):
            it = den_provider.another({"name": name, **more}, asked, kind, made, "tt1160419")
            return "unsure" if it and it.get("unsure") else it and (it["title"], it["kind"], it["year"])
        for name in ("Dune (2021), 1080p, MKV", "Dune.2021.2160p.mkv", "Dune, restored", "Dune", "Dune 2020", "Anything {imdb-tt1160419}"):
            self.assertIsNone(other(name), name)
        self.assertEqual(other("Dune Part Two (2024) 1080p"), ("Dune Part Two", None, 2024))
        self.assertEqual([other(n) for n in ("Large", "1080p, MKV", "Arrival, 1080p")], ["unsure"] * 3)
        self.assertEqual(other("Dune (1984).mkv"), ("Dune", None, 1984))
        self.assertEqual(other("Dune S01 1080p"), ("Dune", "series", None))
        self.assertIsNone(other("The.Wire.S04.1080p", "The Wire", "series", 2002))
        self.assertIsNone(other("The Wire Season 4 (2006)", "The Wire", "series", 2002))
        self.assertEqual(other("Fargo (1996)", "Fargo", "series", 2014), ("Fargo", None, 1996))
        self.assertIsNone(other("Dune Part Two", exact=True))
        self.assertEqual(other("Dune", exact=False, title="Dune World", category="series", year=2000), ("Dune World", "series", 2000))

    def picked(self, body, own=None, kind="movie", title="Fargo", **more):
        """Picks one from the list. Without den_worker.py nobody answers, so there is no DEN_RESULT."""
        return self.run_one(body, kind, title, 2014, DEN_CHOICE="one", DEN_OWN=json.dumps(own) if own else "", **more)

    EPISODES = ["[(work / f'Fargo.S01E0{n}.mkv').write_bytes(b'x' * n) for n in (1, 2)]", "save(work)"]

    def test_another_title_is_saved_under_its_own_name(self):
        self.picked(["(work / 'a.mkv').write_bytes(b'x')", "save(work / 'a.mkv')"], {"title": "Arrival", "kind": None, "year": 2016, "imdb": ""})
        self.assertEqual(self.files(), ["Arrival (2016)/Arrival (2016).mkv"])

    def test_a_show_picked_for_a_film_keeps_every_episode(self):
        self.picked(self.EPISODES, {"title": "The Wire", "kind": None, "year": None, "imdb": "tt0306414"})
        self.assertEqual(self.files(), [f"The Wire {{imdb-tt0306414}}/Season 01/The Wire S01E0{n}.mkv" for n in (1, 2)])

    def test_the_files_say_what_it_is_when_the_name_does_not(self):
        self.picked(self.EPISODES)
        self.assertEqual(self.files(), [f"Fargo/Season 01/Fargo S01E0{n}.mkv" for n in (1, 2)])  # Without the film's year and ID.
        self.picked(["(work / 'Fargo.1996.mkv').write_bytes(b'x')", "save(work / 'Fargo.1996.mkv')"], kind="series")
        self.assertIn("Fargo (1996)/Fargo (1996).mkv", self.files())

    def test_a_name_that_says_too_little_leaves_it_to_the_file(self):
        unsure = {"title": "Large", "kind": None, "year": None, "imdb": "", "unsure": True}
        for file in ("Arrival.2016.1080p.mkv", "x8841.mkv"):
            self.picked([f"(work / {file!r}).write_bytes(b'x')", f"save(work / {file!r})"], unsure)
        self.assertEqual(self.files(), ["Arrival (2016)/Arrival (2016).mkv", "Fargo (2014) {imdb-tt1160419}/Fargo (2014) {imdb-tt1160419}.mkv"])

    def test_a_film_with_numbered_extras_is_a_film(self):
        self.picked(["(work / 'a.mkv').write_bytes(b'x' * 9)", "(work / 'Making of S01E01.mkv').write_bytes(b'x')", "(work / 'Making of S01E02.mkv').write_bytes(b'x')", "save(work)"])
        self.assertEqual(self.files(), ["Fargo (2014) {imdb-tt1160419}/Fargo (2014) {imdb-tt1160419}.mkv"])

    def test_episodes_are_never_saved_as_a_film_nobody_picked(self):
        with self.assertRaisesRegex(Problem, "several episodes, not a movie"):
            self.run_one(self.EPISODES)
        self.assertEqual(self.files(), [])

    def test_the_maximum_is_for_each_episode_of_a_pack(self):
        asked = self.base / "choices.json"
        self.run_one(["return [{'id': n, 'name': n, 'size': 20, **more} for n, more in (('Fargo S01', {}), ('Fargo S02', {'episodes': 10}), ('Fargo S03', {'episodes': 2}), ('Fargo (2014)', {}))]"],
                     title="Fargo", year=2014, DEN_SIZE_MOST="5", DEN_CHOICES=str(asked))
        self.assertEqual([c["id"] for c in json.loads(asked.read_text())], ["Fargo S01", "Fargo S02"])

    def test_its_folder_can_hold_more_code(self):
        (self.providers / "custom" / "mine").mkdir(parents=True)
        (self.providers / "custom" / "mine" / "made_up_helper.py").write_text("SIZE = 7\n")
        self.run_one(["import made_up_helper", "(work / 'a.mkv').write_bytes(b'x' * made_up_helper.SIZE)", "save(work)"])
        self.assertEqual((self.folder / self.files()[0]).stat().st_size, 7)

    @unittest.skipUnless(importlib.util.find_spec("pip"), "pip isn't here")
    def test_its_own_packages(self):
        body = ["import made_up_package", "(work / 'a.mkv').write_bytes(b'x' * made_up_package.SIZE)", "save(work)"]
        with self.assertRaisesRegex(Problem, "needs the package made_up_package.*--install mine"):
            self.run_one(body)
        home = self.providers / "custom" / "mine"
        with zipfile.ZipFile(home / "made_up_package-1.0-py3-none-any.whl", "w") as wheel:  # Made here, so nothing is downloaded.
            wheel.writestr("made_up_package.py", "SIZE = 9\n")
            wheel.writestr("made_up_package-1.0.dist-info/METADATA", "Metadata-Version: 2.1\nName: made_up_package\nVersion: 1.0\n")
            wheel.writestr("made_up_package-1.0.dist-info/WHEEL", "Wheel-Version: 1.0\nGenerator: den\nRoot-Is-Purelib: true\nTag: py3-none-any\n")
            wheel.writestr("made_up_package-1.0.dist-info/RECORD", "")
        (home / "requirements.txt").write_text("# What it needs\n./made_up_package-1.0-py3-none-any.whl\n")
        quiet, run = {"stdout": subprocess.DEVNULL, "stderr": subprocess.DEVNULL}, subprocess.run
        with redirect_stdout(io.StringIO()), mock.patch.object(subprocess, "run", lambda *a, **k: run(*a, **k, **quiet)):
            den_provider.install("mine", self.providers)
            importlib.invalidate_caches()  # Den runs each provider in a new process.
            self.run_one(body)
            self.assertEqual((self.folder / self.files()[0]).stat().st_size, 9)
            (home / "requirements.txt").write_text("./gone-1.0-py3-none-any.whl\n")
            with self.assertRaisesRegex(Problem, "couldn't be installed"):
                den_provider.install("mine", self.providers)
        self.assertTrue((home / "packages" / "made_up_package.py").is_file())  # Those that worked stay.
        self.assertFalse((home / "packages.new").exists())

    def test_a_provider_says_whether_it_takes_magnet_links(self):
        self.run_one(["pass"])
        code = self.providers / "custom" / "mine" / "provider.py"
        self.assertFalse(den_provider.magnets("mine", self.providers))
        code.write_text("# MAGNETS = True\n")
        self.assertFalse(den_provider.magnets("mine", self.providers))
        code.write_text("import os\nMAGNETS = True\n")
        self.assertTrue(den_provider.magnets("mine", self.providers))
        self.assertFalse(den_provider.magnets("gone", self.providers))
        self.assertFalse(den_provider.magnets("default"))  # It only gets films from two websites.

    def test_a_file_from_elsewhere_is_copied_not_moved(self):
        film = self.base / "film.mkv"
        film.write_bytes(b"x")
        self.run_one([f"save({str(film)!r})"])
        self.assertTrue(film.exists())
        self.assertEqual(len(self.files()), 1)

    def test_what_goes_wrong_is_said_without_its_words(self):
        for body, said in ((["save(work / 'gone.mkv')"], "gave a file that isn't there"), (["save(work)"], "gave no video"),
                           (["raise OSError('s3cret')"], r"failed \(OSError, line 5\)"), (["return ("], "failed \\(SyntaxError")):
            with self.assertRaisesRegex(Problem, said) as e:
                self.run_one(body)
            self.assertNotIn("s3cret", str(e.exception))
            self.assertEqual(list(self.folder.iterdir()), [])


if __name__ == "__main__":
    unittest.main()
