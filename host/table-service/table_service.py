"""Adventure Together table service: keeps a shared table's files on your own computer.

Uses only Python's standard library. The app's phones (and later Android and desktop players) read and write
the same small files by path; this service stores them as plain files in a data folder. The app signs and seals
what it writes, so the service never looks inside: it keeps bytes.

    python table_service.py --data ./data

Every request except /health must carry `Authorization: Bearer <token>`. The token comes from the
TABLE_SERVICE_TOKEN environment variable, or else from the file `token` in the data folder, which is made
(and printed once) on first start. Listens on 127.0.0.1 unless told otherwise.

Routes:
    GET    /health              -> 200 {"ok": true}            (no token needed; says nothing else)
    GET    /files/<path>        -> 200 the bytes, or 404
    PUT    /files/<path>        -> 204 stored (body = the bytes, Content-Length required)
    DELETE /files/<path>        -> 204 gone (also when it was never there)
    GET    /list?dir=<folder>   -> 200 {"files": [{"name", "size", "updated"}]}, files directly in that folder,
                                   sorted by name; "updated" is seconds since 1970. dir="" is the top.

A path is 1 to 16 parts joined by "/", each part 1 to 128 of A-Z a-z 0-9 . _ - and not starting with a dot;
512 characters at most. Anything else gets 400, so nothing can reach outside the data folder.
"""
import argparse
import hmac
import json
import os
import re
import secrets
import sys
import tempfile
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from urllib.parse import parse_qs, urlsplit

MAX_PATH = 512
MAX_PARTS = 16
PART = re.compile(r"^[A-Za-z0-9_-][A-Za-z0-9._-]{0,127}$")
# Names Windows won't create as files, in case someone runs this outside Docker on Windows.
WINDOWS_NAMES = {"CON", "PRN", "AUX", "NUL"} | {f"COM{i}" for i in range(10)} | {f"LPT{i}" for i in range(10)}
DEFAULT_MAX_BODY = 16 * 1024 * 1024   # pictures travel as files too; a table's own files are far smaller


def valid_path(path, allow_empty=False):
    """True for a path that stays inside the data folder: see the rules in the module notes."""
    if path == "":
        return allow_empty
    if len(path) > MAX_PATH:
        return False
    parts = path.split("/")
    if len(parts) > MAX_PARTS:
        return False
    return all(PART.match(p) and p.split(".")[0].upper() not in WINDOWS_NAMES for p in parts)


def load_token(data_dir, env_token):
    """The token from the environment, or the one kept in the data folder, made on first start.
    Returns (token, newly_made)."""
    if env_token.strip():
        return env_token.strip(), False
    path = os.path.join(data_dir, "token")
    if os.path.isfile(path):
        with open(path) as f:
            token = f.read().strip()
        if token:
            return token, False
    token = secrets.token_urlsafe(32)
    fd = os.open(path, os.O_WRONLY | os.O_CREAT | os.O_TRUNC, 0o600)
    with os.fdopen(fd, "w") as f:
        f.write(token + "\n")
    return token, True


class OutsideData(Exception):
    """A path that would lead out of the data folder."""


