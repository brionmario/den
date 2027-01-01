"""Den's worker: runs a script for each title that is asked for.

That is den_find.py, or the owner's own, chosen on this computer only with --on-request. The admin page shows how each
run went and can try one again, but can't choose what runs: it is open to the home network. When the title isn't here,
den_provider.py runs next, with the provider chosen there from those in store/providers/.
Used by den_server.py; standard library only.
"""
import json
import os
import re
import secrets
import signal
import subprocess
import sys
import tempfile
import threading
import time
from pathlib import Path

from den_admin import FIND, ServiceError, named, title_of
from den_find import NOT_YET, UNFINISHED
from den_provider import clear, figures, forget, in_env, keep, tidy
from den_log import Output, hidden

HERE = Path(__file__).resolve().parent
LIMIT = 6 * 3600  # Seconds one run may take.
PERCENT = re.compile(rb"(?<![\d.])(\d{1,3})(?:\.\d+)?\s?%")  # The script prints how far it is, as rsync and curl do.
PAUSES = (60, 600)  # Before the second try and the third. Then it has failed.
LOOK_AGAIN, LOOK_LEAST = 600, 6 * 3600  # Not here yet: looked for again after this long, then twice that, up to the second.


class NotYet(str):
    """What the script said when the title isn't here yet: not a failure, so it is looked for again."""

    found = False  # True when it is here but not whole, so nobody else has to get it.
    came = False  # True when some of it was downloaded this time. It carries on from there.


class Choose(NotYet):
    """The provider found several and can't decide."""

    choices = ()


