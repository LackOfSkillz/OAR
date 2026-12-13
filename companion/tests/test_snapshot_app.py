"""tools/snapshot_app.pyw: the desktop button that saves a character snapshot
into Downloads (Gary, 2026-12-13). The window needs a screen; the logic
(Snapshot) is tested here with a fake save and a fake Lua runner."""

import importlib.machinery
import importlib.util
import json
import os
import tempfile
import unittest

HERE = os.path.dirname(os.path.abspath(__file__))
REPO = os.path.dirname(os.path.dirname(HERE))
loader = importlib.machinery.SourceFileLoader("snapshot_app", os.path.join(REPO, "tools", "snapshot_app.pyw"))
spec = importlib.util.spec_from_loader("snapshot_app", loader)
app = importlib.util.module_from_spec(spec)
loader.exec_module(app)


def fake_root(tmp):
    acct = os.path.join(tmp, "WTF", "Account", "1")
    os.makedirs(os.path.join(acct, "SavedVariables"))
    with open(os.path.join(acct, "SavedVariables", "Outrider.lua"), "w") as fh:
        fh.write("Outrider_DB = {}\n")
    os.makedirs(os.path.join(tmp, "tools"))
    with open(os.path.join(tmp, "tools", "local.json"), "w") as fh:
        json.dump({"wtfAccountDir": acct}, fh)
    return acct


class SnapshotTest(unittest.TestCase):
    def test_lists_characters_newest_record_first(self):
        with tempfile.TemporaryDirectory() as tmp:
            fake_root(tmp)
            calls = []

            def run(args):
                calls.append(args)
                return 0, ("Gekkar-Mcluvvin\t6\tROGUE\tno record\n"
                           "Khreos-Airwolf\t33\tHUNTER\t2026-12-13 08:03\n"
                           "Jekkar-Mcluvin\t14\tROGUE\t2026-12-13 11:46\n")
            snap = app.Snapshot(root=tmp, run=run, out_dir=os.path.join(tmp, "dl"))
            keys = [k for k, _ in snap.characters()]
            self.assertEqual(keys, ["Jekkar-Mcluvin", "Khreos-Airwolf", "Gekkar-Mcluvvin"])
            self.assertEqual(calls[0][2], "--list")
            self.assertIn("level 14 Rogue", snap.characters()[0][1])

    def test_saves_one_character_into_the_downloads_folder(self):
        with tempfile.TemporaryDirectory() as tmp:
            fake_root(tmp)
            out = os.path.join(tmp, "dl")
            seen = {}

            def run(args):
                seen["args"] = args
                path = os.path.join(args[2], "Outrider snapshot - Jekkar-Mcluvin - 2026-12-13 1150.md")
                with open(path, "w") as fh:
                    fh.write("# Jekkar\n")
                return 0, "wrote %s\n" % path
            snap = app.Snapshot(root=tmp, run=run, out_dir=out)
            path = snap.save("Jekkar-Mcluvin")
            self.assertTrue(os.path.isfile(path))
            self.assertEqual(os.path.dirname(path), os.path.normpath(out))
            self.assertEqual(seen["args"][4], "Jekkar-Mcluvin", "the full key: only this character")
            self.assertEqual(seen["args"][5], "stamp")

    def test_says_what_to_do_when_there_is_no_save(self):
        with tempfile.TemporaryDirectory() as tmp:
            os.makedirs(os.path.join(tmp, "tools"))
            snap = app.Snapshot(root=tmp, run=lambda a: (0, ""), out_dir=tmp)
            self.assertIn("/reload", snap.saved_note())
            with self.assertRaises(RuntimeError):
                snap.characters()

    def test_a_failed_report_is_not_called_saved(self):
        with tempfile.TemporaryDirectory() as tmp:
            fake_root(tmp)
            snap = app.Snapshot(root=tmp, run=lambda a: (1, "cannot load"), out_dir=tmp)
            with self.assertRaises(RuntimeError):
                snap.save("Jekkar-Mcluvin")

    def test_downloads_folder_and_age(self):
        self.assertTrue(app.downloads_dir())
        self.assertEqual(app.age(30), "just now")
        self.assertEqual(app.age(600), "10 min ago")


if __name__ == "__main__":
    unittest.main()
