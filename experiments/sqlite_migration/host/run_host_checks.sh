#!/usr/bin/env bash
# Development only. Compile Android bridge classes, then run their SQL on the host.
set -euo pipefail
: "${ANDROID_JAR:?path to official Android 35 android.jar}"
: "${ANDROID_LAMBDA_STUBS:?path to build-tools core-lambda-stubs.jar}"
: "${FLUTTER_EMBEDDING_JAR:?path to the pinned Flutter Android embedding}"
: "${ECJ_JAR:?path to org.eclipse.jdt:ecj 3.40.0}"
: "${SQLITE_JDBC_JAR:?path to org.xerial:sqlite-jdbc 3.50.3.0}"
: "${SLF4J_API_JAR:?path to org.slf4j:slf4j-api 2.0.17}"
host="$(cd "$(dirname "$0")" && pwd)"
project="$(cd "$host/../../.." && pwd)"
native="$project/android/app/src/main/java/com/example/flexoes_pro"
work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT
mkdir "$work/app" "$work/host" "$work/data"
java -jar "$ECJ_JAR" -source 8 -target 8 -proc:none \
    -bootclasspath "$ANDROID_JAR:$ANDROID_LAMBDA_STUBS" \
    -cp "$FLUTTER_EMBEDDING_JAR" -d "$work/app" \
    "$native/TrainingShadowBridge.java" "$native/TrainingShadowPayload.java" \
    "$native/TrainingShadowHistory.java"
mapfile -t host_java < <(find "$host" -name '*.java' | sort)
java -jar "$ECJ_JAR" -17 -proc:none \
    -cp "$work/app:$SQLITE_JDBC_JAR" -d "$work/host" "${host_java[@]}" \
    "$project/android/app/src/androidTest/java/com/example/flexoes_pro/RecoveryReservationChecks.java"
java -cp "$work/host:$work/app:$FLUTTER_EMBEDDING_JAR:$ANDROID_JAR:$SQLITE_JDBC_JAR:$SLF4J_API_JAR" \
    com.example.flexoes_pro.ShadowHostChecks "$work/data"
