"""Adventure Together PC helper: starts ComfyUI when the app asks, and stops it when idle. A ComfyUI started by
anyone else is never stopped; when idle it is only asked to free its memory.

Uses only Python's standard library. It is tiny and idle most of the time, so it can be left running;
the heavy programs (ComfyUI holds the graphics card) only run while you're playing.

    python pc_helper.py --comfy-dir "D:/ComfyUI_Windows_portable" --token <secret>

With a token (from --token or the ADVENTURE_HELPER_TOKEN environment variable), every request must carry it in
the X-Adventure-Token header. Type the same token in the app's Settings. Without one, the helper answers anyone who can reach it.

Endpoints (listens on 127.0.0.1; put it behind `tailscale serve` so only your tailnet reaches it):
    GET  /status            -> {"comfy": "stopped|starting|running", "idle_minutes": N, "checker": "ready|no ollama|no model"}
    POST /start?what=comfy  -> starts ComfyUI if needed; returns status at once
    POST /stop?what=comfy   -> stops it now
    GET  /pictures          -> recent app pictures in ComfyUI's output folder, newest first
    GET  /picture?name=...  -> one of those pictures (PNG)
    POST /check?tag=...     -> looks at the character sheet with that tag for faults (checker.py); also takes sex, ears and
                               ranged, what the sheet was asked to show. Answers like GET, at once
    GET  /check?tag=...     -> {"state": "waiting|checking|done|unchecked", "faults": [...]}
    POST /debug/picture     -> a picture the phone painted, with its prompt and references (JSON, the app's
                               debug mirror); saved in --debug-dir/<story>/ as <UTC time>_<tag>.png/.json
    POST /debug/story?id=..&title=..  -> one story's backup (JSON); saved as <story>/story_<UTC time>.json
    POST /convert/in        -> the look files of a story from an older app (JSON); kept as
                               --debug-dir/convert/in/<id>.json
    GET  /convert/out?id=.. -> what was made of them, once --debug-dir/convert/out/<id>.json is there
"""
import argparse
import base64
import hmac
import json
import os
import socket
import subprocess
import threading
import time
import urllib.request
import uuid
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from urllib.parse import parse_qs, urlsplit

from checker import NO_WINDOW, SheetChecker

HERE = os.path.dirname(os.path.abspath(__file__))
DEBUG_LIMIT = 60 * 1024 * 1024      # largest mirrored picture taken (a picture and its references)
STORY_LIMIT = 1024 * 1024 * 1024    # largest story backup taken (it holds every picture of the story)
LOOKS_LIMIT = 20 * 1024 * 1024      # largest set of look files taken
CONVERTING = threading.Lock()
LOOK_FILES = {"story": {"visual.json", "base-looks.json"}, "universe": {"looks.json", "timeline.json"}}


def safe_part(text, fallback):
    """Letters, digits, - and _ only, so a name from the phone can't leave the debug folder."""
    kept = "".join(c if c.isalnum() or c in "-_" else "_" for c in str(text or ""))[:60].strip("_")
    return kept or fallback


def story_folder(debug_dir, story_id, title):
    return os.path.join(debug_dir, f"{safe_part(title, 'story')}_{safe_part(story_id, 'story')[:8]}")


def utc_stamp():
    now = time.time()
    return time.strftime("%Y%m%d-%H%M%S", time.gmtime(now)) + f"-{int(now * 1000) % 1000:03d}"


def save_debug_picture(debug_dir, body):
    """Saves one mirrored picture: the PNG, each reference as a JPEG, and the rest as JSON. Returns the JSON path.
    Raises ValueError for a body that isn't the app's JSON."""
    data = json.loads(body)
    if not isinstance(data, dict):
        raise ValueError("not a JSON object")
    story = data.get("story") if isinstance(data.get("story"), dict) else {}
    folder = story_folder(debug_dir, story.get("id"), story.get("title"))
    os.makedirs(folder, exist_ok=True)
    stem = os.path.join(folder, f"{utc_stamp()}_{safe_part(data.get('tag'), 'picture')}")
    files = {}
    picture = data.pop("picture", None)
    if isinstance(picture, str) and picture:
        with open(stem + ".png", "wb") as f:
            f.write(base64.b64decode(picture, validate=True))
        files["picture"] = os.path.basename(stem + ".png")
    refs = []
    for i, ref in enumerate(data.pop("references", None) or [], 1):
        if isinstance(ref, str) and ref:
            with open(f"{stem}_ref{i}.jpg", "wb") as f:
                f.write(base64.b64decode(ref, validate=True))
            refs.append(os.path.basename(f"{stem}_ref{i}.jpg"))
    files["references"] = refs
    data["files"] = files
    with open(stem + ".json", "w", encoding="utf-8") as f:
        json.dump(data, f, indent=2, ensure_ascii=False)
    return stem + ".json"


