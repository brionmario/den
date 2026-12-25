"""Run from server/: python3 -m unittest"""
import io
import os
import tempfile
import unittest
from contextlib import redirect_stdout
from pathlib import Path
from unittest import mock

import den_find
import den_server


class NameTest(unittest.TestCase):
    """The same cases as web/lib/names.test.ts."""

    def test_movies(self):
        for path, title, year in (
            ("Tears of Steel (2012).mov", "Tears of Steel", 2012), ("Blade.Runner.2049.2017.1080p.BluRay.x264.mkv", "Blade Runner 2049", 2017),
            ("2012 (2009).mkv", "2012", 2009), ("1917.2019.2160p.mkv", "1917", 2019), ("Heat (1995)/heat-disc1.mkv", "Heat", 1995),
            ("Mr. Nobody (2009).mkv", "Mr. Nobody", 2009), ("Some.Film.1080p.WEB-DL.mkv", "Some Film", None), ("Holiday video.mp4", "Holiday video", None), ("1984.mkv", "1984", None),
        ):
            self.assertEqual(den_find.parse(path)[:5], ("movie", title, year, None, None), path)

    def test_episodes(self):
        for path, *want in (
            ("The.Wire.S01E02.720p.mkv", "The Wire", None, 1, 2), ("The Wire/Season 1/S01E02 - The Detail.mkv", "The Wire", None, 1, 2),
            ("Fargo (2014)/Season 02/02 - Before the Law.mkv", "Fargo", 2014, 2, 2), ("Show/Specials/Episode 3.mkv", "Show", None, 0, 3),
            ("Show 3x04.avi", "Show", None, 3, 4), ("Doctor Who (2005) - s10e12.mkv", "Doctor Who", 2005, 10, 12),
        ):
            self.assertEqual(den_find.parse(path)[:5], ("series", *want), path)

    def test_names_that_are_the_same(self):
        self.assertEqual(den_find.parse("Dune {imdb-tt1160419}/Dune.mkv").imdb, "tt1160419")
        self.assertEqual(den_find.key("Am\u00e9lie & Friend's"), den_find.key("amelie and friends"))
        self.assertEqual(den_find.key("Dune: Part Two"), den_find.key("Dune.Part.Two"))


