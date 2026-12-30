import json
import subprocess
import tempfile
import time
import unittest
from pathlib import Path
from unittest import mock

import den_convert as dc
import den_server as fs


class ReadTest(unittest.TestCase):
    def test_reads_the_video_and_the_sound_that_plays_by_itself(self):
        said = {"format": {"duration": "61.5"}, "streams": [
            {"index": 0, "codec_type": "video", "codec_name": "mjpeg", "disposition": {"attached_pic": 1}},
            {"index": 1, "codec_type": "video", "codec_name": "hevc", "height": 1080},
            {"index": 2, "codec_type": "audio", "codec_name": "dts", "channels": 6, "tags": {"language": "fre", "title": "Commentary"}},
            {"index": 3, "codec_type": "audio", "codec_name": "ac3", "disposition": {"default": 1}}]}
        self.assertEqual(dc.Converter.read(said), {"video": "hevc", "audio": "ac3", "length": 61.5, "height": 1080, "tracks": [1, 3], "sounds": [
            {"track": 2, "lang": "fre", "title": "Commentary", "channels": 6, "default": False}, {"track": 3, "lang": "", "title": "", "channels": 0, "default": True}],
            "subtitles": []})
        for nothing in ({}, {"streams": said["streams"]}, {"streams": said["streams"][2:], "format": said["format"]}):
            self.assertIsNone(dc.Converter.read(nothing))

    def test_lists_subtitles_that_are_words(self):
        said = {"streams": [
            {"index": 0, "codec_type": "video", "codec_name": "h264", "duration": "9"},
            {"index": 1, "codec_type": "subtitle", "codec_name": "hdmv_pgs_subtitle", "tags": {"language": "eng"}},
            {"index": 2, "codec_type": "subtitle", "codec_name": "ass", "tags": {"language": "eng", "title": "Signs"}, "disposition": {"forced": 1}},
            {"index": 3, "codec_type": "subtitle", "codec_name": "subrip"}]}
        self.assertEqual(dc.Converter.read(said)["subtitles"], [
            {"track": 2, "lang": "eng", "title": "Signs", "forced": True, "sdh": False},
            {"track": 3, "lang": "", "title": "", "forced": False, "sdh": False}])

    def test_lists_the_whole_video(self):
        lines = dc.Converter.playlist({"length": 15.5}).splitlines()
        self.assertEqual([x for x in lines if not x.startswith("#EXT-X")][1:], ["#EXTINF:6.000,", "0.ts", "#EXTINF:6.000,", "1.ts", "#EXTINF:3.500,", "2.ts"])
        self.assertEqual(dc.Converter.playlist({"length": 12.03}).count("#EXTINF"), 2)


