#!/usr/bin/env bash
# Linux SwiftPM 6.1. Only use public URLs. No account, cookies or URL parameters in logs.
set -euo pipefail
if [ "$#" -eq 0 ]; then
    echo "Usage: bash docs/verification/pages.sh https://example.org/article [...]" >&2
    exit 2
fi
build=${CLIPFLOW_SCRATCH:-.build}
swift test --scratch-path "$build" -j 4
bin=$(swift build --scratch-path "$build" --show-bin-path)
grep -v '/[^/]*Tests[^/]*\.build/' "$bin/ClipFlowKitPackageTests.product/Objects.LinkFileList" > "$build/pages.objects"
swiftc -parse-as-library -I "$bin/Modules" -I "$build/checkouts/ZIPFoundation/Sources/CZLib" \
    docs/verification/SamplePages.swift @"$build/pages.objects" -lstdc++ -lz -o "$build/pages"
"$build/pages" "$@"
