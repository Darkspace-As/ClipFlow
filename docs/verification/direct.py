"""Recheck saved public responses without issuing any website or image requests."""
import argparse
import hashlib
import json
import os
from pathlib import Path
import subprocess

DIRECTORY = Path(__file__).resolve().parents[1] / "platforms"


def check(folder, probe, distro, cycle=False, access=False, paths=False, works=False, mobile=False, embed=False, caption=False, formats=False, public=False, links=False):
    prefix = ["wsl.exe", "-d", distro, "--exec"] if distro else []
    binary = str(probe) if distro else str(Path(probe).resolve())
    if distro:
        if os.name != "nt" or not binary.startswith("/"):
            raise SystemExit("--wsl requires Windows and an absolute Linux probe path")
        linux_dir = subprocess.check_output(
            prefix + ["wslpath", "-a", str(folder.resolve())], encoding="utf8"
        ).strip()
    else:
        linux_dir = str(folder.resolve())
    def run(file, source, kind, expected, body=False):
        if file.stat().st_size != source["bytes"] or hashlib.sha256(file.read_bytes()).hexdigest() != source["sha256"]:
            raise SystemExit(f"Source mismatch: {file.name}")
        flags = ["CLIPFLOW_REQUIRE_BODY=1"] if body else []
        if expected["transport"] == "rendered":
            flags.append("CLIPFLOW_RENDERED=1")
        result = subprocess.run(
            prefix + ["unshare", "--net", "env", "-i", *flags, f"CLIPFLOW_{kind}_FILE={linux_dir}/{file.name}",
                      binary, str(n), source["sample"], source["expected"]],
            stdout=subprocess.PIPE, timeout=90, check=True,
        )
        if json.loads(result.stdout) != expected:
            raise SystemExit(f"Replay mismatch: {file.name} {kind}")

    tested = 0
    name = "LINK" if links else "PUBLIC" if public else "FORMAT" if formats else "CAPTION" if caption else "EMBED" if embed else "MOBILE" if mobile else "WORK" if works else "PATH" if paths else "ACCESS" if access else "CYCLE" if cycle else "DIRECT"
    receipts = DIRECTORY / f"{name}_CHECKS.jsonl"
    for line in receipts.read_text(encoding="utf8").splitlines():
        record = json.loads(line)
        n, route = record["number"], record["route"]
        for key, extra in record.get("supplement", {}).items():
            suffix, kind = {"raw": (".html","HTML"), "dom": ("-rendered.html","HTML"),
                            "text": (".txt","READABLE"), "doc": (".gpx","DOCUMENT"),
                            "share": ("-share.txt","SHARE"), "kml": (".kml","DOCUMENT")}[key]
            run(folder / f"{n}{suffix}", extra, kind, extra["report"], body=extra["report"]["body"])
            tested += 1
        if "second" in record:
            second = record["second"]
            run(folder / f"{n}x.html", second, "HTML", second["replay"], body=True)
            tested += 1
        if "negative" in record:
            control = record["negative"]
            run(folder / f"{n}-negative.html", control, "HTML", control["report"])
            tested += 1
        for key in ("article", "excerpt"):
            if key in record:
                part = record[key]
                run(folder / f"{n}-{key}.html", part, "HTML", part["report"], body=True)
                tested += 1
        if formats and "historical" in record:
            previous = record["historical"]
            suffix = "html" if previous["report"]["transport"] == "rendered" else "json"
            run(folder / f"{n}-supplement.{suffix}", previous, "HTML", previous["report"], body=previous["report"]["body"])
            tested += 1
        if "derivedDOM" in record:
            dom = record["derivedDOM"]
            run(folder / f"{n}-rendered.html", dom, "HTML", dom["report"], body=True)
            tested += 1
        if "refresh" in record:
            source = record["refresh"]
            file = folder / f"{n}.html"
            run(file, source, "HTML", source["report"], body=True)
            run(file, dict(source, sample=record["sample"]), "DOCUMENT", record["document"])
            tested += 2
            continue
        if links and route == "primary":
            source = dict(record["source"], sample=record["sample"], expected=record["expected"])
            run(folder / f"{n}.json", source, "HTML", record["replay"], body=True)
            tested += 1
            continue
        if (public or links) and "replay" in record:
            source = dict(record["source"], sample=record["sample"], expected=record["expected"])
            run(folder / f"{n}.html", source, "HTML", record["replay"], body=True)
            run(folder / f"{n}.html", source, "DOCUMENT", record["document"])
            tested += 2
            continue
        if route not in {"direct", "archive", "text"}:
            continue
        mode, suffix = "HTML", "html"
        if route == "text":
            mode, suffix = "READABLE", "txt"
        elif record["report"]["transport"] in {"rss", "atom"}:
            suffix = "xml"
        file = folder / f"{n}.{suffix}"
        source = dict(record.get("archive") or record["source"], sample=record["sample"], expected=record["expected"])
        run(file, source, mode, record.get("replay") or record["report"], body=cycle or access or paths or works or mobile or embed or caption or formats)
        tested += 1
        if "document" in record:
            run(file, source, "DOCUMENT", record["document"])
            tested += 1
    if links and tested != 13:
        raise SystemExit("Expected a public JSON card and six HTML pages via both offline routes")
    if public and tested != 10:
        raise SystemExit("Expected five original pages with both replay and file-only import")
    print(f"Network-isolated comparisons passed: {tested}")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("folder", type=Path, help="Directory of local HTML, XML and text inputs")
    parser.add_argument("probe", help="Linux Breadth executable built from this revision")
    parser.add_argument("--wsl", metavar="DISTRO", help="Use this WSL distribution when running Python on Windows")
    group = parser.add_mutually_exclusive_group()
    group.add_argument('--links', action='store_true', help='Check the public game page, video card and five original works')
    group.add_argument('--public', action='store_true', help='Check community captures and offline original work samples')
    group.add_argument('--formats', action='store_true', help='Check separate formats without replacing main samples')
    group.add_argument('--caption', action='store_true', help='Verify Kuaishou captions and refreshed post metadata')
    group.add_argument('--embed', action='store_true', help='Use the public trail widgets and mobile video review')
    group.add_argument('--mobile', action='store_true', help='Use the mobile article, share caption and KML review')
    group.add_argument('--works', action='store_true', help='Use the 36-source review and the two unavailable-page controls')
    group.add_argument('--paths', action='store_true', help='Use the 37-source review and its independent inputs')
    group.add_argument('--access', action='store_true', help='Use the 38-source review including the separate news and excerpt inputs')
    group.add_argument('--cycle', action='store_true', help='Use the 39-source rotation and rejection samples')
    args = parser.parse_args()
    check(args.folder, args.probe, args.wsl, args.cycle, args.access, args.paths, args.works, args.mobile, args.embed, args.caption, args.formats, args.public, args.links)
