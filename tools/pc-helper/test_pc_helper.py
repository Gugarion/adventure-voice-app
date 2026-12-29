"""Tests for the PC helper: the debug mirror (saving what the app sends) and freeing an idle ComfyUI (against a
small fake of it). Run: python -m unittest -v"""
import base64
import io
import json
import os
import sys
import tempfile
import threading
import unittest
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer

import pc_helper


def b64(data):
    return base64.b64encode(data).decode()


def story(directory, story_id, title, body, length=None):
    return pc_helper.save_debug_story(directory, story_id, title, io.BytesIO(body), len(body) if length is None else length)


class ConvertTests(unittest.TestCase):
    ID = "1234abcd-0000-4000-8000-000000000000"

    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        self.dir = self.tmp.name

    def tearDown(self):
        self.tmp.cleanup()

    def parcel(self, **changes):
        return json.dumps(dict({"id": self.ID, "kind": "story", "files": {"visual.json": b64(b"{}")}}, **changes)).encode()

    def test_look_files_are_kept_under_their_id(self):
        path = pc_helper.save_looks(self.dir, self.parcel())
        with open(path, encoding="utf-8") as f:
            self.assertEqual(json.load(f)["files"], {"visual.json": b64(b"{}")})
        self.assertEqual(os.listdir(os.path.dirname(path)), [self.ID.upper() + ".json"])

    def test_nothing_else_is_taken(self):
        for bad in ({"id": "../../x"}, {"id": None}, {"kind": "chat"}, {"kind": ["story"]}, {"files": {}}, {"files": {"bible.md": b64(b"x")}},
                    {"kind": "universe"}, {"files": {"visual.json": "not base64!"}}, {"files": {"visual.json": 3}}):
            with self.assertRaises((ValueError, TypeError), msg=str(bad)):
                pc_helper.save_looks(self.dir, self.parcel(**bad))
        with self.assertRaises(ValueError):
            pc_helper.save_looks(self.dir, self.parcel()[:-5])
        self.assertFalse(os.path.exists(os.path.join(self.dir, "convert")))

    def test_the_converter_runs_on_that_story_with_its_answers(self):
        pc_helper.save_looks(self.dir, self.parcel())
        script = os.path.join(self.dir, "c.py")
        with open(script, "w", encoding="utf-8") as f:
            f.write("import sys\nprint('a')\nprint(*[a for a in sys.argv[2:] if not a.endswith('.json')])\n")
        run = lambda s: pc_helper.convert_looks(sys.executable, s, self.dir, self.ID)
        self.assertEqual(run(script), "--only " + self.ID)
        with open(os.path.join(self.dir, "convert", "answers.json"), "w", encoding="utf-8") as f:
            f.write("{}")
        self.assertEqual(run(script), "--only " + self.ID + " --answers")
        self.assertTrue(run(script + "x").startswith("failed"))

    def test_a_conversion_does_not_outwait_the_phone(self):
        with pc_helper.CONVERTING:
            self.assertTrue(pc_helper.convert_looks(sys.executable, "none.py", self.dir, self.ID, limit=0.05).startswith("failed"))

    def test_an_id_cannot_leave_the_folder(self):
        for bad in ("", None, "..", "../../" + self.ID[:30], "{" + self.ID[:34] + "}"):
            with self.assertRaises(ValueError):
                pc_helper.looks_path(self.dir, "out", bad)


