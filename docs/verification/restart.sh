#!/usr/bin/env bash
# Run from the repository root on Linux using the Swift 6.1 SwiftPM layout.
set -euo pipefail
build=${CLIPFLOW_SCRATCH:-$(mktemp -d)}
swift test --scratch-path "$build" -j 4
bin=$(swift build --scratch-path "$build" --show-bin-path)
grep -v '/[^/]*Tests[^/]*\.build/' "$bin/ClipFlowKitPackageTests.product/Objects.LinkFileList" > "$build/probe.objects"
swiftc -parse-as-library -I "$bin/Modules" -I "$build/checkouts/ZIPFoundation/Sources/CZLib" \
    docs/verification/Restart.swift @"$build/probe.objects" -lstdc++ -lz -o "$build/verify"
target=$(mktemp -d "$build/probe.XXXXXX")
for mode in receive preview save export restore reopen
do
    "$build/verify" "$target" "$mode"
done
echo "Probe files: $target"
