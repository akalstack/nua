"""The Gallery's script, with made-up entries. Part of the group "scripts"."""
import json
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path

SCRIPT = Path(__file__).resolve().parent.parent / "gallery.py"
JPEG = b"\xff\xd8\xff\xe0 small"


class Gallery(unittest.TestCase):
    def setUp(self):
        self.place = tempfile.TemporaryDirectory()
        self.root = Path(self.place.name)
        (self.root / "skills").mkdir()
        self.addCleanup(self.place.cleanup)

    def theme(self, more=None, theme=None, pictures=None, preview=JPEG):
        folder = self.root / "themes" / "tide"
        folder.mkdir(parents=True, exist_ok=True)
        about = {"version": 1, "title": "Tide", "description": "Slow water", "maker": "Harbor club", "license": "CC0"}
        (folder / "theme.json").write_text(json.dumps(about | (more or {})))
        made = {"name": "Tide", "look": {}, "credits": [{"title": "Water", "maker": "A", "license": "CC0"}]} | (theme or {})
        (folder / "tide.selancartheme").write_text(json.dumps({"selancarTheme": 1, "theme": made, "pictures": pictures or {}}))
        (folder / "preview.jpg").write_bytes(preview)

    def run_it(self, *more):
        done = subprocess.run([sys.executable, "-B", str(SCRIPT), "--folder", str(self.root), *more], capture_output=True, text=True)
        return done.returncode, done.stdout + done.stderr

    def refuses(self, words, **theme):
        self.theme(**theme)
        code, said = self.run_it()
        self.assertEqual(code, 1, said)
        self.assertIn(words, said)

    def test_a_theme_is_in_the_list_with_what_its_files_have_to_be(self):
        self.theme()
        self.assertEqual(self.run_it()[0], 0)
        [entry] = json.loads((self.root / "gallery.json").read_text())["items"]
        self.assertEqual(entry["file"]["path"], "themes/tide/1.selancartheme")
        self.assertEqual((entry["preview"]["size"], len(entry["preview"]["sha256"])), (len(JPEG), 64))

    def test_what_does_not_belong_into_a_theme_is_refused(self):
        self.refuses("holds no addresses", theme={"look": {"picture": "https://evil.example/a.png"}})
        self.refuses("says where they are from", theme={"credits": []}, pictures={"a.png": "AAAA"})
        self.refuses("names its maker", theme={"credits": [{"title": "Water"}]})
        self.refuses("no JPEG or PNG", preview=b"<svg onload=...>")
        self.refuses("only what is ours", more={"maker": "SeIancar".replace("I", "l") + "."})

    def test_a_changed_picture_needs_a_new_version(self):
        self.theme()
        self.assertEqual(self.run_it()[0], 0)
        self.refuses("its version has to be 2", preview=JPEG + b"!")
        self.theme(more={"version": 2}, preview=JPEG + b"!")
        self.assertEqual(self.run_it()[0], 0)

    def test_only_a_signed_list_goes_online(self):
        self.theme()
        out = self.root / "online"
        code, said = self.run_it("--out", str(out))
        self.assertEqual((code, out.exists()), (1, False), said)
        (self.root / "gallery.json.sig").write_text("signature")
        self.assertEqual(self.run_it("--out", str(out))[0], 0)
        self.assertEqual({p.relative_to(out).as_posix() for p in out.rglob("*") if p.is_file()},
                         {"gallery.json", "gallery.json.sig", "themes/tide/1.selancartheme", "themes/tide/1.jpg"})


if __name__ == "__main__":
    unittest.main()
