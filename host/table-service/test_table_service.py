"""Tests for the table service: run with `python -m unittest` in this folder."""
import http.client
import json
import os
import shutil
import tempfile
import threading
import unittest

import table_service

TOKEN = "test-token-for-the-lantern-road"


class ServiceTests(unittest.TestCase):
    def setUp(self):
        self.data = tempfile.mkdtemp(prefix="table-service-")
        self.server, _, _ = table_service.make_server("127.0.0.1", 0, self.data, TOKEN, max_body=1000)
        self.port = self.server.server_address[1]
        threading.Thread(target=self.server.serve_forever, daemon=True).start()

    def tearDown(self):
        self.server.shutdown()
        self.server.server_close()
        shutil.rmtree(self.data, ignore_errors=True)

    def call(self, method, path, body=None, token=TOKEN, headers=None):
        c = http.client.HTTPConnection("127.0.0.1", self.port, timeout=10)
        h = dict(headers or {})
        if token is not None:
            h["Authorization"] = f"Bearer {token}"
        c.request(method, path, body=body, headers=h)
        r = c.getresponse()
        out = r.status, r.read(), r
        c.close()
        return out

    def names(self, folder):
        status, body, _ = self.call("GET", f"/list?dir={folder}")
        self.assertEqual(status, 200)
        return [f["name"] for f in json.loads(body)["files"]]

    def test_health_needs_no_token_and_says_nothing_else(self):
        status, body, _ = self.call("GET", "/health", token=None)
        self.assertEqual(status, 200)
        self.assertEqual(json.loads(body), {"ok": True})

    def test_write_read_replace_remove(self):
        self.assertEqual(self.call("GET", "/files/table.json")[0], 404)
        self.assertEqual(self.call("PUT", "/files/table.json", b"one")[0], 204)
        self.assertEqual(self.call("PUT", "/files/table.json", b"two")[0], 204)
        status, body, r = self.call("GET", "/files/table.json")
        self.assertEqual((status, body), (200, b"two"))
        self.assertEqual(r.getheader("Content-Type"), "application/octet-stream")
        self.assertEqual(self.call("DELETE", "/files/table.json")[0], 204)
        self.assertEqual(self.call("DELETE", "/files/table.json")[0], 204, "removing what isn't there is fine")
        self.assertEqual(self.call("GET", "/files/table.json")[0], 404)

    def test_empty_file_is_kept(self):
        self.assertEqual(self.call("PUT", "/files/a/empty.json", b"")[0], 204)
        self.assertEqual(self.call("GET", "/files/a/empty.json")[:2], (200, b""))

    def test_list_gives_names_sizes_and_times_in_order(self):
        for p in ["moves/b-2.json", "moves/a-1.json", "moves/notes.txt", "moves/deeper/x.json", "players/kit.json"]:
            self.assertEqual(self.call("PUT", "/files/" + p, b"{}")[0], 204)
        status, body, _ = self.call("GET", "/list?dir=moves")
        files = json.loads(body)["files"]
        self.assertEqual([f["name"] for f in files], ["a-1.json", "b-2.json", "notes.txt"], "files only, not folders")
        self.assertTrue(all(f["size"] == 2 and f["updated"] > 1_600_000_000 for f in files))
        self.assertEqual(self.names(""), [])
        self.assertEqual(self.names("nowhere"), [])

    def test_no_temporary_files_are_left_or_listed(self):
        self.call("PUT", "/files/t/a.json", b"x" * 500)
        self.assertEqual(os.listdir(os.path.join(self.data, "tables", "t")), ["a.json"])

    def test_missing_or_wrong_token_is_refused(self):
        self.call("PUT", "/files/secret.json", b"x")
        for token in [None, "", "wrong", TOKEN + "x", TOKEN[:-1]]:
            for method, path, body in [("GET", "/files/secret.json", None), ("PUT", "/files/secret.json", b"y"),
                                       ("DELETE", "/files/secret.json", None), ("GET", "/list?dir=", None)]:
                status, _, r = self.call(method, path, body, token=token)
                self.assertEqual(status, 401, f"{method} {path} with {token!r}")
                self.assertEqual(r.getheader("WWW-Authenticate"), 'Bearer realm="table"')
        status, _, _ = self.call("GET", "/files/secret.json", headers={"Authorization": TOKEN}, token=None)
        self.assertEqual(status, 401, "the word Bearer is required")
        self.assertEqual(self.call("GET", "/files/secret.json")[:2], (200, b"x"), "nothing changed")

    def test_hostile_paths_are_refused(self):
        outside = os.path.join(self.data, "escape.json")
        hostile = ["../escape.json", "a/../../escape.json", "..", ".", "a/./b.json", "a//b.json", "/escape.json",
                   "a/", "a\\..\\b.json", "%2e%2e/escape.json", "..%2fescape.json", ".hidden.json", ".tmp-abc",
                   "a b.json", "caf%C3%A9.json", "nul\x00.json", "a/" * 20 + "x.json", "x" * 129, ("a/" + "b" * 100) * 6,
                   "CON", "aux.json", "~/x.json", "a:b.json", "a%00.json"]
        for p in hostile:
            quoted = p.replace("\x00", "%00").replace(" ", "%20")
            for method, body in [("PUT", b"x"), ("GET", None), ("DELETE", None)]:
                status, _, _ = self.call(method, "/files/" + quoted, body)
                self.assertIn(status, (400, 404), f"{method} {p!r}")
                self.assertNotEqual(status, 204, f"{method} {p!r}")
            self.assertIn(self.call("GET", "/list?dir=" + quoted)[0], (400,), f"list {p!r}")
        self.assertFalse(os.path.exists(outside))
        self.assertFalse(os.path.exists(os.path.join(self.data, "tables", "escape.json")))
        self.assertEqual(self.call("GET", "/files/token")[0], 404, "the token file is outside the tables folder")
        self.assertEqual(self.call("GET", "/list?dir=..")[0], 400)

    def test_a_link_inside_the_folder_is_not_followed(self):
        os.symlink(self.data, os.path.join(self.data, "tables", "link"))
        self.assertEqual(self.call("GET", "/files/link/token")[0], 400)
        self.assertEqual(self.call("PUT", "/files/link/x.json", b"x")[0], 400)
        self.assertEqual(self.call("GET", "/list?dir=link")[0], 400)

    def test_bodies_over_the_limit_are_refused(self):
        self.assertEqual(self.call("PUT", "/files/big.json", b"x" * 1001)[0], 413)
        self.assertEqual(self.call("GET", "/files/big.json")[0], 404)
        self.assertEqual(self.call("PUT", "/files/ok.json", b"x" * 1000)[0], 204)

    def test_an_upload_must_say_its_length(self):
        c = http.client.HTTPConnection("127.0.0.1", self.port, timeout=10)
        c.putrequest("PUT", "/files/chunks.json")
        c.putheader("Authorization", f"Bearer {TOKEN}")
        c.putheader("Transfer-Encoding", "chunked")
        c.endheaders()
        c.send(b"1\r\nx\r\n0\r\n\r\n")
        self.assertEqual(c.getresponse().status, 411)
        c.close()

    def test_a_file_and_a_folder_cannot_share_a_path(self):
        self.assertEqual(self.call("PUT", "/files/a/b.json", b"x")[0], 204)
        self.assertEqual(self.call("PUT", "/files/a", b"x")[0], 409)
        self.assertEqual(self.call("PUT", "/files/a/b.json/c.json", b"x")[0], 409)
        self.assertEqual(self.call("DELETE", "/files/a")[0], 409)
        self.assertEqual(self.call("GET", "/files/a")[0], 404)

    def test_unknown_routes_and_methods(self):
        self.assertEqual(self.call("GET", "/nothing")[0], 404)
        self.assertEqual(self.call("GET", "/nothing", token=None)[0], 401, "nothing is said about routes without a token")
        self.assertEqual(self.call("PUT", "/list?dir=a", b"x")[0], 405)
        self.assertEqual(self.call("POST", "/files/a.json", b"x")[0], 501)

    def test_many_requests_share_one_connection(self):
        c = http.client.HTTPConnection("127.0.0.1", self.port, timeout=10)
        h = {"Authorization": f"Bearer {TOKEN}"}
        for i in range(5):
            c.request("PUT", f"/files/k/{i}.json", body=b"x", headers=h)
            self.assertEqual(c.getresponse().read(), b"")
            c.request("GET", f"/files/k/{i}.json", headers=h)
            self.assertEqual(c.getresponse().read(), b"x")
        c.close()


class PathRuleTests(unittest.TestCase):
    def test_good_paths(self):
        for p in ["table.json", "6F9619FF-8B86-D011-B42D-00C04FC964FF/players/kit.json", "a/b-c_d.e.json", "x" * 128]:
            self.assertTrue(table_service.valid_path(p), p)
        self.assertTrue(table_service.valid_path("", allow_empty=True))
        self.assertFalse(table_service.valid_path(""))


class TokenTests(unittest.TestCase):
    def setUp(self):
        self.data = tempfile.mkdtemp(prefix="table-token-")

    def tearDown(self):
        shutil.rmtree(self.data, ignore_errors=True)

    def test_made_once_then_kept(self):
        token, new = table_service.load_token(self.data, "")
        self.assertTrue(new)
        self.assertGreaterEqual(len(token), 40)
        self.assertEqual(os.stat(os.path.join(self.data, "token")).st_mode & 0o777, 0o600)
        self.assertEqual(table_service.load_token(self.data, ""), (token, False))

    def test_the_environment_wins(self):
        self.assertEqual(table_service.load_token(self.data, " mine "), ("mine", False))
        self.assertFalse(os.path.exists(os.path.join(self.data, "token")))


if __name__ == "__main__":
    unittest.main()
