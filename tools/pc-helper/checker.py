"""Has a vision model (sheet_check.py) look at finished character sheets, one after the other, while ComfyUI rests.

The painter and the model don't fit on one graphics card together. So a check waits until ComfyUI has no work, asks it to
free its memory, and the model is unloaded as soon as no sheet is left to look at. Whatever goes wrong, the sheet ends as
"unchecked" and the app uses it as it is. An Ollama that was already running is left running."""
import json
import os
import re
import shutil
import subprocess
import threading
import time
import urllib.request

HERE = os.path.dirname(os.path.abspath(__file__))
MODEL = "gemma4:12b"
OLLAMA = "http://127.0.0.1:11434"
NEEDS_MB = 9000             # graphics memory the model takes
WAIT_FOR_PAINTER = 600      # seconds; the app stops asking before that
WAIT_FOR_MEMORY = 30
FORGOTTEN = 45              # seconds; the app asks every three, and one that slept asks again when it wakes
ONE_SHEET = 240             # the slowest of 196 sheets took 46
KEPT = 200                  # answers remembered
ASKED = {"sex": {"man", "woman"}, "ears": {"pointed", "round"}, "ranged": {"crossbow", "bow", "gun"}}
NO_WINDOW = subprocess.CREATE_NO_WINDOW if os.name == "nt" else 0


def free_graphics_memory():
    """MB free on the card with the most, or None when there's no telling."""
    try:
        out = subprocess.run(["nvidia-smi", "--query-gpu=memory.free", "--format=csv,noheader,nounits"], capture_output=True,
                             text=True, timeout=10, creationflags=NO_WINDOW).stdout
        return max(int(line) for line in out.split())
    except (OSError, ValueError, subprocess.SubprocessError):
        return None


class Ollama:
    """The model's server. Started when it isn't running, and then stopped again."""

    def __init__(self, program):
        self.program = program or shutil.which("ollama")
        self.proc = None

    def state(self):
        if not self.program or not os.path.exists(self.program):
            return "no ollama"
        models = os.environ.get("OLLAMA_MODELS") or os.path.join(os.path.expanduser("~"), ".ollama", "models")
        name, version = MODEL.split(":")
        found = os.path.exists(os.path.join(models, "manifests", "registry.ollama.ai", "library", name, version))
        return "ready" if found else "no model"

    def answers(self):
        try:
            urllib.request.urlopen(OLLAMA + "/api/version", timeout=2).close()
            return True
        except OSError:
            return False

    def start(self):
        if self.answers():
            return
        self.proc = subprocess.Popen([self.program, "serve"], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, creationflags=NO_WINDOW)
        for _ in range(60):
            if self.answers():
                return
            time.sleep(0.5)
        raise RuntimeError("Ollama didn't start")

    def close(self):
        """Unloads the model, and stops the server if it was started here."""
        try:
            body = json.dumps({"model": MODEL, "keep_alive": 0}).encode()
            request = urllib.request.Request(OLLAMA + "/api/generate", body, {"Content-Type": "application/json"})
            urllib.request.urlopen(request, timeout=30).close()
            for _ in range(40):             # it says yes before the model is out of the graphics memory
                with urllib.request.urlopen(OLLAMA + "/api/ps", timeout=5) as r:
                    if not any(m.get("name") == MODEL for m in json.load(r).get("models") or []):
                        break
                time.sleep(0.5)
        except (OSError, ValueError) as e:
            print(f"checker: could not unload the model: {e}", flush=True)
        proc, self.proc = self.proc, None
        if proc and proc.poll() is None:
            if os.name == "nt":             # with the process that holds the model, if there's still one
                subprocess.run(["taskkill", "/PID", str(proc.pid), "/T", "/F"], capture_output=True, creationflags=NO_WINDOW)
            else:
                proc.terminate()
            try:
                proc.wait(20)
            except subprocess.TimeoutExpired:
                proc.kill()


class Forgotten(Exception):
    """Nobody asks for this sheet any more."""