class Store:
    """The table files, kept under <data>/tables. The token file sits beside that folder, out of reach."""

    def __init__(self, data_dir):
        self.root = os.path.realpath(os.path.join(data_dir, "tables"))
        os.makedirs(self.root, exist_ok=True)

    def full(self, path):
        full = os.path.join(self.root, *path.split("/")) if path else self.root
        # The path rules already keep it inside; this also refuses a link someone placed in the folder.
        real = os.path.realpath(full)
        if real != self.root and not real.startswith(self.root + os.sep):
            raise OutsideData(path)
        return full

    def read(self, path):
        full = self.full(path)
        if not os.path.isfile(full):
            return None
        with open(full, "rb") as f:
            return f.read()

    def write(self, path, data):
        """Writes to a hidden temporary file beside the target, then swaps it in, so a reader never sees half a file."""
        full = self.full(path)
        folder = os.path.dirname(full)
        os.makedirs(folder, exist_ok=True)
        if os.path.isdir(full):
            raise IsADirectoryError(path)
        fd, temp = tempfile.mkstemp(dir=folder, prefix=".tmp-")
        try:
            with os.fdopen(fd, "wb") as f:
                f.write(data)
                f.flush()
                os.fsync(f.fileno())
            os.replace(temp, full)
        except BaseException:
            try:
                os.remove(temp)
            except OSError:
                pass
            raise

    def remove(self, path):
        full = self.full(path)
        if os.path.isdir(full):
            raise IsADirectoryError(path)
        try:
            os.remove(full)
        except FileNotFoundError:
            pass

    def list(self, folder):
        full = self.full(folder)
        if not os.path.isdir(full):
            return []
        out = []
        with os.scandir(full) as entries:
            for e in entries:
                if e.name.startswith(".") or not e.is_file(follow_symlinks=False):
                    continue
                st = e.stat(follow_symlinks=False)
                out.append({"name": e.name, "size": st.st_size, "updated": st.st_mtime})
        out.sort(key=lambda f: f["name"])
        return out


def make_handler(store, token, max_body):
    class Handler(BaseHTTPRequestHandler):
        protocol_version = "HTTP/1.1"
        timeout = 30          # a stalled client lets go of its thread
        server_version = "AdventureTableService/1"
        sys_version = ""

        def send(self, code, body=b"", content_type="application/json", close=False):
            self.send_response(code)
            if body or code not in (204, 304):
                self.send_header("Content-Type", content_type)
                self.send_header("Content-Length", str(len(body)))
            if close:
                self.send_header("Connection", "close")
                self.close_connection = True
            self.end_headers()
            if body and self.command != "HEAD":
                self.wfile.write(body)

        def reply(self, code, obj, close=False):
            self.send(code, json.dumps(obj).encode(), close=close)

        def allowed(self):
            """True when the request carries the right token; otherwise answers 401."""
            sent = self.headers.get("Authorization", "")
            if sent.startswith("Bearer ") and hmac.compare_digest(sent[7:].strip().encode(), token.encode()):
                return True
            self.send_response(401)
            body = json.dumps({"error": "missing or wrong token"}).encode()
            self.send_header("WWW-Authenticate", 'Bearer realm="table"')
            self.send_header("Content-Type", "application/json")
            self.send_header("Content-Length", str(len(body)))
            # The body of a refused upload is never read, so the connection can't be reused.
            if self.command == "PUT":
                self.send_header("Connection", "close")
                self.close_connection = True
            self.end_headers()
            self.wfile.write(body)
            return False

        def route(self):
            """('files', path), ('list', folder), ('health', None), or None; ('bad', None) for a bad path."""
            parts = urlsplit(self.path)
            if parts.path == "/health":
                return "health", None
            if parts.path == "/list":
                folder = parse_qs(parts.query, keep_blank_values=True).get("dir", [""])[0]
                return ("list", folder) if valid_path(folder, allow_empty=True) else ("bad", None)
            if parts.path.startswith("/files/"):
                path = parts.path[len("/files/"):]
                return ("files", path) if valid_path(path) else ("bad", None)
            return None

        def handle_errors(self, work, close=False):
            try:
                return work()
            except (IsADirectoryError, NotADirectoryError, FileExistsError):
                self.reply(409, {"error": "a folder and a file would share that path"}, close=close)
            except OutsideData:
                self.reply(400, {"error": "bad path"}, close=close)
            except OSError as e:
                print(f"storage error: {e.__class__.__name__}", file=sys.stderr, flush=True)
                self.reply(500, {"error": "could not store that just now"}, close=close)

        def do_GET(self):
            r = self.route()
            if r and r[0] == "health":
                return self.reply(200, {"ok": True})
            if not self.allowed():
                return
            if r is None:
                return self.reply(404, {"error": "not found"})
            kind, path = r
            if kind == "bad":
                return self.reply(400, {"error": "bad path"})
            if kind == "list":
                return self.handle_errors(lambda: self.reply(200, {"files": store.list(path)}))

            def read():
                data = store.read(path)
                if data is None:
                    return self.reply(404, {"error": "no such file"})
                self.send(200, data, "application/octet-stream")
            self.handle_errors(read)

        def do_PUT(self):
            if not self.allowed():
                return
            r = self.route()
            if r is None or r[0] not in ("files", "bad"):
                return self.reply(405 if r else 404, {"error": "PUT goes to /files/<path>"}, close=True)
            if r[0] == "bad":
                return self.reply(400, {"error": "bad path"}, close=True)
            if self.headers.get("Transfer-Encoding"):
                return self.reply(411, {"error": "send Content-Length, not chunks"}, close=True)
            length = self.headers.get("Content-Length")
            if length is None or not length.isdigit():
                return self.reply(411, {"error": "Content-Length required"}, close=True)
            length = int(length)
            if length > max_body:
                return self.reply(413, {"error": f"at most {max_body} bytes"}, close=True)
            data = self.rfile.read(length)
            if len(data) != length:
                return self.reply(400, {"error": "the body ended early"}, close=True)

            def write():
                store.write(r[1], data)
                self.send(204)
            self.handle_errors(write)

        def do_DELETE(self):
            if not self.allowed():
                return
            r = self.route()
            if r is None or r[0] not in ("files", "bad"):
                return self.reply(405 if r else 404, {"error": "DELETE goes to /files/<path>"})
            if r[0] == "bad":
                return self.reply(400, {"error": "bad path"})

            def remove():
                store.remove(r[1])
                self.send(204)
            self.handle_errors(remove)

        def log_message(self, fmt, *args):
            pass      # paths name tables and players; keep them out of logs

    return Handler


