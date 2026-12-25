"""Recheck saved public responses without issuing any website or image requests."""
import argparse
import hashlib
import json
import os
from pathlib import Path
import subprocess

DIRECTORY = Path(__file__).resolve().parents[1] / "platforms"


def check(folder, probe, distro, name="DIRECT"):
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
        if "unloaded" in expected:
            flags.append("CLIPFLOW_MEDIA_AUDIT=1")
        if expected["transport"] == "rendered":
            flags.append("CLIPFLOW_RENDERED=1")
        result = subprocess.run(
            prefix + ["unshare", "--net", "env", "-i", *flags, f"CLIPFLOW_{kind}_FILE={linux_dir}/{file.name}",
                      binary, str(n), source["sample"], source["expected"]],
            stdout=subprocess.PIPE, timeout=90, check=True,
        )
        # Historical receipts retain the old expansion toggle. Only the
        # identical original answer has a revised text-length expectation.
        if n == 50 and expected["length"] == 3424:
            answer = next(row for row in map(json.loads, (DIRECTORY / "DETAIL_CHECKS.jsonl").read_text(encoding="utf8").splitlines())
                          if row["number"] == n)
            if source["sha256"] == answer["source"]["sha256"]:
                assert expected == dict(answer["document" if kind == "DOCUMENT" else "replay"], length=3424)
                expected = dict(expected,length=answer["replay"]["length"])
        if json.loads(result.stdout) != expected:
            raise SystemExit(f"Replay mismatch: {file.name} {kind}")

    tested = 0
    receipts = DIRECTORY / f"{name}_CHECKS.jsonl"
    for line in receipts.read_text(encoding="utf8").splitlines():
        record = json.loads(line)
        n, route = record["number"], record["route"]
        if name == "EDITION":
            for case in record.get("probes", []):
                if "control" not in case:
                    continue
                raw = case["control"]
                source = dict(raw, sample=case["sample"], expected=raw.get("expected", case["expected"]))
                file = folder / source["file"]
                run(file, source, "HTML", raw["report"], body=raw["report"]["body"])
                tested += 1
                if "document" in case:
                    run(file, source, "DOCUMENT", case["document"], body=True)
                    tested += 1
                if "checked" in case:
                    again = dict(case["checked"], sample=case["sample"], expected=case["expected"])
                    run(folder / again["file"], again, "HTML", again["replay"], body=True)
                    tested += 1
            continue
        if name in {"DETAIL","PAGE","MEDIA","PROVIDER"}:
            for case in record.get("probes", []):
                if "control" in case:
                    source = dict(case["control"], sample=case["sample"], expected=case["expected"])
                    run(folder / (case["key"]+"-first.html"), source, "HTML", source["report"])
                    tested += 1
        if name in {"PAGE","MEDIA"}:
            for case in record.get("pages", []):
                run(folder / case["file"], case, "PAGE", case["report"], body=True)
                tested += 1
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
        if name == "FORMAT" and "historical" in record:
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
        if name in {"PUBLIC","LINK","DETAIL","PAGE","MEDIA"} and "replay" in record:
            source = dict(record["source"], sample=record["sample"], expected=record["expected"])
            suffix = {"offline":".html", "rendered":"-rendered.html", "offline-oembed":".json"}[record["replay"]["transport"]]
            file = folder / f"{n}{suffix}"
            run(file, source, "HTML", record["replay"], body=True)
            tested += 1
            if "document" in record:
                run(file, source, "DOCUMENT", record["document"])
                tested += 1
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
        run(file, source, mode, record.get("replay") or record["report"], body=name not in {"DIRECT","PUBLIC","LINK","DETAIL"})
        tested += 1
        if "document" in record:
            run(file, source, "DOCUMENT", record["document"])
            tested += 1
    if name == "EDITION" and tested != 15:
        raise SystemExit("Expected twelve first responses, one recapture and two independent file imports")
    if name == "PROVIDER" and tested != 8:
        raise SystemExit("Expected eight fresh non-content controls")
    if name in {"PAGE","MEDIA"} and tested != 30:
        raise SystemExit("Expected eight controls, nine queued pages, one original DOM and six HTML pairs")
    if name == "DETAIL" and tested != 25:
        raise SystemExit("Expected ten controls, one DOM and seven HTML samples via both offline routes")
    if name == "LINK" and tested != 13:
        raise SystemExit("Expected a public JSON card and six HTML pages via both offline routes")
    if name == "PUBLIC" and tested != 10:
        raise SystemExit("Expected five original pages with both replay and file-only import")
    print(f"Network-isolated comparisons passed: {tested}")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("folder", type=Path, help="Directory of local HTML, XML and text inputs")
    parser.add_argument("probe", help="Linux Breadth executable built from this revision")
    parser.add_argument("--wsl", metavar="DISTRO", help="Use this WSL distribution when running Python on Windows")
    group = parser.add_mutually_exclusive_group()
    group.add_argument('--media', dest='batch', action='store_const', const='MEDIA', help='Check offline media references and loading states without contacting CDNs')
    group.add_argument('--providers', dest='batch', action='store_const', const='PROVIDER', help='Check rejected public pages without contacting the providers')
    group.add_argument('--editions', dest='batch', action='store_const', const='EDITION', help='Check public listings, event rules and negative controls')
    group.add_argument('--pages', dest='batch', action='store_const', const='PAGE', help='Check loaded page queue, original works and rejected responses')
    group.add_argument('--details', dest='batch', action='store_const', const='DETAIL', help='Check original works, a wiki article and a changelog entry')
    group.add_argument('--links', dest='batch', action='store_const', const='LINK', help='Check the public game page, video card and five original works')
    group.add_argument('--public', dest='batch', action='store_const', const='PUBLIC', help='Check community captures and offline original work samples')
    group.add_argument('--formats', dest='batch', action='store_const', const='FORMAT', help='Check separate formats without replacing main samples')
    group.add_argument('--caption', dest='batch', action='store_const', const='CAPTION', help='Verify Kuaishou captions and refreshed post metadata')
    group.add_argument('--embed', dest='batch', action='store_const', const='EMBED', help='Use the public trail widgets and mobile video review')
    group.add_argument('--mobile', dest='batch', action='store_const', const='MOBILE', help='Use the mobile article, share caption and KML review')
    group.add_argument('--works', dest='batch', action='store_const', const='WORK', help='Use the 36-source review and the two unavailable-page controls')
    group.add_argument('--paths', dest='batch', action='store_const', const='PATH', help='Use the 37-source review and its independent inputs')
    group.add_argument('--access', dest='batch', action='store_const', const='ACCESS', help='Use the 38-source review including the separate news and excerpt inputs')
    group.add_argument('--cycle', dest='batch', action='store_const', const='CYCLE', help='Use the 39-source rotation and rejection samples')
    args = parser.parse_args()
    check(args.folder, args.probe, args.wsl, args.batch or "DIRECT")
