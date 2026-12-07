"""Tests for the stats collector. Run: cd host/stats && python -m unittest"""

import json
import os
import socket
import tempfile
import threading
import unittest
import urllib.error
import urllib.request
from datetime import timedelta
from http.server import ThreadingHTTPServer

import stats_service as s

SCHEMA = s.load_schema(os.path.join(os.path.dirname(os.path.abspath(__file__)), "schema.json"))


def batch(day=None, nonce="0" * 31 + "1", **change):
    b = {
        "v": 1,
        "nonce": nonce,
        "day": day or s.today().isoformat(),
        "header": {"app": "2.0", "build": "120", "platform": "ios", "os": "27", "tier": "runsWell"},
        "counts": [{"e": "feature", "f": {"name": "rewind"}, "n": 3}],
    }
    b.update(change)
    return b


class Validation(unittest.TestCase):
    def test_a_good_batch_passes(self):
        self.assertTrue(s.valid_batch(batch(), SCHEMA, s.today()))

    def test_free_text_and_unknown_fields_fail(self):
        for counts in (
            [{"e": "feature", "f": {"name": "Mira opened the vault"}, "n": 1}],
            [{"e": "feature", "f": {"name": "rewind", "who": "Mira"}, "n": 1}],
            [{"e": "feature", "f": {}, "n": 1}],
            [{"e": "story", "f": {"name": "rewind"}, "n": 1}],
            [{"e": "feature", "f": {"name": "rewind"}, "n": 0}],
            [{"e": "feature", "f": {"name": "rewind"}, "n": True}],
            [{"e": "feature", "f": {"name": "rewind"}, "n": 1, "extra": 1}],
            [],
        ):
            self.assertFalse(s.valid_batch(batch(counts=counts), SCHEMA, s.today()), counts)

    def test_header_and_identity_fields_fail(self):
        self.assertFalse(s.valid_batch(batch(header={"app": "2.0", "build": "1", "platform": "ios", "os": "27",
                                                     "tier": "runsWell", "device": "abc"}), SCHEMA, s.today()))
        self.assertFalse(s.valid_batch(batch(header={"app": "two", "build": "1", "platform": "ios", "os": "27",
                                                     "tier": "runsWell"}), SCHEMA, s.today()))
        self.assertFalse(s.valid_batch(dict(batch(), user="someone"), SCHEMA, s.today()))
        self.assertFalse(s.valid_batch(batch(nonce="not-a-nonce"), SCHEMA, s.today()))

    def test_old_or_future_days_fail(self):
        self.assertFalse(s.valid_batch(batch(day=(s.today() - timedelta(days=20)).isoformat()), SCHEMA, s.today()))
        self.assertFalse(s.valid_batch(batch(day=(s.today() + timedelta(days=3)).isoformat()), SCHEMA, s.today()))
        self.assertFalse(s.valid_batch(batch(day="2026-02-30"), SCHEMA, s.today()))


class StoreTests(unittest.TestCase):
    def setUp(self):
        self.dir = tempfile.TemporaryDirectory()
        self.store = s.Store(os.path.join(self.dir.name, "stats.sqlite"))

    def tearDown(self):
        self.store.db.close()
        self.dir.cleanup()

    def test_resends_count_once_and_small_groups_fold(self):
        self.assertTrue(self.store.add(batch()))
        self.assertFalse(self.store.add(batch()))
        self.store.add(batch(nonce="0" * 31 + "2", counts=[{"e": "feature", "f": {"name": "fateCheck"}, "n": 2}]))
        self.store.fold(s.today())
        self.store.fold(s.today())          # folding twice adds nothing
        names = self.store.summary(s.today())["feature"]["name"]
        self.assertEqual(names, {"fewer than 5": 5})
        self.store.add(batch(nonce="0" * 31 + "3", counts=[{"e": "feature", "f": {"name": "rewind"}, "n": 4}]))
        self.store.fold(s.today())
        names = self.store.summary(s.today())["feature"]["name"]
        self.assertEqual(names, {"rewind": 7, "fewer than 5": 2})

    def test_old_data_is_deleted(self):
        self.store.add(batch())
        self.store.fold(s.today())
        self.store.fold(s.today() + timedelta(days=s.RAW_DAYS + 1))
        self.assertEqual(self.store.db.execute("SELECT COUNT(*) FROM batches").fetchone()[0], 0)
        self.assertEqual(self.store.db.execute("SELECT COUNT(*) FROM totals").fetchone()[0], 1)
        self.store.fold(s.today() + timedelta(days=s.TOTAL_DAYS + 1))
        self.assertEqual(self.store.db.execute("SELECT COUNT(*) FROM totals").fetchone()[0], 0)


def free_port():
    with socket.socket() as sock:
        sock.bind(("127.0.0.1", 0))
        return sock.getsockname()[1]


class Routes(unittest.TestCase):
    def setUp(self):
        self.dir = tempfile.TemporaryDirectory()
        self.store = s.Store(os.path.join(self.dir.name, "stats.sqlite"))
        self.up = ThreadingHTTPServer(("127.0.0.1", free_port()), s.upload_handler(self.store, SCHEMA, s.Limiter(1000)))
        self.page = ThreadingHTTPServer(("127.0.0.1", free_port()), s.page_handler(self.store))
        for srv in (self.up, self.page):
            threading.Thread(target=srv.serve_forever, daemon=True).start()

    def tearDown(self):
        for srv in (self.up, self.page):
            srv.shutdown()
            srv.server_close()
        self.store.db.close()
        self.dir.cleanup()

    def call(self, srv, method, path, body=None):
        req = urllib.request.Request(f"http://127.0.0.1:{srv.server_address[1]}{path}", method=method, data=body)
        if body is not None:
            req.add_header("Content-Type", "application/json")
        try:
            with urllib.request.urlopen(req, timeout=5) as r:
                return r.status, r.read()
        except urllib.error.HTTPError as e:
            return e.code, e.read()

    def test_upload_takes_good_batches_only(self):
        self.assertEqual(self.call(self.up, "GET", "/health")[0], 200)
        self.assertEqual(self.call(self.up, "POST", "/stats", json.dumps(batch()).encode())[0], 204)
        self.assertEqual(self.call(self.up, "POST", "/stats", json.dumps(batch()).encode())[0], 204)
        self.assertEqual(self.call(self.up, "POST", "/stats", b"not json")[0], 400)
        bad = batch(counts=[{"e": "feature", "f": {"name": "a dragon"}, "n": 1}])
        self.assertEqual(self.call(self.up, "POST", "/stats", json.dumps(bad).encode())[0], 422)

    def test_upload_listener_never_shows_the_page(self):
        self.assertEqual(self.call(self.up, "GET", "/")[0], 404)
        self.assertEqual(self.call(self.up, "GET", "/summary.json")[0], 404)
        self.assertEqual(self.call(self.page, "POST", "/stats", json.dumps(batch()).encode())[0], 501)

    def test_page_shows_totals(self):
        self.call(self.up, "POST", "/stats", json.dumps(batch(counts=[{"e": "feature", "f": {"name": "rewind"}, "n": 6}])).encode())
        self.store.fold(s.today())
        status, body = self.call(self.page, "GET", "/summary.json")
        self.assertEqual(status, 200)
        self.assertEqual(json.loads(body), {"feature": {"name": {"rewind": 6}}})
        status, body = self.call(self.page, "GET", "/")
        self.assertEqual(status, 200)
        self.assertIn(b"rewind", body)


if __name__ == "__main__":
    unittest.main()
