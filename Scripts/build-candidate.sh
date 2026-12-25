#!/usr/bin/env bash
# Run in a clean checkout. No certificates, profiles or App Store authentication.
set -euo pipefail
cd "$(git rev-parse --show-toplevel)"
python3 -B Scripts/check_project.py
revision=$(python3 -B Scripts/delivery.py)
test "$revision" = "${GITHUB_SHA:-$revision}"
command -v xcodebuild >/dev/null || { echo "Requires macOS and Xcode" >&2; exit 2; }
number=${GITHUB_RUN_NUMBER:-}
if [[ -z "$number" ]]; then
    number=$(python3 -B -c 'import sys; sys.path.insert(0,"Scripts"); from verify_ipa import source_settings; print(source_settings()["CURRENT_PROJECT_VERSION"])')
fi
[[ "$number" =~ ^[1-9][0-9]*$ ]] || { echo "Invalid device build number" >&2; exit 1; }
build=$(mktemp -d "${RUNNER_TEMP:-${TMPDIR:-/tmp}}/ClipFlowDevice.XXXXXXXX")
out="$PWD/DerivedData/Candidate"
test ! -e "$out" || { echo "Move the previous DerivedData/Candidate aside before packaging"; exit 1; }
xcodebuild -version
xcodebuild -project ClipFlow.xcodeproj -scheme ClipFlow -configuration Release \
  -sdk iphoneos -destination 'generic/platform=iOS' -derivedDataPath "$build" \
  ARCHS=arm64 ONLY_ACTIVE_ARCH=NO ENABLE_TESTABILITY=NO SWIFT_OPTIMIZATION_LEVEL=-O \
  CODE_SIGNING_ALLOWED=NO CODE_SIGNING_REQUIRED=NO CODE_SIGN_IDENTITY="" \
  CLIPFLOW_REVISION="$revision" CURRENT_PROJECT_VERSION="$number" build
app="$build/Build/Products/Release-iphoneos/ClipFlow.app"
for binary in "$app/ClipFlow" "$app/PlugIns/ClipFlowShare.appex/ClipFlowShare" \
    "$app/PlugIns/ClipFlowWidget.appex/ClipFlowWidget"; do
    test -x "$binary"
    xcrun vtool -show-build "$binary"
    if codesign -d "$binary" 2>/dev/null; then
        echo "Unexpected signature in unsigned product"
        exit 1
    fi
done
python3 -B Scripts/package_candidate.py "$app" "$out" "$revision" "$number"
(cd "$out" && shasum -a 256 -c SHA256SUMS)
cat "$out/BUILD-INFO"
