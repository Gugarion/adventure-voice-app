#!/usr/bin/env python3
"""Adventure Together stats collector: takes the anonymous daily stats phones send, keeps them briefly, and
shows the totals on a small page.

Python's standard library only. Two listeners, so only the upload can ever be made public:
- upload (default 127.0.0.1:8791): POST /stats and GET /health, nothing else;
- page   (default 127.0.0.1:8792): GET / (the Stats page) and GET /summary.json, never public.

Privacy, as the app promises it:
- every batch is checked against schema.json (the app's own list of fields and values); anything else is refused;
- no IP address, header or request line is ever logged or stored;
- raw batches are kept 30 days, daily totals 25 months, then deleted;
- the page folds any value seen fewer than 5 times into "fewer than 5", and never shows raw batches.
"""

import argparse
import html
import json
import os
import re
import sqlite3
import threading
import time
from datetime import date, datetime, timedelta, timezone
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer

HERE = os.path.dirname(os.path.abspath(__file__))
RAW_DAYS = 30
TOTAL_DAYS = 761          # 25 months
SMALL = 5                 # groups smaller than this are folded on the page
MAX_BODY = 256 * 1024
MAX_COUNTS = 2000
MAX_COUNT = 100_000
POSTS_PER_MINUTE = 600    # for the whole service; nothing is kept per sender

DAY = re.compile(r"^\d{4}-\d{2}-\d{2}$")
NONCE = re.compile(r"^[0-9a-f]{32}$")
APP = re.compile(r"^[0-9]{1,3}(\.[0-9]{1,3}){0,2}$")
BUILD = re.compile(r"^[0-9]{1,6}$")
OS = re.compile(r"^[0-9]{1,3}$")


def load_schema(path):
    with open(path, encoding="utf-8") as f:
        return json.load(f)


def today():
    return datetime.now(timezone.utc).date()


def valid_batch(b, schema, now_day):
    """True when the batch is exactly what the app may send, about a recent day."""
    if not isinstance(b, dict) or set(b) != {"v", "nonce", "day", "header", "counts"} or b["v"] != 1:
        return False
    if not isinstance(b["nonce"], str) or not NONCE.match(b["nonce"]):
        return False
    if not isinstance(b["day"], str) or not DAY.match(b["day"]):
        return False
    try:
        d = date.fromisoformat(b["day"])
    except ValueError:
        return False
    if not (now_day - timedelta(days=15) <= d <= now_day + timedelta(days=1)):
        return False
    h = b["header"]
    if not isinstance(h, dict) or set(h) != {"app", "build", "platform", "os", "tier"}:
        return False
    if not all(isinstance(h[k], str) for k in h):
        return False
    if not (APP.match(h["app"]) and BUILD.match(h["build"]) and OS.match(h["os"])):
        return False
    if h["platform"] not in schema["platforms"] or h["tier"] not in schema["tiers"]:
        return False
    counts = b["counts"]
    if not isinstance(counts, list) or not (1 <= len(counts) <= MAX_COUNTS):
        return False
    for c in counts:
        if not isinstance(c, dict) or set(c) != {"e", "f", "n"}:
            return False
        fields = schema["events"].get(c["e"]) if isinstance(c["e"], str) else None
        if fields is None or not isinstance(c["f"], dict) or set(c["f"]) != set(fields):
            return False
        if not all(isinstance(v, str) and v in fields[k] for k, v in c["f"].items()):
            return False
        if not isinstance(c["n"], int) or isinstance(c["n"], bool) or not (1 <= c["n"] <= MAX_COUNT):
            return False
    return True


class Store:
    """Raw batches (30 days) and daily totals (25 months) in one SQLite file."""

    def __init__(self, path):
        self.lock = threading.Lock()
        self.db = sqlite3.connect(path, check_same_thread=False)
        self.db.executescript("""
            PRAGMA journal_mode=WAL;
            CREATE TABLE IF NOT EXISTS batches (nonce TEXT PRIMARY KEY, day TEXT NOT NULL, body TEXT NOT NULL,
                                                folded INTEGER NOT NULL DEFAULT 0);
            CREATE TABLE IF NOT EXISTS totals (day TEXT NOT NULL, app TEXT NOT NULL, platform TEXT NOT NULL,
                                               tier TEXT NOT NULL, event TEXT NOT NULL, fields TEXT NOT NULL,
                                               n INTEGER NOT NULL,
                                               PRIMARY KEY (day, app, platform, tier, event, fields));
        """)

    def add(self, batch):
        """False when the same batch already came (a resend after a lost answer)."""
        with self.lock, self.db:
            cur = self.db.execute("INSERT OR IGNORE INTO batches (nonce, day, body) VALUES (?, ?, ?)",
                                  (batch["nonce"], batch["day"], json.dumps(batch, sort_keys=True)))
            return cur.rowcount == 1

    def fold(self, now_day):
        """Adds new batches into the daily totals, then deletes what is past its time."""
        with self.lock, self.db:
            rows = self.db.execute("SELECT nonce, body FROM batches WHERE folded = 0").fetchall()
            for nonce, body in rows:
                b = json.loads(body)
                h = b["header"]
                for c in b["counts"]:
                    self.db.execute(
                        "INSERT INTO totals VALUES (?, ?, ?, ?, ?, ?, ?) ON CONFLICT(day, app, platform, tier, event, fields) DO UPDATE SET n = n + excluded.n",
                        (b["day"], h["app"], h["platform"], h["tier"], c["e"], json.dumps(c["f"], sort_keys=True), c["n"]))
                self.db.execute("UPDATE batches SET folded = 1 WHERE nonce = ?", (nonce,))
            self.db.execute("DELETE FROM batches WHERE day < ?", ((now_day - timedelta(days=RAW_DAYS)).isoformat(),))
            self.db.execute("DELETE FROM totals WHERE day < ?", ((now_day - timedelta(days=TOTAL_DAYS)).isoformat(),))

    def summary(self, now_day, days=30):
        """Per event and field, how often each value came up over the last `days` days; small groups folded."""
        since = (now_day - timedelta(days=days)).isoformat()
        with self.lock:
            rows = self.db.execute("SELECT event, fields, n FROM totals WHERE day >= ?", (since,)).fetchall()
        out = {}
        for event, fields, n in rows:
            for k, v in json.loads(fields).items():
                out.setdefault(event, {}).setdefault(k, {}).setdefault(v, 0)
                out[event][k][v] += n
        for event in out.values():
            for field, values in event.items():
                folded = {v: n for v, n in values.items() if n >= SMALL}
                small = sum(n for n in values.values() if n < SMALL)
                if small:
                    folded["fewer than 5"] = small
                event[field] = folded
        return out


