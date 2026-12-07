package com.example.flexoes_pro;

import android.content.ContentValues;
import android.content.Context;
import android.database.Cursor;
import android.database.sqlite.SQLiteDatabase;
import android.database.sqlite.SQLiteFullException;
import io.flutter.plugin.common.BinaryMessenger;
import io.flutter.plugin.common.MethodChannel;
import io.flutter.plugin.common.StandardMethodCodec;

import java.io.File;
import java.io.IOException;
import java.io.RandomAccessFile;
import java.nio.channels.FileLock;
import java.util.HashMap;
import java.util.List;
import java.util.Map;
import java.util.regex.Pattern;

/** Development-only bridge; no migration runs at startup and no app reads from this DB. */
final class TrainingShadowBridge {
    private static final String CHANNEL = "flexoes_pro/training_sqlite_shadow";
    private static final String CANDIDATE_PREFIX = "flexoes_pro_training_shadow_v2_";
    private static final Pattern CANDIDATE_FILE =
            Pattern.compile(CANDIDATE_PREFIX + "[0-9a-f]{64}[.]sqlite");
    private static final int MAX_CANDIDATES = 3;
    private static final int READ_CHUNK_BYTES = 128 * 1024;
    private static final String BASE_SQL = "CREATE TABLE IF NOT EXISTS migration_base ("
            + "singleton INTEGER PRIMARY KEY CHECK (singleton = 1),"
            + " fingerprint TEXT NOT NULL CHECK (length(fingerprint) = 64),"
            + " source_version INTEGER NOT NULL CHECK (source_version IN (1, 2)))";
    private static final String VALUE_SQL = "CREATE TABLE IF NOT EXISTS migration_value ("
            + "source_key TEXT PRIMARY KEY NOT NULL CHECK (source_key IN ("
            + "'flexoes_pro_training_state_v2', 'flexoes_pro_history_v1', 'flexoes_pro_natal_v1',"
            + " 'flexoes_pro_gamification_v1', 'flexoes_pro_workout_draft_v1')),"
            + " original BLOB NOT NULL CHECK (typeof(original) = 'blob'))";

    private final MethodChannel channel;

    TrainingShadowBridge(Context context, BinaryMessenger messenger) {
        Context appContext = context.getApplicationContext();
        channel = new MethodChannel(messenger, CHANNEL, StandardMethodCodec.INSTANCE,
                messenger.makeBackgroundTaskQueue());
        channel.setMethodCallHandler((call, result) -> {
            boolean history = "verifyHistory".equals(call.method);
            if (!history && !"stage".equals(call.method)) {
                result.notImplemented();
                return;
            }
            try {
                Object raw = call.arguments;
                List<TrainingShadowHistory.Row> rows = null;
                if (history) {
                    if (!(raw instanceof Map<?, ?>) || ((Map<?, ?>) raw).size() != 2) {
                        throw new TrainingShadowPayload.Rejected("invalid_shadow_history");
                    }
                    Map<?, ?> request = (Map<?, ?>) raw;
                    rows = TrainingShadowHistory.parseRows(request.get("rows"));
                    raw = request.get("snapshot");
                }
                TrainingShadowPayload payload = TrainingShadowPayload.parse(raw);
                File privateDirectory = appContext.getNoBackupFilesDir();
                if (privateDirectory == null) {
                    throw new TrainingShadowPayload.Rejected("shadow_unavailable");
                }
                File destination = candidate(privateDirectory, payload);
                Map<String, Object> receipt = new HashMap<>();
                if (history) {
                    receipt.put("pageCount", verifyHistory(destination, payload, rows));
                    receipt.put("rowCount", rows.size());
                } else {
                    boolean created = stage(destination, payload);
                    receipt.put("status", created ? "created" : "reused");
                }
                receipt.put("fingerprint", payload.fingerprint);
                receipt.put("sourceVersion", payload.sourceVersion);
                receipt.put("valueCount", payload.originals.size());
                result.success(receipt);
            } catch (TrainingShadowPayload.Rejected rejected) {
                result.error(rejected.code, "Shadow snapshot not accepted", null);
            } catch (IOException | RuntimeException failure) {
                // SQL exceptions can include underlying paths or queries. Do not log or relay them.
                result.error("shadow_io", "Could not verify the shadow snapshot", null);
            }
        });
    }

