package com.example.flexoes_pro;

import java.nio.ByteBuffer;
import java.nio.charset.StandardCharsets;
import java.security.MessageDigest;
import java.security.NoSuchAlgorithmException;
import java.util.Collections;
import java.util.Map;
import java.util.TreeMap;
import java.util.regex.Pattern;

/** Checks the wire format before opening SQLite. The Dart source gate validates domain data. */
final class TrainingShadowPayload {
    static final String TRAINING = "flexoes_pro_training_state_v2";
    static final String HISTORY = "flexoes_pro_history_v1";
    static final String NATAL = "flexoes_pro_natal_v1";
    static final String GAMIFICATION = "flexoes_pro_gamification_v1";
    static final String DRAFT = "flexoes_pro_workout_draft_v1";
    static final long MAX_BYTES = 32L * 1024L * 1024L;
    private static final Pattern SHA = Pattern.compile("[0-9a-f]{64}");
    private static final char[] HEX = "0123456789abcdef".toCharArray();

    final int sourceVersion;
    final String fingerprint;
    final Map<String, byte[]> originals;

    private TrainingShadowPayload(int version, String fingerprint, Map<String, byte[]> originals) {
        sourceVersion = version;
        this.fingerprint = fingerprint;
        this.originals = Collections.unmodifiableMap(originals);
    }

    static TrainingShadowPayload parse(Object arguments) throws Rejected {
        if (!(arguments instanceof Map<?, ?>)) throw new Rejected("invalid_payload");
        Map<?, ?> request = (Map<?, ?>) arguments;
        Object version = request.get("sourceVersion");
        Object supplied = request.get("fingerprint");
        Object input = request.get("original");
        if (request.size() != 3 || !(version instanceof Integer) || !(supplied instanceof String)
                || !SHA.matcher((String) supplied).matches() || !(input instanceof Map<?, ?>)) {
            throw new Rejected("invalid_payload");
        }
        Map<?, ?> values = (Map<?, ?>) input;
        if (values.isEmpty() || values.size() > 5) throw new Rejected("invalid_payload");
        TreeMap<String, byte[]> sorted = new TreeMap<>();
        long bytes = 0;
        for (Map.Entry<?, ?> entry : values.entrySet()) {
            Object key = entry.getKey();
            if (!(key instanceof String) || !allowedKey((String) key)
                    || !(entry.getValue() instanceof byte[])) {
                throw new Rejected("invalid_payload");
            }
            byte[] blob = (byte[]) entry.getValue();
            bytes += blob.length;
            if (bytes > MAX_BYTES) throw new Rejected("snapshot_too_large");
            if (blob.length == 0) throw new Rejected("invalid_payload");
            // The method codec transferred these arrays to this call, not shared Dart memory.
            sorted.put((String) key, blob);
        }
        int expectedVersion = sorted.containsKey(TRAINING) ? 2 : 1;
        if (((Integer) version) != expectedVersion
                || !fingerprint(sorted).equals(supplied)) {
            throw new Rejected("invalid_payload");
        }
        return new TrainingShadowPayload(expectedVersion, (String) supplied, sorted);
    }

    private static boolean allowedKey(String value) {
        return TRAINING.equals(value) || HISTORY.equals(value) || NATAL.equals(value)
                || GAMIFICATION.equals(value) || DRAFT.equals(value);
    }

    private static String fingerprint(TreeMap<String, byte[]> values) throws Rejected {
        final MessageDigest sha;
        try {
            sha = MessageDigest.getInstance("SHA-256");
        } catch (NoSuchAlgorithmException exception) {
            throw new Rejected("shadow_unavailable");
        }
        for (Map.Entry<String, byte[]> entry : values.entrySet()) {
            sha.update(entry.getKey().getBytes(StandardCharsets.US_ASCII));
            sha.update((byte) 0);
            sha.update(ByteBuffer.allocate(8).putLong(entry.getValue().length).array());
            sha.update(entry.getValue());
        }
        byte[] result = sha.digest();
        char[] out = new char[result.length * 2];
        for (int i = 0; i < result.length; i++) {
            int value = result[i] & 255;
            out[i * 2] = HEX[value >>> 4];
            out[i * 2 + 1] = HEX[value & 15];
        }
        return new String(out);
    }

    static final class Rejected extends Exception {
        private static final long serialVersionUID = 1L;
        final String code;

        Rejected(String code) {
            super(code);
            this.code = code;
        }
    }
}
