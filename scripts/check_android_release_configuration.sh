#!/usr/bin/env bash
# Host preflight only: resolve the Gradle project and merge manifests.
# No APK, publication, Android device or credentials are required.
set -euo pipefail

gradle=${1:?absolute path to Gradle 9.5.0}
[[ $gradle == /* && -x $gradle ]]
cd "$(dirname "${BASH_SOURCE[0]}")/.."

# Refuse inherited signing inputs and use an isolated, temporary key.
for var in FLEXOES_RELEASE_PACKAGE FLEXOES_RELEASE_KEYSTORE FLEXOES_RELEASE_SIGNER_SHA256 \
    FLEXOES_RELEASE_KEY_ALIAS FLEXOES_RELEASE_STORE_PASSWORD FLEXOES_RELEASE_KEY_PASSWORD \
    ORG_GRADLE_PROJECT_flexReleaseInstaller ORG_GRADLE_PROJECT_flexUpdateLab \
    ORG_GRADLE_PROJECT_flexRecoveryLab; do
    unset "$var"
done
keydir=$(mktemp -d)
trap 'rm -f -- "$keydir/lab.p12"; rmdir -- "$keydir"' EXIT

export FLEXOES_RELEASE_STORE_PASSWORD
FLEXOES_RELEASE_STORE_PASSWORD=$(python3 -c 'import secrets; print(secrets.token_hex(24))')
export FLEXOES_RELEASE_KEY_PASSWORD="$FLEXOES_RELEASE_STORE_PASSWORD"
export FLEXOES_RELEASE_KEY_ALIAS=flexpreflight
export FLEXOES_RELEASE_KEYSTORE="$keydir/lab.p12"
keytool -genkeypair -storetype PKCS12 -keyalg RSA -keysize 2048 -validity 2 -noprompt \
    -alias "$FLEXOES_RELEASE_KEY_ALIAS" -keystore "$FLEXOES_RELEASE_KEYSTORE" \
    -storepass:env FLEXOES_RELEASE_STORE_PASSWORD -dname 'CN=Flexoes Pro ephemeral preflight'
export FLEXOES_RELEASE_SIGNER_SHA256
FLEXOES_RELEASE_SIGNER_SHA256=$(
   keytool -exportcert -alias "$FLEXOES_RELEASE_KEY_ALIAS" -keystore "$FLEXOES_RELEASE_KEYSTORE" \
       -storepass:env FLEXOES_RELEASE_STORE_PASSWORD | sha256sum | cut -d' ' -f1
)
export FLEXOES_RELEASE_PACKAGE

for mode in normal distribution lab; do
    args=()
    expected=com.example.flexoes_pro
    if [[ $mode != normal ]]; then
        expected=ao.flexoes.preflight
        args+=(-PflexReleaseInstaller=true)
        if [[ $mode == lab ]]; then
            expected+=.upgradelab
            args+=(-PflexUpdateLab=true)
        fi
        FLEXOES_RELEASE_PACKAGE=$expected
        defines=$(python3 - <<'PY'
import base64, os
vals = [
    'FLEXOES_ENABLE_RELEASE_CHECK=true',
    'FLEXOES_ENABLE_RELEASE_INSTALL=true',
    'FLEXOES_RELEASE_PACKAGE=' + os.environ['FLEXOES_RELEASE_PACKAGE'],
    'FLEXOES_RELEASE_SIGNER_SHA256=' + os.environ['FLEXOES_RELEASE_SIGNER_SHA256'],
]
print(','.join(base64.b64encode(v.encode()).decode() for v in vals))
PY
)
        args+=("-Pdart-defines=$defines")
    fi
    "$gradle" -p android --no-daemon --no-configuration-cache --console=plain \
        "${args[@]}" :app:processReleaseMainManifest
    python3 - "$mode" "$expected" <<'PY'
from pathlib import Path
from sys import argv
from xml.etree.ElementTree import parse
mode, package = argv[1:]
a = '{http://schemas.android.com/apk/res/android}'
[merged] = Path('build/app/intermediates/merged_manifest').glob(
    '**/processReleaseMainManifest/AndroidManifest.xml'
)
root = parse(merged).getroot()
assert root.get('package') == package, 'Unexpected application ID'
perm = [e.get(a + 'name') for e in root.findall('uses-permission')]
assert ('android.permission.REQUEST_INSTALL_PACKAGES' in perm) == (mode != 'normal')
assert 'android.permission.RECORD_AUDIO' not in perm
flag = [e.get(a + 'value') for e in root.findall('application/meta-data')
        if e.get(a + 'name') == 'com.flexoespro.UPDATE_LAB']
assert flag == {'normal': [], 'distribution': ['false'], 'lab': ['true']}[mode]
providers = [e for e in root.findall('application/provider')
             if e.get(a + 'authorities') == package + '.update_files']
assert len(providers) == (0 if mode == 'normal' else 1)
if providers:
    assert providers[0].get(a + 'exported') == 'false'
print(f'{mode}: merged manifest verified (no APK).')
PY
done
