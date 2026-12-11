"""Tests for the PC helper's debug mirror (saving what the app sends). Run: python -m unittest -v"""
import base64
import io
import json
import os
import tempfile
import unittest

import pc_helper


def b64(data):
    return base64.b64encode(data).decode()


def story(directory, story_id, title, body, length=None):
    return pc_helper.save_debug_story(directory, story_id, title, io.BytesIO(body), len(body) if length is None else length)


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


if __name__ == "__main__":
    unittest.main()
