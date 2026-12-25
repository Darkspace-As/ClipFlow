"""Recheck saved public responses without issuing any website or image requests."""
import argparse
import hashlib
import json
import os
from pathlib import Path
import subprocess

RECEIPTS = Path(__file__).resolve().parents[1] / "platforms" / "DIRECT_CHECKS.jsonl"


def check(folder, probe, distro):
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
    tested = 0
    for line in RECEIPTS.read_text(encoding="utf8").splitlines():
        record = json.loads(line)
        n, route = record["number"], record["route"]
        if route not in {"direct", "archive", "text"}:
            continue
        mode, suffix = "HTML", "html"
        if route == "text":
            mode, suffix = "READABLE", "txt"
        elif record["report"]["transport"] in {"rss", "atom"}:
            suffix = "xml"
        file = folder / f"{n}.{suffix}"
        source = record.get("archive") or record["source"]
        if file.stat().st_size != source["bytes"] or hashlib.sha256(file.read_bytes()).hexdigest() != source["sha256"]:
            raise SystemExit(f"Source mismatch: {file.name}")
        cases = [(mode, record.get("replay") or record["report"])]
        if "document" in record:
            cases.append(("DOCUMENT", record["document"]))
        for kind, expected in cases:
            result = subprocess.run(
                prefix + ["unshare", "--net", "env", "-i", f"CLIPFLOW_{kind}_FILE={linux_dir}/{file.name}",
                          binary, str(n), record["sample"], record["expected"]],
                stdout=subprocess.PIPE, timeout=90, check=True,
            )
            if json.loads(result.stdout) != expected:
                raise SystemExit(f"Replay mismatch: {n} {kind}")
            tested += 1
    print(f"Network-isolated comparisons passed: {tested}")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("folder", type=Path, help="Directory of local HTML, XML and text inputs")
    parser.add_argument("probe", help="Linux Breadth executable built from this revision")
    parser.add_argument("--wsl", metavar="DISTRO", help="Use this WSL distribution when running Python on Windows")
    args = parser.parse_args()
    check(args.folder, args.probe, args.wsl)
