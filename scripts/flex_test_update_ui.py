"""Drive the real Android installer on the isolated GitHub emulator only."""
import os
from pathlib import Path
import re
import subprocess
import sys
import time
from xml.etree import ElementTree

INSTALLERS = {"com.google.android.packageinstaller", "com.android.packageinstaller"}


def run(serial, *tokens):
    return subprocess.check_output(
        ["adb", "-s", serial, *tokens], text=True, timeout=45,
    ).strip()


def match_button(root, labels, packages):
    exact = {label.casefold() for label in labels if isinstance(label, str)}
    patterns = [label for label in labels if isinstance(label, re.Pattern)]
    def accepts(line):
        text = line.strip()
        return text.casefold() in exact or any(pattern.fullmatch(text) for pattern in patterns)
    matches = set()
    for node in root.iter("node"):
        if node.get("package") not in packages or node.get("enabled") != "true":
            continue
        texts = [node.get("text", ""), node.get("content-desc", "")]
        if not any(accepts(value) for field in texts for value in field.splitlines()):
            continue
        match = re.fullmatch(r"\[(\d+),(\d+)\]\[(\d+),(\d+)\]", node.get("bounds", ""))
        if match:
            x1, y1, x2, y2 = map(int, match.groups())
            if x2 > x1 and y2 > y1:
                matches.add(((x1 + x2) // 2, (y1 + y2) // 2))
    if len(matches) > 1:
        raise RuntimeError("Ambiguous UI match")
    return next(iter(matches), None)


class Emulator:
    def __init__(self, serial, package):
        if not re.fullmatch(r"emulator-[0-9]{4,5}", serial):
            raise ValueError("Disposable emulator required")
        if not re.fullmatch(r"ao\.flexoes\.preview\.r\d+a\d+\.upgradelab", package):
            raise ValueError("Laboratory package required")
        if run(serial, "shell", "getprop", "ro.kernel.qemu") != "1":
            raise ValueError("Refusing a non-emulator")
        self.serial, self.package = serial, package
        self.remote = "/data/local/tmp/flex-updater-test.xml"
        self.root = None

    def adb(self, *tokens):
        return run(self.serial, *tokens)

    def require_connected(self):
        try:
            state = self.adb("get-state")
        except (subprocess.CalledProcessError, subprocess.TimeoutExpired) as exc:
            raise RuntimeError("Lost ADB transport to the test emulator") from exc
        if state != "device":
            raise RuntimeError(f"Unexpected emulator transport state: {state!r}")

    def find(self, labels, packages=None, *, scroll=False, attempts=9):
        for i in range(attempts):
            try:
                self.adb("shell", "rm", "-f", self.remote)
                self.adb("shell", "uiautomator", "dump", self.remote)
                self.root = ElementTree.fromstring(self.adb("exec-out", "cat", self.remote))
                point = match_button(self.root, labels, packages or {self.package})
                if point:
                    return point
            except (ElementTree.ParseError, subprocess.CalledProcessError, subprocess.TimeoutExpired):
                self.require_connected()
            if scroll and i < attempts - 1:
                size = re.findall(r"(\d+)x(\d+)", self.adb("shell", "wm", "size"))
                w, h = map(int, size[-1])
                self.adb("shell", "input", "swipe", str(w // 2), str(4 * h // 5),
                         str(w // 2), str(h // 3), "420")
            time.sleep(1)
        seen = sorted({node.get("package") for node in self.root.iter("node") if node.get("package")}) if self.root is not None else []
        raise RuntimeError(f"Expected UI missing: {labels!r}; visible packages: {seen!r}")

    def press(self, labels, packages=None, **options):
        x, y = self.find(labels, packages, **options)
        self.adb("shell", "input", "tap", str(x), str(y))


    def cold_start(self):
        # Only the isolated lab process is stopped. Never clear app data.
        self.adb("shell", "am", "force-stop", self.package)
        self.adb("shell", "am", "start", "-W", "-n",
                 f"{self.package}/com.example.flexoes_pro.MainActivity")
        self.find(("Hoje",))

    def history_entry(self, reps):
        self.find((re.compile(r".*· " + str(reps) + r" reps · 1 série"),),
                  scroll=True, attempts=20)

    def assert_daily_totals(self, reps, sessions):
        self.press(("Ver detalhe diário",), scroll=True, attempts=12)
        self.find(("Detalhe diário",))
        rep_label = "repetição" if reps == 1 else "repetições"
        session_label = "sessão" if sessions == 1 else "sessões"
        self.find((f"{reps} {rep_label} · {sessions} {session_label}",))
        self.adb("shell", "input", "keyevent", "KEYCODE_BACK")
        self.find(("Ver detalhe diário",))

    def assert_xp(self):
        self.find(("10 / 250 XP para o próximo nível",), scroll=True, attempts=12)

    def draft(self, reps):
        self.press(("Treino",))
        self.find(("Treino por terminar",))
        self.find((re.compile(r".*· " + str(reps) + r" flexões"),))

    def seed_training(self):
        print("Retention: recording the first manual workout on A.", flush=True)
        self.press(("Treino",))
        self.press(("+1 flexão",), scroll=True)
        self.press(("Finalizar",), scroll=True)
        # Wait for the asynchronous workout save to land before the next workout.
        self.press(("Progresso",))
        self.assert_daily_totals(1, 1)
        self.history_entry(1)
        self.press(("Hoje",))
        self.assert_xp()
        print("Retention: A has exactly one workout and 10 XP; creating the draft.", flush=True)
        self.press(("Treino",))
        self.press(("+1 flexão",), scroll=True)
        self.press(("+1 flexão",), scroll=True)
        time.sleep(1)
        self.cold_start()
        self.draft(2)
        self.press(("Hoje",))
        print("Synthetic history and two-repetition draft confirmed before Android replacement.")

    def verify_retention(self):
        print("Retention: checking stored values on B before saving anything.", flush=True)
        self.assert_xp()
        self.press(("Progresso",))
        self.assert_daily_totals(1, 1)
        self.history_entry(1)
        self.draft(2)
        print("Android replacement preserved one workout, the prior 10 XP and the two-repetition draft.", flush=True)
        self.press(("Retomar treino",))
        self.press(("Finalizar",), scroll=True)
        self.press(("Progresso",))
        self.history_entry(2)
        self.cold_start()
        # In the same day there must be no extra XP, even after finishing
        # a second workout and reopening the updated app.
        self.assert_xp()
        self.press(("Progresso",))
        self.assert_daily_totals(3, 2)
        self.history_entry(2)
        self.history_entry(1)
        print("The retained draft was recorded once: exactly two workouts, three reps and 10 XP survive a cold start.", flush=True)


def main():
    serial, package, stage, fixture_directory = sys.argv[1:]
    if os.environ.get("GITHUB_ACTIONS") != "true":
        raise RuntimeError("This test drives only the disposable CI emulator")
    print(f"Starting laboratory UI stage: {stage}", flush=True)
    device = Emulator(serial, package)
    device.require_connected()
    if stage == "seed-training":
        device.seed_training()
    elif stage == "verify-training":
        device.verify_retention()
    elif stage == "prepare":
        device.press(("Mais opções",))
        device.press(("Ajustes",))
        # First open creates the app-specific directory without touching data.
        device.press(("Verificar atualização",), scroll=True)
        device.find(("Ainda não há versão publicada no canal.",))
        folder = f"/sdcard/Android/data/{package}/files/update-fixture"
        device.adb("shell", "mkdir", "-p", folder)
        device.adb("push", str(Path(fixture_directory) / "B.apk"), folder + "/Flexoes-Pro-Android.apk")
        device.adb("push", str(Path(fixture_directory) / "flexoes-update.json"), folder + "/flexoes-update.json")
        device.press(("Verificar atualização",))
        device.press(("Descarregar atualização",))
        device.press(("Instalar",), scroll=True)
        device.find(("Abrir definições do Android",))
        print("Origin-denied UI verified; granting the source to the lab app only.")
        device.adb("shell", "appops", "set", package, "REQUEST_INSTALL_PACKAGES", "allow")
    elif stage in ("cancel", "confirm"):
        device.press(("Instalar",), scroll=True)
        # A button from the app, a settings screen or a security warning must
        # not be mistaken for the actual Android package installer.
        device.find(("Cancel", "Cancelar"), INSTALLERS)
        if stage == "cancel":
            device.press(("Cancel", "Cancelar"), INSTALLERS)
            device.find(("Instalar",))
        else:
            device.press(("Update", "Install", "Atualizar", "Instalar"), INSTALLERS)
    else:
        raise ValueError("Unknown UI test stage")


if __name__ == "__main__":
    main()
