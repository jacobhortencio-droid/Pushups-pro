#!/usr/bin/env python3
"""Check vendored Dart/Android package provenance; offline by default."""

import argparse
import hashlib
import json
from pathlib import Path, PurePosixPath
import re
import subprocess
import sys
import tarfile

ROOT = Path(__file__).resolve().parents[1]


def require(condition, message):
    if not condition:
        raise ValueError(message)


def sha256(data):
    return hashlib.sha256(data).hexdigest()


def tree_hash(files):
    digest = hashlib.sha256()
    for path, value in sorted(files.items()):
        digest.update(path.encode("utf-8") + b"\0" + value.encode("ascii") + b"\n")
    return digest.hexdigest()


def tracked_vendor(root):
    output = subprocess.check_output(["git", "ls-files", "-z", "--", "third_party"],
                                     cwd=root)
    folders = {}
    for item in output.decode("utf-8").split("\0"):
        if not item or item == "third_party/provenance.json":
            continue
        _, package, path = item.split("/", 2)
        full = root / item
        require(full.is_file() and full.resolve().is_relative_to(root / "third_party")
                and full.resolve() == full, f"Not a regular vendored file: {item}")
        folders.setdefault(package, {})[path] = sha256(full.read_bytes())
    return folders


def locked_paths(root):
    lock = (root / "pubspec.lock").read_text(encoding="utf-8")
    # Dart emits stable package blocks at two spaces in the checked lockfile.
    headers = list(re.finditer(r"(?m)^  ([a-z][a-z0-9_]*):\s*$", lock))
    result = {}
    for index, header in enumerate(headers):
        end = headers[index + 1].start() if index + 1 < len(headers) else len(lock)
        block = lock[header.end():end]
        if not re.search(r"(?m)^    source: path\s*$", block):
            continue
        path = re.search(r'(?m)^      path: "?([^"\s]+)"?\s*$', block)
        version = re.search(r'(?m)^    version: "?([^"\s]+)"?\s*$', block)
        require(path is not None and version is not None,
                f"Invalid path override for {header[1]}")
        result[header[1]] = (path[1], version[1])
    return result


def archive_files(archive, expected_hash):
    require(sha256(archive.read_bytes()) == expected_hash,
            f"Upstream archive checksum mismatch: {archive.name}")
    files = {}
    with tarfile.open(archive, "r:gz") as source:
        for member in source:
            if member.isdir():
                continue
            path = member.name.removeprefix("./")
            require(member.isfile() and not PurePosixPath(path).is_absolute()
                    and ".." not in PurePosixPath(path).parts and path not in files,
                    f"Unsafe or duplicate archive entry in {archive.name}")
            with source.extractfile(member) as raw:
                files[path] = sha256(raw.read())
    return files


def verify(root, archives=None):
    manifest = json.loads((root / "third_party" / "provenance.json")
                          .read_text(encoding="utf-8"))
    require(manifest["schema"] == 1, "Unknown vendored provenance schema")
    expected = manifest["packages"]
    actual = tracked_vendor(root)
    # The inventory belongs in third_party but is not itself a package.
    locks = locked_paths(root)
    require(actual.keys() == expected.keys() == locks.keys(),
            "Vendored directories, provenance and lockfile overrides differ")
    for package, facts in sorted(expected.items()):
        files = actual[package]
        version = facts["version"]
        require(locks[package] == (f"third_party/{package}", version),
                f"Wrong path or version in lockfile: {package}")
        config = (root / "third_party" / package / "pubspec.yaml").read_text(
            encoding="utf-8")
        require(re.search(rf"(?m)^name: {re.escape(package)}\s*$", config)
                and re.search(rf"(?m)^version: {re.escape(version)}\s*$", config),
                f"Vendored pubspec mismatch: {package}")
        require("LICENSE" in files, f"Missing upstream LICENSE: {package}")
        require(len(files) == facts["tracked_file_count"]
                and tree_hash(files) == facts["tree_sha256"],
                f"Unreviewed vendored file changes: {package}")
        if archives is not None:
            upstream = archive_files(archives / (package + ".tar.gz"),
                                     facts["archive_sha256"])
            changed = {p for p in upstream.keys() & files.keys()
                       if upstream[p] != files[p]}
            require(changed == set(facts["modified"])
                    and files.keys() - upstream.keys() == set(facts["added"])
                    and upstream.keys() - files.keys() == set(facts["omitted"]),
                    f"Unreviewed upstream diff: {package}")
            require(upstream.get("LICENSE") == files["LICENSE"],
                    f"Upstream LICENSE changed: {package}")
        print(f"OK {package} {version} ({len(files)} files)")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--archives", type=Path,
                        help="Directory with original <package>.tar.gz files")
    args = parser.parse_args()
    try:
        verify(ROOT, args.archives)
    except (OSError, ValueError, KeyError, subprocess.CalledProcessError,
            tarfile.TarError) as error:
        print(f"Vendored verification failed: {error}", file=sys.stderr)
        return 1
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
