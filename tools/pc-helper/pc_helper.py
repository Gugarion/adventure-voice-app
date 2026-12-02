"""Adventure Together PC helper: starts ComfyUI and the table relay when the app asks, and stops them when idle.

Uses only Python's standard library. It is tiny and idle most of the time, so it can be left running;
the heavy programs (ComfyUI holds the graphics card) only run while you're playing.

    python pc_helper.py --comfy-dir "D:/ComfyUI_Windows_portable" --relay-dir "D:/relay-tables" --token <secret>

With a token (from --token or the ADVENTURE_HELPER_TOKEN environment variable), every request must carry it in
the X-Adventure-Token header (or, for /picture only, a token= query parameter, so the app can show the picture
directly). Type the same token in the app's Settings. Without one, the helper answers anyone who can reach it.

Endpoints (listens on 127.0.0.1; put it behind `tailscale serve` so only your tailnet reaches it):
    GET  /status            -> {"comfy": "stopped|starting|running", "relay": "...", "idle_minutes": N}
    POST /start?what=comfy  -> starts ComfyUI if needed (also what=relay, what=all); returns status at once
    POST /stop?what=comfy   -> stops it now
    GET  /pictures          -> recent app pictures in ComfyUI's output folder, newest first
    GET  /picture?name=...  -> one of those pictures (PNG)
"""
import argparse
import hmac
import json
import os
import subprocess
import sys
import threading
import time
import urllib.request
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from urllib.parse import parse_qs, urlsplit

HERE = os.path.dirname(os.path.abspath(__file__))


class Service:
    def __init__(self, name, cmd, cwd, port, health_path, log_path):
        self.name, self.cmd, self.cwd, self.port, self.health_path, self.log_path = name, cmd, cwd, port, health_path, log_path
        self.proc = None
        self.last_used = time.time()
        self.lock = threading.Lock()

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
            self.last_used = time.time()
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


def comfy_busy(port):
    """True while ComfyUI has work queued or running."""
    try:
        q = json.load(urllib.request.urlopen(f"http://127.0.0.1:{port}/queue", timeout=3))
        return bool(q.get("queue_running") or q.get("queue_pending"))
    except Exception:
        return False


def tables_mtime(folder):
    newest = 0.0
    for root, _, files in os.walk(folder):
        for f in files:
            try:
                newest = max(newest, os.path.getmtime(os.path.join(root, f)))
            except OSError:
                pass
    return newest


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--port", type=int, default=8789)
    ap.add_argument("--comfy-dir", required=True, help="the ComfyUI_Windows_portable folder")
    ap.add_argument("--comfy-port", type=int, default=8188)
    ap.add_argument("--relay-dir", required=True, help="where the relay keeps table files")
    ap.add_argument("--relay-port", type=int, default=8790)
    ap.add_argument("--idle-minutes", type=float, default=20, help="stop a service after this long unused")
    ap.add_argument("--log-dir", default=HERE)
    ap.add_argument("--picture-prefix", default="adventure", help="file name prefix of the app's pictures in ComfyUI's output folder")
    ap.add_argument("--token", default=os.environ.get("ADVENTURE_HELPER_TOKEN", ""),
                    help="shared secret the app must send in the X-Adventure-Token header")
    a = ap.parse_args()
    token = a.token.strip()

    py_embedded = os.path.join(a.comfy_dir, "python_embeded", "python.exe")
    comfy = Service("comfy",
                    [py_embedded, "-s", os.path.join("ComfyUI", "main.py"), "--windows-standalone-build",
                     "--listen", "127.0.0.1", "--port", str(a.comfy_port), "--disable-auto-launch"],
                    a.comfy_dir, a.comfy_port, "/system_stats", os.path.join(a.log_dir, "comfy.log"))
    relay = Service("relay",
                    [sys.executable, os.path.join(HERE, "..", "table-relay", "relay.py"),
                     "--port", str(a.relay_port), "--dir", a.relay_dir],
                    HERE, a.relay_port, "/", os.path.join(a.log_dir, "relay.log"))
    services = {"comfy": comfy, "relay": relay}

    def watchdog():
        last_tables = tables_mtime(a.relay_dir)
        while True:
            time.sleep(30)
            if comfy.state() == "running" and comfy_busy(a.comfy_port):
                comfy.last_used = time.time()
            t = tables_mtime(a.relay_dir)
            if t > last_tables:
                last_tables, relay.last_used = t, time.time()
            for s in services.values():
                if s.proc and s.state() != "stopped" and time.time() - s.last_used > a.idle_minutes * 60:
                    print(f"{s.name}: idle for {a.idle_minutes} min, stopping", flush=True)
                    s.stop()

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
            return {"comfy": comfy.state(), "relay": relay.state(), "idle_minutes": idle,
                    "stops_after_minutes": a.idle_minutes}

        def targets(self):
            what = parse_qs(urlsplit(self.path).query).get("what", ["all"])[0]
            return list(services.values()) if what == "all" else [services[what]] if what in services else None

        def allowed(self, path):
            """True when no token is set, or the request carries the right one."""
            if not token:
                return True
            sent = self.headers.get("X-Adventure-Token", "")
            if not sent and path == "/picture":
                sent = parse_qs(urlsplit(self.path).query).get("token", [""])[0]
            if hmac.compare_digest(sent.encode(), token.encode()):
                return True
            self.reply(401, {"error": "missing or wrong X-Adventure-Token"})
            return False

        def do_GET(self):
            path = urlsplit(self.path).path
            if not self.allowed(path):
                return
            if path == "/status":
                return self.reply(200, self.status())
            out_dir = os.path.join(a.comfy_dir, "ComfyUI", "output")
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
            if not self.allowed(path):
                return
            ts = self.targets()
            if ts is None or path not in ("/start", "/stop", "/touch"):
                return self.reply(404, {"error": "use /start, /stop or /touch with what=comfy|relay|all"})
            for s in ts:
                s.start() if path == "/start" else s.stop() if path == "/stop" else setattr(s, "last_used", time.time())
            self.reply(200, self.status())

        def log_message(self, fmt, *args):
            pass

    print(f"Adventure Together PC helper on http://127.0.0.1:{a.port}; stops services after {a.idle_minutes} idle minutes"
          + ("; requests need the token" if token else "; no token set, so anyone who can reach it may use it"), flush=True)
    ThreadingHTTPServer(("127.0.0.1", a.port), Handler).serve_forever()


if __name__ == "__main__":
    main()
