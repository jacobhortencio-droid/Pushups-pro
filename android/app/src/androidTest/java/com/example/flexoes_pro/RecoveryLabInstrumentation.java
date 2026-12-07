package com.example.flexoes_pro;

import android.app.Activity;
import android.app.Instrumentation;
import android.content.Context;
import android.content.SharedPreferences;
import android.content.pm.ApplicationInfo;
import android.database.sqlite.SQLiteDatabase;
import android.os.Bundle;

import static com.example.flexoes_pro.RecoveryReservationChecks.require;

import org.json.JSONObject;

import java.io.ByteArrayOutputStream;
import java.io.File;
import java.io.IOException;
import java.io.InputStream;
import java.nio.ByteBuffer;
import java.nio.charset.StandardCharsets;
import java.security.MessageDigest;
import java.util.HashMap;
import java.util.Map;
import java.util.TreeMap;

/** Run only against the separate debug fixture installation. */
public final class RecoveryLabInstrumentation extends Instrumentation {
    private static final String PACKAGE = "com.example.flexoes_pro.recoverylab";

    @Override public void onCreate(Bundle arguments) {
        super.onCreate(arguments);
        start();
    }

    @Override public void onStart() {
        Bundle result = new Bundle();
        try {
            Context target = getTargetContext();
            require(PACKAGE.equals(target.getPackageName())
                    && (target.getApplicationInfo().flags & ApplicationInfo.FLAG_DEBUGGABLE) != 0,
                    "wrong_installation");
            runChecks(target);
            result.putString("stream", "PASS: registo, reserva, quota SQLite, nova tentativa e cinco chaves intactas\n");
            finish(Activity.RESULT_OK, result);
        } catch (RecoveryReservationChecks.Check failed) {
            result.putString("stream", "FAIL: " + failed.step + "\n");
            finish(Activity.RESULT_CANCELED, result);
        } catch (Exception failed) {
            // Neither exception details nor original records belong in instrumentation output.
            result.putString("stream", "FAIL: " + failed.getClass().getSimpleName() + "\n");
            finish(Activity.RESULT_CANCELED, result);
        }
    }

    private void runChecks(Context target) throws Exception {
        String training = asset("natal_transfer_training_v2.json");
        String draft = new JSONObject(asset("natal_migration_retired_draft_v2.json"))
                .put("generation", new JSONObject(training).getInt("draftGeneration")).toString();
        TreeMap<String, String> originals = new TreeMap<>();
        originals.put(TrainingShadowPayload.TRAINING, training);
        originals.put(TrainingShadowPayload.DRAFT, draft);
        originals.put(TrainingShadowPayload.HISTORY, "[]\n");
        originals.put(TrainingShadowPayload.NATAL, "{\"ensaio\":false}");
        originals.put(TrainingShadowPayload.GAMIFICATION, "{\"xp\":1}");
        SharedPreferences prefs = target.getSharedPreferences(
                "FlutterSharedPreferences", Context.MODE_PRIVATE);
        Map<String, String> expected = new HashMap<>();
        originals.forEach((key, value) -> expected.put("flutter." + key, value));
        // No clear(), and never replace an existing different fixture.
        Map<String, ?> before = prefs.getAll();
        if (before.isEmpty()) {
            SharedPreferences.Editor edit = prefs.edit();
            expected.forEach(edit::putString);
            require(edit.commit(), "fixture_write");
        } else {
            require(expected.equals(before), "fixture_not_empty");
        }
        require(expected.equals(prefs.getAll()), "fixture_readback");

        File base = target.getNoBackupFilesDir();
        require(base != null && base.isDirectory(), "private_directory");
        File reservation = File.createTempFile("recovery-lab-", ".tmp", base);
        require(reservation.delete() && reservation.mkdir(), "lab_directory");
        TrainingShadowPayload current = payload(originals);
        TreeMap<String, String> earlier = new TreeMap<>(originals);
        earlier.put(TrainingShadowPayload.HISTORY, "[ ]\n");
        TrainingShadowPayload previous = payload(earlier);
        RecoveryReservationChecks.VerifySource verifySource =
                () -> require(expected.equals(prefs.getAll()), "active_prefs_changed");
        RecoveryReservationChecks.run(reservation, previous, current, verifySource);

        File verified = TrainingShadowBridge.candidate(reservation, current);
        byte[] verifiedHash = RecoveryReservationChecks.digest(verified);
        TreeMap<String, String> large = new TreeMap<>(originals);
        // JSON whitespace changes the fingerprint and size, not the workout.
        large.put(TrainingShadowPayload.TRAINING, training + repeatSpaces(256 * 1024));
        TrainingShadowPayload extra = payload(large);
        File limited = TrainingShadowBridge.candidate(reservation, extra);
        try {
            TrainingShadowBridge.stage(limited, extra, RecoveryLabInstrumentation::openWithQuota);
            require(false, "quota_error_missing");
        } catch (TrainingShadowPayload.Rejected rejected) {
            require("shadow_no_space".equals(rejected.code), "wrong_quota_error");
        }
        RecoveryReservationChecks.verifyIntact(verifySource, verified, verifiedHash);
        require(TrainingShadowBridge.stage(limited, extra), "quota_retry");
        require(!TrainingShadowBridge.stage(limited, extra), "quota_readback");
        RecoveryReservationChecks.verifyIntact(verifySource, verified, verifiedHash);
    }

    private static SQLiteDatabase openWithQuota(File file) {
        SQLiteDatabase database = SQLiteDatabase.openOrCreateDatabase(file, null);
        boolean ready = false;
        try {
            long limit = 8 * database.getPageSize();
            if (database.setMaximumSize(limit) != limit) {
                throw new IllegalStateException("Could not apply lab quota");
            }
            ready = true;
            return database;
        } finally {
            if (!ready) database.close();
        }
    }

    private static String repeatSpaces(int count) {
        char[] spaces = new char[count];
        java.util.Arrays.fill(spaces, ' ');
        return new String(spaces);
    }

    private String asset(String name) throws IOException {
        try (InputStream in = getContext().getAssets().open(name);
             ByteArrayOutputStream out = new ByteArrayOutputStream()) {
            byte[] buffer = new byte[4096];
            for (int n; (n = in.read(buffer)) != -1;) out.write(buffer, 0, n);
            return new String(out.toByteArray(), StandardCharsets.UTF_8);
        }
    }

    private static TrainingShadowPayload payload(TreeMap<String, String> source) throws Exception {
        MessageDigest sha = MessageDigest.getInstance("SHA-256");
        Map<String, byte[]> blobs = new TreeMap<>();
        for (Map.Entry<String, String> entry : source.entrySet()) {
            byte[] bytes = entry.getValue().getBytes(StandardCharsets.UTF_8);
            sha.update(entry.getKey().getBytes(StandardCharsets.US_ASCII));
            sha.update((byte) 0);
            sha.update(ByteBuffer.allocate(8).putLong(bytes.length).array());
            sha.update(bytes);
            blobs.put(entry.getKey(), bytes);
        }
        StringBuilder fingerprint = new StringBuilder(64);
        for (byte value : sha.digest()) {
            fingerprint.append(Character.forDigit((value & 0xff) >>> 4, 16));
            fingerprint.append(Character.forDigit(value & 0xf, 16));
        }
        Map<String, Object> request = new HashMap<>();
        request.put("sourceVersion", 2);
        request.put("fingerprint", fingerprint.toString());
        request.put("original", blobs);
        return TrainingShadowPayload.parse(request);
    }
}
