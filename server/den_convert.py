"""Converts a video while it is watched, for a browser that can't play the file as it is.

Browsers play little besides MP4 with H.264, so for the rest ffmpeg makes H.264 and AAC in pieces of PIECE seconds, and the
browser gets a playlist of them (HLS). The playlist lists the whole video at once, so the seek bar is right from the start.
A piece that is asked for is made on the spot, and those after it follow. Skipping starts ffmpeg again from there.

The file itself is only read. The pieces are in a temporary folder, a few minutes of them at most, and go when nobody has
asked for one for a while. Subtitles, in the video or beside it, are given as WebVTT, the only kind a browser shows.
Without ffmpeg and ffprobe on this computer nothing is converted. Standard library only.
"""
import json
import math
import shutil
import signal
import subprocess
import sys
import tempfile
import threading
import time
from pathlib import Path

PIECE = 6  # Seconds in each.
AHEAD, RESUME = 15, 8  # Pieces to make before it waits, and how few are left when it goes on.
BEHIND = 5  # Pieces kept for a short skip back.
IDLE = 90  # Seconds without a request before it is given up. A paused player that goes on starts it again.
WAIT = 25  # Seconds a piece may take. The first after a skip takes the longest.
MOST = 3  # At a time.
FOLDER = "den-play-"
TEXT = {"subrip", "ass", "ssa", "mov_text", "webvtt", "text"}  # Subtitles that are words. The others are pictures.
READING = 600  # Seconds to read a track of subtitles: they are spread over the whole video.
CAN_WAIT = hasattr(signal, "SIGSTOP")  # Not on Windows, where it makes the whole rest at once.


class Busy(Exception):
    """As many are converted as this computer should do at a time."""


