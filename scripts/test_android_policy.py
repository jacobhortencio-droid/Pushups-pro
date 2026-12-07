"""Static regression checks; package/OEM behavior requires Android validation."""
import re
import subprocess
from pathlib import Path
from unittest import TestCase, main
from xml.etree import ElementTree


ROOT = Path(__file__).resolve().parents[1]
SOURCE = ROOT / "android/app/src/main"
ANDROID = "{http://schemas.android.com/apk/res/android}"
TOOLS = "{http://schemas.android.com/tools}"
DOMAINS = frozenset(
    ("root", "file", "database", "sharedpref", "external", "device_root",
     "device_file", "device_database", "device_sharedpref")
)


def read_xml(relative_path):
    return ElementTree.parse(SOURCE / relative_path).getroot()


class AndroidPolicyTest(TestCase):
    def setUp(self):
        self.manifest = read_xml("AndroidManifest.xml")
        self.application = self.manifest.find("application")
        self.assertIsNotNone(self.application)

    def linked_resource(self, attr, root_tag):
        reference = self.application.attrib[ANDROID + attr]
        folder, filename = reference.split("/")
        self.assertEqual(folder, "@xml")
        xml = read_xml(f"res/xml/{filename}.xml")
        self.assertEqual(xml.tag, root_tag)
        return xml

    def assert_all_storage_excluded(self, rules):
        self.assertCountEqual(
            [(rule.tag, rule.attrib.get("domain"), rule.attrib.get("path")) for rule in rules],
            [("exclude", domain, "./") for domain in DOMAINS],
        )

    def test_private_files_opt_out_of_backups_and_device_transfer(self):
        self.assertEqual(self.application.get(ANDROID + "allowBackup"), "false")
        self.assert_all_storage_excluded(
            self.linked_resource("fullBackupContent", "full-backup-content")
        )
        extraction = self.linked_resource("dataExtractionRules", "data-extraction-rules")
        self.assertCountEqual([section.tag for section in extraction], ("cloud-backup", "device-transfer"))
        for section in extraction:
            with self.subTest(section=section.tag):
                self.assert_all_storage_excluded(section)

    def test_cleartext_disabled_with_no_loopback_exception(self):
        self.assertEqual(self.application.get(ANDROID + "usesCleartextTraffic"), "false")
        security = self.linked_resource("networkSecurityConfig", "network-security-config")
        self.assertEqual(security.find("base-config").get("cleartextTrafficPermitted"), "false")
        exceptions = security.findall(".//domain-config[@cleartextTrafficPermitted='true']")
        self.assertEqual(exceptions, [])
        self.assertEqual(security.findall(".//domain"), [])
        self.assertIsNone(security.find("debug-overrides"))

    def test_source_keeps_only_camera_network_and_removed_audio(self):
        self.assertCountEqual(
            [(p.get(ANDROID + "name"), p.get(TOOLS + "node")) for p in self.manifest.findall("uses-permission")],
            [
                ("android.permission.INTERNET", None),
                ("android.permission.CAMERA", None),
                ("android.permission.RECORD_AUDIO", "remove"),
            ],
        )
        self.assertCountEqual(
            [(c.tag, c.get(ANDROID + "name")) for c in self.application if c.get(ANDROID + "exported") == "true"],
            [("activity", ".MainActivity")],
        )


    def test_voice_only_queries_the_system_tts_intent(self):
        self.assertCountEqual(
            [action.get(ANDROID + "name")
             for action in self.manifest.findall("queries/intent/action")],
            ["android.intent.action.PROCESS_TEXT", "android.intent.action.TTS_SERVICE"],
        )
        self.assertEqual(self.manifest.findall("queries/package"), [])
        self.assertEqual(self.manifest.findall("queries/provider"), [])


    def test_apk_workflow_ref_guard_runs_before_checkout(self):
        workflow = (ROOT / ".github/workflows/android-apk.yml").read_text(encoding="utf-8")
        guard = re.search(
            r"(?m)^    steps:\n(?:      # .*\n)*"
            r"      - name: Refuse packaging outside the APK branches\n"
            r"        shell: bash\n        run: \|\n((?:          [^\n]*\n)+)"
            r"\n      - name: Checkout\n",
            workflow,
        )
        self.assertIsNotNone(guard)
        script = "\n".join(line[10:] for line in guard.group(1).splitlines())
        expected = [
            ("refs/heads/main", True),
            ("refs/heads/jacob/flexoes-pro-estabilizacao", True),
            ("refs/heads/jacob/flexoes-pro-plano-integral", False),
            ("refs/heads/jacob/qualquer-outra", False),
            ("refs/tags/main", False),
            ("refs/heads/Main", False),
            ("refs/pull/1/merge", False),
            (None, False),
        ]
        for ref, allowed in expected:
            with self.subTest(ref=ref):
                env = {"GITHUB_REF": ref} if ref is not None else {}
                result = subprocess.run(
                    ["bash", "--noprofile", "--norc", "-c", script],
                    env=env, text=True, capture_output=True, check=False,
                )
                self.assertEqual(result.returncode, 0 if allowed else 1)
                self.assertEqual("APK build disabled" in result.stdout, not allowed)

    def test_update_installer_is_explicit_release_only_and_private(self):
        app = ROOT / "android/app"
        build = (app / "build.gradle.kts").read_text(encoding="utf-8")
        self.assertIn('providers.gradleProperty("flexReleaseInstaller").orNull == "true"', build)
        self.assertRegex(
            build, r'if \(flexReleaseInstaller\) \{\s*sourceSets.getByName\("release"\) \{'
            r'\s*manifest.srcFile\("src/sideload/AndroidManifest.xml"\)',
        )
        sideload = app / "src/sideload"
        manifest = ElementTree.parse(sideload / "AndroidManifest.xml").getroot()
        self.assertEqual(
            [p.get(ANDROID + "name") for p in manifest.findall("uses-permission")],
            ["android.permission.REQUEST_INSTALL_PACKAGES"],
        )
        self.assertCountEqual([el.tag for el in manifest.findall("application/*")], ["provider", "meta-data"])
        provider = manifest.find("application/provider")
        self.assertEqual(provider.get(ANDROID + "authorities"), "${applicationId}.update_files")
        self.assertEqual(provider.get(ANDROID + "exported"), "false")
        self.assertEqual(provider.get(ANDROID + "grantUriPermissions"), "true")
        self.assertEqual(provider.find("meta-data").get(ANDROID + "resource"), "@xml/flex_update_paths")
        paths = ElementTree.parse(sideload / "res/xml/flex_update_paths.xml").getroot()
        self.assertEqual(
            [(path.tag, path.get("path")) for path in paths],
            [("cache-path", "flex-android-updates/")],
        )
        for standard in ["main", "debug", "profile"]:
            variant = app / "src" / standard / "AndroidManifest.xml"
            if variant.exists():
                self.assertNotIn("REQUEST_INSTALL_PACKAGES", variant.read_text())
                self.assertNotIn("update_files", variant.read_text())

    def test_local_fixtures_require_lab_opt_in_and_separate_package(self):
        app = ROOT / "android/app"
        build = (app / "build.gradle.kts").read_text()
        self.assertIn('providers.gradleProperty("flexUpdateLab").orNull == "true"', build)
        self.assertIn('require(!flexUpdateLab || flexReleaseInstaller)', build)
        self.assertIn('it.packageName.endsWith(".upgradelab") == flexUpdateLab', build)
        manifest = ElementTree.parse(app / "src/sideload/AndroidManifest.xml").getroot()
        flag = manifest.find("application/meta-data")
        self.assertEqual(flag.get(ANDROID + "name"), "com.flexoespro.UPDATE_LAB")
        self.assertEqual(flag.get(ANDROID + "value"), "${flexUpdateLab}")
        native = (SOURCE / "kotlin/com/example/flexoes_pro/UpdateInstallerBridge.kt").read_text()
        self.assertIn('!activity.packageName.endsWith(".upgradelab")', native)
        self.assertIn('.metaData?.getBoolean("com.flexoespro.UPDATE_LAB", false) != true', native)
        self.assertIn('val folder = File(external, "update-fixture")', native)
        self.assertNotIn("com.flexoespro.UPDATE_LAB", (SOURCE / "AndroidManifest.xml").read_text())

    def test_distribution_has_no_debug_signing_fallback(self):
        build = (ROOT / "android/app/build.gradle.kts").read_text(encoding="utf-8")
        self.assertIn("val flexReleaseIdentity = if (flexReleaseInstaller)", build)
        self.assertIn("checkedReleaseIdentity(", build)
        self.assertIn("require(!flexRecoveryLab)", build)
        self.assertIn('if (flexReleaseIdentity != null) "flexDistribution" else "debug"', build)
        self.assertIn('if (variant.buildType != "release") variant.enable = false', build)
        self.assertIn('require(!debugName && fingerprint == signer)', build)
        self.assertIn('providers.gradleProperty("dart-defines").orNull', build)
        self.assertNotIn('FLEXOES_RELEASE_STORE_PASSWORD', (ROOT / "lib/services/android_update_check.dart").read_text())

    def test_recovery_runner_is_opt_in_and_targets_only_isolated_debug(self):
        app = ROOT / "android/app"
        gradle = (app / "build.gradle.kts").read_text(encoding="utf-8")
        self.assertIn('providers.gradleProperty("flexRecoveryLab").orNull == "true"', gradle)
        self.assertRegex(gradle, r'buildTypes\s*\{\s*if \(flexRecoveryLab\)\s*\{'
                         r'\s*getByName\("debug"\)\s*\{'
                         r'\s*applicationIdSuffix = "\.recoverylab"')
        name = "RecoveryLabInstrumentation.java"
        runner = (app / "src/androidTest/java/com/example/flexoes_pro" /
                  name).read_text(encoding="utf-8")
        self.assertIn('"com.example.flexoes_pro.recoverylab"', runner)
        self.assertRegex(runner, r'FLAG_DEBUGGABLE\) != 0,\s*"wrong_installation"\);'
                         r'\s*runChecks\(target\);')
        self.assertIn('before.isEmpty()', runner)
        self.assertIn('expected.equals(before)', runner)
        self.assertNotRegex(runner, r'\.clear\s*\(')
        self.assertNotIn(name, [p.name for p in SOURCE.rglob("*.java")])

    def test_sqlite_shadow_is_private_debug_only_and_never_runs_at_startup(self):
        activity = (SOURCE / "kotlin/com/example/flexoes_pro/MainActivity.kt").read_text(encoding="utf-8")
        bridge = (SOURCE / "java/com/example/flexoes_pro/TrainingShadowBridge.java").read_text(encoding="utf-8")
        self.assertEqual(activity.count("TrainingShadowBridge(this,"), 1)
        self.assertRegex(
            activity,
            r"if\s*\(\(applicationInfo\.flags and ApplicationInfo\.FLAG_DEBUGGABLE\) != 0\)"
            r"\s*\{\s*trainingShadow = TrainingShadowBridge\(this,",
        )
        self.assertIn("getNoBackupFilesDir()", bridge)
        self.assertIn('boolean history = "verifyHistory".equals(call.method);', bridge)
        self.assertIn('if (!history && !"stage".equals(call.method))', bridge)
        calls = [
            path.relative_to(ROOT / "lib").as_posix()
            for path in (ROOT / "lib").rglob("*.dart")
            if re.search(r"\b(?:stageCurrent|verifyCurrentHistory)\s*\(", path.read_text(encoding="utf-8"))
        ]
        self.assertEqual(calls, ["services/sqlite_migration_shadow.dart"])


if __name__ == "__main__":
    main()