def save_debug_story(debug_dir, story_id, title, stream, length):
    """Saves one story's backup as it came, read from `stream` in chunks (a backup carries every picture of the
    story, so it can be hundreds of MB). Returns its path. Raises ValueError when it isn't a JSON object or is cut
    short."""
    folder = story_folder(debug_dir, story_id, title)
    os.makedirs(folder, exist_ok=True)
    path = os.path.join(folder, f"story_{utc_stamp()}.json")
    part = path + ".part"
    try:
        left, first = length, True
        with open(part, "wb") as f:
            while left > 0:
                chunk = stream.read(min(left, 1024 * 1024))
                if not chunk:
                    raise ValueError("the backup was cut short")
                if first and not chunk.lstrip().startswith(b"{"):
                    raise ValueError("not a JSON object")
                first = False
                f.write(chunk)
                left -= len(chunk)
        os.replace(part, path)
    finally:
        if os.path.exists(part):
            os.remove(part)
    return path


def looks_path(debug_dir, way, story_id):
    """Where a story's looks wait on their way "in" or "out". Raises ValueError for anything but a UUID."""
    if not isinstance(story_id, str) or len(story_id) != 36:
        raise ValueError("bad id")
    return os.path.join(debug_dir, "convert", way, str(uuid.UUID(story_id)).upper() + ".json")


def save_looks(debug_dir, body):
    """Keeps the look files of one story. Returns the path. Raises ValueError for anything else than look files."""
    parcel = json.loads(body)
    if not isinstance(parcel, dict):
        raise ValueError("not a JSON object")
    path = looks_path(debug_dir, "in", parcel.get("id"))
    kind, files = parcel.get("kind"), parcel.get("files")
    if kind not in ("story", "universe") or not isinstance(files, dict) or not files or not set(files) <= LOOK_FILES[kind]:
        raise ValueError("not look files")
    for content in files.values():
        base64.b64decode(content, validate=True)
    os.makedirs(os.path.dirname(path), exist_ok=True)
    part = f"{path}.{threading.get_ident()}.part"
    with open(part, "wb") as f:
        f.write(body)
    os.replace(part, path)
    return path


def convert_looks(python, converter, debug_dir, story_id, limit=50):
    """Runs the look converter on one story a phone sent (`converter <debug-dir>/convert --only <id>`, one run at a
    time), with that folder's answers.json if there is one. Within `limit` seconds, so the phone still waits.
    Returns what to log: the converter's last line, or what went wrong. Never a word of a look."""
    folder = os.path.join(debug_dir, "convert")
    answers = os.path.join(folder, "answers.json")
    cmd = [python, "-I", converter, folder, "--only", story_id] + (["--answers", answers] if os.path.exists(answers) else [])
    end = time.monotonic() + limit
    if not CONVERTING.acquire(timeout=limit):
        return "failed: another conversion took too long"
    try:
        done = subprocess.run(cmd, capture_output=True, text=True, timeout=max(1, end - time.monotonic()), creationflags=NO_WINDOW)
    except (OSError, subprocess.TimeoutExpired) as e:
        return f"failed: {type(e).__name__}"
    finally:
        CONVERTING.release()
    said = done.stdout.strip().splitlines()
    return f"failed: exit {done.returncode}" if done.returncode else said[-1] if said else "done"


