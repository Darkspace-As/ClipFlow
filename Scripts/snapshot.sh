#!/bin/bash
set -euo pipefail
device=$(xcrun simctl list devices available -j | python3 -c 'import sys,json; print(next(d["udid"] for k,devices in reversed(list(json.load(sys.stdin)["devices"].items())) if ".iOS-26" in k for d in devices if d["name"].startswith("iPhone 16") or d["name"].startswith("iPhone 17")))')
b="$RUNNER_TEMP/ClipBuild"
mkdir -p Snapshots
cp App/ClipFlowApp.swift "$RUNNER_TEMP/original.swift"
trap 'cp "$RUNNER_TEMP/original.swift" App/ClipFlowApp.swift; xcrun simctl shutdown "$device" || true' EXIT
python3 - <<'PY'
from pathlib import Path
p=Path("App/ClipFlowApp.swift")
p.write_text(p.read_text().replace("func resume() {",'''func resume() {
        if let page = ProcessInfo.processInfo.environment["CF_PREVIEW"] {
            if clips.isEmpty { do { try snapshot(page) } catch { alert = String(describing:error) } }
            loadingLibrary = false
            return
        }''') + '\n' + Path('Scripts/SnapshotFixture.swift').read_text())
PY
xcodebuild -quiet -project ClipFlow.xcodeproj -scheme ClipFlow -sdk iphonesimulator -configuration Debug -destination "platform=iOS Simulator,id=$device" -derivedDataPath "$b" ONLY_ACTIVE_ARCH=YES CODE_SIGNING_ALLOWED=NO build
xcrun simctl bootstatus "$device" -b
xcrun simctl install "$device" "$b/Build/Products/Debug-iphonesimulator/ClipFlow.app"
for pair in glass:浮光 focus:留白 paper:素纸 stream:脉动 folders:浮光 search:浮光 reader:留白 stats:浮光 settings:浮光; do
  page=$(echo "$pair"|cut -d: -f1)
  theme=$(echo "$pair"|cut -d: -f2)
  SIMCTL_CHILD_CF_PREVIEW="$page" xcrun simctl launch --terminate-running-process "$device" org.example.clipflow -AppleLanguages '(zh-Hans)' -AppleLocale zh_CN -flow.family "$theme"
  sleep 5
  xcrun simctl io "$device" screenshot "Snapshots/$page.png"
done
