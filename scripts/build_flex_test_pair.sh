#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")/.."

[[ "${GITHUB_ACTIONS:-}" == true && "${GITHUB_REF:-}" == refs/heads/jacob/flexoes-pro-plano-integral ]]
[[ "${GITHUB_RUN_ID:-}" =~ ^[0-9]+$ && "${GITHUB_RUN_ATTEMPT:-}" =~ ^[0-9]+$ ]]
pkg="ao.flexoes.preview.r${GITHUB_RUN_ID}a${GITHUB_RUN_ATTEMPT}.upgradelab"
sdk="${ANDROID_SDK_ROOT:-${ANDROID_HOME:?}}"
# The certificate reader deliberately accepts the pinned Build Tools output.
# Newer SDK images may list certificates by signature scheme instead.
toolsdir="$sdk/build-tools/35.0.0"
buildtools="$toolsdir/apksigner"
test -x "$buildtools" && test -x "$toolsdir/aapt"
arm="${RUNNER_TEMP:?}/flex-test-arm64"
emu="$RUNNER_TEMP/flex-test-x86"
if [[ "${1:-}" == smoke ]]; then
    serial=$(adb devices | awk '$1 ~ /^emulator-[0-9]+$/ && $2 == "device" {print $1}')
    [[ "$serial" =~ ^emulator-[0-9]+$ ]]
    signer=$(cat "$emu/signer.txt")
    observe() {
        python3 scripts/verify_android_update_rehearsal.py \
            --serial "$serial" --phase "$1" --package "$pkg" \
            --signer-sha256 "$signer" --current "$emu/A.apk" --candidate "$emu/B.apk" \
            --aapt "$toolsdir/aapt" --apksigner "$buildtools"
    }
    launch() {
        adb -s "$serial" shell am start -W -n "$pkg/com.example.flexoes_pro.MainActivity"
        for i in {1..10}; do
            sleep 2
            adb -s "$serial" shell uiautomator dump /data/local/tmp/flex-lab-ui.xml >/dev/null || continue
            if adb -s "$serial" shell cat /data/local/tmp/flex-lab-ui.xml | grep -F 'Hoje' >/dev/null; then
                adb -s "$serial" shell pidof "$pkg"
                return 0
            fi
        done
        adb -s "$serial" logcat -d -b crash -t 80
        return 1
    }
    adb -s "$serial" install "$emu/A.apk"
    observe baseline
    launch
    python3 scripts/flex_test_update_ui.py "$serial" "$pkg" seed-training "$emu"
    python3 scripts/flex_test_update_ui.py "$serial" "$pkg" prepare "$emu"
    python3 scripts/flex_test_update_ui.py "$serial" "$pkg" cancel "$emu"
    observe cancelled
    python3 scripts/flex_test_update_ui.py "$serial" "$pkg" confirm "$emu"
    for i in {1..10}; do
        if observe confirmed; then
            # The platform keeps the success dialog in front after installation.
            # Dismiss only that known system activity before reopening the app.
            for wait in {1..6}; do
                focus=$(adb -s "$serial" shell dumpsys activity activities | grep -E 'topResumedActivity|mResumedActivity' || true)
                if grep -Eq 'com\.(google\.)?android\.packageinstaller/[^ ]*InstallSuccess' <<<"$focus"; then
                    adb -s "$serial" shell input keyevent KEYCODE_BACK
                    break
                fi
                if grep -Fq "$pkg/com.example.flexoes_pro.MainActivity" <<<"$focus"; then
                    break
                fi
                sleep 1
            done
            launch
            echo "Android installer cancellation preserved A; in-app installer confirmation installed B."
            python3 scripts/flex_test_update_ui.py "$serial" "$pkg" verify-training "$emu"
            exit 0
        fi
        sleep 2
    done
    echo "Installer did not install the verified candidate." >&2
    exit 1
fi

