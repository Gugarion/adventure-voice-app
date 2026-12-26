"""Tests for the line of sheets to check: who gets the graphics card when, and what happens when something is missing.
The model itself is replaced. Run: python -m unittest -v"""
import json
import os
import tempfile
import time
import unittest

import checker


class FakeOllama:
    def __init__(self, events, state="ready"):
        self.events, self.is_state = events, state

    def state(self):
        return self.is_state

    def start(self):
        self.events.append("start")

    def close(self):
        self.events.append("close")


class CheckerTests(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        self.addCleanup(self.tmp.cleanup)
        self.events = []
        self.painting = []              # what ComfyUI answers next; then False
        self.free_mb = 11000

    def make(self, look=None, state="ready"):
        c = checker.SheetChecker("python", self.tmp.name, "adventure", self.tmp.name,
                                 busy=lambda: self.painting.pop(0) if self.painting else False,
                                 free=lambda: self.events.append("free"),
                                 sleep=lambda s: self.events.append("sleep"), memory=lambda: self.free_mb)
        c.ollama = FakeOllama(self.events, state)
        def seen(sheet):
            self.events.append("look")
            return look(sheet) if look else []
        c.look = seen
        return c

    def picture(self, tag):
        open(os.path.join(self.tmp.name, f"adventure_{tag}_00001_.png"), "wb").close()

    def settled(self, c, tag):
        for _ in range(500):
            if c.worker is None and c.answer(tag)["state"] in ("done", "unchecked"):
                return c.answer(tag)
            time.sleep(0.01)
        self.fail("no answer")

    def test_a_sheet_is_checked_once_the_painter_rests_and_the_card_is_given_back(self):
        self.picture("ab12")
        self.painting = [True, True]
        c = self.make(look=lambda s: ["wrong sex"])
        self.assertIn(c.ask("ab12", {"sex": "woman"})["state"], ("waiting", "checking", "done"))
        self.assertEqual(self.settled(c, "ab12"), {"state": "done", "faults": ["wrong sex"]})
        self.assertEqual(self.events, ["sleep", "sleep", "free", "start", "look", "close"])

    def test_sheets_in_line_share_one_change_of_the_card(self):
        for tag in ("a", "b", "c"):
            self.picture(tag)
        c = self.make()
        def first(sheet):
            if len(c.sheets) == 1:
                c.ask("b", {})
                c.ask("c", {})
            return []
        c.look = lambda sheet: self.events.append("look") or first(sheet)
        c.ask("a", {})
        self.settled(c, "c")
        self.assertEqual(self.events, ["free", "start", "look", "look", "look", "close"])

    def test_asked_again_a_sheet_keeps_its_answer(self):
        self.picture("ab12")
        c = self.make(look=lambda s: ["tusks"])
        c.ask("ab12", {})
        self.settled(c, "ab12")
        self.assertEqual(c.ask("ab12", {}), {"state": "done", "faults": ["tusks"]})
        self.assertEqual(self.events.count("look"), 1)

    def test_without_the_model_or_the_memory_a_sheet_is_unchecked(self):
        self.picture("ab12")
        for state, mb in (("no ollama", 11000), ("no model", 11000), ("ready", 3000)):
            self.events, self.free_mb = [], mb
            c = self.make(state=state)
            c.ask("ab12", {})
            self.assertEqual(self.settled(c, "ab12"), {"state": "unchecked", "faults": []}, state)
            self.assertNotIn("look", self.events)
            self.assertNotIn("close", self.events)
        notes = [json.loads(line) for line in open(os.path.join(self.tmp.name, "sheet-checks.jsonl"), encoding="utf-8")]
        self.assertEqual([n["unchecked"] for n in notes], ["no ollama", "no model", "only 3000 MB of graphics memory free"])

    def test_a_check_that_breaks_leaves_the_sheet_unchecked_and_the_card_free(self):
        self.picture("ab12")
        self.picture("cd34")
        def broken(sheet):
            raise RuntimeError("out of memory")
        c = self.make(look=broken)
        c.ask("ab12", {})
        self.assertEqual(self.settled(c, "ab12")["state"], "unchecked")
        self.assertEqual(self.events[-1], "close")
        c.look = lambda sheet: []
        c.ask("cd34", {})
        self.assertEqual(self.settled(c, "cd34")["state"], "done", "the next one is looked at as usual")

    def test_a_painter_that_never_rests_ends_the_wait(self):
        self.picture("ab12")
        self.painting = [True] * 1000
        c = self.make()
        c.ask("ab12", {})
        self.assertEqual(self.settled(c, "ab12")["state"], "unchecked")
        self.assertNotIn("free", self.events)

    def test_the_answer_waits_until_the_card_is_free(self):
        self.picture("ab12")
        c = self.make(look=lambda s: ["tusks"])
        c.ollama.close = lambda: self.events.append(c.sheets["ab12"]["state"])
        c.ask("ab12", {})
        self.settled(c, "ab12")
        self.assertEqual(self.events[-1], "checking")

    def test_a_sheet_nobody_asks_for_any_more_is_let_go(self):
        self.picture("ab12")
        self.painting = [True] * 1000
        clock = [0]
        c = self.make()
        c.now = lambda: clock[0]
        def later(seconds):
            clock[0] += seconds
        c.sleep = later
        c.ask("ab12", {})
        for _ in range(500):
            if c.worker is None:
                break
            time.sleep(0.01)
        self.assertEqual(c.sheets, {})
        self.assertNotIn("look", self.events)
        self.painting = []
        c.ask("ab12", {})
        self.assertEqual(self.settled(c, "ab12")["state"], "done", "asked again, it's back in line")

    def test_a_worker_that_died_is_replaced(self):
        self.picture("ab12")
        self.picture("cd34")
        c = self.make()
        c.note = lambda *a: (_ for _ in ()).throw(SystemExit)
        c.ask("ab12", {})
        for _ in range(500):
            if not c.worker.is_alive():
                break
            time.sleep(0.01)
        del c.note
        c.ask("cd34", {})
        self.assertEqual(self.settled(c, "cd34")["state"], "done")

    def test_only_the_apps_pictures_and_known_wishes_are_taken(self):
        self.picture("ab12")
        c = self.make()
        for tag in ("", "zz", "../ab12", "ab12*"):
            self.assertIsNone(c.ask(tag, {}))
            self.assertIsNone(c.answer(tag))
        c.ask("ab12", {"sex": "woman", "ears": "square", "other": "x"})
        self.settled(c, "ab12")
        self.assertEqual(c.sheets["ab12"]["wants"], {"sex": "woman"})


if __name__ == "__main__":
    unittest.main()
