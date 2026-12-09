"""Launch work that the hang watch found on the main thread stays off it (UI run 45589509156,
25.11.2026, flow-other): the keychain read of the free-album count held the main thread for
2.3 s, and the database folder's file calls (setResourceValues in AppModel.databaseURL) for
220 ms. Both now run off it; these checks keep them there. The behaviour itself is tested in
App/AlbumistTests/PurchasesKeychainTests.swift and LaunchOffMainTests.swift."""
import os
import re
import unittest

ROOT = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "..", "..")


def read(*parts: str) -> str:
    with open(os.path.join(ROOT, *parts), encoding="utf-8") as f:
        return f.read()


def code_only(swift: str) -> str:
    """Swift without // comments, so a comment naming a call is no call."""
    return re.sub(r"//[^\n]*", "", swift)


class LaunchMainThreadRuleTests(unittest.TestCase):
    def test_the_keychain_is_only_reached_through_its_queue(self):
        purchases = code_only(read("App", "Albumist", "Platform", "Purchases.swift"))
        self.assertNotRegex(purchases, r"(LedgerKeychain|FilmKeychain)\.(load|save|loadNow|saveNow)\(")
        self.assertIn("keychain.beginLoad()", purchases)
        # The free films' copy (E30-21) is read the same way, and this iPhone's mark off the main thread.
        self.assertIn("filmKeychain?.beginLoad()", purchases)
        marks = [m.start() for m in re.finditer(r"deviceMark\?\(\)", purchases)]
        self.assertEqual(len(marks), 1, "Purchases reads the device mark once")
        self.assertIn("Task.detached", purchases[max(0, marks[0] - 80):marks[0]])
        keychain = code_only(read("App", "Albumist", "Platform", "LedgerKeychain.swift"))
        # Only the app's copies call the keychain itself, on their own serial queue: the album count and,
        # since E30-21, the film count.
        copies = list(re.finditer(
            r"Self\(queue: DispatchQueue\(label: \"[^\"]+\", qos: \.userInitiated\), asksForTime: true,\s*"
            r"read: \{ (\w+)\.loadNow\(\) \}, write: \{ \1\.saveNow\(\$0\) \}", keychain))
        self.assertEqual(sorted(m.group(1) for m in copies), ["FilmKeychain", "LedgerKeychain"])
        for call in re.finditer(r"\b(loadNow|saveNow)\(\)?", keychain):
            line = keychain[keychain.rfind("\n", 0, call.start()) + 1:keychain.find("\n", call.end())]
            if "static func" in line:
                continue
            self.assertTrue(any(m.start() <= call.start() < m.end() for m in copies), line)

    def test_a_plan_waits_for_the_keychain_before_it_checks_the_free_albums(self):
        model = code_only(read("App", "Albumist", "Model", "AppModel.swift"))
        # run() asks freeAlbumsRefusal before anything else of the plan runs; it waits for the
        # keychain before it checks.
        run = model[model.index("private func run(_ plan: ChangePlan"):]
        run = run[:run.index("\n    }\n")]
        self.assertIn("await freeAlbumsRefusal(plan, resume: resume)", run)
        refusal = model[model.index("private func freeAlbumsRefusal("):]
        refusal = refusal[:refusal.index("\n    }\n")]
        wait = refusal.index("await Purchases.shared.keychainRead()")
        # Since E30-21 it counts per album, and only once the purchase is read (KAUF-02).
        ready = refusal.index("await Purchases.shared.ready()")
        check = refusal.index("Purchases.shared.decide(plan.freeAlbums(")
        self.assertLess(wait, check)
        self.assertLess(ready, check)

    def test_the_database_folder_is_made_off_the_main_thread(self):
        model = code_only(read("App", "Albumist", "Model", "AppModel.swift"))
        self.assertIn("nonisolated static func databaseURL()", model)
        load = model[model.index("private func load() async"):]
        load = load[:load.index("\n    }\n")]
        calls = [m.start() for m in re.finditer(r"Self\.databaseURL\(\)", load)]
        self.assertEqual(len(calls), 1, "load() calls databaseURL() once")
        before = load[max(0, calls[0] - 80):calls[0]]
        self.assertIn("Task.detached", before)


if __name__ == "__main__":
    unittest.main()
