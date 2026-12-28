#!/bin/bash
set -euo pipefail
device=$(xcrun simctl list devices available -j | python3 -c 'import sys,json; print(next(d["udid"] for k,devices in reversed(list(json.load(sys.stdin)["devices"].items())) if ".iOS-26" in k for d in devices if d["name"].startswith("iPhone") and "Pro Max" not in d["name"]))')
b="$RUNNER_TEMP/ClipBuild"
echo "CF_TEST_DEVICE=$device" >> "$GITHUB_ENV"
mkdir -p Snapshots
defaults write com.apple.iphonesimulator ConnectHardwareKeyboard -bool false
xcrun simctl boot "$device"
cp App/ClipFlowApp.swift "$RUNNER_TEMP/original.swift"
trap 'cp "$RUNNER_TEMP/original.swift" App/ClipFlowApp.swift' EXIT
python3 - <<'PY'
from pathlib import Path
p=Path("App/ClipFlowApp.swift")
# Never place fixture image-only directories inside the live test library.
source = p.read_text()
needle = "if let shared = try? Inbox.shared() {"
assert source.count(needle) == 1
source = source.replace(needle, """if ProcessInfo.processInfo.environment["CF_PREVIEW"] != nil {
            library = Library(inbox:Inbox(root:FileManager.default.temporaryDirectory.appending(path:"VisualFixtures")))
            localOnly = true
        } else if let shared = try? Inbox.shared() {""")
p.write_text(source.replace("func resume() {",'''func resume() {
        if let page = ProcessInfo.processInfo.environment["CF_PREVIEW"] {
            if clips.isEmpty { do { try snapshot(page) } catch { alert = String(describing:error) } }
            loadingLibrary = false
            Task { @MainActor in
                while context.checkingOnReturn { try? await Task.sleep(for:.milliseconds(200)) }
                try? await Task.sleep(for:.seconds(2))
                let url = URL.documentsDirectory.appending(path:"cf-snapshot-ready")
                try? Data(page.utf8).write(to:url,options:.atomic)
            }
            return
        }''') + '\n' + Path('Scripts/SnapshotFixture.swift').read_text())
PY
xcodebuild -quiet -project ClipFlow.xcodeproj -scheme ClipFlow -sdk iphonesimulator -configuration Debug -destination "platform=iOS Simulator,id=$device" -derivedDataPath "$b" ONLY_ACTIVE_ARCH=YES CODE_SIGNING_ALLOWED=NO build-for-testing
xcrun simctl bootstatus "$device" -b
xcrun simctl install "$device" "$b/Build/Products/Debug-iphonesimulator/ClipFlow.app"
data=$(xcrun simctl get_app_container "$device" org.example.clipflow data)
marker="$data/Documents/cf-snapshot-ready"
pages=(glass:浮光 capture:浮光 folders:浮光 search:浮光 sidebar:留白)
if [[ "${CF_SEARCH_ONLY:-false}" != true ]]; then
  pages+=(paper:素纸 focus:留白 stream:脉动 reader:留白 stats:浮光 settings:浮光 emptyGlass:浮光 emptyFocus:留白 emptyPaper:素纸 emptyStream:脉动)
fi
for pair in "${pages[@]}"; do
  page=$(echo "$pair"|cut -d: -f1)
  theme=$(echo "$pair"|cut -d: -f2)
  SIMCTL_CHILD_CF_PREVIEW="$page" xcrun simctl launch --terminate-running-process "$device" org.example.clipflow -AppleLanguages '(zh-Hans)' -AppleLocale zh_CN -flow.family "$theme"
  # A busy simulator can spend several seconds on the launch surface.
  for attempt in {1..60}; do
    if [[ -f "$marker" && "$(cat "$marker")" == "$page" ]]; then break; fi
    sleep 1
  done
  [[ -f "$marker" && "$(cat "$marker")" == "$page" ]] || { echo "$page never became ready"; exit 1; }
  xcrun simctl io "$device" screenshot "Snapshots/$page.png"
done

xcrun simctl terminate "$device" org.example.clipflow || true
xcrun simctl io "$device" recordVideo --codec=h264 Snapshots/dock.mp4 &
recorder=$!
result=0
xcodebuild -project ClipFlow.xcodeproj -scheme ClipFlow -destination "platform=iOS Simulator,id=$device" -derivedDataPath "$b" -parallel-testing-enabled NO CODE_SIGNING_ALLOWED=NO -only-testing:ClipFlowUITests/ClipFlowUITests/testDockMotion test-without-building > "$RUNNER_TEMP/dock-test.log" 2>&1 || result=$?
kill -INT "$recorder" || true
wait "$recorder" || true
cp "$RUNNER_TEMP/dock-test.log" Snapshots/dock-test.txt
echo "UI test status $result" >> Snapshots/dock-test.txt
# Preserve diagnostic media even on failure. The workflow runs all tests again as a required step.