    void close() {
        channel.setMethodCallHandler(null);
    }

    /**
     * Reserve a diagnostic file for this validated snapshot. Previous candidates
     * and the old single-file shadow are not deleted or reused for other bytes.
     */
    static synchronized File candidate(File directory, TrainingShadowPayload payload)
            throws IOException, TrainingShadowPayload.Rejected {
        File destination = new File(directory, CANDIDATE_PREFIX + payload.fingerprint + ".sqlite");
        File lockFile = new File(directory, CANDIDATE_PREFIX + "registry.lock");
        // The Java monitor handles multiple engines in this process; FileLock
        // also serializes reservations by other debug processes. This lock
        // never covers SQLite verification or active preference reads/writes.
        try (RandomAccessFile registry = new RandomAccessFile(lockFile, "rw");
             FileLock lock = registry.getChannel().lock()) {
            if (!lock.isValid()) throw new IOException("Could not reserve shadow");
            if (destination.isFile()) return destination;
            if (destination.exists()) throw new IOException("Invalid shadow destination");
            String[] candidates = directory.list((dir, name) -> CANDIDATE_FILE.matcher(name).matches());
            if (candidates == null) throw new IOException("Could not enumerate shadows");
            if (candidates.length >= MAX_CANDIDATES) {
                throw new TrainingShadowPayload.Rejected("shadow_capacity");
            }
            // Reserving an empty file counts towards the cap. If interrupted
            // here, SQLite can initialize the same reserved file on retry.
            if (!destination.createNewFile()) throw new IOException("Could not reserve shadow");
            return destination;
        }
    }

    // Package visibility permits a host harness or future Android instrumentation test.
    static boolean stage(File destination, TrainingShadowPayload payload)
            throws TrainingShadowPayload.Rejected {
        return stage(destination, payload, file -> SQLiteDatabase.openOrCreateDatabase(file, null));
    }

    @FunctionalInterface
    interface WritableShadow {
        SQLiteDatabase open(File file);
    }

    // The lab injects a SQLite page quota at open. No channel operation can
    // choose the opener or apply that quota to an installed app's data.
    static boolean stage(File destination, TrainingShadowPayload payload, WritableShadow writable)
            throws TrainingShadowPayload.Rejected {
        boolean created;
        // Exclusive transaction serializes attempts, including other Flutter engines.
        try (SQLiteDatabase database = writable.open(destination);
             ShadowTransaction transaction = new ShadowTransaction(database)) {
            database.execSQL(BASE_SQL);
            database.execSQL(VALUE_SQL);
            created = !verifyMarker(database, payload);
            if (created) {
                if (countValues(database) != 0) throw corrupt();
                for (Map.Entry<String, byte[]> entry : payload.originals.entrySet()) {
                    ContentValues row = new ContentValues(2);
                    row.put("source_key", entry.getKey());
                    row.put("original", entry.getValue());
                    database.insertOrThrow("migration_value", null, row);
                }
                ContentValues marker = new ContentValues(3);
                marker.put("singleton", 1);
                marker.put("fingerprint", payload.fingerprint);
                marker.put("source_version", payload.sourceVersion);
                database.insertOrThrow("migration_base", null, marker);
            }
            verifyValues(database, payload);
            transaction.commit();
        } catch (SQLiteFullException full) {
            throw noSpace();
        }
        // Do not return a receipt until a separate connection verifies committed data.
        try (SQLiteDatabase reopened = SQLiteDatabase.openDatabase(
                destination.getPath(), null, SQLiteDatabase.OPEN_READONLY)) {
            if (!verifyMarker(reopened, payload)) throw corrupt();
            verifyValues(reopened, payload);
        }
        return created;
    }

