#!/usr/bin/env python3
"""Read-only APK compatibility gate. No installation, credentials or publication."""
import argparse
import hashlib
import json
import re
import subprocess
import sys
from dataclasses import dataclass
from pathlib import Path

MAX_CODE = 2_100_000_000
MAX_APK_BYTES = 128 * 1024 * 1024
PACKAGE = re.compile(r"[a-zA-Z][a-zA-Z0-9_]*(\.[a-zA-Z][a-zA-Z0-9_]*)+")
VERSION = re.compile(r"[0-9]+\.[0-9]+\.[0-9]+(?:-[a-zA-Z0-9.]+)?")
SHA256 = re.compile(r"[a-f0-9]{64}")


class GateError(Exception):
    pass


@dataclass(frozen=True)
class Apk:
    package: str
    version_code: int
    version_name: str
    signers: tuple[str, ...]
    debug: bool


def metadata(badging: str, certificates: str) -> Apk:
    fields = [
        re.fullmatch(r"package: name='([^']+)' versionCode='([0-9]{1,10})' versionName='([^']+)'(?: .*|)", line)
        for line in badging.splitlines()
        if line.startswith("package:")
    ]
    if len(fields) != 1 or fields[0] is None:
        raise GateError("Não foi possível identificar o pacote")
    package, code, name = fields[0].groups()
    if not PACKAGE.fullmatch(package) or len(package) > 150:
        raise GateError("O identificador do pacote é inválido")
    signers = tuple(re.findall(
        r"^Signer #[0-9]+ certificate SHA-256 digest: ([a-f0-9]{64})$",
        certificates,
        flags=re.MULTILINE,
    ))
    if not signers:
        raise GateError("Não foi possível conferir o certificado")
    debug = "application-debuggable" in badging.splitlines() or bool(re.search(
        r"^Signer #[0-9]+ certificate DN: .*\bCN=Android Debug(?:,|$)",
        certificates,
        flags=re.MULTILINE,
    ))
    return Apk(package, int(code), name, signers, debug)


def require_pair(current: Apk, candidate: Apk, package: str, signer: str) -> None:
    issues = []
    if not PACKAGE.fullmatch(package) or len(package) > 150 or not SHA256.fullmatch(signer):
        raise GateError("O canal exige um pacote e certificado aprovados")
    if current.package != package or candidate.package != package:
        issues.append("os pacotes não correspondem ao ID estável aprovado")
    if current.debug or candidate.debug:
        issues.append("um dos APKs é depurável ou usa assinatura de teste")
    if current.signers != (signer,) or candidate.signers != (signer,):
        issues.append("os dois APKs não usam o certificado único aprovado")
    if not 0 < current.version_code < candidate.version_code <= MAX_CODE:
        issues.append("o código da versão nova não é estritamente maior")
    if not VERSION.fullmatch(candidate.version_name) or len(candidate.version_name) > 40:
        issues.append("o nome da versão nova não é válido para o canal")
    if issues:
        raise GateError("; ".join(issues))


def tool(args: list[str]) -> str:
    try:
        return subprocess.run(args, check=True, stdout=subprocess.PIPE,
                              stderr=subprocess.PIPE, text=True, timeout=90).stdout
    except (OSError, subprocess.CalledProcessError, subprocess.TimeoutExpired) as exc:
        raise GateError(f"Não foi possível verificar com {Path(args[0]).name}") from exc


def inspect(path: Path, aapt: str, apksigner: str) -> Apk:
    if not path.is_file() or not 0 < path.stat().st_size <= MAX_APK_BYTES:
        raise GateError("O APK está ausente ou fora do limite de tamanho")
    return metadata(tool([aapt, "dump", "badging", str(path)]),
                    tool([apksigner, "verify", "--print-certs", str(path)]))


def manifest(candidate: Apk, path: Path) -> dict:
    # Input is an immutable local build artifact; do not use a path being built.
    size = path.stat().st_size
    if not 0 < size <= MAX_APK_BYTES:
        raise GateError("O APK está fora do limite de tamanho")
    digest = hashlib.sha256()
    used = 0
    with path.open("rb") as apk:
        while chunk := apk.read(64 * 1024):
            used += len(chunk)
            if used > size:
                raise GateError("O tamanho do APK mudou durante a leitura")
            digest.update(chunk)
    if used != size:
        raise GateError("O tamanho do APK mudou durante a leitura")
    return {
        "format": "flexoes-pro-android-update-v1",
        "packageName": candidate.package,
        "versionCode": candidate.version_code,
        "versionName": candidate.version_name,
        "sizeBytes": size,
        "sha256": digest.hexdigest(),
    }


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--current", type=Path, required=True)
    parser.add_argument("--candidate", type=Path, required=True)
    parser.add_argument("--package", required=True)
    parser.add_argument("--signer-sha256", required=True,
                        help="fingerprint público do certificado aprovado (não é uma chave)")
    parser.add_argument("--aapt", default="aapt")
    parser.add_argument("--apksigner", default="apksigner")
    args = parser.parse_args()
    try:
        current = inspect(args.current, args.aapt, args.apksigner)
        candidate = inspect(args.candidate, args.aapt, args.apksigner)
        require_pair(current, candidate, args.package, args.signer_sha256)
        print(json.dumps(manifest(candidate, args.candidate), indent=2))
        return 0
    except (GateError, OSError) as exc:
        message = str(exc) if isinstance(exc, GateError) else "Não foi possível ler o APK"
        print(f"Atualização recusada: {message}", file=sys.stderr)
        return 1


if __name__ == "__main__":
    sys.exit(main())
