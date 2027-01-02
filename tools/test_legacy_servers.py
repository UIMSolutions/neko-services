import csv
import unittest
from collections import Counter

from legacy_servers import CATALOG, owner, validate


class LegacyServersTest(unittest.TestCase):
    def setUp(self):
        with CATALOG.open() as stream:
            self.rows = list(csv.DictReader(stream))

    def test_inventory(self):
        validate(self.rows)
        self.assertEqual(Counter(r["source"] for r in self.rows), {
            "server-systems": 24, "server-modeller": 27, "server-portals": 1})
        for row in self.rows:
            self.assertEqual(bool(row["entity"]), row["kind"] == "family")
            if row["source"] != "server-portals":
                self.assertEqual(row["review"], owner(row["path"]))
            if row["kind"] in ("POST", "dynamic-GET") or row["path"] == "/logout":
                self.assertFalse(row["candidate"])
        self.assertEqual(sum(r["kind"] == "family" for r in self.rows), 28)
        self.assertEqual(sum(bool(r["candidate"]) for r in self.rows), 10)

    def test_disabled_examples_and_dynamic_registry(self):
        self.assertFalse(any(r["path"] == "/modeller/functions" for r in self.rows))
        self.assertEqual([(r["kind"], r["path"]) for r in self.rows
                          if r["source"] == "server-portals"],
                         [("dynamic-GET", "/{lowercase-class}*")])

    def test_reject_duplicate_and_unapproved_mapping(self):
        with self.assertRaises(ValueError):
            validate(self.rows + self.rows[:1])
        with self.assertRaises(ValueError):
            validate([dict(self.rows[-1], candidate="GET /")])