class Limiter:
    def __init__(self, per_minute):
        self.per_minute, self.lock, self.window, self.count = per_minute, threading.Lock(), 0, 0

    def allow(self):
        with self.lock:
            w = int(time.time() // 60)
            if w != self.window:
                self.window, self.count = w, 0
            self.count += 1
            return self.count <= self.per_minute


class Quiet(BaseHTTPRequestHandler):
    """Never logs: no addresses, no request lines."""
    server_version = "stats"
    sys_version = ""

    def log_message(self, *args):
        pass

    def answer(self, status, body=b"", kind="application/json"):
        self.send_response(status)
        self.send_header("Content-Type", kind)
        self.send_header("Content-Length", str(len(body)))
        self.send_header("Cache-Control", "no-store")
        self.end_headers()
        self.wfile.write(body)


def upload_handler(store, schema, limiter):
    class Upload(Quiet):
        def do_GET(self):
            if self.path == "/health":
                return self.answer(200, b'{"ok": true}')
            self.answer(404)

        def do_POST(self):
            if self.path != "/stats":
                return self.answer(404)
            if not limiter.allow():
                return self.answer(429)
            length = self.headers.get("Content-Length")
            if length is None or not length.isdigit():
                return self.answer(411)
            if int(length) > MAX_BODY:
                return self.answer(413)
            try:
                batch = json.loads(self.rfile.read(int(length)))
            except (ValueError, UnicodeDecodeError):
                return self.answer(400)
            if not valid_batch(batch, schema, today()):
                return self.answer(422)
            store.add(batch)
            self.answer(204)

        def do_PUT(self):
            self.answer(405)
        do_DELETE = do_PATCH = do_PUT
    return Upload


PAGE = """<!doctype html><meta charset="utf-8"><meta name="viewport" content="width=device-width">
<title>Adventure Together stats</title>
<style>body{{font:15px system-ui;margin:2rem;max-width:56rem}}h2{{margin-top:2rem}}table{{border-collapse:collapse;
margin:.5rem 0 1rem}}td,th{{padding:.2rem .8rem;border-bottom:1px solid #ddd;text-align:left}}td.n{{text-align:right}}</style>
<h1>Adventure Together stats</h1><p>Last 30 days. Values seen fewer than 5 times are folded together.</p>{body}"""


def page_handler(store):
    class Page(Quiet):
        def do_GET(self):
            s = store.summary(today())
            if self.path == "/summary.json":
                return self.answer(200, json.dumps(s, sort_keys=True).encode())
            if self.path != "/":
                return self.answer(404)
            parts = []
            for event in sorted(s):
                parts.append(f"<h2>{html.escape(event)}</h2>")
                for field in sorted(s[event]):
                    rows = "".join(f"<tr><td>{html.escape(v)}</td><td class=n>{n}</td></tr>"
                                   for v, n in sorted(s[event][field].items(), key=lambda kv: -kv[1]))
                    parts.append(f"<table><tr><th>{html.escape(field)}</th><th>count</th></tr>{rows}</table>")
            body = "".join(parts) or "<p>Nothing yet.</p>"
            self.answer(200, PAGE.format(body=body).encode(), "text/html; charset=utf-8")
    return Page


def serve(args):
    schema = load_schema(args.schema)
    os.makedirs(args.data, exist_ok=True)
    store = Store(os.path.join(args.data, "stats.sqlite"))
    upload = ThreadingHTTPServer((args.host, args.upload_port), upload_handler(store, schema, Limiter(POSTS_PER_MINUTE)))
    page = ThreadingHTTPServer((args.page_host, args.page_port), page_handler(store))

    def folding():
        while True:
            store.fold(today())
            time.sleep(3600)

    for target in (upload.serve_forever, page.serve_forever, folding):
        threading.Thread(target=target, daemon=True).start()
    print(f"stats: upload on {args.host}:{args.upload_port}, page on {args.page_host}:{args.page_port}", flush=True)
    threading.Event().wait()


def main():
    env = os.environ.get
    p = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    p.add_argument("--host", default=env("STATS_HOST", "127.0.0.1"))
    p.add_argument("--upload-port", type=int, default=int(env("STATS_UPLOAD_PORT", "8791")))
    p.add_argument("--page-host", default=env("STATS_PAGE_HOST", "127.0.0.1"))
    p.add_argument("--page-port", type=int, default=int(env("STATS_PAGE_PORT", "8792")))
    p.add_argument("--data", default=env("STATS_DATA", "./stats-data"))
    p.add_argument("--schema", default=env("STATS_SCHEMA", os.path.join(HERE, "schema.json")))
    serve(p.parse_args())


if __name__ == "__main__":
    main()