class SheetChecker:
    def __init__(self, python, pictures, prefix, log_dir, busy, free, ollama=None, sleep=time.sleep, memory=free_graphics_memory):
        self.python, self.pictures, self.prefix = python, pictures, prefix
        self.log_path = os.path.join(log_dir, "sheet-checks.jsonl")
        self.busy, self.free = busy, free           # ComfyUI: has work (None: it isn't running), let go of its memory
        self.ollama = Ollama(ollama)
        self.sleep, self.memory = sleep, memory
        self.lock = threading.Lock()
        self.now = time.monotonic
        self.sheets = {}                            # tag: {"state", "faults", "file", "wants", "asked"}, oldest first
        self.worker = None

    def state(self):
        return self.ollama.state()

    def answer(self, tag):
        with self.lock:
            sheet = self.sheets.get(tag)
            if sheet:
                sheet["asked"] = self.now()
            return sheet and {"state": sheet["state"], "faults": sheet["faults"]}

    def ask(self, tag, wants):
        """Puts a sheet in line, once: asked again, it has the answer it had. None when there's no such picture."""
        file = self.find(tag)
        if file is None:
            return None
        with self.lock:
            if tag not in self.sheets:
                wants = {k: v for k, v in wants.items() if v in ASKED.get(k, ())}
                self.sheets[tag] = {"state": "waiting", "faults": [], "file": file, "wants": wants, "asked": self.now()}
                for old in [t for t, s in self.sheets.items() if s["state"] in ("done", "unchecked")][:max(0, len(self.sheets) - KEPT)]:
                    del self.sheets[old]
            if self.worker is not None and not self.worker.is_alive():
                self.worker = None
                for s in self.sheets.values():
                    if s["state"] == "checking":
                        s["state"] = "waiting"
            if self.worker is None and any(s["state"] == "waiting" for s in self.sheets.values()):
                self.worker = threading.Thread(target=self.work, daemon=True)
                self.worker.start()
        return self.answer(tag)

    def find(self, tag):
        if not re.fullmatch(r"[A-Za-z0-9-]+", tag) or not os.path.isdir(self.pictures):
            return None
        files = [os.path.join(self.pictures, f) for f in os.listdir(self.pictures)
                 if f.startswith(f"{self.prefix}_{tag}_") and f.lower().endswith(".png")]
        return max(files, key=os.path.getmtime, default=None)

    # ---- the worker: it ends when nothing waits, and leaves the card free ----

    def next(self):
        """The first sheet that waits; one nobody asks for any more leaves the line."""
        with self.lock:
            for t in [t for t, s in self.sheets.items() if s["state"] == "waiting" and self.now() - s["asked"] > FORGOTTEN]:
                del self.sheets[t]
            return next((t for t, s in self.sheets.items() if s["state"] == "waiting"), None)

    def work(self):
        loaded = False
        while True:
            tag = self.next()
            if tag is None:
                if loaded:                  # the last one was forgotten while another was looked at
                    self.close()
                    loaded = False
                with self.lock:
                    if not any(s["state"] == "waiting" for s in self.sheets.values()):
                        self.worker = None
                        return
                continue
            started = time.time()
            faults, why = None, None
            try:
                if not loaded:
                    self.make_room(tag)
                    loaded = True
                    self.ollama.start()
                self.settle(tag, "checking", [])
                started = time.time()
                faults = self.look(self.sheets[tag])
                why = None if faults is not None else "the model gave no answer"
            except Forgotten:
                continue
            except Exception as e:          # this thread must outlive anything the PC does
                why = str(e) or repr(e)
            if loaded and self.next() is None:
                # Before the answer: the app sends its next picture as soon as it has it.
                self.close()
                loaded = False
            self.settle(tag, "unchecked" if faults is None else "done", faults or [])
            self.note(tag, faults, why, time.time() - started)

    def settle(self, tag, state, faults):
        with self.lock:
            self.sheets[tag].update(state=state, faults=faults)

    def close(self):
        try:
            self.ollama.close()
        except Exception as e:
            print(f"checker: could not stop the model: {e!r}", flush=True)

    def make_room(self, tag):
        state = self.state()
        if state != "ready":
            raise RuntimeError(state)
        waited = 0
        while self.busy():
            if waited >= WAIT_FOR_PAINTER:
                raise RuntimeError("ComfyUI kept painting")
            self.sleep(2)
            waited += 2
            self.next()
            if tag not in self.sheets:
                raise Forgotten
        if self.busy() is False:
            self.free()
        for _ in range(WAIT_FOR_MEMORY):
            free = self.memory()
            if free is None or free >= NEEDS_MB:
                return
            self.sleep(1)
        raise RuntimeError(f"only {free} MB of graphics memory free")

    def look(self, sheet):
        done = subprocess.run([self.python, "-s", os.path.join(HERE, "sheet_check.py"), sheet["file"], json.dumps(sheet["wants"])],
                              capture_output=True, text=True, timeout=ONE_SHEET, creationflags=NO_WINDOW)
        if done.returncode:
            raise RuntimeError((done.stderr.strip().splitlines() or ["the check failed"])[-1])
        return json.loads(done.stdout)["faults"]

    def note(self, tag, faults, why, seconds):
        line = {"time": time.strftime("%Y-%m-%dT%H:%M:%SZ", time.gmtime()), "tag": tag, "file": os.path.basename(self.sheets[tag]["file"]),
                "wants": self.sheets[tag]["wants"], "faults": faults, "unchecked": why, "seconds": round(seconds, 1)}
        try:
            with open(self.log_path, "a", encoding="utf-8") as f:
                f.write(json.dumps(line) + "\n")
        except Exception as e:
            print(f"checker: could not write its log: {e}", flush=True)
