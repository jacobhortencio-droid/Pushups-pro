"""Regression checks for the vendored dependency guard."""
import io
import json
from pathlib import Path
import subprocess
import tarfile
import tempfile
import unittest

import verify_vendored_dependencies as guard


class VendorGuardTest(unittest.TestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory()
        self.addCleanup(self.temp.cleanup)
        self.root = Path(self.temp.name).resolve()
        self.git("init", "--quiet")
        folder = self.root / "third_party" / "android_sample"
        folder.mkdir(parents=True)
        self.license = folder / "LICENSE"
        self.license.write_text("Synthetic licence fixture\n", encoding="utf-8")
        (folder / "pubspec.yaml").write_text(
            "name: android_sample\nversion: 1.2.3\n", encoding="utf-8")
        self.lock = self.root / "pubspec.lock"
        self.lock.write_text(
            'packages:\n  android_sample:\n    dependency: direct\n'
            '    description:\n      path: "third_party/android_sample"\n'
            '      relative: true\n    source: path\n    version: "1.2.3"\n',
            encoding="utf-8")
        self.archives = self.root / "archives"
        self.archives.mkdir()
        self.archive = self.archives / "android_sample.tar.gz"
        with tarfile.open(self.archive, "w:gz") as archive:
            for file in folder.iterdir():
                data = file.read_bytes()
                entry = tarfile.TarInfo(file.name)
                entry.size = len(data)
                archive.addfile(entry, io.BytesIO(data))
        self.git("add", "third_party")
        files = guard.tracked_vendor(self.root)["android_sample"]
        manifest = {"schema": 1, "packages": {"android_sample": {
            "version": "1.2.3",
            "tree_sha256": guard.tree_hash(files),
            "tracked_file_count": len(files),
            "archive_sha256": guard.sha256(self.archive.read_bytes()),
            "added": [], "modified": [], "omitted": [],
        }}}
        inventory = self.root / "third_party" / "provenance.json"
        inventory.write_text(json.dumps(manifest), encoding="utf-8")
        self.git("add", inventory.relative_to(self.root).as_posix())

    def git(self, *args):
        subprocess.run(["git", *args], cwd=self.root, check=True,
                       stdout=subprocess.PIPE, stderr=subprocess.PIPE)

    def test_clean_tree_passes_offline_and_with_original_archive(self):
        guard.verify(self.root)
        guard.verify(self.root, self.archives)

    def test_vendored_content_or_lock_version_drift_fails(self):
        original = self.license.read_bytes()
        self.license.write_bytes(b"Changed")
        with self.assertRaisesRegex(ValueError, "Unreviewed vendored file"):
            guard.verify(self.root)
        self.license.write_bytes(original)
        self.lock.write_text(self.lock.read_text().replace("1.2.3", "1.2.4"))
        with self.assertRaisesRegex(ValueError, "Wrong path or version"):
            guard.verify(self.root)

    def test_unexpected_archive_hash_fails(self):
        self.archive.write_bytes(self.archive.read_bytes() + b"X")
        with self.assertRaisesRegex(ValueError, "archive checksum mismatch"):
            guard.verify(self.root, self.archives)


if __name__ == "__main__":
    unittest.main()