keydir=$(mktemp -d "$RUNNER_TEMP/flex-signing.XXXXXX")
trap 'rm -f -- "$keydir/fixture.p12"; rmdir -- "$keydir"' EXIT
export FLEXOES_RELEASE_PACKAGE="$pkg"
export FLEXOES_RELEASE_KEYSTORE="$keydir/fixture.p12"
export FLEXOES_RELEASE_KEY_ALIAS=flexlab
export FLEXOES_RELEASE_STORE_PASSWORD
FLEXOES_RELEASE_STORE_PASSWORD=$(python3 -c 'import secrets; print(secrets.token_hex(24))')
export FLEXOES_RELEASE_KEY_PASSWORD="$FLEXOES_RELEASE_STORE_PASSWORD"
keytool -genkeypair -storetype PKCS12 -keyalg RSA -keysize 2048 -validity 3650 -noprompt \
    -alias "$FLEXOES_RELEASE_KEY_ALIAS" -keystore "$FLEXOES_RELEASE_KEYSTORE" \
    -storepass:env FLEXOES_RELEASE_STORE_PASSWORD -dname 'CN=Flexoes Pro isolated test'
export FLEXOES_RELEASE_SIGNER_SHA256
FLEXOES_RELEASE_SIGNER_SHA256=$(
    keytool -exportcert -alias "$FLEXOES_RELEASE_KEY_ALIAS" -keystore "$FLEXOES_RELEASE_KEYSTORE" \
        -storepass:env FLEXOES_RELEASE_STORE_PASSWORD | sha256sum | cut -d' ' -f1
)
export ORG_GRADLE_PROJECT_flexReleaseInstaller=true ORG_GRADLE_PROJECT_flexUpdateLab=true

# Only this CI checkout changes the launcher label; it cannot be mistaken for
# the installed beta. No source commit or release is made by the workflow.
python3 - <<'PY'
from pathlib import Path
p = Path('android/app/src/main/AndroidManifest.xml')
source = p.read_text()
label = 'android:label="flexoes_pro"'
assert source.count(label) == 1
p.write_text(source.replace(label, 'android:label="Flexões Pro Teste"'))
PY
mkdir -p "$arm" "$emu"

for label in A B; do
    number=16
    [[ "$label" == A ]] || number=17
    flutter build apk --release --target-platform android-arm64,android-x64 --split-per-abi \
        --build-name "1.12.0-lab$label" --build-number "$number" \
        --dart-define=FLEXOES_ENABLE_RELEASE_CHECK=true \
        --dart-define=FLEXOES_ENABLE_RELEASE_INSTALL=true \
        --dart-define="FLEXOES_RELEASE_PACKAGE=$pkg" \
        --dart-define="FLEXOES_RELEASE_SIGNER_SHA256=$FLEXOES_RELEASE_SIGNER_SHA256"
    cp build/app/outputs/flutter-apk/app-arm64-v8a-release.apk "$arm/Flexoes-Pro-Teste-$label.apk"
    cp build/app/outputs/flutter-apk/app-x86_64-release.apk "$emu/$label.apk"
done

for arch in arm64-v8a x86_64; do
    if [[ "$arch" == arm64-v8a ]]; then
        folder="$arm"; first="Flexoes-Pro-Teste-A.apk"; second="Flexoes-Pro-Teste-B.apk"
    else
        folder="$emu"; first="A.apk"; second="B.apk"
    fi
    for name in "$first" "$second"; do
        dump=$("$toolsdir/aapt" dump badging "$folder/$name")
        grep -Fx "native-code: '$arch' " <<<"$dump" || grep -Fx "native-code: '$arch'" <<<"$dump"
        flags=$("$toolsdir/aapt" dump permissions "$folder/$name")
        grep -F 'android.permission.REQUEST_INSTALL_PACKAGES' <<<"$flags"
        if grep -Eq 'android[.]permission[.](RECORD_AUDIO|READ_EXTERNAL_STORAGE|WRITE_EXTERNAL_STORAGE|MANAGE_EXTERNAL_STORAGE|READ_MEDIA_)' <<<"$flags"; then
            echo "Unexpected storage or audio permission" >&2
            exit 1
        fi
    done
    python3 scripts/verify_android_update_pair.py --package "$pkg" \
        --signer-sha256 "$FLEXOES_RELEASE_SIGNER_SHA256" --current "$folder/$first" \
        --candidate "$folder/$second" --aapt "$toolsdir/aapt" --apksigner "$buildtools" > "$folder/flexoes-update.json"
done
printf '%s\n' "$FLEXOES_RELEASE_SIGNER_SHA256" > "$emu/signer.txt"
cp "$arm/Flexoes-Pro-Teste-B.apk" "$arm/Flexoes-Pro-Android.apk"
rm "$arm/Flexoes-Pro-Teste-B.apk"
(cd "$arm"; sha256sum ./*.apk flexoes-update.json > SHA256SUMS.txt)
