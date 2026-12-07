package com.example.flexoes_pro;

import android.database.sqlite.SQLiteDatabase;

import java.io.File;
import java.nio.ByteBuffer;
import java.nio.charset.StandardCharsets;
import java.nio.file.Path;
import java.security.MessageDigest;
import java.util.ArrayList;
import java.util.Collections;
import java.util.HashMap;
import java.util.List;
import java.util.HashSet;
import java.util.Map;
import java.util.TreeMap;
import java.util.concurrent.CountDownLatch;
import java.util.concurrent.Executors;
import java.util.concurrent.Future;
import java.util.concurrent.TimeUnit;

public final class ShadowHostChecks {
    private static final String HISTORY = TrainingShadowPayload.HISTORY;
    private static final String NATAL = TrainingShadowPayload.NATAL;
    private static final String TRAINING = TrainingShadowPayload.TRAINING;
    private static final String KNOWN_SHA =
            "6ebc1ca4f91ad7f57ca29fca556ef896fbda93509ed4af681eebdd041eff74d2";

    public static void main(String[] args) throws Exception {
        File directory = new File(args[0]);
        TreeMap<String, byte[]> originals = new TreeMap<>();
        originals.put(HISTORY, utf8("[ ]\n"));
        originals.put(NATAL, utf8("{\"manhã\":false}"));

        if (args.length == 2) {
            switch (args[1]) {
                case "before" -> SQLiteDatabase.haltAfterNextValue = true;
                case "after" -> SQLiteDatabase.haltAfterCommit = true;
                case "candidate-base" -> {
                    TrainingShadowPayload a = payload(originals, KNOWN_SHA, 1);
                    TrainingShadowBridge.stage(TrainingShadowBridge.candidate(directory, a), a);
                    Runtime.getRuntime().halt(SQLiteDatabase.HALTED_WITHOUT_CLEANUP);
                }
                case "candidate-reserved" -> {
                    TrainingShadowBridge.candidate(directory, payload(originals, KNOWN_SHA, 1));
                    Runtime.getRuntime().halt(SQLiteDatabase.HALTED_WITHOUT_CLEANUP);
                }
                default -> throw new IllegalArgumentException("Unknown interruption checkpoint");
            }
            TrainingShadowBridge.stage(directory, payload(originals, KNOWN_SHA, 1));
            throw new AssertionError("Expected child to terminate without cleanup");
        }

        check("fingerprint from Dart and Python", () -> {
            TrainingShadowPayload payload = payload(originals, KNOWN_SHA, 1);
            require(payload.originals.size() == 2, "lost document");
            reject("invalid_payload", () -> payload(originals, KNOWN_SHA, 2));
            reject("invalid_payload", () -> payload(originals, "0".repeat(64), 1));
            reject("invalid_payload",
                    () -> payload(Map.of("flexoes_pro_settings_v1", utf8("{}")), KNOWN_SHA, 1));
        });

        check("registry and candidate I/O failures do not overwrite any verified copy", () -> {
            File folder = new File(directory, "reservation-errors");
            require(folder.mkdir(), "test directory missing");
            TrainingShadowPayload earlier = payload(originals, KNOWN_SHA, 1);
            TreeMap<String, byte[]> updated = new TreeMap<>(originals);
            updated.put(HISTORY, utf8("[]\n"));
            int[] checks = {0};
            RecoveryReservationChecks.run(folder, earlier, payload(updated), () -> checks[0]++);
            require(checks[0] == 3, "source check skipped after failure or retry");
        });

        check("commit, read-only reopen and exact idempotent retry", () -> {
            File file = new File(directory, "retry.sqlite");
            TrainingShadowPayload initial = payload(originals, KNOWN_SHA, 1);
            require(TrainingShadowBridge.stage(file, initial), "unexpected retry");
            require(!TrainingShadowBridge.stage(file, initial), "unexpected creation");
            TreeMap<String, byte[]> changed = new TreeMap<>(originals);
            changed.put(HISTORY, utf8("[]"));
            reject("shadow_conflict", () -> TrainingShadowBridge.stage(file, payload(changed)));
            require(!TrainingShadowBridge.stage(file, initial), "previous snapshot changed");
        });

        check("rollback after first write makes a new complete attempt possible", () -> {
            File file = new File(directory, "rollback.sqlite");
            TrainingShadowPayload initial = payload(originals, KNOWN_SHA, 1);
            SQLiteDatabase.interruptAfterNextValue = true;
            try {
                TrainingShadowBridge.stage(file, initial);
                throw new AssertionError("forced interruption not received");
            } catch (IllegalStateException expected) {
                require(expected.getMessage().contains("simulated failure"), "unexpected error");
            }
            require(TrainingShadowBridge.stage(file, initial), "partial marker survived");
            require(!TrainingShadowBridge.stage(file, initial), "retry lost written values");
        });

        check("SQLite FULL rejects a partial snapshot without touching an older candidate", () -> {
            File candidates = new File(directory, "full-candidates");
            require(candidates.mkdir(), "test candidates folder");
            TrainingShadowPayload prior = payload(originals, KNOWN_SHA, 1);
            File previous = TrainingShadowBridge.candidate(candidates, prior);
            require(TrainingShadowBridge.stage(previous, prior), "earlier copy not staged");
            TrainingShadowPayload next = payload(Map.of(
                    HISTORY, utf8("[]"),
                    TRAINING, utf8("{\"history\":[]" + " ".repeat(256 * 1024) + "}")));
            File target = TrainingShadowBridge.candidate(candidates, next);
            int before = SQLiteDatabase.fullFailures;
            SQLiteDatabase.writablePageLimit = 8;
            try {
                reject("shadow_no_space", () -> TrainingShadowBridge.stage(target, next));
            } finally {
                SQLiteDatabase.writablePageLimit = 0;
            }
            require(SQLiteDatabase.fullFailures > before, "real SQLite FULL not observed");
            require(!TrainingShadowBridge.stage(previous, prior), "earlier copy changed");
            require(TrainingShadowBridge.stage(target, next), "partial snapshot persisted");
            require(!TrainingShadowBridge.stage(target, next), "retry failed exact readback");
        });

        check("SQLite FULL during index creation leaves verified originals usable", () -> {
            File file = new File(directory, "full-index.sqlite");
            TrainingShadowPayload initial = payload(Map.of(HISTORY, utf8("""
                    [{"id":"wk","dateISO":"2026-12-05","routineName":"Sintético",
                    "setsCompleted":[2],"totalReps":2}]
                    """)));
            var rows = TrainingShadowHistory.parseRows(List.of(List.of(0, "2026-12-05", "wk", 2)));
            require(TrainingShadowBridge.stage(file, initial), "originals not staged");
            int pages;
            try (SQLiteDatabase db = SQLiteDatabase.openDatabase(
                    file.getPath(), null, SQLiteDatabase.OPEN_READONLY);
                 var cursor = db.rawQuery("PRAGMA page_count", null)) {
                require(cursor.moveToFirst(), "page count missing");
                pages = cursor.getInt(0);
            }
            int before = SQLiteDatabase.fullFailures;
            SQLiteDatabase.writablePageLimit = pages;
            try {
                reject("shadow_no_space", () -> TrainingShadowBridge.verifyHistory(file, initial, rows));
            } finally {
                SQLiteDatabase.writablePageLimit = 0;
            }
            require(SQLiteDatabase.fullFailures > before, "real SQLite FULL not observed");
            require(!TrainingShadowBridge.stage(file, initial), "verified originals changed");
            require(TrainingShadowBridge.verifyHistory(file, initial, rows) == 1, "index retry failed");
        });

        check("abrupt process loss before commit rolls back on restart", () -> {
            File file = new File(directory, "halt-before.sqlite");
            haltChild(file, "before");
            TrainingShadowPayload initial = payload(originals, KNOWN_SHA, 1);
            require(TrainingShadowBridge.stage(file, initial), "uncommitted state survived");
            require(!TrainingShadowBridge.stage(file, initial), "verified retry created twice");
        });

        check("abrupt process loss after commit recovers without rewriting", () -> {
            File file = new File(directory, "halt-after.sqlite");
            haltChild(file, "after");
            TrainingShadowPayload initial = payload(originals, KNOWN_SHA, 1);
            require(!TrainingShadowBridge.stage(file, initial), "committed snapshot was lost");
            TreeMap<String, byte[]> changed = new TreeMap<>(originals);
            changed.put(HISTORY, utf8("[]"));
            reject("shadow_conflict", () -> TrainingShadowBridge.stage(file, payload(changed)));
            require(!TrainingShadowBridge.stage(file, initial), "conflict modified committed data");
        });

        check("large BLOB, equal-length corruption after commit, and reopen verification", () -> {
            File file = new File(directory, "corruption.sqlite");
            byte[] large = new byte[3 * 1024 * 1024 + 17];
            for (int i = 0; i < large.length; i++) large[i] = (byte) (i % 251);
            TrainingShadowPayload initial = payload(Map.of(TRAINING, large));
            require(TrainingShadowBridge.stage(file, initial), "large snapshot not committed");
            require(!TrainingShadowBridge.stage(file, initial), "large snapshot failed readback");
            SQLiteDatabase.corruptBeforeNextReopen = true;
            reject("shadow_corrupt", () -> TrainingShadowBridge.stage(file, initial));
            reject("shadow_corrupt", () -> TrainingShadowBridge.stage(file, initial));
        });

        check("native pages match 10000 rows with same-day ties and repeated ids", () -> {
            File file = new File(directory, "paged.sqlite");
            List<List<?>> input = new ArrayList<>();
            StringBuilder source = new StringBuilder("[");
            for (int i = 0; i < 10000; i++) {
                String day = "2026-12-0" + (1 + (i % 3));
                long total = 4000000000L + i; // StandardMessageCodec transmits as Long.
                if (i != 0) source.append(',');
                source.append("""
                        {"id":"mesmo-id-manha","dateISO":"%s","routineName":"Sintético",
                        "setsCompleted":[2],"totalReps":%d}
                        """.formatted(day, total));
            }
            source.append(']');
            for (int day = 3; day >= 1; day--) {
                for (int i = day - 1; i < 10000; i += 3) {
                    input.add(List.of(i, "2026-12-0" + day, "mesmo-id-manha", 4000000000L + i));
                }
            }
            TrainingShadowPayload initial = payload(Map.of(HISTORY, utf8(source.toString())));
            Collections.swap(input, 0, 1);
            List<TrainingShadowHistory.Row> wrongOrder = TrainingShadowHistory.parseRows(input);
            reject("shadow_history_corrupt",
                    () -> TrainingShadowBridge.verifyHistory(file, initial, wrongOrder));
            Collections.swap(input, 0, 1);
            List<TrainingShadowHistory.Row> expected = TrainingShadowHistory.parseRows(input);
            require(TrainingShadowBridge.verifyHistory(file, initial, expected) == 250,
                    "bad page count");
            require(TrainingShadowBridge.verifyHistory(file, initial, expected) == 250,
                    "retry changed pages");
            try (SQLiteDatabase db = SQLiteDatabase.openOrCreateDatabase(file, null)) {
                // Same row count and same marker, but alter a row late in a page.
                db.execSQL("UPDATE shadow_history_row SET total_reps=9 WHERE source_order=-9999");
            }
            reject("shadow_history_corrupt",
                    () -> TrainingShadowBridge.verifyHistory(file, initial, expected));
            require(!TrainingShadowBridge.stage(file, initial), "projection changed originals");
        });


        check("new workout can stage a new candidate after process loss", () -> {
            File candidates = new File(directory, "recovered-candidates");
            require(candidates.mkdir(), "test candidates folder");
            File oldCopy = new File(candidates, "flexoes_pro_training_shadow_v1.sqlite");
            TrainingShadowPayload a = payload(originals, KNOWN_SHA, 1);
            require(TrainingShadowBridge.stage(oldCopy, a), "old snapshot not staged");
            haltChild(candidates, "candidate-base");
            File before = TrainingShadowBridge.candidate(candidates, a);
            require(!TrainingShadowBridge.stage(before, a), "first candidate overwritten or lost");
            TreeMap<String, byte[]> changed = new TreeMap<>(originals);
            changed.put(HISTORY, utf8("""
                    [{"id":"novo","dateISO":"2026-12-06","routineName":"Sintético",
                    "setsCompleted":[4],"totalReps":4}]
                    """));
            TrainingShadowPayload b = payload(changed);
            File after = TrainingShadowBridge.candidate(candidates, b);
            require(!before.equals(after), "different sources must not share a file");
            List<TrainingShadowHistory.Row> added = TrainingShadowHistory.parseRows(
                    List.of(List.of(0, "2026-12-06", "novo", 4)));
            require(TrainingShadowBridge.verifyHistory(after, b, added) == 1, "new page absent");
            require(TrainingShadowBridge.verifyHistory(after, b, added) == 1, "retry changed page");
            require(!TrainingShadowBridge.stage(before, a), "old candidate changed");
            require(!TrainingShadowBridge.stage(oldCopy, a), "old fixed shadow changed");
        });

        check("reservation survives process loss and cap keeps all earlier candidates", () -> {
            File candidates = new File(directory, "candidate-cap");
            require(candidates.mkdir(), "test candidates folder");
            haltChild(candidates, "candidate-reserved");
            TrainingShadowPayload a = payload(originals, KNOWN_SHA, 1);
            File reserved = TrainingShadowBridge.candidate(candidates, a);
            require(reserved.length() == 0, "reservation should be empty");
            require(TrainingShadowBridge.stage(reserved, a), "could not complete reservation");
            for (int n = 1; n <= 2; n++) {
                TrainingShadowPayload other = payload(Map.of(HISTORY, utf8("[" + " ".repeat(n) + "]")));
                File occupied = TrainingShadowBridge.candidate(candidates, other);
                require(TrainingShadowBridge.stage(occupied, other), "could not allocate candidate");
            }
            reject("shadow_capacity", () -> TrainingShadowBridge.candidate(candidates,
                    payload(Map.of(HISTORY, utf8("[   ]")))));
            require(TrainingShadowBridge.candidate(candidates, a).equals(reserved), "original unavailable");
            require(!TrainingShadowBridge.stage(reserved, a), "reservation content changed");
        });
        check("parallel reservations never exceed capacity", () -> {
            File candidates = new File(directory, "candidate-race");
            require(candidates.mkdir(), "test candidates folder");
            var workers = Executors.newFixedThreadPool(8);
            var start = new CountDownLatch(1);
            var attempts = new ArrayList<Future<File>>();
            try {
                for (int i = 0; i < 8; i++) {
                    TrainingShadowPayload source = payload(
                            Map.of(HISTORY, utf8("[" + " ".repeat(i) + "]")));
                    attempts.add(workers.submit(() -> {
                        start.await();
                        try {
                            return TrainingShadowBridge.candidate(candidates, source);
                        } catch (TrainingShadowPayload.Rejected full) {
                            require("shadow_capacity".equals(full.code), "unexpected reservation error");
                            return null;
                        }
                    }));
                }
                start.countDown();
                var accepted = new HashSet<File>();
                for (Future<File> pending : attempts) {
                    File candidate = pending.get(5, TimeUnit.SECONDS);
                    if (candidate != null) require(accepted.add(candidate), "duplicate reservation");
                }
                require(accepted.size() == 3, "parallel attempts exceeded or missed capacity");
            } finally {
                workers.shutdownNow();
            }
        });

        check("native partial index rolls back and empty history is valid", () -> {
            File file = new File(directory, "history-rollback.sqlite");
            TrainingShadowPayload initial = payload(Map.of(HISTORY, utf8("""
                    [{"id":"wk","dateISO":"2026-12-05","routineName":"Sintético",
                    "setsCompleted":[2],"totalReps":2}]
                    """)));
            List<TrainingShadowHistory.Row> expected = TrainingShadowHistory.parseRows(
                    List.of(List.of(0, "2026-12-05", "wk", 2)));
            SQLiteDatabase.interruptAfterNextHistoryRow = true;
            try {
                TrainingShadowBridge.verifyHistory(file, initial, expected);
                throw new AssertionError("forced interruption not received");
            } catch (IllegalStateException stopped) {
                require(stopped.getMessage().contains("simulated failure"), "unexpected error");
            }
            require(!TrainingShadowBridge.stage(file, initial), "original marker rolled back");
            require(TrainingShadowBridge.verifyHistory(file, initial, expected) == 1,
                    "partial projection survived");
            File empty = new File(directory, "history-empty.sqlite");
            require(TrainingShadowBridge.verifyHistory(empty, payload(Map.of(HISTORY, utf8("[]"))),
                    TrainingShadowHistory.parseRows(List.of())) == 0, "expected no pages");
            reject("invalid_shadow_history", () -> TrainingShadowHistory.parseRows(
                    List.of(List.of(0, "2026-12-05", "x".repeat(1025), 1))));
            reject("invalid_shadow_history", () -> TrainingShadowHistory.parseRows(
                    List.of(List.of(0, "2026-12-05", "wk", 1.0))));
        });
    }