class DebugMirrorTests(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        self.dir = self.tmp.name

    def tearDown(self):
        self.tmp.cleanup()

    def test_a_picture_is_saved_with_its_prompt_and_references(self):
        body = json.dumps({
            "story": {"id": "1234abcd-0000-0000-0000-000000000000", "title": "Harbour Lights"},
            "tag": "ab12cd34", "kind": "scene", "by": "PC", "sentText": "A ferry at dusk",
            "picture": b64(b"png-bytes"), "references": [b64(b"ref-one"), b64(b"ref-two")],
        }).encode()
        path = pc_helper.save_debug_picture(self.dir, body)
        folder = os.path.dirname(path)
        self.assertEqual(os.path.basename(folder), "Harbour_Lights_1234abcd")
        saved = json.load(open(path, encoding="utf-8"))
        self.assertNotIn("picture", saved)
        self.assertNotIn("references", saved)
        self.assertEqual(saved["sentText"], "A ferry at dusk")
        self.assertTrue(saved["files"]["picture"].endswith("_ab12cd34.png"))
        self.assertEqual(open(os.path.join(folder, saved["files"]["picture"]), "rb").read(), b"png-bytes")
        refs = saved["files"]["references"]
        self.assertEqual([open(os.path.join(folder, r), "rb").read() for r in refs], [b"ref-one", b"ref-two"])

    def test_names_from_the_phone_cannot_leave_the_debug_folder(self):
        body = json.dumps({"story": {"id": "../../x", "title": "..\\..\\Windows"}, "tag": "../../evil",
                           "picture": b64(b"p")}).encode()
        path = pc_helper.save_debug_picture(self.dir, body)
        self.assertTrue(os.path.realpath(path).startswith(os.path.realpath(self.dir) + os.sep))
        self.assertEqual(os.path.dirname(os.path.dirname(path)), self.dir)
        saved = story(self.dir, "/etc", "../..", b"{}")
        self.assertEqual(os.path.dirname(os.path.dirname(saved)), self.dir)

    def test_a_story_backup_is_kept_as_it_came(self):
        body = b'{"stories": [' + b'"x",' * 500_000 + b'"y"]}'           # bigger than one chunk
        path = story(self.dir, "5678efgh-1111", "Harbour Lights", body)
        self.assertEqual(os.path.basename(os.path.dirname(path)), "Harbour_Lights_5678efgh")
        self.assertTrue(os.path.basename(path).startswith("story_"))
        self.assertEqual(open(path, "rb").read(), body)

    def test_bodies_that_are_not_the_apps_json_are_refused(self):
        with self.assertRaises(ValueError):
            pc_helper.save_debug_picture(self.dir, b"not json")
        with self.assertRaises(ValueError):
            pc_helper.save_debug_picture(self.dir, b"[1, 2]")
        with self.assertRaises(ValueError):
            pc_helper.save_debug_picture(self.dir, json.dumps({"picture": "%%%"}).encode())
        with self.assertRaises(ValueError):
            story(self.dir, "id", "t", b"not json")
        with self.assertRaises(ValueError):                         # cut short: nothing is left behind
            story(self.dir, "id", "t", b'{"a": 1}', length=100)
        leftovers = [f for _, _, files in os.walk(self.dir) for f in files if f.startswith("story_")]
        self.assertEqual(leftovers, [])


class FakeComfy:
    """The few ComfyUI routes the helper's watchdog asks, on a free local port."""

    def __init__(self):
        self.queue, self.queue_later, self.history, self.freed = [], [], {}, []
        self.broken = set()                 # paths that answer 500
        fake = self

        class Handler(BaseHTTPRequestHandler):
            def reply(self, obj):
                body = json.dumps(obj).encode()
                self.send_response(500 if self.path.split("?")[0] in fake.broken else 200)
                self.send_header("Content-Length", str(len(body)))
                self.end_headers()
                self.wfile.write(body)

            def do_GET(self):
                if self.path == "/queue":
                    queued = fake.queue
                    if fake.queue_later:        # what the next look at the queue finds
                        fake.queue = fake.queue_later.pop(0)
                    return self.reply({"queue_running": queued, "queue_pending": []})
                if self.path.startswith("/history"):
                    return self.reply(dict(list(fake.history.items())[-1:]))
                self.reply({})

            def do_POST(self):
                body = self.rfile.read(int(self.headers["Content-Length"]))
                if self.path == "/free" and "/free" not in fake.broken:
                    fake.freed.append(json.loads(body))
                self.reply({})

            def log_message(self, fmt, *args):
                pass

        self.server = ThreadingHTTPServer(("127.0.0.1", 0), Handler)
        self.port = self.server.server_address[1]
        threading.Thread(target=self.server.serve_forever, daemon=True).start()

    def finish(self, job_id, at):
        self.history[job_id] = {"status": {"messages": [["execution_start", {"timestamp": int((at - 5) * 1000)}],
                                                        ["execution_success", {"timestamp": int(at * 1000)}]]}}

    def close(self):
        self.server.shutdown()
        self.server.server_close()


class OwnProcess:
    """Stands for the ComfyUI process the helper started."""

    def __init__(self):
        self.stopped = False

    def poll(self):
        return 0 if self.stopped else None

    def terminate(self):
        self.stopped = True

    def wait(self, timeout=None):
        return 0


START = 1_000_000.0             # when the helper started, in these tests


class IdleTests(unittest.TestCase):
    def setUp(self):
        self.fake = FakeComfy()
        self.addCleanup(self.fake.close)
        self.comfy = pc_helper.Service("comfy", [], ".", self.fake.port, "/system_stats", os.devnull)
        self.comfy.last_used = START
        self.watch = pc_helper.IdleWatch(self.comfy, idle_seconds=20 * 60)

    def at(self, minutes):
        self.watch.check(START + minutes * 60)

    def frees(self):
        return len(self.fake.freed)

    def test_someone_elses_comfyui_is_freed_once_counting_from_its_last_job(self):
        self.fake.finish("a", START - 15 * 60)          # finished 15 minutes before the helper started
        self.at(4)
        self.assertEqual(self.frees(), 0)
        self.at(6)
        self.assertEqual(self.fake.freed, [{"unload_models": True, "free_memory": True}])
        self.at(60)
        self.assertEqual(self.frees(), 1)

    def test_a_short_job_between_two_checks_is_noticed_and_allows_another_free(self):
        self.fake.finish("a", START - 60 * 60)
        self.at(0.5)
        self.assertEqual(self.frees(), 1)
        self.fake.finish("b", START + 10 * 60)          # started and finished between checks
        self.at(29)
        self.assertEqual(self.frees(), 1)
        self.at(31)
        self.assertEqual(self.frees(), 2)

    def test_queued_work_counts_as_use(self):
        self.fake.queue = [["job"]]
        self.at(25)
        self.fake.queue = []
        self.at(44)
        self.assertEqual(self.frees(), 0)
        self.at(46)
        self.assertEqual(self.frees(), 1)

    def test_an_unreadable_queue_or_history_counts_as_busy_and_is_no_reason_to_free_again(self):
        self.fake.broken = {"/queue"}
        self.at(30)
        self.fake.broken = {"/history"}
        self.at(60)
        self.fake.broken = set()
        self.at(79)
        self.assertEqual(self.frees(), 0)
        self.at(81)
        self.assertEqual(self.frees(), 1)
        self.fake.broken = {"/queue"}
        self.at(90)
        self.fake.broken = set()
        self.at(120)
        self.assertEqual(self.frees(), 1)

    def test_work_queued_just_before_freeing_stops_it(self):
        self.at(0)
        self.fake.queue_later = [[["job"]]]             # empty at the first look, busy at the second
        self.at(21)
        self.assertEqual(self.frees(), 0)

    def test_a_failed_free_is_tried_again(self):
        self.fake.broken = {"/free"}
        self.at(0)
        self.at(21)
        self.assertEqual(self.frees(), 0)
        self.fake.broken = set()
        self.at(22)
        self.assertEqual(self.frees(), 1)

    def test_the_app_using_it_holds_off_freeing(self):
        self.fake.finish("a", START - 60 * 60)
        self.comfy.touch(START + 10 * 60)
        self.at(29)
        self.assertEqual(self.frees(), 0)
        self.at(31)
        self.assertEqual(self.frees(), 1)

    def test_the_helpers_own_comfyui_is_stopped_not_freed(self):
        own = self.comfy.proc = OwnProcess()
        self.at(19)
        self.assertFalse(own.stopped)
        self.at(21)
        self.assertTrue(own.stopped)
        self.assertEqual(self.frees(), 0)

    def test_the_helpers_own_comfyui_stays_while_short_jobs_come(self):
        own = self.comfy.proc = OwnProcess()
        self.at(1)
        self.fake.finish("a", START + 15 * 60)
        self.at(21)
        self.assertFalse(own.stopped)
        self.at(36)
        self.assertTrue(own.stopped)


if __name__ == "__main__":
    unittest.main()
