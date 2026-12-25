#!/bin/bash
# Local build only. Never dispatch a workflow or install a signing profile.
set -euo pipefail
cd "$(dirname "$0")/.."
if ! command -v xcodebuild >/dev/null || ! xcrun --sdk iphoneos --show-sdk-path >/dev/null 2>&1; then
    echo "Full Xcode with an iOS SDK is required. No Apple builds ran." >&2
    exit 2
fi
ui=0
ipa=0
for opt in "$@"; do
    case "$opt" in
        --ui) ui=1 ;;
        --ipa) ipa=1 ;;
        *) echo "Usage: $0 [--ipa] [--ui]" >&2; exit 2 ;;
    esac
done
out=$(mktemp -d "${TMPDIR:-/tmp}/ClipFlow-check.XXXXXXXX")
echo "Local reports: $out"
xcodebuild -version
python3 -B Scripts/check_project.py
revision=$(git rev-parse HEAD)
if (( ipa )); then
    revision=$(python3 -B Scripts/delivery.py)
    kit="$PWD/DerivedData/Unsigned-${revision:0:12}"
    [[ ! -e "$kit" ]] || { echo "Preserve or move existing $kit first" >&2; exit 1; }
fi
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
xcodebuild "${common[@]}" -sdk iphoneos -configuration Release \
    -destination 'generic/platform=iOS' -derivedDataPath "$out/device" \
    ARCHS=arm64 ONLY_ACTIVE_ARCH=NO ENABLE_TESTABILITY=NO SWIFT_OPTIMIZATION_LEVEL=-O \
    CLIPFLOW_REVISION="$revision" \
    "$diagnostics" -resultBundlePath "$out/Release.xcresult" build | tee "$out/release.log"
app="$out/device/Build/Products/Release-iphoneos/ClipFlow.app"
verify_bundle "$app"
for file in "$app/ClipFlow" "$app/PlugIns/ClipFlowShare.appex/ClipFlowShare" \
            "$app/PlugIns/ClipFlowWidget.appex/ClipFlowWidget"; do
    xcrun vtool -show-build "$file" | grep -E 'platform[[:space:]]+IOS[[:space:]]*$'
done
if (( ipa )); then
    # Reuse the device build above. A UI test failure does not delete the kit.
    number=$(/usr/libexec/PlistBuddy -c "Print :CFBundleVersion" "$app/Info.plist")
    python3 -B Scripts/package_candidate.py "$app" "$kit" "$revision" "$number"
    (cd "$kit" && shasum -a 256 -c SHA256SUMS)
    echo "Unsigned, requires signing: $kit"
fi
xcodebuild "${common[@]}" -sdk iphonesimulator -configuration Debug \
    -destination 'generic/platform=iOS Simulator' -derivedDataPath "$out/sim" \
    CLIPFLOW_REVISION="$revision" "$diagnostics" -resultBundlePath "$out/Debug.xcresult" build-for-testing | tee "$out/debug.log"
verify_bundle "$out/sim/Build/Products/Debug-iphonesimulator/ClipFlow.app"
echo "PASS · Apple simulator build-for-testing and unsigned device build."
if (( ui )); then
    # Use installed simulator runtimes. Never erase, create, or reset a device.
    xcrun simctl list devices available -j > "$out/devices.json"
    for family in iPhone iPad; do
        udid=$(python3 -B - "$out/devices.json" "$family" <<'PY'
import json, os, re, sys
family = sys.argv[2]
wanted = os.environ.get("CLIPFLOW_" + family.upper() + "_UDID")
available = []
with open(sys.argv[1]) as source:
    for runtime, devices in json.load(source)["devices"].items():
        match = re.search(r"\.iOS-(\d+)-(\d+)", runtime)
        if not match or int(match[1]) < 17:
            continue
        for device in devices:
            if (device.get("deviceTypeIdentifier", "").split(".")[-1].startswith(family)
                    and (not wanted or device["udid"] == wanted)):
                available.append((int(match[1]), int(match[2]), device["state"] == "Booted", device["udid"]))
if not available:
    sys.exit("No available iOS 17+ " + family + " simulator matching the requested device")
print(max(available)[-1])
PY
)
        echo "$family $udid"
        # The Simulator uses local signing. No developer account or device profile is requested.
        xcodebuild -project ClipFlow.xcodeproj -scheme ClipFlow -configuration Debug \
            -destination "platform=iOS Simulator,id=$udid" -derivedDataPath "$out/ui" \
            -parallel-testing-enabled NO -resultBundlePath "$out/$family.xcresult" \
            CLIPFLOW_REVISION="$revision" test | tee "$out/$family.log"
        grep -Eq 'Executed [1-9][0-9]* tests?, with 0 failures' "$out/$family.log" || {
            echo "Check executed UI cases in $out/$family.xcresult" >&2
            exit 1
        }
    done
    echo "PASS · iPhone and iPad Simulator UI. Screenshots attached to local xcresult bundles."
else
    echo "No UI tests requested. Use --ui for iPhone and iPad Simulator."
fi