    private static void haltChild(File file, String checkpoint) throws Exception {
        String java = Path.of(System.getProperty("java.home"), "bin", "java").toString();
        Process child = new ProcessBuilder(java, "-cp", System.getProperty("java.class.path"),
                ShadowHostChecks.class.getName(), file.toString(), checkpoint)
                .inheritIO().start();
        try {
            require(child.waitFor(15, TimeUnit.SECONDS), "interruption fixture timed out");
            require(child.exitValue() == SQLiteDatabase.HALTED_WITHOUT_CLEANUP,
                    "child did not reach interruption checkpoint");
        } finally {
            if (child.isAlive()) child.destroyForcibly().waitFor();
        }
    }

    private static byte[] utf8(String text) { return text.getBytes(StandardCharsets.UTF_8); }

    private static TrainingShadowPayload payload(Map<String, byte[]> data) throws Exception {
        MessageDigest sha = MessageDigest.getInstance("SHA-256");
        for (Map.Entry<String, byte[]> entry : new TreeMap<>(data).entrySet()) {
            sha.update(utf8(entry.getKey() + "\0"));
            sha.update(ByteBuffer.allocate(8).putLong(entry.getValue().length).array());
            sha.update(entry.getValue());
        }
        StringBuilder value = new StringBuilder();
        for (byte b : sha.digest()) value.append(String.format("%02x", b));
        return payload(data, value.toString(), data.containsKey(TRAINING) ? 2 : 1);
    }

    private static TrainingShadowPayload payload(
            Map<String, byte[]> data, String sha, int version) throws Exception {
        Map<String, Object> args = new HashMap<>();
        args.put("fingerprint", sha);
        args.put("sourceVersion", version);
        args.put("original", data);
        return TrainingShadowPayload.parse(args);
    }

    private interface Action { void run() throws Exception; }

    private static void check(String label, Action action) throws Exception {
        action.run();
        System.out.println("PASS " + label);
    }

    private static void require(boolean value, String message) {
        if (!value) throw new AssertionError(message);
    }

    private static void reject(String code, Action action) throws Exception {
        try {
            action.run();
        } catch (TrainingShadowPayload.Rejected expected) {
            require(code.equals(expected.code), "expected " + code + " got " + expected.code);
            return;
        }
        throw new AssertionError("expected " + code);
    }
}
