#!/usr/bin/env python3
"""Adventure Together table relay.

A tiny file drop that lets friends who aren't in the same room play a story live. The host's phone and
each friend's phone read and write small JSON files here; the host's phone still runs the story.
Standard library only. Run it on a computer that stays on, and reach it with Tailscale (see README.md).

  python relay.py                    # listens on 127.0.0.1:8765, stores files in ./tables
  python relay.py --port 9000 --dir D:/relay-tables

Every table lives under its own table code, which works as the password: anyone with the address and
the code can read that table's files, so share the code only with the players.

  GET    /t/<code>/<path>            a file (404 if missing)
  PUT    /t/<code>/<path>            store a file (JSON, at most 1 MB)
  DELETE /t/<code>/<path>            remove a file
  GET    /t/<code>/<dir>/?list       the .json files in a folder, as a JSON list
  GET    /t/<code>/?stories          the story folders, as a JSON list
"""
import argparse
import json
import os
import re
import shutil
import threading
import time
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from urllib.parse import urlsplit

CODE = re.compile(r"^[A-Za-z0-9-]{12,64}$")
SEGMENT = re.compile(r"^[A-Za-z0-9_-][A-Za-z0-9._-]{0,99}$")
MAX_FILE = 1_000_000
MAX_TABLE = 50_000_000
STALE_DAYS = 60

lock = threading.Lock()
recent = {}          # client -> [timestamps], for a simple rate limit


def table_size(folder):
    total = 0
    for root, _, files in os.walk(folder):
        for f in files:
            total += os.path.getsize(os.path.join(root, f))
    return total


class Relay(BaseHTTPRequestHandler):
    server_version = "AdventureVoiceRelay/1"
    root = "tables"

    def log_message(self, fmt, *args):      # quiet: no paths or contents in the console
        pass

    def reply(self, status, body=b"", kind="application/json"):
        self.send_response(status)
        self.send_header("Content-Type", kind)
        self.send_header("Content-Length", str(len(body)))
        self.send_header("Cache-Control", "no-store")
        self.end_headers()
        if body:
            self.wfile.write(body)

    def limited(self):
        who = self.headers.get("X-Forwarded-For", self.client_address[0]).split(",")[0].strip()
        now = time.time()
        with lock:
            hits = [t for t in recent.get(who, []) if now - t < 60]
            hits.append(now)
            recent[who] = hits
        return len(hits) > 600              # ten requests a second, averaged over a minute

    def target(self):
        """Returns (table folder, file path or folder, query) or None when the request isn't allowed."""
        parts = urlsplit(self.path)
        bits = [b for b in parts.path.split("/") if b]
        if len(bits) < 2 or bits[0] != "t" or not CODE.match(bits[1]):
            return None
        rest = bits[2:]
        if len(rest) > 3 or not all(SEGMENT.match(b) for b in rest):
            return None
        table = os.path.join(self.root, bits[1])
        return table, os.path.join(table, *rest), parts.query

    def handle_any(self, method):
        if self.limited():
            return self.reply(429)
        t = self.target()
        if t is None:
            return self.reply(404)
        table, path, query = t
        if method == "GET":
            if query == "stories":
                names = sorted(d for d in os.listdir(table) if os.path.isdir(os.path.join(table, d))) if os.path.isdir(table) else []
                return self.reply(200, json.dumps(names).encode())
            if query == "list":
                names = sorted(f for f in os.listdir(path) if f.endswith(".json")) if os.path.isdir(path) else []
                return self.reply(200, json.dumps(names).encode())
            if not os.path.isfile(path):
                return self.reply(404)
            with open(path, "rb") as f:
                return self.reply(200, f.read())
        if method == "PUT":
            size = int(self.headers.get("Content-Length") or 0)
            if size <= 0 or size > MAX_FILE or not path.endswith(".json"):
                return self.reply(413 if size > MAX_FILE else 400)
            body = self.rfile.read(size)
            try:
                json.loads(body)
            except ValueError:
                return self.reply(400)
            with lock:
                if os.path.isdir(table) and table_size(table) + size > MAX_TABLE:
                    return self.reply(507)
                os.makedirs(os.path.dirname(path), exist_ok=True)
                tmp = path + ".part"
                with open(tmp, "wb") as f:
                    f.write(body)
                os.replace(tmp, path)
            return self.reply(204)
        if method == "DELETE":
            if os.path.isfile(path):
                os.remove(path)
            return self.reply(204)
        return self.reply(405)

    def do_GET(self):
        self.handle_any("GET")

    def do_PUT(self):
        self.handle_any("PUT")

    def do_DELETE(self):
        self.handle_any("DELETE")


def tidy(root):
    """Removes tables nobody has touched for a long time."""
    while True:
        cutoff = time.time() - STALE_DAYS * 86400
        for name in os.listdir(root):
            folder = os.path.join(root, name)
            if os.path.isdir(folder) and os.path.getmtime(folder) < cutoff:
                newest = max((os.path.getmtime(os.path.join(r, f)) for r, _, fs in os.walk(folder) for f in fs), default=0)
                if newest < cutoff:
                    shutil.rmtree(folder, ignore_errors=True)
        time.sleep(86400)


def main():
    ap = argparse.ArgumentParser(description="Adventure Together table relay")
    ap.add_argument("--host", default="127.0.0.1", help="address to listen on (default 127.0.0.1, for Tailscale Funnel or Serve)")
    ap.add_argument("--port", type=int, default=8765)
    ap.add_argument("--dir", default="tables", help="where table files are kept")
    args = ap.parse_args()
    os.makedirs(args.dir, exist_ok=True)
    Relay.root = os.path.abspath(args.dir)
    threading.Thread(target=tidy, args=(Relay.root,), daemon=True).start()
    print(f"Adventure Together relay on http://{args.host}:{args.port}, files in {Relay.root}")
    ThreadingHTTPServer((args.host, args.port), Relay).serve_forever()


if __name__ == "__main__":
    main()