class Service:
    def __init__(self, name, cmd, cwd, port, health_path, log_path):
        self.name, self.cmd, self.cwd, self.port, self.health_path, self.log_path = name, cmd, cwd, port, health_path, log_path
        self.proc = None
        self.last_used = time.time()
        self.asked = 0.0            # when the app last asked for it; unlike last_used, not set by the helper starting
        self.lock = threading.Lock()

    def touch(self, now=None):
        """The app asked for it, so it is in use."""
        self.last_used = self.asked = time.time() if now is None else now

    def ours(self):
        """True while the process this helper started is alive."""
        return self.proc is not None and self.proc.poll() is None

    def healthy(self):
        try:
            urllib.request.urlopen(f"http://127.0.0.1:{self.port}{self.health_path}", timeout=2)
            return True
        except urllib.error.HTTPError:
            return True  # it answered, even if with 404
        except Exception:
            return False

    def state(self):
        if self.healthy():
            return "running"
        if self.proc and self.proc.poll() is None:
            return "starting"
        return "stopped"

    def start(self):
        with self.lock:
            self.touch()
            if self.state() != "stopped":
                return
            log = open(self.log_path, "ab")
            flags = subprocess.CREATE_NEW_PROCESS_GROUP | subprocess.CREATE_NO_WINDOW if os.name == "nt" else 0
            self.proc = subprocess.Popen(self.cmd, cwd=self.cwd, stdout=log, stderr=subprocess.STDOUT, creationflags=flags)

    def stop(self):
        with self.lock:
            if self.proc and self.proc.poll() is None:
                self.proc.terminate()
                try:
                    self.proc.wait(20)
                except subprocess.TimeoutExpired:
                    self.proc.kill()
            self.proc = None


def comfy_json(port, path):
    with urllib.request.urlopen(f"http://127.0.0.1:{port}{path}", timeout=3) as r:
        return json.load(r)


def comfy_busy(port):
    """True while ComfyUI has work queued or running, None when it can't be told."""
    try:
        q = comfy_json(port, "/queue")
        return bool(q["queue_running"] or q["queue_pending"])
    except Exception:
        return None


def painter_busy(port):
    """The same for who wants the graphics card: a ComfyUI too busy to answer counts as busy, and None means that it
    isn't running."""
    busy = comfy_busy(port)
    if busy is not None:
        return busy
    try:
        socket.create_connection(("127.0.0.1", port), timeout=10).close()
        return True
    except ConnectionRefusedError:
        return None
    except OSError:
        return True


def newest_job(port):
    """The last finished job as (id, when it finished or None); (None, None) when the history is empty."""
    for job_id, job in comfy_json(port, "/history?max_items=1").items():
        messages = (job.get("status") or {}).get("messages") or []
        stamps = [data["timestamp"] for _, data in messages if "timestamp" in data]
        return job_id, max(stamps) / 1000 if stamps else None
    return None, None


def free_memory(port):
    """Asks ComfyUI to unload its models. Raises when it doesn't take the request."""
    body = json.dumps({"unload_models": True, "free_memory": True}).encode()
    request = urllib.request.Request(f"http://127.0.0.1:{port}/free", body, {"Content-Type": "application/json"})
    urllib.request.urlopen(request, timeout=10).close()


