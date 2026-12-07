from pathlib import Path
from types import SimpleNamespace
from unittest import TestCase, main

from verify_android_update_pair import Apk, GateError
from verify_android_update_rehearsal import verify_installed


class RehearsalTests(TestCase):
    def setUp(self):
        self.signer = "a" * 64
        self.package = "app.flexoes.fixture.upgradelab"
        self.baseline = Apk(self.package, 30, "1.1.0", (self.signer,), False)
        self.candidate = Apk(self.package, 31, "1.2.0", (self.signer,), False)
        self.installed = self.baseline
        self.remote = f"package:/data/app/~~abc/{self.package}-a_bc==/base.apk"
        self.qemu = "1"
        self.calls = []
        self.tampered = False
        self.args = SimpleNamespace(
            serial="emulator-5554", package=self.package, signer_sha256=self.signer,
            phase="baseline", aapt="aapt", apksigner="apksigner", adb="adb",
            current=Path("a.apk"), candidate=Path("b.apk"),
        )

    def run_tool(self, command):
        self.calls.append(command[3])
        self.assertEqual(command[:3], ["adb", "-s", self.args.serial])
        if command[3:] == ["shell", "getprop", "ro.kernel.qemu"]:
            return self.qemu + "\r\n"
        if command[3:] == ["shell", "getprop", "ro.build.version.sdk"]:
            return "35\n"
        if command[3:] == ["shell", "pm", "path", "--user", "0", self.package]:
            return self.remote + "\n"
        if command[3] == "pull":
            self.assertEqual(command[4], self.remote.removeprefix("package:"))
            return ""
        raise AssertionError(command)

    def metadata(self, path, aapt, signer):
        return {"a.apk": self.baseline, "b.apk": self.candidate,
                "installed.apk": self.installed}[path.name]

    def digest(self, identity, path):
        return {"sha256": "wrong" if self.tampered and path.name == "installed.apk"
                else str(identity.version_code)}

    def check(self):
        return verify_installed(self.args, self.run_tool, self.metadata, self.digest)

    def test_baseline_and_cancel_keep_a_and_confirmation_uses_b(self):
        self.assertEqual(self.check()["versionCode"], 30)
        self.args.phase = "cancelled"
        self.assertEqual(self.check()["versionCode"], 30)
        self.args.phase = "confirmed"
        with self.assertRaises(GateError):
            self.check()
        self.installed = self.candidate
        evidence = self.check()
        self.assertEqual(evidence["versionCode"], 31)
        self.assertFalse(evidence["trainingDataVerified"])
        self.assertNotIn("serial", evidence)
        self.assertEqual(set(self.calls), {"shell", "pull"})

    def test_no_device_access_for_wrong_target_or_unsigned_pair(self):
        for serial, package in [("phone-id", self.package), ("emulator-5554", "app.flexoes.prod")]:
            self.args.serial, self.args.package = serial, package
            with self.assertRaises(GateError):
                self.check()
        self.args.package = self.package
        self.candidate = Apk(self.package, 31, "1.2.0", ("c" * 64,), False)
        with self.assertRaises(GateError):
            self.check()
        self.assertEqual(self.calls, [])

    def test_non_emulator_and_unsafe_or_split_paths_do_not_pull(self):
        self.qemu = "0"
        with self.assertRaises(GateError):
            self.check()
        self.assertEqual(self.calls, ["shell"])
        self.qemu = "1"
        for bad in ["package:/data/app/sub/../../base.apk",
                    "package:/data/app/sub/base.apk;echo BAD",
                    self.remote + "\npackage:/data/app/sub/split.apk"]:
            self.remote = bad
            with self.assertRaises(GateError):
                self.check()
        self.assertNotIn("pull", self.calls)

    def test_wrong_installed_bytes_are_not_accepted(self):
        self.tampered = True
        with self.assertRaisesRegex(GateError, "bytes"):
            self.check()


if __name__ == "__main__":
    main()
