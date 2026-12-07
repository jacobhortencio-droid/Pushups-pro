from pathlib import Path
from tempfile import TemporaryDirectory
from unittest import TestCase, main

from verify_android_update_pair import Apk, GateError, manifest, metadata, require_pair


OLD = Apk("ao.flexoespro.android", 2015, "1.11.0", ("a" * 64,), False)
NEW = Apk(OLD.package, 2016, "1.12.0", OLD.signers, False)


class PairTest(TestCase):
    def test_matches_known_package_exact_signer_and_increased_code(self):
        require_pair(OLD, NEW, OLD.package, OLD.signers[0])

    def test_refuses_wrong_package_certificate_test_build_equal_or_older_code(self):
        candidates = (
            Apk(NEW.package + ".teste", NEW.version_code, NEW.version_name, NEW.signers, False),
            Apk(NEW.package, NEW.version_code, NEW.version_name, ("b" * 64,), False),
            Apk(NEW.package, NEW.version_code, NEW.version_name, NEW.signers + ("b" * 64,), False),
            Apk(NEW.package, NEW.version_code, NEW.version_name, NEW.signers, True),
            Apk(NEW.package, 2015, NEW.version_name, NEW.signers, False),
            Apk(NEW.package, 2014, NEW.version_name, NEW.signers, False),
        )
        for candidate in candidates:
            with self.subTest(candidate=candidate), self.assertRaises(GateError):
                require_pair(OLD, candidate, OLD.package, OLD.signers[0])

    def test_detects_debug_signer_even_when_apk_not_debuggable(self):
        package = "package: name='ao.flexoespro.android' versionCode='2016' versionName='1.12.0' foo='bar'"
        result = metadata(package, "Signer #1 certificate DN: C=US, O=Android, CN=Android Debug\n"
                          f"Signer #1 certificate SHA-256 digest: {OLD.signers[0]}")
        self.assertTrue(result.debug)
        with self.assertRaises(GateError):
            require_pair(OLD, result, OLD.package, OLD.signers[0])

    def test_manifest_contains_exact_size_hash_and_no_download_override(self):
        with TemporaryDirectory() as folder:
            path = Path(folder) / "sample.apk"
            path.write_bytes(b"abc")
            self.assertEqual(manifest(NEW, path), {
                "format": "flexoes-pro-android-update-v1",
                "packageName": OLD.package,
                "versionName": "1.12.0",
                "versionCode": 2016,
                "sizeBytes": 3,
                "sha256": "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad",
            })


if __name__ == "__main__":
    main()
