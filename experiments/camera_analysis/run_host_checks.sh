#!/usr/bin/env bash
# Pure Java numerical checks; no Android build or image input.
set -euo pipefail
experiment="$(cd "$(dirname "$0")" && pwd)"
project="$(cd "$experiment/../.." && pwd)"
src="$project/third_party/camera_android/android/src/main/java/io/flutter/plugins/camera/media"
classes="$(mktemp -d)"
trap 'rm -rf "$classes"' EXIT
if [[ -n "${ECJ_JAR:-}" ]]; then
  java -jar "$ECJ_JAR" -source 8 -target 8 -proc:none -d "$classes" \
    "$src/AnalysisNv21.java" "$experiment/AnalysisNv21HostChecks.java"
else
  javac -d "$classes" "$src/AnalysisNv21.java" "$experiment/AnalysisNv21HostChecks.java"
fi
java -cp "$classes" io.flutter.plugins.camera.media.AnalysisNv21HostChecks
