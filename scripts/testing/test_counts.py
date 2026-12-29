"""The numbers of scripts/counts.py, with a made-up answer of Cloudflare."""
import json
import pathlib
import sys
import unittest

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parents[1]))
import counts  # noqa: E402

ANSWER = json.dumps({"data": [
    {"day": "2027-01-02 00:00:00", "kind": "download", "version": "0.1.0", "count": "3"},
    {"day": "2027-01-03", "kind": "download", "version": "0.1.0", "count": 4.0},
    {"day": "2027-01-03", "kind": "download", "version": "0.10.0", "count": 1},
    {"day": "2027-01-03", "kind": "check", "version": "0.1.0", "count": 9},
    {"day": "2027-01-03", "kind": "check", "version": "0.2.0", "count": 2},
]})


class Counts(unittest.TestCase):
    def test_downloads_are_added_up_for_each_version_with_the_newest_first(self):
        lines = [line.split() for line in counts.report(counts.rows_of(ANSWER)).splitlines()]
        self.assertEqual(lines[1:3], [["0.10.0", "1"], ["0.1.0", "7"]])

    def test_checks_stand_by_day_and_version(self):
        lines = [line.split() for line in counts.report(counts.rows_of(ANSWER)).splitlines()]
        self.assertIn(["day", "all", "0.2.0", "0.1.0"], lines)
        self.assertIn(["2027-01-03", "11", "2", "9"], lines)

    def test_it_only_asks_for_day_kind_version_and_count(self):
        chosen = counts.question(30).split(" FROM ")[0]
        self.assertEqual([part.split(" AS ")[1] for part in chosen.split(", ")], ["day", "kind", "version", "count"])

    def test_no_numbers_yet(self):
        self.assertEqual(counts.report([]).count("none"), 3)


if __name__ == "__main__":
    unittest.main(verbosity=0)