@unittest.skipUnless(dc.Converter.able(), "needs ffmpeg")
class ConvertTest(unittest.TestCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.base = Path(tmp.name)
        for name, seconds in (("a.avi", 200), ("b.avi", 5)):
            subprocess.run(["ffmpeg", "-v", "error", "-f", "lavfi", "-i", f"testsrc=s=160x120:r=24000/1001:d={seconds}", "-f", "lavfi", "-i", f"sine=d={seconds}",
                            "-c:v", "mpeg4", "-c:a", "ac3", str(self.base / name)], check=True, stdin=subprocess.DEVNULL)
        self.heard = []
        self.converter = dc.Converter(lambda who, change: self.heard.append((who, change)))
        self.addCleanup(self.converter.stop)
        self.path = self.base / "a.avi"
        self.about = self.converter.about(self.path)

    def starts(self, piece):
        file = self.base / "piece.ts"
        file.write_bytes(piece)
        said = json.loads(subprocess.run(["ffprobe", "-v", "error", "-show_streams", "-of", "json", str(file)], capture_output=True).stdout)
        return {s["codec_name"]: float(s["start_time"]) for s in said["streams"]}

    def test_makes_pieces_in_order_and_after_a_skip(self):
        self.assertEqual((self.about["video"], self.about["audio"]), ("mpeg4", "ac3"))
        for n in (0, 1, 20, 21, 2):
            found = self.starts(self.converter.piece("tv", self.path, self.about, n))
            self.assertEqual(set(found), {"h264", "aac"})
            self.assertAlmostEqual(found["h264"], n * dc.PIECE, delta=0.06)
        self.assertEqual(sum(c for _, c in self.heard), 1)
        self.assertIsNone(self.converter.piece("tv", self.path, self.about, 90))  # Past the end.

    def test_starts_again_with_another_sound(self):
        path = self.base / "two.mkv"
        subprocess.run(["ffmpeg", "-v", "error", "-f", "lavfi", "-i", "testsrc=s=160x120:d=20", "-f", "lavfi", "-i", "sine=d=20", "-f", "lavfi", "-i", "anullsrc=d=20",
                        "-map", "0", "-map", "1", "-map", "2", "-t", "20", "-c:v", "mpeg4", "-c:a", "ac3", str(path)], check=True, stdin=subprocess.DEVNULL)
        about = self.converter.about(path)
        self.assertEqual([s["track"] for s in about["sounds"]], [1, 2])
        self.assertIsNone(self.converter.hearing(about, 0))

        def loud(piece):
            (self.base / "loud.ts").write_bytes(piece)
            said = subprocess.run(["ffmpeg", "-i", str(self.base / "loud.ts"), "-af", "volumedetect", "-vn", "-f", "null", "-"], capture_output=True, text=True, stdin=subprocess.DEVNULL).stderr
            return float(said.split("max_volume:")[1].split()[0]) > -60
        for sound, heard in ((about, True), (self.converter.hearing(about, 2), False), (about, True)):
            self.assertEqual(loud(self.converter.piece("tv", path, sound, 1)), heard)
        self.assertEqual(len(self.converter.runs), 1)

    @unittest.skipUnless(dc.CAN_WAIT, "only where a program can be held")
    def test_waits_when_far_ahead_and_clears_what_was_watched(self):
        with mock.patch.multiple(dc, AHEAD=3, RESUME=2):
            self.converter.piece("tv", self.path, self.about, 0)
            run = next(iter(self.converter.runs.values()))
            for _ in range(100):
                run.tend()
                if run.waits or run.process.poll() is not None:
                    break
                time.sleep(0.02)
            run.at = 9
            run.tend()
            self.assertFalse(any((run.folder / f"{n}.ts").exists() for n in range(9 - dc.BEHIND)))
        self.converter.stop()
        self.assertFalse(run.folder.exists())
        self.assertIsNotNone(run.process.poll())
        self.assertEqual(self.heard, [("tv", 1), ("tv", -1)])

    def test_does_no_more_than_it_should_at_a_time(self):
        for who in range(dc.MOST):
            self.assertTrue(self.converter.piece(who, self.path, self.about, 0))
        with self.assertRaises(dc.Busy):
            self.converter.piece("more", self.path, self.about, 0)
        self.converter.runs[(0, str(self.path))].asked -= 60
        self.assertTrue(self.converter.piece("more", self.path, self.about, 0))
        self.assertEqual(len(self.converter.runs), dc.MOST)


@unittest.skipUnless(dc.Converter.able(), "needs ffmpeg")
class SubtitlesTest(unittest.TestCase):
    def test_reads_them_in_a_video_and_beside_it(self):
        with tempfile.TemporaryDirectory() as tmp:
            base = Path(tmp)
            (base / "a.srt").write_text("1\n00:00:01,000 --> 00:00:02,000\nHello\n")
            for args in (["-i", "a.srt", "a.ass"], ["-f", "lavfi", "-i", "testsrc=s=160x120:d=4", "-i", "a.srt", "-map", "0", "-map", "1",
                         "-c:v", "mpeg4", "-c:s", "copy", "-metadata:s:s:0", "language=eng", "v.mkv"]):
                subprocess.run(["ffmpeg", "-v", "error", *args], check=True, cwd=base, stdin=subprocess.DEVNULL)
            converter = dc.Converter()
            self.assertEqual([(s["track"], s["lang"]) for s in converter.about(base / "v.mkv")["subtitles"]], [(1, "eng")])
            for name, track in (("v.mkv", 1), ("a.ass", None), ("a.srt", None)):
                said = converter.subtitles(base / name, track)
                self.assertTrue(said.startswith(b"WEBVTT"))
                self.assertIn(b"00:01.000 --> 00:02.000\nHello", said)
            with mock.patch.object(dc.subprocess, "run", side_effect=AssertionError("read again")):
                self.assertTrue(converter.subtitles(base / "v.mkv", 1))
            (base / "bad.ass").write_text("not subtitles")
            self.assertIsNone(converter.subtitles(base / "bad.ass"))
            self.assertIsNone(converter.subtitles(base / "gone.ass"))


class ServeTest(unittest.TestCase):
    def setUp(self):
        import test_den_server as t
        self.t = next(c for c in vars(t).values() if isinstance(c, type) and hasattr(c, "film") and hasattr(c, "ask"))("test_needs_the_token")
        self.t.setUp()
        self.addCleanup(self.t.doCleanups)
        self.film = f"/file/{self.t.film()['id']}"

    def test_needs_a_paired_device_and_a_video(self):
        for what in ("about", "index.m3u8", "0.ts", "2.vtt", "subtitles.vtt"):
            self.assertEqual(self.t.ask("GET", f"{self.film}/play/{what}", token=False)[0].status, 401)
            self.assertEqual(self.t.ask("GET", f"/file/{'0' * 24}/play/{what}")[0].status, 404)
        # Its bytes aren't a video, so there is nothing to convert.
        self.assertEqual(json.loads(self.t.ask("GET", f"{self.film}/play/about")[1]), {"convert": False})
        self.assertEqual(self.t.ask("GET", f"{self.film}/play/index.m3u8")[0].status, 404)

    def test_gives_the_list_and_the_pieces(self):
        about = {"video": "mpeg4", "audio": None, "length": 9, "height": 400, "tracks": [0], "sounds": [{"track": 1, "lang": "eng", "title": "", "channels": 2, "default": False}], "subtitles": [{"track": 2, "lang": "eng", "title": "", "forced": False, "sdh": False}]}
        with mock.patch.object(fs.Converter, "about", return_value=about), mock.patch.object(fs.Converter, "piece", side_effect=[b"piece", None, fs.Busy, b"other"]) as piece:
            self.assertEqual(json.loads(self.t.ask("GET", f"{self.film}/play/about")[1]), {"convert": True, "video": "mpeg4", "audio": None, "sounds": about["sounds"], "subtitles": about["subtitles"]})
            r, data = self.t.ask("GET", f"{self.film}/play/index.m3u8")
            self.assertEqual((r.getheader("Content-Type"), data.count(b".ts")), ("application/vnd.apple.mpegurl", 2))
            self.assertEqual([(r.status, d) for r, d in [self.t.ask("GET", f"{self.film}/play/0.ts")]], [(200, b"piece")])
            self.assertEqual([self.t.ask("GET", f"{self.film}/play/1.ts")[0].status for _ in range(2)], [404, 503])
            self.assertEqual(self.t.ask("GET", f"{self.film}/play/1/0.ts")[1], b"other")
            self.assertEqual(piece.call_args.args[2]["tracks"], [0, 1])
            self.assertEqual([self.t.ask("GET", f"{self.film}/play/{what}")[0].status for what in ("1/index.m3u8", "2/index.m3u8", "2/0.ts", "1/about")], [200, 404, 404, 404])
            with mock.patch.object(fs.Converter, "subtitles", side_effect=[b"WEBVTT", None]) as read:
                r, data = self.t.ask("GET", f"{self.film}/play/2.vtt")
                self.assertEqual((r.getheader("Content-Type"), data), ("text/vtt; charset=utf-8", b"WEBVTT"))
                self.assertEqual([self.t.ask("GET", f"{self.film}/play/{what}")[0].status for what in ("2.vtt", "0.vtt", "subtitles.vtt")], [404] * 3)
                self.assertEqual(read.call_count, 2)


if __name__ == "__main__":
    unittest.main()
