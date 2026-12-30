#!/usr/bin/env bash
# Only this step may access the signing key. Never invoke Flutter or Gradle here.
set +x
set -euo pipefail
umask 077
export -n ANDROID_KEYSTORE_BASE64 ANDROID_KEYSTORE_PASSWORD
fail() { echo "$*" >&2; exit 1; }

[[ $# == 1 && -f $1 ]] || fail "Usage: $0 <unsigned.apk>"
root=$(cd "$(dirname "$0")/.." && pwd)
tools="${ANDROID_HOME:-${ANDROID_SDK_ROOT:-$HOME/Library/Android/sdk}}/build-tools/36.0.0"
[[ -x "$tools/apksigner" ]] || fail "Install Android SDK Build Tools 36.0.0 and set ANDROID_HOME."
version=$(awk '/^version:/ {print $2}' "$root/mobile/pubspec.yaml")
[[ $version =~ ^[0-9]+\.[0-9]+\.[0-9]+\+[0-9]+$ ]] || fail "Invalid App version."
package="package: name='com.icxl.icxl_rtemp_companion' versionCode='${version#*+}' versionName='${version%+*}'"
badging=$("$tools/aapt" dump badging "$1")
[[ $badging == "$package "* && $badging != *application-debuggable* ]] || fail "Unexpected APK identity or build type."
grep -Fxq "native-code: 'arm64-v8a'" <<< "$badging" || fail "Expected an ARM64 APK."
"$tools/zipalign" -c -P 16 4 "$1"
if "$tools/apksigner" verify "$1" >/dev/null 2>&1; then
    fail "Refusing to re-sign an already signed APK."
fi

work=$(mktemp -d "${RUNNER_TEMP:-${TMPDIR:-/tmp}}/rider-sign.XXXXXXXX")
trap 'rm -rf -- "$work"' EXIT
if [[ ${GITHUB_ACTIONS:-} == true ]]; then
    [[ ${GITHUB_REF:-} == refs/heads/master ]] || fail "Signing requires master."
    case "${GITHUB_EVENT_NAME:-}" in
        push|workflow_dispatch) ;;
        *) fail "Signing requires a master push or manual run." ;;
    esac
    [[ -n ${ANDROID_KEYSTORE_BASE64:-} ]] || fail "Missing signing keystore."
    [[ -n ${ANDROID_KEYSTORE_PASSWORD:-} ]] || fail "Missing signing password."
    [[ -n ${ANDROID_SIGNING_CERT_SHA256:-} ]] || fail "Missing certificate fingerprint."
    key="$work/release.p12"
    printf '%s' "$ANDROID_KEYSTORE_BASE64" | base64 --decode > "$key"
    unset ANDROID_KEYSTORE_BASE64
    expected=$ANDROID_SIGNING_CERT_SHA256
else
    keydir="$HOME/.android/rider-core-temp"
    key="$keydir/release.p12"
    [[ -f $key && -f $keydir/release.sha256 && -x /usr/bin/security ]] ||
        fail "Local release signing requires a provisioned Mac. See docs/android-signing.md."
    expected=$(cat "$keydir/release.sha256")
    ANDROID_KEYSTORE_PASSWORD=$(/usr/bin/security find-generic-password \
        -s net.icxl.rider-core-temp.android-release -a rider-core-temp -w)
fi
[[ $expected =~ ^[0-9a-f]{64}$ ]] || fail "Invalid signing certificate fingerprint."
name="rider-core-temp-android-$version-arm64-release.apk"
ANDROID_KEYSTORE_PASSWORD="$ANDROID_KEYSTORE_PASSWORD" "$tools/apksigner" sign \
    --ks "$key" --ks-type PKCS12 --ks-key-alias rider-core-temp \
    --ks-pass env:ANDROID_KEYSTORE_PASSWORD --key-pass env:ANDROID_KEYSTORE_PASSWORD \
    --v4-signing-enabled false --out "$work/$name" "$1"
unset ANDROID_KEYSTORE_PASSWORD
report=$("$tools/apksigner" verify --verbose --print-certs "$work/$name")
actual=$(awk '/^Signer #[0-9]+ certificate SHA-256 digest:/ {print $NF}' <<< "$report")
[[ $actual == "$expected" ]] || fail "APK signing certificate mismatch."
"$tools/zipalign" -c -P 16 4 "$work/$name"
out="$root/dist/android-release"
mkdir -p "$out"
mv "$work/$name" "$out/$name"
cd "$out"
shasum -a 256 "$name" > SHA256SUMS
shasum -a 256 -c SHA256SUMS
echo "Signing certificate SHA-256: $actual"
echo "Signed $PWD/$name"
