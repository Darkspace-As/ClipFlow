#!/usr/bin/env bash
# Linux SwiftPM. One explicitly selected public sample at a time. Never echo HTML or response URLs.
set -euo pipefail
[[ $# == 1 && $1 =~ ^[1-9][0-9]{0,2}$ && $1 -le 129 ]] || { echo 'usage: bash docs/verification/breadth.sh 1..129' >&2; exit 2; }
if [[ ${CLIPFLOW_FORMAT:-0} == 1 ]]; then
    [[ -z ${CLIPFLOW_EXCERPT_FILE:-} && -z ${CLIPFLOW_READABLE_FILE:-} && -z ${CLIPFLOW_SHARE_FILE:-} &&
       ${CLIPFLOW_LOCAL_LINK:-} != 1 && ${CLIPFLOW_RENDERED:-} != 1 && ${CLIPFLOW_FILING:-} != 1 ]] || exit 2
    if [[ -n ${CLIPFLOW_DOCUMENT_FILE:-} || -n ${CLIPFLOW_HTML_FILE:-} ]]; then
        [[ ${CLIPFLOW_LIVE:-} != 1 && ${CLIPFLOW_IMAGES:-} != 1 ]] || exit 2
        [[ -z ${CLIPFLOW_DOCUMENT_FILE:-} || -z ${CLIPFLOW_HTML_FILE:-} ]] || exit 2
    fi
    IFS=$'\t' read -r number address expected < <(tr -d '\r' <docs/platforms/FORMAT_INPUTS.tsv | grep -E "^$1[[:space:]]") || exit 2
    export CLIPFLOW_REQUIRE_BODY=1
elif [[ -n ${CLIPFLOW_DOCUMENT_FILE:-} ]]; then
    [[ $CLIPFLOW_DOCUMENT_FILE == *.html && -z ${CLIPFLOW_HTML_FILE:-} && -z ${CLIPFLOW_READABLE_FILE:-} &&
       -z ${CLIPFLOW_EXCERPT_FILE:-} && ${CLIPFLOW_LOCAL_LINK:-} != 1 && ${CLIPFLOW_FILING:-} != 1 &&
       ${CLIPFLOW_LIVE:-} != 1 && ${CLIPFLOW_IMAGES:-} != 1 && ${CLIPFLOW_RENDERED:-} != 1 ]] || exit 2
    IFS=$'\t' read -r number address expected < <(tr -d '\r' <docs/platforms/DOCUMENT_INPUTS.tsv | grep -E "^$1[[:space:]]") || exit 2
elif [[ -n ${CLIPFLOW_READABLE_FILE:-} || ${CLIPFLOW_FILING:-} == 1 ]]; then
    [[ -z ${CLIPFLOW_EXCERPT_FILE:-} && -z ${CLIPFLOW_HTML_FILE:-} && ${CLIPFLOW_LOCAL_LINK:-} != 1 && ${CLIPFLOW_IMAGES:-} != 1 ]] || exit 2
    IFS=$'\t' read -r number address expected mode < <(tr -d '\r' <docs/platforms/ROUND_INPUTS.tsv | grep -E "^$1[[:space:]]") || exit 2
    if [[ $mode == pdf ]]; then
        [[ ${CLIPFLOW_FILING:-} == 1 && ${CLIPFLOW_LIVE:-} == 1 && -z ${CLIPFLOW_READABLE_FILE:-} ]] || exit 2
    else
        [[ -n ${CLIPFLOW_READABLE_FILE:-} && ${CLIPFLOW_FILING:-} != 1 ]] || exit 2
    fi
elif [[ -n ${CLIPFLOW_EXCERPT_FILE:-} || ${CLIPFLOW_LOCAL_LINK:-} == 1 ]]; then
    IFS=$'\t' read -r number address expected mode via < <(tr -d '\r' <docs/platforms/SHARE_INPUTS.tsv | grep -E "^$1[[:space:]]") || {
        echo 'No recorded shared input for this platform.' >&2; exit 2
    }
    unset CLIPFLOW_VIA CLIPFLOW_SCREENSHOT
    if [[ $via != - ]]; then export CLIPFLOW_VIA=$via; fi
    if [[ $mode == shot ]]; then export CLIPFLOW_SCREENSHOT=1; fi
    if [[ $mode == shot || $mode == file ]]; then
        : "${CLIPFLOW_ATTACHMENT:?Pass the local screenshot or PDF for this sample}"
    fi
    if [[ $mode == pin ]]; then
        [[ -z ${CLIPFLOW_EXCERPT_FILE:-} && ${CLIPFLOW_LOCAL_LINK:-} == 1 ]] || exit 2
    else
        [[ -n ${CLIPFLOW_EXCERPT_FILE:-} && ${CLIPFLOW_LOCAL_LINK:-} != 1 ]] || exit 2
    fi
else
    IFS=$'\t' read -r number address expected < <(cat docs/platforms/samples/*.tsv docs/platforms/PRODUCT_INPUTS.tsv | tr -d '\r' | grep -E "^0?$1[[:space:]]")
fi
[[ $address == https://* || ( $address == http://* && ( -n ${CLIPFLOW_DOCUMENT_FILE:-} || -n ${CLIPFLOW_EXCERPT_FILE:-} || ( ${CLIPFLOW_HTML_FILE:-} == *.html && ${CLIPFLOW_LIVE:-} != 1 && ${CLIPFLOW_IMAGES:-} != 1 && ${CLIPFLOW_RENDERED:-} != 1 ) ) ) ]] || { echo '此项仅测试主动提供的内容，无公开链接。' >&2; exit 2; }
if [[ -z ${CLIPFLOW_DOCUMENT_FILE:-} && -z ${CLIPFLOW_READABLE_FILE:-} && -z ${CLIPFLOW_HTML_FILE:-} && -z ${CLIPFLOW_EXCERPT_FILE:-} && ${CLIPFLOW_LOCAL_LINK:-} != 1 && ${CLIPFLOW_LIVE:-} != 1 ]]; then
    echo 'Set CLIPFLOW_LIVE=1 for a live page, or CLIPFLOW_HTML_FILE for a saved page.' >&2
    exit 2
fi
b=${CLIPFLOW_SCRATCH:-.build}
swift test --scratch-path "$b" -j 4 --filter 'BreadthTests|SharedEvidenceTests|WebRoundTests|SourceSnapshotTests|PublicFeedTests|RotationTests' >&2
bin=$(swift build --scratch-path "$b" --show-bin-path)
grep -v '/[^/]*Tests[^/]*\.build/' "$bin/ClipFlowKitPackageTests.product/Objects.LinkFileList" > "$b/breadth.objects"
swiftc -parse-as-library -I "$bin/Modules" -I "$b/checkouts/ZIPFoundation/Sources/CZLib" \
    docs/verification/Breadth.swift @"$b/breadth.objects" -lstdc++ -lz -o "$b/Breadth"
"$b/Breadth" "$number" "$address" "$expected"
