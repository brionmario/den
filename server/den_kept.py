"""What each profile keeps, for every device to share: its watchlist, places, history, searches and requests.

It is a list of small records, each with a key and when it was made. The newest one for a key wins, so a device
that was away for a while can send what it has at any time. Den's apps say what a record holds; here it is only
stored. A record without a value was taken away, and is kept so that every device hears of it.
"""
import json
import os
import re
import secrets
import threading
import time
from pathlib import Path

# The first part of a key. What a private account hides until its password is typed, and what the owner's switches turn off.
KINDS = ("list", "place", "seen", "hidden", "searches", "asked", "news")
HISTORY, SEARCHES = ("place", "seen", "hidden"), ("searches",)
KEY = re.compile(r"(%s)(:[^\x00-\x1f]{1,300})?" % "|".join(KINDS))
ID = re.compile(r"[A-Za-z0-9_-]{1,64}")
MOST, MOST_AT_ONCE, MOST_BYTES = 20000, 2000, 4096


def now_ms():
    return int(time.time() * 1000)


class Kept:
    """One file for each profile, beside the settings."""

    def __init__(self, folder):
        self.folder, self.lock, self.open = Path(folder), threading.Lock(), {}

    def _file(self, profile):
        if not ID.fullmatch(profile):
            raise ValueError("Not a profile's ID.")
        return self.folder / f"{profile}.json"

    def _read(self, profile):
        if profile not in self.open:
            path = self._file(profile)
            try:
                raw = json.loads(path.read_text("utf-8"))
                kept = {"made": str(raw["made"]), "rev": int(raw["rev"]), "records": dict(raw["records"])}
            except FileNotFoundError:
                kept = {"made": secrets.token_hex(4), "rev": 0, "records": {}}
            except (ValueError, KeyError, TypeError):
                # Kept aside, so nothing is lost for good. The devices send what they have again.
                os.replace(path, path.with_suffix(".unreadable"))
                kept = {"made": secrets.token_hex(4), "rev": 0, "records": {}}
            self.open[profile] = kept
        return self.open[profile]

    def _write(self, profile, kept):
        path = self._file(profile)
        self.folder.mkdir(parents=True, exist_ok=True, mode=0o700)
        tmp = path.with_suffix(".tmp")
        with os.fdopen(os.open(tmp, os.O_WRONLY | os.O_CREAT | os.O_TRUNC, 0o600), "w", encoding="utf-8") as f:
            json.dump(kept, f, separators=(",", ":"))
        os.replace(tmp, path)

    @staticmethod
    def _good(record, now):
        """A record as it is stored, or None. One made in the future was made by a clock that is wrong."""
        if not isinstance(record, dict):
            return None
        key, at, value = record.get("key"), record.get("at"), record.get("value")
        if not (isinstance(key, str) and KEY.fullmatch(key) and type(at) is int and at > 0 and (value is None or isinstance(value, dict))):
            return None
        if value is not None and len(json.dumps(value)) > MOST_BYTES:
            return None
        return key, min(at, now), value

    @staticmethod
    def _shows(key, record, rules, open_):
        kind, value = key.partition(":")[0], record["value"]
        if kind in HISTORY and not rules["history"] or kind in SEARCHES and not rules["searches"]:
            return False
        if open_:
            return True
        title = (value or {}).get("title")
        # Its watchlist isn't hidden, except for what came from TMDB.
        return kind == "list" and not (isinstance(title, dict) and (title.get("tmdb") or title.get("adult")))

    def sync(self, profile, cursor, records, rules, open_):
        """Takes what a device has that is new, and gives what is new to it since `cursor`, with the next cursor.

        `open_`: whether what a private account hides may be given. It is taken either way."""
        now, records = now_ms(), records if isinstance(records, list) else []
        with self.lock:
            kept = self._read(profile)
            all_, sent, refused = kept["records"], set(), set()
            for key, at, value in filter(None, (self._good(r, now) for r in records[:MOST_AT_ONCE])):
                old = all_.get(key)
                if old and old["at"] >= at:
                    if old["value"] != value:
                        refused.add(key)  # Another device was later.
                    continue
                kept["rev"] += 1
                all_[key] = {"at": at, "rev": kept["rev"], "value": value}
                sent.add(key)
            if len(all_) > MOST:
                for key in sorted(all_, key=lambda k: all_[k]["at"])[:len(all_) - MOST]:
                    del all_[key]
            if sent:
                self._write(profile, kept)
            # What shows is part of the cursor: once more of it does, everything is given again.
            view = "".join("01"[bool(v)] for v in (rules["history"], rules["searches"], open_))
            made, _, rest = str(cursor or "").partition(".")
            rev, _, seen = rest.partition(".")
            since = int(rev) if made == kept["made"] and seen == view and rev.isascii() and rev.isdigit() else 0
            new = [{"key": k, "at": r["at"], "value": r["value"]} for k, r in all_.items()
                   if (r["rev"] > since and k not in sent or k in refused) and self._shows(k, r, rules, open_)]
            return {"cursor": f"{kept['made']}.{kept['rev']}.{view}", "records": new}

    def forget(self, profile):
        with self.lock:
            self.open.pop(profile, None)
            if ID.fullmatch(profile):
                self._file(profile).unlink(missing_ok=True)
