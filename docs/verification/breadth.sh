#!/usr/bin/env bash
# Linux SwiftPM. One explicitly selected public sample at a time. Never echo HTML or response URLs.
set -euo pipefail
[[ $# == 1 && $1 =~ ^[1-9][0-9]{0,2}$ && $1 -le 120 ]] || { echo 'usage: bash docs/verification/breadth.sh 1..120' >&2; exit 2; }
IFS=$'\t' read -r number address expected < <(cat docs/platforms/samples/*.tsv | tr -d '\r' | grep -E "^0?$1[[:space:]]")
[[ $address == https://* || ( $address == http://* && -n ${CLIPFLOW_EXCERPT_FILE:-} ) ]] || { echo '此项仅测试主动提供的内容，无公开链接。' >&2; exit 2; }
if [[ -z ${CLIPFLOW_HTML_FILE:-} && -z ${CLIPFLOW_EXCERPT_FILE:-} && ${CLIPFLOW_LOCAL_LINK:-} != 1 && ${CLIPFLOW_LIVE:-} != 1 ]]; then
    echo 'Set CLIPFLOW_LIVE=1 for a live page, or CLIPFLOW_HTML_FILE for a saved page.' >&2
    exit 2
fi
b=${CLIPFLOW_SCRATCH:-.build}
swift test --scratch-path "$b" -j 4 --filter BreadthTests >&2
bin=$(swift build --scratch-path "$b" --show-bin-path)
grep -v '/[^/]*Tests[^/]*\.build/' "$bin/ClipFlowKitPackageTests.product/Objects.LinkFileList" > "$b/breadth.objects"
swiftc -parse-as-library -I "$bin/Modules" -I "$b/checkouts/ZIPFoundation/Sources/CZLib" \
    docs/verification/Breadth.swift @"$b/breadth.objects" -lstdc++ -lz -o "$b/Breadth"
"$b/Breadth" "$number" "$address" "$expected"
