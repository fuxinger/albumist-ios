"""mac_needed.py: a draft's run that would only double the full run orders no Mac; anything unclear orders it as before.

The two answers are cut down from GitHub's own of 22.12.2026 for #204 (pulls/204, commits/76f99024), whose CI Mac job ran 47
minutes beside its full run: the draft was opened 03:55:08 UTC and marked ready in the same minute.

Run: python3 -m unittest discover -s .github/scripts/tests -v
"""
import io
import os
import sys
import tempfile
import unittest
from contextlib import redirect_stdout
from unittest import mock

sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), ".."))
import mac_needed  # noqa: E402

HEAD = "76f99024" + "0" * 32
PULL = {"number": 204, "state": "open", "draft": False, "head": {"sha": HEAD, "ref": "claude/project-thread-s40xiv"}}
COMMIT = {"sha": HEAD, "commit": {"message": "Paket: Entwurf A, neuer Film, Reise-Alben (Z326) und Stadtalben (Z330)"}}


def message(text):
    return {"sha": HEAD, "commit": {"message": text}}


class DecideTests(unittest.TestCase):
    def test_a_draft_marked_ready_meanwhile_needs_no_mac(self):
        needed, why = mac_needed.decide(PULL, COMMIT, HEAD)
        self.assertFalse(needed)
        self.assertIn("ready for review", why)

    def test_a_draft_needs_its_mac(self):
        self.assertTrue(mac_needed.decide(dict(PULL, draft=True), COMMIT, HEAD)[0])

    def test_a_newer_head_or_a_closed_pull_request_changes_nothing(self):
        # Ready, but another commit is the head: no full run tests this one.
        self.assertTrue(mac_needed.decide(dict(PULL, head={"sha": "b" * 40}), COMMIT, HEAD)[0])
        self.assertTrue(mac_needed.decide(dict(PULL, state="closed"), COMMIT, HEAD)[0])

    def test_the_mark_asks_for_linux_only(self):
        draft = dict(PULL, draft=True)
        for text in ("Zählung [linux]", "Zählung\n\nNur die Prüfungen auf Linux. [Linux]\n"):
            with self.subTest(text=text):
                needed, why = mac_needed.decide(draft, message(text), HEAD)
                self.assertFalse(needed)
                self.assertIn("[linux]", why)
        for text in ("Linux-Prüfung schneller", "linux", ""):
            with self.subTest(text=text):
                self.assertTrue(mac_needed.decide(draft, message(text), HEAD)[0])

    def test_an_answer_without_its_fields_orders_the_mac(self):
        self.assertTrue(mac_needed.decide({}, {}, HEAD)[0])
        self.assertTrue(mac_needed.decide({"head": {"sha": HEAD}, "state": "open"}, {"commit": None}, HEAD)[0])


class MainTests(unittest.TestCase):
    def run_main(self, answers):
        def call(path):
            answer = answers[path]
            if isinstance(answer, Exception):
                raise answer
            return answer

        with tempfile.TemporaryDirectory() as folder:
            output, out = os.path.join(folder, "output"), io.StringIO()
            with redirect_stdout(out):
                status = mac_needed.main(["--pr", "204", "--sha", HEAD], call=call, env={"GITHUB_OUTPUT": output})
            with open(output, encoding="utf-8") as f:
                return status, out.getvalue(), f.read()

    def test_the_double_is_left_out_and_said(self):
        status, out, output = self.run_main({"pulls/204": PULL, f"commits/{HEAD}": COMMIT})
        self.assertEqual(status, 0)
        self.assertIn("MAC_NEEDED no: ", out)
        self.assertIn("::notice title=No Mac for this draft::", out)
        self.assertTrue(output.startswith("needed=false\nwhy="))

    def test_an_unreadable_answer_never_leaves_a_test_out(self):
        for path in ("pulls/204", f"commits/{HEAD}"):
            answers = {"pulls/204": PULL, f"commits/{HEAD}": COMMIT, path: OSError("503\nneeded=false")}
            with self.subTest(path=path):
                status, out, output = self.run_main(answers)
                self.assertEqual(status, 0)
                self.assertNotIn("::notice", out)
                # One line each, so an answer's text cannot set the output itself.
                self.assertEqual(output.splitlines()[0], "needed=true")
                self.assertEqual(len(output.splitlines()), 2)

    def test_the_question_is_asked_twice_at_most(self):
        env = {"GITHUB_REPOSITORY": "o/r", "GH_TOKEN": "t"}
        with mock.patch.dict(os.environ, env), mock.patch.object(mac_needed.time, "sleep"), \
                mock.patch.object(mac_needed.urllib.request, "urlopen", side_effect=OSError("down")) as asked:
            with self.assertRaises(OSError):
                mac_needed.api("pulls/204")
            self.assertEqual(asked.call_count, 2)
            self.assertEqual(asked.call_args.kwargs, {"timeout": 20})
        with mock.patch.dict(os.environ, env), mock.patch.object(mac_needed.time, "sleep"), \
                mock.patch.object(mac_needed.urllib.request, "urlopen", side_effect=[OSError("reset"), io.BytesIO(b'{"a": 1}')]):
            self.assertEqual(mac_needed.api("pulls/204"), {"a": 1})


if __name__ == "__main__":
    unittest.main()
