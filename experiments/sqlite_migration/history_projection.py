"""Host-only candidate for SQLite history queries over an immutable shadow.

Input must already have passed the Dart migration domain validator. This
module does not restore, update or otherwise open the app's active storage.
"""
from dataclasses import dataclass
from datetime import date
import hashlib
import json
from pathlib import Path

INDEX_SCHEMA = Path(__file__).with_name("history_index.sql").read_text()
TRAINING = "flexoes_pro_training_state_v2"
HISTORY = "flexoes_pro_history_v1"
SOURCE_KEYS = {
    TRAINING, HISTORY, "flexoes_pro_natal_v1",
    "flexoes_pro_gamification_v1", "flexoes_pro_workout_draft_v1",
}
MAX_PAGE = 100
MAX_SOURCE_BYTES = 32 * 1024 * 1024
PROJECTION_VERSION = 1
_ORDER = " ORDER BY local_day DESC, source_order DESC LIMIT ?"
_COLUMNS = "SELECT source_order, local_day, workout_id, total_reps FROM shadow_history_row"
FIRST_PAGE = _COLUMNS + _ORDER
NEXT_PAGE = _COLUMNS + " WHERE (local_day, source_order) < (?, ?)" + _ORDER


class InvalidShadow(ValueError):
    """Generic errors only; do not include any workout content."""


@dataclass(frozen=True)
class HistoryCursor:
    fingerprint: str
    day: str
    source_index: int


@dataclass(frozen=True)
class HistoryRow:
    source_index: int
    day: str
    workout_id: str
    total_reps: int


def _valid_day(day):
    if not isinstance(day, str) or len(day) != 10:
        return False
    try:
        return date.fromisoformat(day).isoformat() == day
    except ValueError:
        return False


def _read_source(db, fingerprint):
    marker = db.execute(
        "SELECT fingerprint, source_version FROM migration_base WHERE singleton=1",
    ).fetchone()
    if marker is None or marker[0] != fingerprint:
        raise InvalidShadow("No staged snapshot matches the requested fingerprint")

    originals = {}
    digest = hashlib.sha256()
    total = 0
    for key, value in db.execute(
        "SELECT source_key, original FROM migration_value ORDER BY source_key",
    ):
        if key not in SOURCE_KEYS or not isinstance(value, bytes) or not value:
            raise InvalidShadow("Invalid staged data")
        total += len(value)
        if total > MAX_SOURCE_BYTES:
            raise InvalidShadow("Staged data too large")
        digest.update(key.encode("ascii") + b"\x00")
        digest.update(len(value).to_bytes(8, "big"))
        digest.update(value)
        # Other original blobs are verified but not needed for the index.
        if key in (TRAINING, HISTORY):
            originals[key] = value

    if not total or digest.hexdigest() != fingerprint or marker[1] != (
        2 if TRAINING in originals else 1
    ):
        raise InvalidShadow("Staged originals do not match their marker")

    try:
        if TRAINING in originals:
            document = json.loads(originals[TRAINING].decode("utf-8"))
            if type(document["version"]) is not int or document["version"] != 2:
                raise ValueError()
            if document.get("legacyRecoveryNeeded", False) is not False:
                raise ValueError()
            rows = document["history"]
        else:
            rows = json.loads(originals[HISTORY].decode("utf-8")) if HISTORY in originals else []
        if not isinstance(rows, list):
            raise ValueError()
        result = []
        for ordinal, row in enumerate(rows):
            day, workout, reps = row["dateISO"], row["id"], row["totalReps"]
            if (
                not _valid_day(day) or not isinstance(workout, str) or not workout
                or type(reps) is not int or not 0 < reps <= 2**63 - 1
            ):
                raise ValueError()
            # SQLite also requires encodable text. Do not leak parser errors.
            workout.encode("utf-8")
            result.append((-ordinal, day, workout, reps))
        return result
    except (KeyError, TypeError, ValueError, RecursionError):
        raise InvalidShadow("Staged history cannot be projected") from None


def _verify_rows(db, expected):
    # Compare all values, not just row count. Stable ordinal is the key.
    actual = db.execute(_COLUMNS + " ORDER BY source_order DESC").fetchall()
    if actual != expected:
        raise InvalidShadow("Projection read-back failed")


def _receipt(db):
    return db.execute(
        "SELECT source_fingerprint, projection_version, row_count "
        "FROM shadow_history_meta WHERE singleton=1",
    ).fetchone()


def stage_projection(db, fingerprint, before_commit=lambda: None):
    """Populate the index; return False if the exact projection already existed."""
    db.execute("BEGIN IMMEDIATE")
    try:
        expected = _read_source(db, fingerprint)
        # executescript commits implicitly. Keep DDL in the same transaction.
        for statement in INDEX_SCHEMA.split(";"):
            if statement.strip():
                db.execute(statement)
        meta = _receipt(db)
        receipt = (fingerprint, PROJECTION_VERSION, len(expected))
        if meta is None:
            if db.execute("SELECT 1 FROM shadow_history_row LIMIT 1").fetchone():
                raise InvalidShadow("Projection has rows without a marker")
            db.executemany("INSERT INTO shadow_history_row VALUES (?, ?, ?, ?)", expected)
            db.execute("INSERT INTO shadow_history_meta VALUES (1, ?, ?, ?)", receipt)
        elif meta != receipt:
            raise InvalidShadow("Projection marker does not match the originals")

        _verify_rows(db, expected)
        before_commit()
        db.commit()
        return meta is None
    except BaseException:
        db.rollback()
        raise


def verify_projection(db, fingerprint):
    """Recheck exact contents on an independent, read-only connection."""
    db.execute("BEGIN")
    try:
        expected = _read_source(db, fingerprint)
        if _receipt(db) != (fingerprint, PROJECTION_VERSION, len(expected)):
            raise InvalidShadow("Projection marker does not match the originals")
        _verify_rows(db, expected)
        db.commit()
    except BaseException:
        db.rollback()
        raise


def history_page(db, fingerprint, *, limit=40, after=None):
    """Page the verified immutable projection in Flutter HistoryIndex order.

    Verify once on reopen, before use, not once per page. Each page checks its
    generation marker in the same read transaction as its rows.
    """
    if type(limit) is not int or not 1 <= limit <= MAX_PAGE:
        raise ValueError("Invalid page size")
    if after is not None and (
        not isinstance(after, HistoryCursor) or after.fingerprint != fingerprint
        or not _valid_day(after.day) or type(after.source_index) is not int
        or not 0 <= after.source_index < 2**63
    ):
        raise InvalidShadow("Cursor does not belong to this snapshot")

    db.execute("BEGIN")
    try:
        marker = db.execute(
            "SELECT 1 FROM shadow_history_meta AS projection JOIN migration_base AS base "
            "ON projection.singleton=base.singleton "
            "WHERE base.fingerprint=? AND projection.source_fingerprint=base.fingerprint "
            "AND projection.projection_version=?",
            (fingerprint, PROJECTION_VERSION),
        ).fetchone()
        if marker is None:
            raise InvalidShadow("No verified projection for this snapshot")
        if after is None:
            rows = db.execute(FIRST_PAGE, (limit + 1,)).fetchall()
        else:
            rows = db.execute(
                NEXT_PAGE, (after.day, -after.source_index, limit + 1),
            ).fetchall()
        db.commit()
    except BaseException:
        db.rollback()
        raise

    page = [HistoryRow(-order, day, workout, reps) for order, day, workout, reps in rows[:limit]]
    tail = page[-1] if len(rows) > limit else None
    return page, HistoryCursor(fingerprint, tail.day, tail.source_index) if tail else None