class Worker:
    """Oldest first, as many at once as the admin page says. A failed run is tried again later without holding up the rest."""

    def __init__(self, config, say=print, limit=LIMIT, pauses=PAUSES):
        self.config, self.say, self.limit, self.pauses = config, say, limit, pauses
        self.stopping = threading.Event()
        self.lock = threading.Lock()  # Held while a run starts, so stop() can't miss it.
        self.processes, self.runs, self.thread = {}, set(), None  # Each process with the request it is for.
        config.requests.dropped = self.drop
        self.ordered = {}  # Where the provider of each run looks for orders, by its request.
        config.requests.ordered = self.order

    def start(self):
        if self.config.on_request:
            for folder in self.config.folders[:1]:
                clear(folder)
            waiting = [r["id"] for r in self.config.requests.list() if r["state"] == "waiting"]
            for n, folder in enumerate(self.config.folders):  # Downloads are kept in the first. It may have been another one before.
                tidy(folder, () if n else waiting)
            self.thread = threading.Thread(target=self._work, daemon=True)
            self.thread.start()

    def drop(self, row):
        """A request was removed, so what runs for it ends, and what that had so far goes."""
        with self.lock:
            processes = [p for p, theirs in self.processes.items() if theirs is row]
        for process in processes:  # Not waited for: whoever removed it needn't either.
            threading.Thread(target=self._end, args=(process,), daemon=True).start()
        if row["state"] != "working":  # Otherwise _one does it, once the run has ended.
            self._forget(row)

    def _forget(self, row):
        for folder in self.config.folders[:1]:
            forget(folder, row["id"])

    def order(self, row, order):
        """Passes on what was pressed on the Downloads page. False when nothing runs for it any more."""
        with self.lock:
            path = self.ordered.get(id(row))
            if path:
                with open(path, "a", encoding="utf-8") as f:
                    f.write(json.dumps(order) + "\n")
        return bool(path)

    def stop(self):
        """Ends the runs in progress too. Their requests wait, and carry on next time with what they have so far."""
        self.stopping.set()
        self.config.requests.changed.set()
        with self.lock:
            processes, runs = list(self.processes), list(self.runs)
        for process in processes:  # All at the same time: each can take a while to end.
            threading.Thread(target=self._end, args=(process,), daemon=True).start()
        until = time.monotonic() + 12
        for thread in [self.thread, *runs]:
            if thread:
                thread.join(max(0, until - time.monotonic()))

    def _work(self):
        requests = self.config.requests
        while not self.stopping.is_set():
            requests.changed.clear()  # Before looking, so one added meanwhile isn't missed.
            with self.lock:
                full = len(self.runs) >= self.config.at_once
            row, wait = (None, None) if full else requests.take()
            if row is None:
                requests.changed.wait(wait)
                continue
            run = threading.Thread(target=self._one, args=(row,), daemon=True)
            with self.lock:
                self.runs.add(run)
            run.start()

    def _one(self, row):
        requests = self.config.requests
        try:
            self._get(row)
        except Exception as e:  # The others go on.
            requests.mark(row, "failed", note=f"Den had a problem with it ({type(e).__name__}).")
            self._log(row, f"Den had a problem with it ({type(e).__name__}).", "error")
        finally:
            again = self.stopping.is_set() or row.get("kept") and row["state"] in ("waiting", "missing")
            if not again or not requests.wanted(row):  # Kept only while it is going to carry on.
                self._forget(row)
            requests.over(row)
            with self.lock:
                self.runs.discard(threading.current_thread())
            requests.changed.set()  # There is room for another.

    def _get(self, row):
        requests = self.config.requests
        self.say(f"Working on a request: {self._plain(named(row))}")
        script = self.config.on_request
        self._log(row, "Looking for it on this computer and its drives." if script == FIND else "Running your script.")
        problem = self._run(row, [sys.executable, str(HERE / "den_find.py")] if script == FIND else [script])
        if isinstance(problem, NotYet) and not self.stopping.is_set() and requests.wanted(row):
            problem = self._provide(row, problem)
        if problem is not None and row.get("switched"):
            self._log(row, "Den stopped getting this one, as another was chosen.")
            return self.say(f"Stopped, as another was chosen: {self._plain(named(row))}")
        if problem is not None and not requests.wanted(row):
            self._log(row, "It was removed, so Den stopped getting it.")
            return self.say(f"Stopped, as it was removed: {self._plain(named(row))}")
        if self.stopping.is_set():
            requests.mark(row, "waiting")
            self._log(row, "Stopped. It carries on when the server is back.", "warn")
        elif problem is None:
            requests.mark(row, "done", **({"note": f"Something else was chosen, so it is saved as {row['became']}."} if row.get("became") else {}))
            self._log(row, "It is in your folder now." if script == FIND else "Your script finished.", "ok")
            self.say(f"Done: {self._plain(named(row))}")
        elif isinstance(problem, Choose):
            requests.mark(row, "choose", choices=problem.choices)
            self._log(row, f"The movie store has {len(problem.choices)} and can't decide. Den asks whoever wanted it to choose.", "warn")
            self.say(f"Waiting for a choice: {self._plain(named(row))}")
        elif isinstance(problem, NotYet):
            looks = 1 if problem.came else row.get("looks", 0) + 1  # One that gets somewhere needn't wait longer each time.
            wait = min(LOOK_AGAIN * 2 ** min(looks - 1, 10), LOOK_LEAST)
            requests.mark(row, "missing", looks=looks, note=problem or "It isn't here yet.", next=time.time() + wait)
            self._log(row, f"Not here yet. Den looks again in {self._time(wait)}.", "warn")
            self.say(f"Not here yet: {self._plain(named(row))}")
        else:
            tries = row.get("tries", 0) + 1
            again = tries <= len(self.pauses)
            requests.mark(row, "waiting" if again else "failed", tries=tries, note=problem,
                          next=time.time() + self.pauses[tries - 1] if again else 0)
            self._log(row, f"{problem} " + (f"Den tries again in {self._time(self.pauses[tries - 1])}." if again else "Den stopped trying."), "error")
            self.say(f"The script failed for {self._plain(named(row))}: {self._plain(problem)}")

    def _provide(self, row, problem, again=False):
        """Has the provider get a title that isn't here. None when it is saved now, or the note."""
        requests = self.config.requests
        if problem.found:
            return problem
        self._log(row, f"It isn't on this computer. Asking the movie store {self.config.provider}.")
        with tempfile.TemporaryDirectory() as folder:
            choices, result, going, orders = (Path(folder, f"{n}.json") for n in ("choices", "result", "going", "orders"))

            def meanwhile():
                self._announced(row, result)
                return self._going(row, going)

            with self.lock:
                self.ordered[id(row)] = orders
            try:
                said = self._run(row, [sys.executable, str(HERE / "den_provider.py"), self.config.provider],
                                 {**in_env(self.config.want), "DEN_CHOICE": row.get("choice") or "", "DEN_CHOICES": str(choices),
                                  "DEN_OWN": json.dumps(row["own"]) if row.get("own") else "", "DEN_RESULT": str(result), "DEN_GOING": str(going),
                                  "DEN_ORDERS": str(orders), "DEN_KEEP": str(keep(self.config.folders[0], row["id"]))}, meanwhile)
            finally:
                with self.lock:
                    self.ordered.pop(id(row), None)
            ended = json.loads(result.read_text("utf-8")) if result.is_file() else {}
            if isinstance(said, NotYet) and choices.is_file():
                said = Choose(said)
                said.choices = [{"key": secrets.token_hex(6), "id": c["id"], "name": hidden(c["name"])[:120], "size": c["size"], "about": c["about"], "source": c["source"], "own": c["own"]}
                                for c in json.loads(choices.read_text("utf-8"))]
                return said
        if not requests.wanted(row):
            return said
        came = bool(row.get("progress")) and not ended.get("useless")
        requests.kept(row, came, ended.get("useless"))
        if said is not None and ended.get("useless") and row.get("choice") and not again:
            self._log(row, f"What was chosen can't be used: {said} Asking the movie store again.", "warn")
            requests.unpick(row)
            return self._provide(row, problem, True)
        if said is None and ended.get("became"):
            requests.became(row, ended["became"])
        if said is not None:
            self._log(row, "The movie store doesn't have it." if isinstance(said, NotYet) else f"The movie store failed: {said}", "warn" if isinstance(said, NotYet) else "error")
        if said is None:
            return None
        said = NotYet(f"{problem} {said}".strip())
        said.came = came
        return said

    def _announced(self, row, result):
        """The provider is about to save another title than the one asked for. It belongs to whoever asked, before it is there."""
        seen = Path(str(result) + ".seen")
        if result.is_file() and not seen.exists() and self.config.requests.wanted(row):
            it = json.loads(result.read_text("utf-8"))
            if it.get("became"):
                self.config.accounts.passes(title_of(row), it["top"], it["here"])
            seen.touch()

    def _going(self, row, going):
        """How the download is doing, when the provider says so with progress(). True while it is paused."""
        try:
            now = figures(json.loads(going.read_text("utf-8")))
        except (OSError, ValueError):
            return False  # Nothing said yet.
        self.config.requests.going(row, now)
        return now.get("doing") == "paused"

    def _run(self, row, command, more={}, meanwhile=None):
        """None when the script ended well, or a line saying what went wrong."""
        # Values go in the environment, never in a command line: the title comes from a device.
        env = {**os.environ, "DEN_ID": title_of(row), "DEN_KIND": row["kind"], "DEN_TITLE": row["name"],
               "DEN_YEAR": str(row["year"] or ""), **{f"DEN_{k.upper()}": str(row.get(k, "")) for k in ("season", "episode")}, "DEN_FOLDER": next(iter(self.config.folders), ""),
               "DEN_FOLDERS": os.pathsep.join(self.config.folders),
               "PYTHONUNBUFFERED": "1",  # So what a Python script prints is in the log at once,
               "PYTHONIOENCODING": "utf-8", **more}  # and Windows lets it print a title in any alphabet.
        try:
            with self.lock:
                if self.stopping.is_set() or not self.config.requests.wanted(row):
                    return "Stopped."
                process = subprocess.Popen(command, env=env, stdin=subprocess.DEVNULL,
                                                stdout=subprocess.PIPE, stderr=subprocess.STDOUT, start_new_session=True)
                self.processes[process] = row
        except (OSError, ValueError) as e:
            return f"The script couldn't start ({getattr(e, 'strerror', None) or 'the title has characters it can not take'})."
        tail = bytearray()
        reader = threading.Thread(target=self._read, args=(process.stdout, tail, row), daemon=True)
        reader.start()
        try:
            code = self._wait(process, meanwhile)
        except subprocess.TimeoutExpired:
            self._end(process)
            return "It took too long and was stopped."
        finally:
            with self.lock:
                self.processes.pop(process, None)
            for folder in self.config.folders[:1]:
                clear(folder, process.pid)  # Left when it had to be made to stop.
        reader.join(1)  # Something the script left running can hold the output open for longer.
        if code in (NOT_YET, UNFINISHED):
            problem = NotYet(self._last_line(bytes(tail)))
            problem.found = code == UNFINISHED
            return problem
        return None if code == 0 else self._last_line(bytes(tail)) or f"It ended with code {code}."

    def _wait(self, process, meanwhile):
        if not meanwhile:
            return process.wait(self.limit)
        last = time.monotonic()
        until = last + self.limit
        while True:
            try:
                return process.wait(0.2)
            except subprocess.TimeoutExpired:
                now = time.monotonic()
                if now > until:
                    raise
                if meanwhile():
                    until += now - last  # Paused, which can take as long as the owner likes.
                last = now

    def _read(self, out, tail, row):
        """Keeps the end of what the script prints, and how far it says it is."""
        lines = Output(self.config.log, row["id"], named(row))
        with out:
            while True:
                some = out.read1(4096)
                if not some:
                    return lines.close()
                lines.write(some)
                tail += some
                del tail[:-4096]
                found = PERCENT.findall(tail)
                if found and int(found[-1]) <= 100:
                    self.config.requests.progress(row, int(found[-1]))

    def _log(self, row, words, kind=""):
        self.config.log.add(hidden(words) if kind == "error" else words, kind, row["id"], named(row))

    @staticmethod
    def _time(seconds):
        n, unit = (round(seconds / 60), "minute") if seconds < 7200 else (round(seconds / 3600), "hour")
        return f"{n} {unit}{'' if n == 1 else 's'}"

    @staticmethod
    def _end(process):
        """The script and whatever it started: asked to stop, then made to. Windows can only make them."""
        if sys.platform == "win32":
            try:
                subprocess.run(["taskkill", "/F", "/T", "/PID", str(process.pid)], stdin=subprocess.DEVNULL,
                               stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, timeout=10)
            except (OSError, subprocess.TimeoutExpired):
                pass
        for how in ("SIGTERM", "SIGKILL"):
            try:
                if hasattr(os, "killpg"):
                    os.killpg(process.pid, getattr(signal, how))
                else:
                    process.kill()
            except OSError:
                return
            try:
                process.wait(5)
                return
            except subprocess.TimeoutExpired:
                pass

    @staticmethod
    def _last_line(tail):
        lines = [" ".join("".join(c if c.isprintable() else " " for c in line).split())
                 for line in tail.decode("utf-8", "replace").splitlines()]
        return next((line[:200] for line in reversed(lines) if line), "")

    @staticmethod
    def _plain(words):
        return "".join(c if " " <= c <= "~" else "?" for c in words)[:80]
