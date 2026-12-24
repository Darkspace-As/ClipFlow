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
probe=SamplePages
if [[ -n "${CLIPFLOW_REPAIR:-}" ]]; then
    [[ "$#" == 1 && ("$CLIPFLOW_REPAIR" == images || "$CLIPFLOW_REPAIR" == comments || "$CLIPFLOW_REPAIR" == html || "$CLIPFLOW_REPAIR" == rotated) ]] || exit 2
    probe=RepairPage
fi
swiftc -parse-as-library -I "$bin/Modules" -I "$build/checkouts/ZIPFoundation/Sources/CZLib" \
    "docs/verification/$probe.swift" @"$build/pages.objects" -lstdc++ -lz -o "$build/$probe"
if [[ "$probe" == RepairPage ]]; then
    tmp=$(mktemp -d "$build/repair.XXXXXXXX")
    trap 'rm -rf -- "$tmp"' EXIT
    for step in receive repair restore
    do
        if [[ "$CLIPFLOW_REPAIR" == rotated && "$step" == repair ]]; then
            sleep "${CLIPFLOW_ROTATION_DELAY:-75}"
        fi
        "$build/$probe" "$step" "$CLIPFLOW_REPAIR" "$1" "$tmp"
    done
else
    "$build/$probe" "$@"
fi
