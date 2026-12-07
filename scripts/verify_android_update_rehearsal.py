#!/usr/bin/env python3
"""Verify which APK is installed during an isolated Android A/B rehearsal.

Read-only on the emulator. No install, uninstall, app-data access or release.
"""
import argparse
import json
import re
import tempfile
from pathlib import Path

from verify_android_update_pair import GateError, inspect, manifest, require_pair, tool

SERIAL = re.compile(r"emulator-[0-9]{4,5}")
APK_PATH = re.compile(r"/data/app/[a-zA-Z0-9_+~.=/\-]+/base\.apk")
PHASES = ("baseline", "cancelled", "confirmed")


def verify_installed(args, run=tool, apk_info=inspect, digest=manifest):
    if not SERIAL.fullmatch(args.serial) or not args.package.endswith(".upgradelab"):
        raise GateError("Usa o serial de um emulador e um pacote isolado .upgradelab")
    baseline = apk_info(args.current, args.aapt, args.apksigner)
    candidate = apk_info(args.candidate, args.aapt, args.apksigner)
    require_pair(baseline, candidate, args.package, args.signer_sha256)
    if args.phase not in PHASES:
        raise GateError("Fase de ensaio inválida")
    expected, source = (
        (candidate, args.candidate) if args.phase == "confirmed"
        else (baseline, args.current)
    )
    adb = [args.adb, "-s", args.serial]
    if run(adb + ["shell", "getprop", "ro.kernel.qemu"]).strip() != "1":
        raise GateError("O destino não confirmou ser um emulador")
    sdk = run(adb + ["shell", "getprop", "ro.build.version.sdk"]).strip()
    if not re.fullmatch(r"[1-9][0-9]{1,2}", sdk):
        raise GateError("Não foi possível determinar a versão Android")
    paths = run(adb + ["shell", "pm", "path", "--user", "0", args.package]).splitlines()
    # This harness checks complete sideload APKs, not Play split APKs.
    if len(paths) != 1 or not paths[0].startswith("package:"):
        raise GateError("Esperava exatamente um APK base para o pacote de laboratório")
    remote = paths[0].removeprefix("package:")
    if not APK_PATH.fullmatch(remote) or any(part in (".", "..") for part in remote.split("/")):
        raise GateError("O Android devolveu um caminho fora do formato esperado")
    with tempfile.TemporaryDirectory(prefix="flex-apk-rehearsal-") as directory:
        fetched = Path(directory) / "installed.apk"
        run(adb + ["pull", remote, str(fetched)])
        actual = apk_info(fetched, args.aapt, args.apksigner)
        if actual != expected:
            raise GateError("O pacote, a versão ou a assinatura instalada não correspondem à fase")
        installed_digest = digest(actual, fetched)
        if installed_digest != digest(expected, source):
            raise GateError("Os bytes do APK instalado não correspondem aos do ficheiro esperado")
    return {
        "phase": args.phase,
        "androidApi": int(sdk),
        "packageName": actual.package,
        "versionCode": actual.version_code,
        "apkSha256": installed_digest["sha256"],
        "trainingDataVerified": False,
    }


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--phase", choices=PHASES, required=True)
    parser.add_argument("--serial", required=True)
    parser.add_argument("--package", required=True)
    parser.add_argument("--signer-sha256", required=True)
    parser.add_argument("--current", type=Path, required=True)
    parser.add_argument("--candidate", type=Path, required=True)
    for name in ("adb", "aapt", "apksigner"):
        parser.add_argument(f"--{name}", default=name)
    try:
        print(json.dumps(verify_installed(parser.parse_args()), indent=2))
        return 0
    except (GateError, OSError) as exc:
        parser.exit(1, f"Ensaio não confirmado: {exc if isinstance(exc, GateError) else 'erro de ficheiro'}\n")


if __name__ == "__main__":
    raise SystemExit(main())
