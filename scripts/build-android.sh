#!/usr/bin/env bash
# Keep signing material out of Flutter, Gradle, and third-party build scripts.
set -euo pipefail
root=$(cd "$(dirname "$0")/.." && pwd)
cd "$root/mobile"
mode=test
pub_args=(pub get --enforce-lockfile)
for arg in "$@"; do
    case "$arg" in
        --offline) pub_args+=(--offline) ;;
        --release|--unsigned) [[ $mode == test ]] || exit 2; mode=${arg#--} ;;
        *) echo "Usage: $0 [--offline] [--release | --unsigned]" >&2; exit 2 ;;
    esac
done
unset ANDROID_KEYSTORE_BASE64 ANDROID_KEYSTORE_PASSWORD
version=$(awk '/^version:/ {print $2}' pubspec.yaml)
[[ $version =~ ^[0-9]+\.[0-9]+\.[0-9]+\+[0-9]+$ ]] || { echo "Check pubspec.yaml version" >&2; exit 1; }
out="$root/dist/android"
suffix=test
export RIDER_UNSIGNED_APK=0
if [[ $mode != test ]]; then
    export RIDER_UNSIGNED_APK=1
    out="$root/dist/android-unsigned"
    suffix=unsigned
fi
name="rider-core-temp-android-$version-arm64-$suffix.apk"

echo '6f8dec58c53c33dc9b1189d6aa1ecc4a0fe6a43ecf44bb4c79bbee723e0d2550  android/app/libs/jl_bt_ota_V1.11.0_11015-release.aar' | shasum -a 256 -c -
flutter "${pub_args[@]}"
flutter analyze --no-pub
flutter test --no-pub --reporter expanded
flutter build apk --release --target-platform android-arm64 --no-pub

apk=build/app/outputs/flutter-apk/app-release.apk
unzip -tq "$apk"
abis=$(unzip -Z1 "$apk" | awk -F/ '/^lib\/.*\.so$/ {print $2}' | sort -u)
[[ "$abis" == arm64-v8a ]] || { echo "Unexpected APK ABIs: $abis" >&2; exit 1; }
mkdir -p "$out"
cp "$apk" "$out/$name"
cd "$out"
shasum -a 256 "$name" > SHA256SUMS
shasum -a 256 -c SHA256SUMS
echo "Built $PWD/$name"
if [[ $mode == release ]]; then
    exec "$root/scripts/sign-android.sh" "$PWD/$name"
fi
