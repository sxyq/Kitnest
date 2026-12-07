"""Focused strict-gate tests using only temporary synthetic audit CSVs."""

import contextlib
import csv
import io
from pathlib import Path
import sys
import tempfile
import unittest
from unittest.mock import patch

sys.path.insert(0, str(Path(__file__).resolve().parents[3] / "tools"))
import func_table
import rebuild_ledger


class StrictLedgerTests(unittest.TestCase):
    identity = {
        "file": "Module/Fixture.swift", "owner": "Fixture", "kind": "func",
        "name": "check", "signature": "func check(_ value: Int)", "line": "12",
    }
    ledger_fields = ["module", "file", "owner", "name", "kind", "signature",
                     "line", "status", "evidence"]

    def setUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        root = Path(tmp.name)
        self.inventory = root / "inventory.csv"
        self.ledger = root / "ledger.csv"
        self.review = root / "review.csv"
        replacements = patch.multiple(
            rebuild_ledger, CSV=str(self.inventory), LED=str(self.ledger)
        )
        replacements.start()
        self.addCleanup(replacements.stop)
        reviews = patch.object(func_table, "REVIEW", str(self.review))
        reviews.start()
        self.addCleanup(reviews.stop)
        func_table.write_csv(str(self.ledger), [], self.ledger_fields)
        self.set_inventory()

    def set_inventory(self, has_body="1", **updates):
        row = {**self.identity, "module": "Module", "has_body": has_body, **updates}
        func_table.write_csv(str(self.inventory), [row], list(row))

    def set_review(self, status="REVIEWED_OK", evidence="Exact human evidence", **updates):
        row = {**self.identity, "review_status": status, "review_note": evidence, **updates}
        func_table.write_csv(str(self.review), [row], list(row))

    def read_ledger(self):
        with self.ledger.open(newline="", encoding="utf-8-sig") as handle:
            return list(csv.DictReader(handle))

    def check_cli(self, args):
        stderr = io.StringIO()
        with contextlib.redirect_stderr(stderr), contextlib.redirect_stdout(io.StringIO()):
            code = rebuild_ledger.main(args)
        return code, stderr.getvalue()

    def test_missing_evidence_fails_without_mutation(self):
        before = self.ledger.read_bytes()
        code, stderr = self.check_cli(["--strict"])
        self.assertEqual(code, 1)
        self.assertIn(self.identity["signature"], stderr)
        self.assertEqual(self.ledger.read_bytes(), before)

    def test_blank_or_unreviewed_record_does_not_satisfy_gate(self):
        before = self.ledger.read_bytes()
        for status, note in (("REVIEWED_OK", " \t"), ("NOT_REVIEWED", "Backlog note"),
                             ("", "Note but no status"), ("UNKNOWN", "Invalid state")):
            with self.subTest(status=status, note=note):
                self.set_review(status, note)
                self.assertEqual(self.check_cli(["--strict"])[0], 1)
                self.assertEqual(self.ledger.read_bytes(), before)

    def test_different_overload_evidence_does_not_satisfy_gate(self):
        self.set_review(signature="func check(_ value: String)")
        self.assertEqual(self.check_cli(["--strict"])[0], 1)
        self.assertEqual(self.read_ledger(), [])

    def test_reviewed_exact_implementation_is_saved(self):
        self.set_review()
        self.assertEqual(self.check_cli(["--strict"])[0], 0)
        row, = self.read_ledger()
        self.assertEqual((row["status"], row["evidence"]),
                         ("REVIEWED_OK", "Exact human evidence"))

    def test_declaration_is_not_gated(self):
        self.set_inventory(has_body="0")
        self.assertEqual(self.check_cli(["--strict"])[0], 0)
        row, = self.read_ledger()
        self.assertEqual(row["status"], "DECLARATION")

    def test_removed_implementation_does_not_cover_declaration(self):
        historical = {**self.identity, "module": "Module", "line": "11",
                      "status": "KEEP", "evidence": "original implementation evidence"}
        func_table.write_csv(str(self.ledger), [historical], self.ledger_fields)
        self.set_inventory(has_body="0")
        self.assertEqual(self.check_cli(["--strict"])[0], 0)
        old, current = self.read_ledger()
        self.assertEqual(old, historical)
        self.assertEqual((current["line"], current["status"]), ("12", "DECLARATION"))

    def test_permissive_mode_still_writes_unreviewed_rows(self):
        self.assertEqual(self.check_cli([])[0], 0)
        row, = self.read_ledger()
        self.assertEqual(row["status"], "NOT_REVIEWED")

    def test_existing_unreviewed_and_historical_rows_are_preserved(self):
        current = {**self.identity, "module": "Module", "line": "11",
                   "status": "NOT_REVIEWED", "evidence": "original pending evidence"}
        historical = {**current, "signature": "func checkOld()", "evidence": "Historical"}
        func_table.write_csv(str(self.ledger), [current, historical], self.ledger_fields)
        self.assertEqual(self.check_cli(["--strict"])[0], 0)
        self.assertCountEqual(self.read_ledger(), [{**current, "line": "12"}, historical])

    def test_unknown_option_is_rejected_without_mutation(self):
        before = self.ledger.read_bytes()
        with contextlib.redirect_stderr(io.StringIO()), self.assertRaises(SystemExit) as error:
            rebuild_ledger.main(["--unknown"])
        self.assertEqual(error.exception.code, 2)
        self.assertEqual(self.ledger.read_bytes(), before)


if __name__ == "__main__":
    unittest.main()
