"""What the server did lately, for the admin page's Logs: requests, what their scripts print, devices and choices.

Kept in memory only, so it starts empty each time. Used by den_server.py; standard library only.
"""
import re
import threading
import time
from collections import deque

# A script can print an address or a header with a key in it, and the page is open to the home network.
SECRETS = [
    (re.compile(r"(?i)\b(bearer|basic)\s+\S+"), r"\1 …"),
    (re.compile(r"(?i)\b([a-z]+://)(?:[^\s/@]*@)?([^\s/?#\"'<>]+)[^\s\"'<>)]*"), r"\1\2/…"),
    (re.compile(r"(?i)\b(magnet:)\S+"), r"\1…"),
    (re.compile(r"(?i)([\w-]*(?:key|token|secret|passw(?:or)?d|cookie)[\w-]*[\"']?\s*[=:]\s*)(?:\"[^\"]*\"|'[^']*'|\S+)"), r"\1…"),
]


def plain(words, limit=300):
    """One line that can be shown."""
    return " ".join("".join(c if c.isprintable() else " " for c in str(words)).split())[:limit]


def hidden(words):
    """What a script printed, without web addresses past the site's name, or keys."""
    words = plain(words, 2000)
    for found, left in SECRETS:
        words = found.sub(left, words)
    return words[:300]


class Log:
    """The last things that happened, oldest first.

    `kind` is "" for a step, "ok", "warn", "error", or "output" for what a script printed. `about` is a request's ID.
    """

    MOST = 1000

    def __init__(self):
        self.rows, self.lock, self.last = deque(maxlen=self.MOST), threading.Lock(), 0

    def add(self, words, kind="", about="", title=""):
        with self.lock:
            self.last += 1
            row = {"id": self.last, "at": time.time(), "kind": kind, "text": plain(words), "about": about, "title": plain(title, 200)}
            self.rows.append(row)
            return row

    def change(self, row, words, at=None):
        """The same line with other words, as for how far something is."""
        with self.lock:
            row.update(text=plain(words), at=at or time.time())

    def drop(self, row):
        with self.lock:
            if any(r is row for r in self.rows):  # Not when newer ones pushed it out already.
                self.rows.remove(row)

    def list(self):
        with self.lock:
            return [dict(r) for r in self.rows]


class Output:
    """What one run prints, added line by line. A percentage replaces the one before it. A long run can't fill the
    log: its oldest lines make room for its newest, which say how it went."""

    PERCENT = re.compile(r"(?<![\d.])\d{1,3}(?:\.\d+)?\s?%")
    MOST = 300

    def __init__(self, log, about, title):
        self.log, self.about, self.title = log, about, title
        self.rest, self.rows, self.going = b"", deque(), None

    def write(self, some):
        *lines, rest = re.split(rb"[\r\n]+", self.rest + some)
        self.rest = rest[-4096:]
        for line in lines:
            self._line(line)

    def close(self):
        self._line(self.rest)
        self.rest = b""

    def _line(self, line):
        words = hidden(line.decode("utf-8", "replace"))
        if not words:
            return
        far = bool(self.PERCENT.search(words))
        if far and self.going:
            return self.log.change(self.going, words)
        if len(self.rows) >= self.MOST:
            # The first one says so from now on, and the one after it goes.
            first, old = self.rows[0], self.rows[1]
            self.log.change(first, "Older lines were cleared to make room.", first["at"])
            del self.rows[1]
            self.log.drop(old)
        row = self.log.add(words, "output", self.about, self.title)
        self.rows.append(row)
        self.going = row if far else None
