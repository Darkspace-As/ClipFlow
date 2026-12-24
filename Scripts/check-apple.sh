#!/bin/bash
# Local build only. Never dispatch a workflow or install a signing profile.
set -euo pipefail
cd "$(dirname "$0")/.."
if ! command -v xcodebuild >/dev/null || ! xcrun --sdk iphoneos --show-sdk-path >/dev/null 2>&1; then
    echo "Full Xcode with an iOS SDK is required. No Apple builds ran." >&2
    exit 2
fi
out=$(mktemp -d "${TMPDIR:-/tmp}/ClipFlow-check.XXXXXXXX")
echo "Local reports: $out"
xcodebuild -version
python3 -B Scripts/check_project.py
common=(-project ClipFlow.xcodeproj -scheme ClipFlow CODE_SIGNING_ALLOWED=NO
        CODE_SIGNING_REQUIRED=NO COMPILER_INDEX_STORE_ENABLE=NO)
diagnostics='OTHER_SWIFT_FLAGS=$(inherited) -Xfrontend -warn-long-expression-type-checking=500 -Xfrontend -warn-long-function-bodies=1500'
verify_bundle() {
    local app=$1
    test -x "$app/ClipFlow"
    test -s "$app/Assets.car"
    test -s "$app/Preprocess.js"
    test -x "$app/PlugIns/ClipFlowShare.appex/ClipFlowShare"
    test -s "$app/PlugIns/ClipFlowShare.appex/Preprocess.js"
    test -x "$app/PlugIns/ClipFlowWidget.appex/ClipFlowWidget"
}
xcodebuild "${common[@]}" -sdk iphonesimulator -configuration Debug \
    -destination 'generic/platform=iOS Simulator' -derivedDataPath "$out/sim" \
    "$diagnostics" -resultBundlePath "$out/Debug.xcresult" build-for-testing | tee "$out/debug.log"
verify_bundle "$out/sim/Build/Products/Debug-iphonesimulator/ClipFlow.app"
xcodebuild "${common[@]}" -sdk iphoneos -configuration Release \
    -destination 'generic/platform=iOS' -derivedDataPath "$out/device" \
    "$diagnostics" -resultBundlePath "$out/Release.xcresult" build | tee "$out/release.log"
app="$out/device/Build/Products/Release-iphoneos/ClipFlow.app"
verify_bundle "$app"
for file in "$app/ClipFlow" "$app/PlugIns/ClipFlowShare.appex/ClipFlowShare" \
            "$app/PlugIns/ClipFlowWidget.appex/ClipFlowWidget"; do
    xcrun vtool -show-build "$file" | grep -E 'platform[[:space:]]+IOS[[:space:]]*$'
done
echo "PASS · Apple simulator build-for-testing and unsigned device build. No UI tests ran."
