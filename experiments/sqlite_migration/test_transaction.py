"""Exercise the candidate SQL transaction with synthetic data, not app data."""
import hashlib
import json
import sqlite3
from pathlib import Path
import tempfile
from contextlib import closing
import unittest


SCHEMA = Path(__file__).with_name("schema.sql").read_text()
TRAINING = "flexoes_pro_training_state_v2"
DRAFT = "flexoes_pro_workout_draft_v1"
V1 = ("flexoes_pro_history_v1", "flexoes_pro_natal_v1", "flexoes_pro_gamification_v1")
KEYS = {TRAINING, DRAFT, *V1}


def stage(db, source, before_commit=lambda: None):
    if not source.keys() <= KEYS:
        raise ValueError("Unexpected snapshot key")
    # Domain verification is an explicit caller precondition in this experiment.
    values = sorted(source.items())
    h = hashlib.sha256()
    for key, value in values:
        h.update(key.encode("ascii") + b"\x00")
        h.update(len(value).to_bytes(8, "big"))
        h.update(value)
    digest = h.hexdigest()
    db.execute("BEGIN IMMEDIATE")
    try:
        prior = db.execute("SELECT fingerprint FROM migration_base WHERE singleton=1").fetchone()
        if prior is not None and prior[0] != digest:
            raise ValueError("Snapshot changed; leave the staged copy alone")
        if prior is None:
            db.executemany("INSERT INTO migration_value VALUES (?,?)", values)
            db.execute(
                "INSERT INTO migration_base VALUES (1, ?, ?)",
                (digest, 2 if TRAINING in source else 1),
            )
        if db.execute("SELECT source_key,original FROM migration_value ORDER BY source_key").fetchall() != values:
            raise ValueError("Read-back differs from source")
        before_commit()
        db.commit()
    except BaseException:
        db.rollback()
        raise
    return digest


class MigrationTransaction(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        self.addCleanup(self.tmp.cleanup)
        self.path = Path(self.tmp.name) / "shadow.db"
        with closing(sqlite3.connect(self.path)) as db:
            db.executescript(SCHEMA)

    def test_preserves_exact_bytes_and_retry_is_idempotent(self):
        original = {V1[0]: b"[ ]\n", DRAFT: b'{ "generation":0 }'}
        with closing(sqlite3.connect(self.path)) as db:
            first = stage(db, original)
        with closing(sqlite3.connect(self.path)) as db:
            self.assertEqual(first, stage(db, original))
            self.assertEqual(original, dict(db.execute("SELECT * FROM migration_value")))

    def test_preserves_natal_marks_and_workout_rows_after_reopen(self):
        fixture = Path(__file__).resolve().parents[2] / "test" / "fixtures" / "natal_transfer_training_v2.json"
        original = {TRAINING: fixture.read_bytes()}
        with closing(sqlite3.connect(self.path)) as db:
            expected = stage(db, original)
        with closing(sqlite3.connect(self.path)) as db:
            raw = db.execute("SELECT original FROM migration_value WHERE source_key=?", (TRAINING,)).fetchone()[0]
            self.assertEqual(raw, original[TRAINING])
            self.assertEqual(stage(db, original), expected)
        payload = json.loads(raw)
        self.assertEqual(payload["natalDone"], {"5_manha": True, "5_tarde": True, "6_manha": False})
        self.assertEqual([row["attribution"]["natalKey"] for row in payload["history"]], ["5_manha", "6_manha", "6_tarde"])
        self.assertEqual(payload["history"][-1]["setsCompleted"], [2])
        self.assertNotIn("6_tarde", payload["natalDone"])

    def test_interruption_leaves_no_partial_snapshot(self):
        original = {TRAINING: b"{ }", DRAFT: b"{ }"}

        def cancel():
            raise RuntimeError("Interrupted before commit")

        with closing(sqlite3.connect(self.path)) as db:
            with self.assertRaises(RuntimeError):
                stage(db, original, cancel)
        with closing(sqlite3.connect(self.path)) as db:
            self.assertEqual([], db.execute("SELECT * FROM migration_base").fetchall())
            self.assertEqual([], db.execute("SELECT * FROM migration_value").fetchall())
            stage(db, original)

    def test_changed_source_never_overwrites_staging(self):
        with closing(sqlite3.connect(self.path)) as db:
            stage(db, {TRAINING: b"{ }"})
            with self.assertRaises(ValueError):
                stage(db, {TRAINING: b"{}"})
            self.assertEqual([(TRAINING, b"{ }")], db.execute("SELECT * FROM migration_value").fetchall())

    def test_unrelated_preferences_never_enter_staging(self):
        with closing(sqlite3.connect(self.path)) as db:
            with self.assertRaises(ValueError):
                stage(db, {"flexoes_pro_preferences_bundle_v2": b"{}"})

    def test_idempotent_retry_still_verifies_read_back(self):
        with closing(sqlite3.connect(self.path)) as db:
            original = {TRAINING: b"{}"}
            stage(db, original)
            db.execute("DELETE FROM migration_value")
            db.commit()
            with self.assertRaises(ValueError):
                stage(db, original)


if __name__ == "__main__":
    unittest.main()
