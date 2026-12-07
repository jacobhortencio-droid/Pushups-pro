package com.example.flexoes_pro;

import java.io.File;
import java.io.FileInputStream;
import java.io.IOException;
import java.io.InputStream;
import java.security.MessageDigest;
import java.util.Arrays;

/** Shared by the installed Android exercise and the reproducible desktop SQLite harness. */
final class RecoveryReservationChecks {
    private static final String PREFIX = "flexoes_pro_training_shadow_v2_";

    interface VerifySource {
        void run() throws Exception;
    }

    static void run(File directory, TrainingShadowPayload previous,
                    TrainingShadowPayload current, VerifySource verifySource) throws Exception {
        require(directory.isDirectory(), "lab_directory");
        require(!previous.fingerprint.equals(current.fingerprint), "different_fixtures");
        File verified = TrainingShadowBridge.candidate(directory, previous);
        require(TrainingShadowBridge.stage(verified, previous), "prior_copy");
        byte[] priorHash = digest(verified);

        File registry = new File(directory, PREFIX + "registry.lock");
        // Move only the empty registry in this newly created lab directory.
        File savedRegistry = new File(directory, "saved-registry");
        require(registry.isFile() && registry.length() == 0
                && registry.renameTo(savedRegistry) && registry.mkdir(), "registry_blocker");
        expectReservationFailure(directory, current, "registry_error_missing");
        verifyIntact(verifySource, verified, priorHash);
        require(registry.delete() && savedRegistry.renameTo(registry), "registry_retry");

        File destination = new File(directory, PREFIX + current.fingerprint + ".sqlite");
        require(destination.mkdir(), "candidate_blocker");
        expectReservationFailure(directory, current, "candidate_error_missing");
        verifyIntact(verifySource, verified, priorHash);
        require(destination.delete(), "candidate_retry");

        File retry = TrainingShadowBridge.candidate(directory, current);
        require(destination.equals(retry)
                && TrainingShadowBridge.stage(retry, current), "new_copy");
        require(!TrainingShadowBridge.stage(retry, current), "same_copy_readback");
        verifyIntact(verifySource, verified, priorHash);
    }

    private static void expectReservationFailure(File folder, TrainingShadowPayload payload,
                                                 String missing) throws Exception {
        try {
            TrainingShadowBridge.candidate(folder, payload);
        } catch (IOException expected) {
            return; // The MethodChannel maps this reservation error to shadow_io.
        }
        throw new Check(missing);
    }

    static void verifyIntact(VerifySource verifySource, File earlier,
                                     byte[] previous) throws Exception {
        verifySource.run();
        require(Arrays.equals(previous, digest(earlier)), "prior_copy_changed");
    }

    static byte[] digest(File file) throws Exception {
        MessageDigest sha = MessageDigest.getInstance("SHA-256");
        try (InputStream in = new FileInputStream(file)) {
            byte[] buffer = new byte[4096];
            for (int n; (n = in.read(buffer)) != -1;) sha.update(buffer, 0, n);
        }
        return sha.digest();
    }

    static void require(boolean accepted, String step) throws Check {
        if (!accepted) throw new Check(step);
    }

    static final class Check extends Exception {
        private static final long serialVersionUID = 1L;
        final String step;

        private Check(String step) {
            this.step = step;
        }
    }
}
