#!/usr/bin/env bash
# Run from the repository root on Linux using the Swift 6.1 SwiftPM layout.
set -euo pipefail
build=${CLIPFLOW_SCRATCH:-$(mktemp -d)}
mode_flag=debug
flags=()
isolated=()
if [[ "${CLIPFLOW_OFFLINE:-0}" == 1 ]]; then
    mode_flag=release
    flags=(-O)
    isolated=(unshare --net)
    # A new network namespace affects only the probe process. Never adjust host routes.
    "${isolated[@]}" sh -ec 'cat /proc/net/dev; test "$(wc -l < /proc/net/route)" -le 1'
fi
swift test -c "$mode_flag" --scratch-path "$build" -j 4
bin=$(swift build -c "$mode_flag" --scratch-path "$build" --show-bin-path)
grep -v '/[^/]*Tests[^/]*\.build/' "$bin/ClipFlowKitPackageTests.product/Objects.LinkFileList" > "$build/probe.objects"
swiftc "${flags[@]}" -parse-as-library -I "$bin/Modules" -I "$build/checkouts/ZIPFoundation/Sources/CZLib" \
    docs/verification/Restart.swift @"$build/probe.objects" -lstdc++ -lz -o "$build/verify"
target=$(mktemp -d "$build/probe.XXXXXX")
for mode in receive preview save; do
    "$build/verify" "$target" "$mode"
done
for mode in search export restore reopen; do
    "${isolated[@]}" "$build/verify" "$target" "$mode"
done
echo "Probe files: $target"
