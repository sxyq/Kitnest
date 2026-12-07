"""Exercise SQLite failure semantics behind CaptureHistoryStore's cleanup guards.

Runs with stdlib SQLite in a temporary directory, not the Swift/macOS store.
"""
from pathlib import Path
import sqlite3
import tempfile
import unittest


class CaptureHistorySQLiteSemantics(unittest.TestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory()
        self.addCleanup(self.temp.cleanup)
        self.root = Path(self.temp.name)
        self.thumb = self.root / "thumb-1.png"
        self.thumb.write_bytes(b"fixture")
        self.db_path = self.root / "capture-history.sqlite"
        self.db = sqlite3.connect(self.db_path)
        self.addCleanup(self.db.close)
        self.db.execute("CREATE TABLE capture_history (id TEXT PRIMARY KEY, thumb_path TEXT)")
        self.db.execute("INSERT INTO capture_history VALUES (?, ?)", ("1", str(self.thumb)))
        self.db.commit()

    def test_failed_query_is_not_an_empty_result(self):
        with sqlite3.connect(":memory:") as isolated:
            with self.assertRaises(sqlite3.OperationalError):
                isolated.execute("SELECT thumb_path FROM capture_history").fetchall()
        self.assertEqual(self.db.execute(
            "SELECT thumb_path FROM capture_history WHERE id = ?", ("missing",)
        ).fetchall(), [])
        self.assertTrue(self.thumb.is_file())

    def test_memory_fallback_omits_persisted_references(self):
        with sqlite3.connect(":memory:") as fallback:
            fallback.execute("CREATE TABLE capture_history (id TEXT PRIMARY KEY, thumb_path TEXT)")
            self.assertEqual(fallback.execute("SELECT thumb_path FROM capture_history").fetchall(), [])
        self.assertEqual(self.db.execute("SELECT thumb_path FROM capture_history").fetchall(),
                         [(str(self.thumb),)])
        self.assertTrue(self.thumb.is_file())

    def test_failed_delete_leaves_record_and_thumbnail(self):
        self.db.execute("""
            CREATE TRIGGER reject_delete BEFORE DELETE ON capture_history
            BEGIN SELECT RAISE(ABORT, 'intentional test failure'); END
        """)
        with self.assertRaises(sqlite3.IntegrityError):
            self.db.execute("DELETE FROM capture_history WHERE id = ?", ("1",))
        self.assertEqual(self.db.execute("SELECT thumb_path FROM capture_history").fetchall(),
                         [(str(self.thumb),)])
        self.assertEqual(self.thumb.read_bytes(), b"fixture")


if __name__ == "__main__":
    unittest.main()