class FindTest(unittest.TestCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.base = Path(tmp.name).resolve()
        self.look, self.folder = self.base / "look", self.base / "Den"
        self.look.mkdir()
        self.folder.mkdir()

    def put(self, name, size=10, root=None, age=1000):
        path = (root or self.look) / name
        path.parent.mkdir(parents=True, exist_ok=True)
        path.write_bytes(name.encode()[:1] * size)
        then = den_find.time.time() - age
        os.utime(path, (then, then))
        return path

    def find(self, title="Dune", year=2021, kind="movie", wanted="tt1160419", **env):
        """(how it ended, what it printed)"""
        out = io.StringIO()
        with redirect_stdout(out):
            code = den_find.main({"DEN_TITLE": title, "DEN_YEAR": str(year or ""), "DEN_KIND": kind, "DEN_ID": wanted,
                                  "DEN_FOLDER": str(self.folder), "DEN_LOOK_IN": str(self.look), **env})
        return code, out.getvalue()

    def copied(self):
        return sorted(p.relative_to(self.folder).as_posix() for p in self.folder.rglob("*") if p.is_file())

    def test_a_film_is_copied_with_its_subtitles(self):
        (self.folder / "Movies").mkdir()
        film = self.put("Dune.2021.1080p/Dune.2021.1080p.mkv", 5000)
        for name in ("Dune.2021.1080p/Dune.2021.1080p.en.srt", "Dune.2021.1080p/other.srt", "Dune.2021.1080p/Dune.2021.trailer.mkv", "Dune.1984.mkv", "Dune Part Two (2024).mkv"):
            self.put(name, 9000)
        for how in (True, False):  # Cloned where the disk can, and copied in full.
            with self.subTest(clone=how), mock.patch.object(den_find, "clone", den_find.clone if how else lambda *a: False):
                code, said = self.find()
                self.assertEqual((code, said.splitlines()[-1]), (0, "100%"))
                name = "Movies/Dune (2021) {imdb-tt1160419}/Dune (2021) {imdb-tt1160419}"
                self.assertEqual(self.copied(), [name + ".en.srt", name + ".mkv"])
                self.assertEqual((self.folder / (name + ".mkv")).read_bytes(), film.read_bytes())
                self.assertTrue(film.exists())
                for p in self.copied():
                    (self.folder / p).unlink()

    def test_den_knows_what_was_copied(self):
        self.put("The Wire/Season 1/S01E02.mkv")
        self.put("the.wire.s01e02.720p.mkv", 50)
        self.put("The.Wire.S02E01.mkv")
        self.put("The Wire (2002).mkv")  # A film.
        self.assertEqual(self.find("The Wire", 2002, "series", "tt0306414")[0], 0)
        self.assertEqual([(n.kind, n.title, n.season, n.episode, n.imdb) for n in map(den_find.parse, self.copied())],
                         [("series", "The Wire", 1, 2, "tt0306414"), ("series", "The Wire", 2, 1, "tt0306414")])
        self.assertEqual([i["size"] for i in den_server.Library([str(self.folder)]).list()], [50, 10])

    def test_only_the_part_of_a_show_that_was_asked_for(self):
        for at in ("S01E01", "S04E01", "S04E02"):
            self.put(f"The.Wire.{at}.mkv")
        wire = lambda **env: self.find("The Wire", 2002, "series", "tt0306414", **env)
        episodes = lambda: [f[-10:-4] for f in self.copied()]
        self.assertEqual(wire(DEN_SEASON="4", DEN_EPISODE="2")[0], 0)
        self.assertEqual(episodes(), ["S04E02"])
        self.assertIn("already", wire(DEN_SEASON="4", DEN_EPISODE="2")[1])
        self.assertEqual(wire(DEN_SEASON="4")[0], 0)
        self.assertEqual(episodes(), ["S04E01", "S04E02"])
        code, said = wire(DEN_SEASON="4")  # So the store is asked for the rest of it.
        self.assertEqual((code, "already" in said), (den_find.NOT_YET, True))
        self.assertEqual(wire(DEN_SEASON="2")[0], den_find.NOT_YET)
        self.assertEqual(wire(DEN_SEASON="", DEN_EPISODE="")[0], 0)
        self.assertEqual(episodes(), ["S01E01", "S04E01", "S04E02"])

    def test_a_disc_without_episode_numbers_is_reported(self):
        wire = lambda: self.find("The Wire", 2002, "series", "tt0306414")
        for other in ("The Wire (2002).mkv", "THE_OFFICE_S1_D1/title_t00.mkv", "The Wire (1990)/title_t00.mkv", "The Wire/trailer.mkv"):
            self.put(other)  # A film, another show, another year and an extra.
        self.assertEqual(wire(), (den_find.NOT_YET, "Not found in the folders Den looks in.\n"))
        for name in ("THE_WIRE_S1_D1/title_t00.mkv", "The Wire Season 1 Disc 2/title_t01.mkv", "The Wire/Season 1/title_t02.mkv", "THE_WIRE_S1_D3_t03.mkv", "The Wire/DVD 4/title_t04.mkv"):
            with self.subTest(name=name):
                path = self.put(name)
                code, said = wire()
                self.assertEqual((code, said), (den_find.NOT_YET, f"Found 1 video of this show, such as {path.name}, but not which episode. Name each like The Wire S01E02.mkv.\n"))
                path.unlink()
        self.put("THE_WIRE_S1_D1/title_t00.mkv")
        self.put("THE_WIRE_S1_D1/title_t01.mkv")
        self.assertIn("Found 2 videos of this show, such as title_t00.mkv,", wire()[1])
        self.assertEqual(self.copied(), [])
        self.put("The Wire/Season 1/02 - The Detail.mkv")  # Named, so it is copied.
        self.assertEqual(wire()[0], 0)
        self.assertEqual(len(self.copied()), 1)

    def test_windows_drives_are_looked_in_but_not_the_one_it_is_on(self):
        system, other = "X:\\", self.base / "other"  # Not C:, where the tests' own folder can be.
        self.put("Dune (2021).mkv", root=other / "Films")
        self.put("Dune (2021).mkv", 99, root=other / "$RECYCLE.BIN")
        with mock.patch.object(den_find, "drives", lambda: [system, str(other)]), mock.patch.object(den_find.Path, "is_dir", lambda p: True):
            roots, chosen = den_find.places({"SystemDrive": "x:"})
        self.assertEqual((other in roots, Path(system) in roots, chosen), (True, False, False))
        self.assertEqual([p.parent.name for p, _ in den_find.videos([other], set(), [])], ["Films"])

    def test_it_never_guesses(self):
        self.put("Dune.1984.mkv")
        self.assertEqual(self.find(), (den_find.NOT_YET, "Not found in the folders Den looks in.\n"))
        self.put("Dune.mkv")
        code, said = self.find()
        self.assertEqual(code, den_find.NOT_YET)
        self.assertIn("Found Dune.mkv, but its name has no year", said)
        self.put("Dune {imdb-tt0087182}.mkv")  # Another film's ID.
        self.assertEqual(self.find()[0], den_find.NOT_YET)
        self.assertEqual(self.copied(), [])

    def test_what_is_already_shared_or_hidden_is_left_out(self):
        self.folder = self.look / "Den"
        self.folder.mkdir()
        other = self.look / "Other"
        for where in (self.folder, other, self.look / ".Trash", self.look / "Mac.backup"):
            self.put("Dune (2021).mkv", root=where)
        outside = self.put("Dune (2021).mkv", root=self.base / "outside")
        (self.look / "Dune.2021.mkv").symlink_to(outside)
        self.assertEqual(self.find(DEN_FOLDERS=os.pathsep.join([str(self.folder), str(other)]))[0], den_find.NOT_YET)

    def test_one_still_downloading_waits(self):
        self.put("Dune (2021).mkv", age=5)
        self.assertEqual(self.find()[0], den_find.UNFINISHED)
        self.assertEqual(self.copied(), [])

    def test_a_copy_that_can_not_finish_leaves_nothing(self):
        self.put("Dune (2021).mkv")
        full = mock.Mock(return_value=mock.Mock(free=5))
        with mock.patch.object(den_find, "clone", lambda *a: False), mock.patch.object(den_find.shutil, "disk_usage", full):
            with self.assertRaisesRegex(den_find.Problem, "enough space"):
                self.find()
        self.assertEqual(self.copied(), [])

    def test_a_title_can_not_leave_the_folder(self):
        for title in ("../../out", "/etc/x", "..", "a" * 400, 'What? "Now": \x00Then'):
            to = den_find.target(self.folder, "movie", title, 2020, "x/../../y", (None, None), ".mkv")
            self.assertEqual(to.parent.parent, self.folder)
            self.assertNotIn("..", to.parts)
            self.assertLess(len(to.name.encode()), 240)


if __name__ == "__main__":
    unittest.main()
