#!/bin/bash
# Xcode Cloud runs this beside Runner.xcworkspace, before xcodebuild archive.
set -euo pipefail

cd "$(dirname "$0")/../.."
version=$(awk '/^version:/ {print $2}' pubspec.yaml)
if [[ ! "$version" =~ ^[0-9]+\.[0-9]+\.[0-9]+\+[1-9][0-9]*$ ||
      "${CI_TAG:-}" != "ios-testflight-${version/+/-}" ||
      "${CI_COMMIT:-}" != "$(git rev-parse HEAD)" ||
      "${CI_BUNDLE_ID:-}" != com.icxl.ocbt ||
      ! "${CI_BUILD_NUMBER:-}" =~ ^[1-9][0-9]*$ ]]; then
    echo "Expected an OCBT TestFlight tag matching pubspec.yaml and the checked-out commit." >&2
    exit 1
fi

# A later master push may already have landed. Check ancestry, not just the tip.
git fetch --no-tags --filter=tree:0 https://github.com/L-X-J/OpenCoreBodyTemp.git refs/heads/master
git merge-base --is-ancestor "$CI_COMMIT" FETCH_HEAD || {
    echo "Refusing to archive a commit outside master." >&2
    exit 1
}

flutter_version=$(plutil -extract flutter raw -o - .fvmrc)
[[ "$flutter_version" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]]
sdk="$HOME/flutter-$flutter_version"
git clone --depth 1 --branch "$flutter_version" https://github.com/flutter/flutter.git "$sdk"
export PATH="$sdk/bin:$PATH" FLUTTER_SUPPRESS_ANALYTICS=true
flutter precache --ios
flutter pub get --enforce-lockfile

export HOMEBREW_NO_AUTO_UPDATE=1 COCOAPODS_DISABLE_STATS=true
if ! command -v pod >/dev/null; then
    brew install cocoapods
fi
(cd ios && pod install --deployment)
# Flutter backs CFBundleVersion with FLUTTER_BUILD_NUMBER. Use Apple's number
# even on a retry of the same tag, without performing a second archive.
flutter build ios --config-only --release --no-codesign --no-pub --build-number "$CI_BUILD_NUMBER"
git diff --exit-code -- pubspec.lock ios/Podfile.lock
