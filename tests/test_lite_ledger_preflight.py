"""Lite ledger safety checks; all CSV writes use temporary fixtures."""

import contextlib
import csv
import io
from pathlib import Path
import sys
import tempfile
import unittest
from unittest.mock import patch

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "tools"))
import rebuild_ledger as adapter


class LiteLedgerPreflightTests(unittest.TestCase):
    TARGET = "Features/Fixture.swift"
    OTHER = "Features/Other.swift"

    def setUp(self):
        fixture = tempfile.TemporaryDirectory()
        self.addCleanup(fixture.cleanup)
        root = Path(fixture.name)
        self.current = root / "current.csv"
        self.prior = root / "before.csv"
        self.ledger = root / "ledger.csv"
        settings = patch.multiple(adapter, CSV=str(self.current), LED=str(self.ledger))
        settings.start()
        self.addCleanup(settings.stop)
        self.write(self.current, adapter.INVENTORY_FIELDS, [self.inventory()])
        self.write(self.prior, adapter.INVENTORY_FIELDS, [self.inventory()])
        self.write(self.ledger, adapter.LEDGER_FIELDS, [self.history()])

    def inventory(self, **values):
        row = dict.fromkeys(adapter.INVENTORY_FIELDS, "")
        row.update(module="Fixture", file=self.TARGET, owner="Fixture", kind="func",
                   name="work", signature="func work(_ item: Int)", line="12")
        row.update(values)
        return row

    def history(self, **values):
        row = dict(module="Fixture", file=self.TARGET, owner="Fixture", kind="func",
                   name="work", line="12", status="KEEP", evidence='exact, historical\nevidence "payload"')
        row.update(values)
        return row

    def write(self, path, fields, rows):
        with path.open("w", newline="", encoding="utf-8-sig") as stream:
            writer = csv.DictWriter(stream, fields)
            writer.writeheader()
            writer.writerows(rows)

    def check(self, *argv):
        stdout, stderr = io.StringIO(), io.StringIO()
        with contextlib.redirect_stdout(stdout), contextlib.redirect_stderr(stderr):
            code = adapter.main(list(argv))
        return code, stdout.getvalue(), stderr.getvalue()

    def scoped(self, *args):
        return self.check("--files", self.TARGET, *args)

    def apply(self):
        return self.scoped("--strict", "--prior-inventory", str(self.prior), "--apply")

    def test_coordinate_smoke_not_strict_identity(self):
        original = self.ledger.read_bytes()
        code, stdout, _ = self.scoped("--check")
        self.assertEqual(code, 0)
        self.assertIn("coordinate-only=1; signature-linked=0", stdout)
        self.assertEqual(self.scoped("--strict")[0], 1)
        self.assertEqual(self.ledger.read_bytes(), original)

    def test_strict_never_applies_without_explicit_opt_in(self):
        self.write(self.current, adapter.INVENTORY_FIELDS, [self.inventory(line="19")])
        original = self.ledger.read_bytes()
        code, stdout, _ = self.scoped("--strict", "--prior-inventory", str(self.prior))
        self.assertEqual(code, 0)
        self.assertIn("planned-line-edits=1", stdout)
        self.assertEqual(self.ledger.read_bytes(), original)

    def test_apply_preserves_payload_order_and_out_of_scope_bytes(self):
        other = self.history(file=self.OTHER, line="70", evidence="other payload")
        removed = self.history(name="removed", line="33", evidence="historical-only payload")
        self.write(self.current, adapter.INVENTORY_FIELDS, [self.inventory(line="19")])
        self.write(self.ledger, adapter.LEDGER_FIELDS, [other, self.history(), removed])
        raw = self.ledger.read_bytes().replace(b",other payload", b',"other payload"')
        self.ledger.write_bytes(raw)
        self.assertEqual(self.apply()[0], 0)
        expected = raw.replace(b",12,KEEP,", b",19,KEEP,", 1)
        self.assertEqual(self.ledger.read_bytes(), expected)

    def test_changed_signature_is_never_reanchored(self):
        self.write(self.current, adapter.INVENTORY_FIELDS, [
            self.inventory(signature="func work(_ item: String)", line="19")])
        original = self.ledger.read_bytes()
        code, _, stderr = self.apply()
        self.assertEqual(code, 1)
        self.assertIn("signature", stderr)
        self.assertEqual(self.ledger.read_bytes(), original)

    def test_ambiguous_legacy_keys_never_match_by_line_order(self):
        self.write(self.current, adapter.INVENTORY_FIELDS,
                   [self.inventory(), self.inventory(signature="func work(_ item: String)", line="19")])
        self.write(self.ledger, adapter.LEDGER_FIELDS, [self.history(), self.history(line="19")])
        original = self.ledger.read_bytes()
        code, _, stderr = self.apply()
        self.assertEqual(code, 1)
        self.assertIn("ambiguous", stderr)
        self.assertEqual(self.ledger.read_bytes(), original)

    def test_new_callable_without_evidence_does_not_replace_history(self):
        self.write(self.current, adapter.INVENTORY_FIELDS,
                   [self.inventory(name="new", signature="func new()", line="27")])
        original = self.ledger.read_bytes()
        self.assertEqual(self.apply()[0], 1)
        self.assertEqual(self.ledger.read_bytes(), original)

    def test_selected_removal_is_reported_without_dropping_history(self):
        still = self.inventory(name="still", signature="func still()", line="21")
        self.write(self.prior, adapter.INVENTORY_FIELDS, [self.inventory(), still])
        self.write(self.current, adapter.INVENTORY_FIELDS, [still])
        self.write(self.ledger, adapter.LEDGER_FIELDS, [self.history(), self.history(name="still", line="21")])
        original = self.ledger.read_bytes()
        code, _, stderr = self.apply()
        self.assertEqual(code, 1)
        self.assertIn("removal/rename needs manual review", stderr)
        self.assertEqual(self.ledger.read_bytes(), original)

    def test_placeholders_and_pending_evidence_do_not_pass(self):
        for values in ({"evidence":" "}, {"evidence":"待补证据：新增函数"},
                       {"status":"NOT_REVIEWED", "evidence":"ordinary backlog explanation"},
                       {"status":"UNKNOWN", "evidence":"arbitrary state"}):
            with self.subTest(values=values):
                self.write(self.ledger, adapter.LEDGER_FIELDS, [self.history(**values)])
                original = self.ledger.read_bytes()
                self.assertEqual(self.apply()[0], 1)
                self.assertEqual(self.ledger.read_bytes(), original)

    def test_malformed_csv_fails_before_any_write(self):
        for kind, broken in (("inventory schema", b"file,line\nFake.swift,10\n"),
                             ("inventory row", b'\n"unterminated'),
                             ("inventory line", b"")):
            with self.subTest(kind=kind):
                self.write(self.current, adapter.INVENTORY_FIELDS, [self.inventory()])
                if kind == "inventory schema":
                    self.current.write_bytes(broken)
                elif kind == "inventory row":
                    self.current.write_bytes(self.current.read_bytes() + broken)
                else:
                    self.write(self.current, adapter.INVENTORY_FIELDS, [self.inventory(line="0")])
                original = self.ledger.read_bytes()
                self.assertEqual(self.apply()[0], 2)
                self.assertEqual(self.ledger.read_bytes(), original)

    def test_malformed_ledger_fails_before_any_write(self):
        raw = self.ledger.read_bytes() + b"too,few,fields\n"
        self.ledger.write_bytes(raw)
        self.assertEqual(self.apply()[0], 2)
        self.assertEqual(self.ledger.read_bytes(), raw)

    def test_apply_detects_inventory_change_after_preflight(self):
        self.write(self.current, adapter.INVENTORY_FIELDS, [self.inventory(line="19")])
        original = self.ledger.read_bytes()
        inspect = adapter.inspect_scope

        def change_inventory(*args):
            result = inspect(*args)
            self.write(self.current, adapter.INVENTORY_FIELDS, [self.inventory(line="20")])
            return result

        with patch.object(adapter, "inspect_scope", change_inventory):
            code, _, stderr = self.apply()
        self.assertEqual(code, 2)
        self.assertIn("inventory changed", stderr)
        self.assertEqual(self.ledger.read_bytes(), original)

    def test_apply_does_not_overwrite_a_concurrent_ledger_change(self):
        self.write(self.current, adapter.INVENTORY_FIELDS, [self.inventory(line="19")])
        inspect = adapter.inspect_scope
        kept = self.history(evidence="other writer evidence")

        def change_ledger(*args):
            result = inspect(*args)
            self.write(self.ledger, adapter.LEDGER_FIELDS, [kept])
            return result

        with patch.object(adapter, "inspect_scope", change_ledger):
            code, _, stderr = self.apply()
        self.assertEqual(code, 2)
        self.assertIn("ledger changed", stderr)
        with self.ledger.open(newline="", encoding="utf-8-sig") as stream:
            self.assertEqual(list(csv.DictReader(stream)), [kept])
        self.assertEqual(sorted(p.name for p in self.ledger.parent.iterdir()),
                         ["before.csv", "current.csv", "ledger.csv"])

    def test_apply_cannot_run_without_an_explicit_scope(self):
        raw = self.ledger.read_bytes()
        with contextlib.redirect_stderr(io.StringIO()), self.assertRaises(SystemExit) as caught:
            adapter.main(["--strict", "--prior-inventory", str(self.prior), "--apply"])
        self.assertEqual(caught.exception.code, 2)
        self.assertEqual(self.ledger.read_bytes(), raw)


if __name__ == "__main__":
    unittest.main()
