package com.example.flexoes_pro;

import android.content.ContentValues;
import android.database.Cursor;
import android.database.sqlite.SQLiteDatabase;

import java.nio.charset.StandardCharsets;
import java.util.ArrayList;
import java.util.List;
import java.util.regex.Pattern;

/** Disposable development index of the validated Flutter snapshot, not an active repository. */
final class TrainingShadowHistory {
    static final int PAGE_SIZE = 40;
    private static final int MAX_ROWS = 50000;
    private static final int MAX_ID_BYTES = 1024;
    private static final int MAX_TOTAL_ID_BYTES = 8 * 1024 * 1024;
    private static final Pattern DAY = Pattern.compile("[0-9]{4}-[0-9]{2}-[0-9]{2}");
    private static final String TABLE = "shadow_history_row";
    private static final String META = "shadow_history_meta";
    private static final String SOURCE_TABLE = "CREATE TABLE IF NOT EXISTS " + TABLE + " ("
            + "source_order INTEGER PRIMARY KEY CHECK (source_order <= 0),"
            + " local_day TEXT NOT NULL, workout_id TEXT NOT NULL,"
            + " total_reps INTEGER NOT NULL CHECK (total_reps > 0))";
    private static final String SOURCE_INDEX = "CREATE INDEX IF NOT EXISTS shadow_history_by_day"
            + " ON " + TABLE + "(local_day DESC, source_order DESC)";
    private static final String SOURCE_META = "CREATE TABLE IF NOT EXISTS " + META + " ("
            + "singleton INTEGER PRIMARY KEY CHECK (singleton = 1),"
            + " fingerprint TEXT NOT NULL CHECK (length(fingerprint) = 64),"
            + " projection_version INTEGER NOT NULL CHECK (projection_version = 1),"
            + " row_count INTEGER NOT NULL CHECK (row_count >= 0))";
    private static final String COLUMNS = "SELECT local_day, source_order, workout_id, total_reps FROM "
            + TABLE;
    private static final String ORDER = " ORDER BY local_day DESC, source_order DESC LIMIT ?";

    static final class Row {
        final int ordinal;
        final String day;
        final String workout;
        final long reps;

        Row(int ordinal, String day, String workout, long reps) {
            this.ordinal = ordinal;
            this.day = day;
            this.workout = workout;
            this.reps = reps;
        }
    }

    static List<Row> parseRows(Object input) throws TrainingShadowPayload.Rejected {
        if (!(input instanceof List<?>)) throw invalid();
        List<?> values = (List<?>) input;
        if (values.size() > MAX_ROWS) throw invalid();
        ArrayList<Row> rows = new ArrayList<>(values.size());
        int bytes = 0;
        boolean[] seen = new boolean[values.size()];
        for (Object value : values) {
            if (!(value instanceof List<?>)) throw invalid();
            List<?> fields = (List<?>) value;
            if (fields.size() != 4 || !(fields.get(0) instanceof Integer)
                    || !(fields.get(1) instanceof String) || !(fields.get(2) instanceof String)
                    || (!(fields.get(3) instanceof Integer) && !(fields.get(3) instanceof Long))) {
                throw invalid();
            }
            int ordinal = (Integer) fields.get(0);
            String day = (String) fields.get(1);
            String workout = (String) fields.get(2);
            long reps = ((Number) fields.get(3)).longValue();
            if (ordinal < 0 || ordinal >= seen.length || seen[ordinal]) throw invalid();
            seen[ordinal] = true;
            int length = workout.getBytes(StandardCharsets.UTF_8).length;
            bytes += length;
            if (!DAY.matcher(day).matches() || length < 1 || length > MAX_ID_BYTES
                    || bytes > MAX_TOTAL_ID_BYTES || workout.indexOf(0) != -1 || reps <= 0) {
                throw invalid();
            }
            // Preserve the order sent by Flutter and independently verify that
            // SQLite yields exactly those positions in the same order.
            rows.add(new Row(ordinal, day, workout, reps));
        }
        return rows;
    }