    static int verifyHistory(File destination, TrainingShadowPayload payload,
                             List<TrainingShadowHistory.Row> rows)
            throws TrainingShadowPayload.Rejected {
        stage(destination, payload);
        try (SQLiteDatabase database = SQLiteDatabase.openOrCreateDatabase(destination, null);
             ShadowTransaction transaction = new ShadowTransaction(database)) {
            if (!verifyMarker(database, payload)) throw corrupt();
            verifyValues(database, payload);
            TrainingShadowHistory.stage(database, payload.fingerprint, rows);
            transaction.commit();
        } catch (SQLiteFullException full) {
            throw noSpace();
        }
        // Reopen under the same source stamp. Both sets of rows are immutable
        // by design; a missing or modified shadow is a failing diagnostic.
        try (SQLiteDatabase reopened = SQLiteDatabase.openDatabase(
                destination.getPath(), null, SQLiteDatabase.OPEN_READONLY)) {
            if (!verifyMarker(reopened, payload)) throw corrupt();
            verifyValues(reopened, payload);
            return TrainingShadowHistory.verify(reopened, payload.fingerprint, rows);
        }
    }

    // Preserve the original write failure if SQLite has already rolled back
    // and ending the transaction also reports an error. Java keeps the
    // cleanup error suppressed instead of replacing the primary exception.
    private static final class ShadowTransaction implements AutoCloseable {
        private final SQLiteDatabase database;

        private ShadowTransaction(SQLiteDatabase database) {
            this.database = database;
            database.beginTransaction();
        }

        private void commit() {
            database.setTransactionSuccessful();
        }

        @Override public void close() {
            database.endTransaction();
        }
    }

    private static TrainingShadowPayload.Rejected noSpace() {
        return new TrainingShadowPayload.Rejected("shadow_no_space");
    }

    private static boolean verifyMarker(SQLiteDatabase database, TrainingShadowPayload expected)
            throws TrainingShadowPayload.Rejected {
        try (Cursor marker = database.rawQuery(
                "SELECT fingerprint, source_version FROM migration_base WHERE singleton=1", null)) {
            if (!marker.moveToFirst()) return false;
            if (!expected.fingerprint.equals(marker.getString(0))) {
                throw new TrainingShadowPayload.Rejected("shadow_conflict");
            }
            if (marker.getInt(1) != expected.sourceVersion) throw corrupt();
            return true;
        }
    }

    private static int countValues(SQLiteDatabase database) throws TrainingShadowPayload.Rejected {
        try (Cursor cursor = database.rawQuery("SELECT COUNT(*) FROM migration_value", null)) {
            if (!cursor.moveToFirst()) throw corrupt();
            return cursor.getInt(0);
        }
    }

    private static void verifyValues(SQLiteDatabase database, TrainingShadowPayload payload)
            throws TrainingShadowPayload.Rejected {
        if (countValues(database) != payload.originals.size()) throw corrupt();
        for (Map.Entry<String, byte[]> entry : payload.originals.entrySet()) {
            String key = entry.getKey();
            byte[] expected = entry.getValue();
            try (Cursor cursor = database.rawQuery(
                    "SELECT length(original), typeof(original) FROM migration_value WHERE source_key=?",
                    new String[] {key})) {
                if (!cursor.moveToFirst() || cursor.getLong(0) != expected.length
                        || !"blob".equals(cursor.getString(1))) throw corrupt();
            }
            // Do not read a multi-megabyte BLOB into a single Android CursorWindow row.
            for (int offset = 0; offset < expected.length; offset += READ_CHUNK_BYTES) {
                int length = Math.min(READ_CHUNK_BYTES, expected.length - offset);
                try (Cursor cursor = database.rawQuery(
                        "SELECT substr(original,?,?) FROM migration_value WHERE source_key=?",
                        new String[] {Integer.toString(offset + 1), Integer.toString(length), key})) {
                    if (!cursor.moveToFirst()) throw corrupt();
                    byte[] actual = cursor.getBlob(0);
                    if (actual == null || actual.length != length) throw corrupt();
                    for (int i = 0; i < length; i++) {
                        if (actual[i] != expected[offset + i]) throw corrupt();
                    }
                }
            }
        }
    }

    private static TrainingShadowPayload.Rejected corrupt() {
        return new TrainingShadowPayload.Rejected("shadow_corrupt");
    }
}