class IdleWatch:
    """What happens to an unused ComfyUI. The one this helper started is stopped. One started by anyone else is only
    asked to free its memory, once, until it has had new work; its process is left alone."""
    NEVER_LOOKED = object()

    def __init__(self, service, idle_seconds):
        self.service, self.idle_seconds = service, idle_seconds
        self.job = self.NEVER_LOOKED    # id of the newest finished job seen
        self.worked = 0.0               # when it last had (or may have had) work
        self.freed = False

    def check(self, now):
        s = self.service
        state = s.state()
        if state == "running":
            self.look(now)
        else:
            self.worked = now           # no answer is no proof it was idle
        if s.ours():
            if now - s.last_used > self.idle_seconds:
                print(f"{s.name}: idle for {self.idle_seconds / 60:g} min, stopping", flush=True)
                s.stop()
        elif state == "running" and not self.freed and now - max(self.worked, s.asked) > self.idle_seconds:
            self.free(now)

    def look(self, now):
        """Notes work that is queued now, or that finished since the last check."""
        s = self.service
        busy = comfy_busy(s.port)
        try:
            job, finished = newest_job(s.port)
        except Exception:
            busy = None
        else:
            if job != self.job:
                first = self.job is self.NEVER_LOOKED
                self.job = job
                self.worked = max(self.worked, finished or now)
                if job is not None:
                    s.last_used = max(s.last_used, finished or now)
                if not first:
                    self.freed = False
        if busy is not False:
            self.worked = s.last_used = now
            if busy:
                self.freed = False

    def free(self, now):
        s = self.service
        if comfy_busy(s.port) is not False:     # work may have arrived since the look
            self.worked = s.last_used = now
            return
        try:
            free_memory(s.port)
        except Exception as e:
            print(f"{s.name}: could not free its memory, will try again: {e}", flush=True)
            return
        self.freed = True
        print(f"{s.name}: idle for {self.idle_seconds / 60:g} min, asked it to free its memory", flush=True)


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--port", type=int, default=8789)
    ap.add_argument("--comfy-dir", required=True, help="the ComfyUI_Windows_portable folder")
    ap.add_argument("--comfy-port", type=int, default=8188)
    ap.add_argument("--idle-minutes", type=float, default=20, help="after this long unused, stop ComfyUI, or free its memory if something else started it")
    ap.add_argument("--log-dir", default=HERE)
    ap.add_argument("--debug-dir", default=None,
                    help="where pictures and stories the app sends for debugging are saved (default: <log-dir>/debug)")
    ap.add_argument("--look-converter", default=None,
                    help="a Python script that converts the looks older stories send, run as soon as they arrive (default: none)")
    ap.add_argument("--picture-prefix", default="adventure", help="file name prefix of the app's pictures in ComfyUI's output folder")
    ap.add_argument("--reserve-vram", default="3",
                    help="GB of video memory ComfyUI leaves free; without it a 12 GB card overfills, spills into "
                         "system memory, and a sheet takes minutes where it took under one")
    ap.add_argument("--ollama", default=None, help="the ollama program, for checking character sheets (default: the one on the PATH)")
    ap.add_argument("--token", default=os.environ.get("ADVENTURE_HELPER_TOKEN", ""),
                    help="shared secret the app must send in the X-Adventure-Token header")
    a = ap.parse_args()
    token = a.token.strip()
    debug_dir = a.debug_dir or os.path.join(a.log_dir, "debug")

    py_embedded = os.path.join(a.comfy_dir, "python_embeded", "python.exe")
    comfy = Service("comfy",
                    [py_embedded, "-s", os.path.join("ComfyUI", "main.py"), "--windows-standalone-build",
                     "--listen", "127.0.0.1", "--port", str(a.comfy_port), "--disable-auto-launch",
                     "--reserve-vram", str(a.reserve_vram)],
                    a.comfy_dir, a.comfy_port, "/system_stats", os.path.join(a.log_dir, "comfy.log"))
    services = {"comfy": comfy}
    out_dir = os.path.join(a.comfy_dir, "ComfyUI", "output")
    checker = SheetChecker(py_embedded, out_dir, a.picture_prefix, a.log_dir, busy=lambda: painter_busy(a.comfy_port),
                           free=lambda: free_memory(a.comfy_port), ollama=a.ollama)

    watch = IdleWatch(comfy, a.idle_minutes * 60)

    def watchdog():
        while True:
            time.sleep(30)
            try:
                watch.check(time.time())
            except Exception as e:      # this thread must outlive anything ComfyUI answers
                print(f"watchdog: {e!r}", flush=True)

    threading.Thread(target=watchdog, daemon=True).start()

    class Handler(BaseHTTPRequestHandler):
        def reply(self, code, obj):
            body = json.dumps(obj).encode()
            self.send_response(code)
            self.send_header("Content-Type", "application/json")
            self.send_header("Content-Length", str(len(body)))
            self.end_headers()
            self.wfile.write(body)

        def status(self):
            idle = {n: round((time.time() - s.last_used) / 60, 1) for n, s in services.items()}
            return {"comfy": comfy.state(), "idle_minutes": idle,
                    "stops_after_minutes": a.idle_minutes, "checker": checker.state()}

        def query(self):
            return {k: v[0] for k, v in parse_qs(urlsplit(self.path).query).items()}

        def checked(self, answer):
            return self.reply(200, answer) if answer else self.reply(404, {"error": "no such sheet"})

        def targets(self):
            what = parse_qs(urlsplit(self.path).query).get("what", ["all"])[0]
            return list(services.values()) if what == "all" else [services[what]] if what in services else None

        def allowed(self):
            """True when no token is set, or the request carries the right one."""
            if not token:
                return True
            sent = self.headers.get("X-Adventure-Token", "")
            if hmac.compare_digest(sent.encode(), token.encode()):
                return True
            self.reply(401, {"error": "missing or wrong X-Adventure-Token"})
            return False

        def do_GET(self):
            path = urlsplit(self.path).path
            if not self.allowed():
                return
            if path == "/status":
                return self.reply(200, self.status())
            if path == "/convert/out":
                return self.converted()
            if path == "/check":
                return self.checked(checker.answer(self.query().get("tag", "")))
            if path == "/pictures":
                # Recent app pictures, newest first, even after ComfyUI restarted and forgot its history.
                files = [f for f in os.listdir(out_dir) if f.startswith(a.picture_prefix) and f.lower().endswith(".png")] if os.path.isdir(out_dir) else []
                files.sort(key=lambda f: os.path.getmtime(os.path.join(out_dir, f)), reverse=True)
                return self.reply(200, {"pictures": [{"name": f, "modified": os.path.getmtime(os.path.join(out_dir, f))} for f in files[:100]]})
            if path == "/picture":
                name = os.path.basename(parse_qs(urlsplit(self.path).query).get("name", [""])[0])
                full = os.path.join(out_dir, name)
                if not name.startswith(a.picture_prefix) or not os.path.isfile(full):
                    return self.reply(404, {"error": "no such picture"})
                data = open(full, "rb").read()
                self.send_response(200)
                self.send_header("Content-Type", "image/png")
                self.send_header("Content-Length", str(len(data)))
                self.end_headers()
                self.wfile.write(data)
                return
            self.reply(404, {"error": "not found"})

        def do_POST(self):
            path = urlsplit(self.path).path
            if not self.allowed():
                return
            if path in ("/debug/picture", "/debug/story", "/convert/in"):
                return self.debug(path)
            if path == "/check":
                q = self.query()
                return self.checked(checker.ask(q.pop("tag", ""), q))
            ts = self.targets()
            if ts is None or path not in ("/start", "/stop", "/touch"):
                return self.reply(404, {"error": "use /start, /stop or /touch with what=comfy|all"})
            for s in ts:
                s.start() if path == "/start" else s.stop() if path == "/stop" else s.touch()
            self.reply(200, self.status())

        def converted(self):
            if not token:
                return self.reply(403, {"error": "set a token (--token) for this"})
            try:
                with open(looks_path(debug_dir, "out", self.query().get("id")), "rb") as f:
                    data = f.read()
            except ValueError:
                return self.reply(400, {"error": "bad id"})
            except OSError:
                return self.reply(404, {"error": "not converted yet"})
            self.send_response(200)
            self.send_header("Content-Type", "application/json")
            self.send_header("Content-Length", str(len(data)))
            self.end_headers()
            self.wfile.write(data)

        def debug(self, path):
            """The app's debug mirror: saves what it sent under the debug folder. Only with a token set, since it
            writes large files to disk."""
            if not token:
                return self.reply(403, {"error": "set a token (--token) to take debug uploads"})
            try:
                length = int(self.headers.get("Content-Length", ""))
            except ValueError:
                return self.reply(411, {"error": "Content-Length needed"})
            limit = {"/debug/picture": DEBUG_LIMIT, "/convert/in": LOOKS_LIMIT}.get(path, STORY_LIMIT)
            if length <= 0 or length > limit:
                return self.reply(413, {"error": f"body must be 1 byte to {limit} bytes"})
            try:
                if path == "/debug/picture":
                    saved = save_debug_picture(debug_dir, self.rfile.read(length))
                elif path == "/convert/in":
                    body = self.rfile.read(length)
                    if len(body) < length:
                        raise ValueError("the files were cut short")
                    saved = save_looks(debug_dir, body)
                    if a.look_converter:
                        story_id = os.path.splitext(os.path.basename(saved))[0]
                        print("convert:", convert_looks(py_embedded, a.look_converter, debug_dir, story_id), flush=True)
                else:
                    q = parse_qs(urlsplit(self.path).query)
                    saved = save_debug_story(debug_dir, q.get("id", [""])[0], q.get("title", [""])[0], self.rfile, length)
            except (ValueError, TypeError, RecursionError) as e:  # bad JSON or base64 (binascii.Error is a ValueError)
                return self.reply(400, {"error": f"not saved: {e}"})
            except OSError as e:
                return self.reply(500, {"error": f"not saved: {e}"})
            print(f"debug: saved {saved}", flush=True)
            self.reply(200, {"saved": os.path.basename(saved)})

        def log_message(self, fmt, *args):
            pass

    print(f"Adventure Together PC helper on http://127.0.0.1:{a.port}; stops services after {a.idle_minutes} idle minutes"
          + ("; requests need the token" if token else "; no token set, so anyone who can reach it may use it"), flush=True)
    ThreadingHTTPServer(("127.0.0.1", a.port), Handler).serve_forever()


if __name__ == "__main__":
    main()