    /** Must run in the caller's transaction after checking the source marker and bytes. */
    static void stage(SQLiteDatabase db, String fingerprint, List<Row> expected)
            throws TrainingShadowPayload.Rejected {
        db.execSQL(SOURCE_TABLE);
        db.execSQL(SOURCE_INDEX);
        db.execSQL(SOURCE_META);
        if (hasMarker(db, fingerprint, expected.size())) {
            // Repeated staging verifies the existing rows and never rewrites.
            verify(db, fingerprint, expected);
            return;
        }
        try (Cursor any = db.rawQuery("SELECT 1 FROM " + TABLE + " LIMIT 1", null)) {
            if (any.moveToFirst()) throw corrupt();
        }
        for (Row source : expected) {
            ContentValues row = new ContentValues(4);
            row.put("source_order", -source.ordinal);
            row.put("local_day", source.day);
            row.put("workout_id", source.workout);
            row.put("total_reps", source.reps);
            db.insertOrThrow(TABLE, null, row);
        }
        ContentValues marker = new ContentValues(4);
        marker.put("singleton", 1);
        marker.put("fingerprint", fingerprint);
        marker.put("projection_version", 1);
        marker.put("row_count", expected.size());
        db.insertOrThrow(META, null, marker);
        verify(db, fingerprint, expected);
    }

    /** Compares every page and rejects any appended, missing or altered row. */
    static int verify(SQLiteDatabase db, String fingerprint, List<Row> expected)
            throws TrainingShadowPayload.Rejected {
        if (!hasMarker(db, fingerprint, expected.size())) throw corrupt();
        int offset = 0;
        int pages = 0;
        Row previous = null;
        while (true) {
            int end = Math.min(offset + PAGE_SIZE, expected.size());
            int next;
            if (previous == null) {
                next = consume(db, COLUMNS + ORDER, new String[] {"" + PAGE_SIZE},
                        expected, offset, end);
            } else {
                // Two index ranges rather than a row-value comparison: this also
                // works on SQLite versions before row-value syntax was added.
                next = consume(db, COLUMNS + " WHERE local_day=? AND source_order<CAST(? AS INTEGER)"
                                + ORDER, new String[] {previous.day, "" + -previous.ordinal, "" + PAGE_SIZE},
                        expected, offset, end);
                if (next - offset < PAGE_SIZE) {
                    next = consume(db, COLUMNS + " WHERE local_day<?" + ORDER,
                            new String[] {previous.day, "" + (PAGE_SIZE - (next - offset))},
                            expected, next, end);
                }
            }
            if (next != end) throw corrupt();
            if (next == offset) return pages;
            ++pages;
            previous = expected.get(next - 1);
            offset = next;
        }
    }

    private static int consume(SQLiteDatabase db, String sql, String[] args,
                               List<Row> expected, int offset, int end)
            throws TrainingShadowPayload.Rejected {
        try (Cursor cursor = db.rawQuery(sql, args)) {
            while (cursor.moveToNext()) {
                if (offset >= end) throw corrupt();
                Row row = expected.get(offset++);
                if (!row.day.equals(cursor.getString(0)) || -row.ordinal != cursor.getLong(1)
                        || !row.workout.equals(cursor.getString(2)) || row.reps != cursor.getLong(3)) {
                    throw corrupt();
                }
            }
            return offset;
        }
    }

    private static boolean hasMarker(SQLiteDatabase db, String fingerprint, int count)
            throws TrainingShadowPayload.Rejected {
        try (Cursor marker = db.rawQuery("SELECT fingerprint, projection_version, row_count FROM "
                + META + " WHERE singleton=1", null)) {
            if (!marker.moveToFirst()) return false;
            if (!fingerprint.equals(marker.getString(0)) || marker.getLong(1) != 1
                    || marker.getLong(2) != count) throw corrupt();
            return true;
        }
    }

    private static TrainingShadowPayload.Rejected invalid() {
        return new TrainingShadowPayload.Rejected("invalid_shadow_history");
    }

    private static TrainingShadowPayload.Rejected corrupt() {
        return new TrainingShadowPayload.Rejected("shadow_history_corrupt");
    }
}