class Run:
    """One ffmpeg, making pieces from `first` on."""

    def __init__(self, command, first, tracks):
        self.first = self.at = first
        self.tracks = tracks
        self.asked = time.monotonic()
        self.waits = False
        self.folder = Path(tempfile.mkdtemp(prefix=FOLDER))
        try:
            self.process = subprocess.Popen(command(first), cwd=self.folder, stdin=subprocess.DEVNULL, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
        except OSError:
            shutil.rmtree(self.folder, ignore_errors=True)
            raise

    def made(self):
        """The last piece that is whole: ffmpeg gives each its name once it is."""
        return max((int(p.stem) for p in self.folder.glob("*.ts")), default=self.first - 1)

    def reaches(self, n):
        """Whether waiting for it is better than starting again there."""
        return (self.folder / f"{n}.ts").is_file() or n > self.made() and n >= self.first and (n <= self.made() + 3 or self.process.poll() is not None)

    def tend(self):
        """Holds ffmpeg back when it is far ahead, and clears what was watched."""
        made = self.made()
        for p in self.folder.glob("*.ts"):
            if int(p.stem) < self.at - BEHIND:
                p.unlink(missing_ok=True)
        if CAN_WAIT and self.process.poll() is None and (made - self.at < RESUME if self.waits else made - self.at > AHEAD):
            self.waits = not self.waits
            self.process.send_signal(signal.SIGSTOP if self.waits else signal.SIGCONT)

    def stop(self):
        if self.process.poll() is None:
            self.process.kill()
        self.process.wait()
        shutil.rmtree(self.folder, ignore_errors=True)


class Converter:
    def __init__(self, watching=lambda who, change: None):
        """`watching` hears who started (1) and stopped (-1)."""
        self.watching = watching
        self.lock = threading.Lock()
        self.runs = {}  # (who, path) to its Run.
        self.known = {}  # What is in each file, until it changes.
        self.texts = {}  # Subtitles that were read: a lock and the words of each.
        self.encoder = None
        self.tending = None

    @staticmethod
    def able():
        return bool(shutil.which("ffmpeg") and shutil.which("ffprobe"))

    def about(self, path):
        """What is in the file: the formats of its video and sound, each sound and subtitles in it, its length in seconds and its height. None when it can't be converted."""
        if not self.able():
            return None
        try:
            stat = path.stat()
        except OSError:
            return None
        mark = (str(path), stat.st_mtime_ns, stat.st_size)
        if mark not in self.known:
            try:
                done = subprocess.run(["ffprobe", "-v", "error", "-protocol_whitelist", "file", "-show_streams", "-show_format", "-of", "json", f"file:{path}"],
                                      stdin=subprocess.DEVNULL, capture_output=True, timeout=30)
                found = self.read(json.loads(done.stdout or b"{}"))
            except (OSError, ValueError, subprocess.TimeoutExpired):
                return None
            if len(self.known) > 500:
                self.known.clear()
            self.known[mark] = found
        return self.known[mark]

    @staticmethod
    def read(said):
        def seconds(given):
            try:
                n = float(given.get("duration"))
            except (TypeError, ValueError):
                return 0
            return n if math.isfinite(n) and n > 0 else 0

        streams = said.get("streams", [])
        # A cover picture is a video too, as far as ffprobe is concerned.
        video = next((s for s in streams if s.get("codec_type") == "video" and not s.get("disposition", {}).get("attached_pic")), None)
        sounds = [s for s in streams if s.get("codec_type") == "audio"]
        sound = next((s for s in sounds if s.get("disposition", {}).get("default")), sounds[0] if sounds else None)
        length = video and (seconds(video) or seconds(said.get("format", {})))
        if not length:
            return None
        return {"video": video.get("codec_name"), "audio": sound and sound.get("codec_name"), "length": length,
                "height": video.get("height") or 0, "tracks": [s["index"] for s in (video, sound) if s],
                "sounds": [{"track": s["index"], "lang": s.get("tags", {}).get("language", ""), "title": s.get("tags", {}).get("title", ""),
                            "channels": s.get("channels") or 0, "default": s is sound} for s in sounds],
                "subtitles": [{"track": s["index"], "lang": s.get("tags", {}).get("language", ""), "title": s.get("tags", {}).get("title", ""),
                               "forced": bool(s.get("disposition", {}).get("forced")), "sdh": bool(s.get("disposition", {}).get("hearing_impaired"))}
                              for s in streams if s.get("codec_type") == "subtitle" and s.get("codec_name") in TEXT]}

    @staticmethod
    def hearing(about, track):
        """The same video with another of its sounds. None when it has no such sound."""
        if not any(s["track"] == track for s in about["sounds"]):
            return None
        return {**about, "tracks": [about["tracks"][0], track]}

    def subtitles(self, path, track=None):
        """A track of subtitles in a video, or a subtitle file, as WebVTT. None when it can't be read."""
        if not self.able():
            return None
        try:
            stat = path.stat()
        except OSError:
            return None
        mark = (str(path), stat.st_mtime_ns, stat.st_size, track)
        with self.lock:
            if mark not in self.texts and len(self.texts) >= 20:
                self.texts.pop(next(iter(self.texts)))
            kept = self.texts.setdefault(mark, {"lock": threading.Lock(), "words": None})
        with kept["lock"]:  # Asked for twice, it is read once.
            if kept["words"] is None:
                kind = [] if track is not None else ["-f", "ass" if path.suffix.lower() in (".ass", ".ssa") else "srt"]
                try:
                    done = subprocess.run(["ffmpeg", "-v", "quiet", "-nostdin", "-protocol_whitelist", "file", *kind, "-i", f"file:{path}",
                                           "-map", "0:s:0" if track is None else f"0:{track}", "-f", "webvtt", "pipe:1"],
                                          stdin=subprocess.DEVNULL, capture_output=True, timeout=READING)
                except (OSError, subprocess.TimeoutExpired):
                    return None
                if done.returncode == 0 and b"-->" in done.stdout:  # Of a broken file it makes an empty one.
                    kept["words"] = done.stdout
            return kept["words"]

    @staticmethod
    def playlist(about):
        length = about["length"]
        count = max(1, math.ceil(length / PIECE - 0.01))  # Not one for a last frame or two.
        lines = ["#EXTM3U", "#EXT-X-VERSION:3", f"#EXT-X-TARGETDURATION:{PIECE + 1}", "#EXT-X-MEDIA-SEQUENCE:0", "#EXT-X-PLAYLIST-TYPE:VOD"]
        for n in range(count):
            lines += [f"#EXTINF:{PIECE if n < count - 1 else length - PIECE * n:.3f},", f"{n}.ts"]
        return "\n".join([*lines, "#EXT-X-ENDLIST", ""])

    def command(self, path, about):
        if self.encoder is None:
            # The Mac's own chip does it with hardly any work.
            listed = subprocess.run(["ffmpeg", "-hide_banner", "-encoders"], stdin=subprocess.DEVNULL, capture_output=True, text=True).stdout if sys.platform == "darwin" else ""
            self.encoder = "h264_videotoolbox" if "h264_videotoolbox" in listed else "libx264"
        height = about["height"]
        video = ["-c:v", "h264_videotoolbox", "-b:v", "8M" if height > 720 else "5M" if height > 480 else "3M"] if self.encoder != "libx264" else \
            ["-c:v", "libx264", "-preset", "veryfast", "-crf", "21"]

        def at(first):
            return ["ffmpeg", "-v", "quiet", "-nostdin", "-protocol_whitelist", "file", "-ss", str(first * PIECE), "-i", f"file:{path}",
                    *(a for t in about["tracks"] for a in ("-map", f"0:{t}")), "-sn", "-dn", "-map_metadata", "-1", "-map_chapters", "-1", *video,
                    "-vf", "scale=-2:'min(1080,trunc(ih/2)*2)',format=yuv420p", "-force_key_frames", f"expr:gte(t,n_forced*{PIECE})",
                    "-c:a", "aac", "-ac", "2", "-b:a", "160k", "-output_ts_offset", str(first * PIECE), "-muxdelay", "0",
                    "-f", "hls", "-hls_time", str(PIECE), "-hls_list_size", "0", "-hls_flags", "temp_file", "-start_number", str(first),
                    "-hls_segment_filename", "%d.ts", "list.m3u8"]
        return at

    def piece(self, who, path, about, n):
        """One piece, made now if it isn't there yet. None when there is none, or when whoever asked has skipped elsewhere since."""
        key, until = (who, str(path)), time.monotonic() + WAIT
        with self.lock:
            run = self.runs.get(key)
            if not run or run.tracks != about["tracks"] or not run.reaches(n):
                if run:
                    self.end(key)
                self.room()
                run = self.runs[key] = Run(self.command(path, about), n, about["tracks"])
                self.watching(who, 1)
                if not self.tending:
                    self.tending = threading.Thread(target=self.tend, daemon=True)
                    self.tending.start()
            run.at, run.asked = n, time.monotonic()
        file = run.folder / f"{n}.ts"
        while time.monotonic() < until:
            over = run.process.poll() is not None  # Before looking, so its last one isn't missed.
            try:
                return file.read_bytes() or None  # Asked for past the end, ffmpeg leaves an empty one.
            except OSError:
                pass
            if over or self.runs.get(key) is not run:
                return None
            time.sleep(0.05)
        return None

    def room(self):
        """Ends the one asked longest ago when there are too many, unless all are being watched."""
        if len(self.runs) < MOST:
            return
        key = min(self.runs, key=lambda k: self.runs[k].asked)
        if time.monotonic() - self.runs[key].asked < 3 * PIECE:
            raise Busy
        self.end(key)

    def end(self, key):
        self.runs.pop(key).stop()
        self.watching(key[0], -1)

    def tend(self):
        while True:
            time.sleep(1)
            with self.lock:
                for key, run in list(self.runs.items()):
                    if time.monotonic() - run.asked > IDLE:
                        self.end(key)
                    else:
                        run.tend()
                if not self.runs:
                    self.tending = None
                    return

    def stop(self):
        with self.lock:
            for key in list(self.runs):
                self.end(key)

    @staticmethod
    def tidy():
        """What a server that was cut off left behind."""
        for left in Path(tempfile.gettempdir()).glob(FOLDER + "*"):
            try:
                if time.time() - left.stat().st_mtime > 24 * 3600:
                    shutil.rmtree(left, ignore_errors=True)
            except OSError:
                pass