def make_server(host, port, data_dir, env_token="", max_body=DEFAULT_MAX_BODY):
    """The server, not yet serving, plus its token and whether that token was just made."""
    os.makedirs(data_dir, exist_ok=True)
    token, new = load_token(data_dir, env_token)
    server = ThreadingHTTPServer((host, port), make_handler(Store(data_dir), token, max_body))
    server.daemon_threads = True
    return server, token, new


def main():
    ap = argparse.ArgumentParser(description="Keeps shared table files for Adventure Together.")
    ap.add_argument("--host", default=os.environ.get("TABLE_SERVICE_HOST", "127.0.0.1"),
                    help="address to listen on (default 127.0.0.1: this computer only)")
    ap.add_argument("--port", type=int, default=int(os.environ.get("TABLE_SERVICE_PORT", "8790")))
    ap.add_argument("--data", default=os.environ.get("TABLE_SERVICE_DATA", "data"), help="folder for the token and the tables")
    ap.add_argument("--max-body", type=int, default=int(os.environ.get("TABLE_SERVICE_MAX_BODY", str(DEFAULT_MAX_BODY))),
                    help="largest file accepted, in bytes")
    a = ap.parse_args()
    server, token, new = make_server(a.host, a.port, a.data, os.environ.get("TABLE_SERVICE_TOKEN", ""), a.max_body)
    if new:
        print(f"New token (shown only this once; it is also in {os.path.join(a.data, 'token')}):\n\n    {token}\n", flush=True)
    print(f"Adventure Together table service on http://{a.host}:{a.port}", flush=True)
    if a.host not in ("127.0.0.1", "localhost", "::1"):
        print("Listening on every address here; in Docker, docker-compose.yml decides who can reach it.", flush=True)
    try:
        server.serve_forever()
    except KeyboardInterrupt:
        pass


if __name__ == "__main__":
    main()
