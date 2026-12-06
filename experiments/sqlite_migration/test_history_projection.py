"""Exercise the shadow index on real file-backed SQLite and synthetic data."""
from contextlib import closing
from datetime import date, timedelta
import json
from pathlib import Path
import sqlite3
import subprocess
import sys
import tempfile
import unittest

from history_projection import (
    HistoryCursor, HistoryRow, InvalidShadow, NEXT_PAGE, history_page,
    stage_projection, verify_projection,
)
from test_transaction import DRAFT, SCHEMA, TRAINING, V1, stage


def _row(day, workout="id-repetido", reps=8):
    return {
        "id": workout,
        "dateISO": day,
        "routineName": "Treino fictício",
        "setsCompleted": [2, 3],
        "totalReps": reps,
    }


def _blob(value):
    return json.dumps(value, ensure_ascii=False).encode("utf-8")


class HistoryProjectionTest(unittest.TestCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.path = Path(tmp.name) / "shadow.sqlite"
        with closing(sqlite3.connect(self.path)) as db:
            db.executescript(SCHEMA)

    def _prepare(self, original):
        with closing(sqlite3.connect(self.path)) as db:
            return stage(db, original)

    def test_v2_precedence_frozen_marks_and_draft_bytes(self):
        fixtures = Path(__file__).resolve().parents[2] / "test" / "fixtures"
        original = {
            TRAINING: (fixtures / "natal_transfer_training_v2.json").read_bytes(),
            V1[0]: _blob([_row("2026-12-31", "legacy-recovery-only")]),
            DRAFT: (fixtures / "natal_migration_retired_draft_v2.json").read_bytes(),
        }
        fingerprint = self._prepare(original)
        with closing(sqlite3.connect(self.path)) as db:
            self.assertTrue(stage_projection(db, fingerprint))
        with closing(sqlite3.connect(f"file:{self.path}?mode=ro", uri=True)) as db:
            verify_projection(db, fingerprint)
            first, cursor = history_page(db, fingerprint, limit=1)
            second, after = history_page(db, fingerprint, limit=2, after=cursor)
            self.assertIsNone(after)
            self.assertEqual(
                first + second,
                [
                    HistoryRow(1, "2026-12-06", "natal-fixture-6_manha", 8),
                    HistoryRow(2, "2026-12-06", "natal-fixture-6_tarde", 2),
                    HistoryRow(0, "2026-12-05", "natal-fixture-5_manha", 8),
                ],
            )
            reopened = dict(db.execute("SELECT * FROM migration_value"))
            self.assertEqual(reopened, original)
            state = json.loads(reopened[TRAINING])
            self.assertEqual(state["natalDone"], {
                "5_manha": True, "5_tarde": True, "6_manha": False,
            })
            self.assertEqual(state["gamification"], {"xp": 30})
            self.assertNotIn("6_tarde", state["natalDone"])

    def test_10000_rows_pages_keep_same_day_and_duplicate_ids(self):
        start = date(2026, 12, 1)
        original = [
            _row((start + timedelta(days=i % 3)).isoformat(), reps=1 + i % 30)
            for i in range(10_000)
        ]
        fingerprint = self._prepare({V1[0]: _blob(original)})
        with closing(sqlite3.connect(self.path)) as db:
            self.assertTrue(stage_projection(db, fingerprint))
            self.assertFalse(stage_projection(db, fingerprint))
            plan = db.execute(
                "EXPLAIN QUERY PLAN " + NEXT_PAGE, ("2026-12-02", -9, 41),
            ).fetchall()
            self.assertTrue(any("SEARCH" in p[3] and "shadow_history_by_day" in p[3] for p in plan))
            self.assertFalse(any("TEMP B-TREE" in p[3] for p in plan))
        with closing(sqlite3.connect(f"file:{self.path}?mode=ro", uri=True)) as db:
            verify_projection(db, fingerprint)
            rows, cursor = history_page(db, fingerprint)
            self.assertEqual(len(rows), 40)
            for _ in range((len(original) - 1) // 40):
                self.assertIsNotNone(cursor)
                page, cursor = history_page(db, fingerprint, after=cursor)
                rows.extend(page)
            self.assertIsNone(cursor)
            expect = [
                HistoryRow(i, original[i]["dateISO"], original[i]["id"], original[i]["totalReps"])
                for i in sorted(range(len(original)), key=lambda i: (original[i]["dateISO"], -i), reverse=True)
            ]
            self.assertEqual(rows, expect)

    def test_rollback_of_index_preserves_staged_bytes_and_allows_retry(self):
        original = {V1[0]: _blob([_row("2026-12-05")])}
        fingerprint = self._prepare(original)

        def stop():
            raise RuntimeError("interrupted")

        with closing(sqlite3.connect(self.path)) as db:
            with self.assertRaises(RuntimeError):
                stage_projection(db, fingerprint, stop)
        with closing(sqlite3.connect(self.path)) as db:
            self.assertEqual([], db.execute(
                "SELECT name FROM sqlite_master WHERE name LIKE 'shadow_history_%'",
            ).fetchall())
            self.assertEqual(original, dict(db.execute("SELECT * FROM migration_value")))
            self.assertTrue(stage_projection(db, fingerprint))

    def test_process_interruption_before_and_after_commit(self):
        fingerprint = self._prepare({V1[0]: _blob([_row("2026-12-05")])})
        experiment = Path(__file__).resolve().parent
        child = """
import os
import sqlite3
import sys
from history_projection import stage_projection
db = sqlite3.connect(sys.argv[1])
stop = lambda: os._exit(73)
stage_projection(db, sys.argv[2], stop if sys.argv[3] == "before" else lambda: None)
stop()
"""
        for checkpoint in ("before", "after"):
            result = subprocess.run(
                [sys.executable, "-c", child, str(self.path), fingerprint, checkpoint],
                cwd=experiment, timeout=15, capture_output=True, check=False,
            )
            self.assertEqual(result.returncode, 73, result.stderr)
            if checkpoint == "before":
                with closing(sqlite3.connect(self.path)) as db:
                    self.assertIsNone(db.execute(
                        "SELECT 1 FROM sqlite_master WHERE name='shadow_history_meta'",
                    ).fetchone())
            else:
                with closing(sqlite3.connect(f"file:{self.path}?mode=ro", uri=True)) as db:
                    verify_projection(db, fingerprint)
                    self.assertEqual(history_page(db, fingerprint)[0][0].total_reps, 8)
                with closing(sqlite3.connect(self.path)) as db:
                    self.assertFalse(stage_projection(db, fingerprint))

    def test_modified_original_or_projection_is_never_accepted_as_existing(self):
        raw = _blob([_row("2026-12-05")])
        fingerprint = self._prepare({V1[0]: raw})
        with closing(sqlite3.connect(self.path)) as db:
            db.execute("UPDATE migration_value SET original=?", (raw.replace(b"repetido", b"alterado"),))
            db.commit()
            with self.assertRaisesRegex(InvalidShadow, "originals"):
                stage_projection(db, fingerprint)
            db.execute("UPDATE migration_value SET original=?", (raw,))
            db.commit()
            stage_projection(db, fingerprint)
            db.execute("UPDATE shadow_history_row SET total_reps=9")
            db.commit()
        with closing(sqlite3.connect(self.path)) as db:
            with self.assertRaisesRegex(InvalidShadow, "read-back"):
                stage_projection(db, fingerprint)
            self.assertEqual(db.execute("SELECT total_reps FROM shadow_history_row").fetchone(), (9,))
        with closing(sqlite3.connect(f"file:{self.path}?mode=ro", uri=True)) as db:
            with self.assertRaisesRegex(InvalidShadow, "read-back"):
                verify_projection(db, fingerprint)

    def test_bounds_stale_cursor_and_empty_history(self):
        fingerprint = self._prepare({DRAFT: b"{ }"})
        with closing(sqlite3.connect(self.path)) as db:
            stage_projection(db, fingerprint)
            self.assertEqual(history_page(db, fingerprint), ([], None))
            for limit in (True, -1, 0, 101):
                with self.assertRaises(ValueError):
                    history_page(db, fingerprint, limit=limit)
            for cursor in (
                HistoryCursor("f" * 64, "2026-12-05", 0),
                HistoryCursor(fingerprint, "2026-02-31", 0),
                HistoryCursor(fingerprint, "2026-12-05", 2**80),
            ):
                with self.assertRaises(InvalidShadow):
                    history_page(db, fingerprint, after=cursor)
            with self.assertRaises(InvalidShadow):
                history_page(db, "f" * 64)

    def test_invalid_day_refuses_projection_without_fallback(self):
        original = {
            TRAINING: _blob({"version": 2, "history": [_row("2026-02-31")]}),
            V1[0]: _blob([_row("2026-12-05")]),
        }
        fingerprint = self._prepare(original)
        with closing(sqlite3.connect(self.path)) as db:
            with self.assertRaisesRegex(InvalidShadow, "cannot be projected"):
                stage_projection(db, fingerprint)
            self.assertEqual(original, dict(db.execute("SELECT * FROM migration_value")))
