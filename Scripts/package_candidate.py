"""Only the Release device product enters Payload. Verify the actual ZIP before publishing."""
import json
import os
import subprocess
import sys
from datetime import datetime, timezone
from pathlib import Path
from zipfile import ZIP_DEFLATED, ZipFile

from delivery import publish
from verify_ipa import ROOT, check, digest, verify


def tool(*args):
    return subprocess.check_output(args, text=True, timeout=60).strip()


def package(app, out, revision, number):
    check(app.parts[-2:] == ("Release-iphoneos", "ClipFlow.app") and app.is_dir(), "wrong product")
    with publish(out, revision, signed=False) as stage:
        write_kit(app, stage, revision, number)


def write_kit(app, out, revision, number):
    ipa = out / "ClipFlow-unsigned.ipa"
    with ZipFile(ipa, "x", compression=ZIP_DEFLATED) as archive:
        for item in sorted(app.rglob("*")):
            check(not item.is_symlink(), "unexpected symlink")
            if item.is_file():
                archive.write(item, "Payload/" + item.relative_to(app.parent).as_posix())
    report = verify(ipa, revision, number)
    repo = os.environ.get("GITHUB_REPOSITORY", "Darkspace-As/ClipFlow")
    run = os.environ.get("GITHUB_RUN_ID")
    attempt = os.environ.get("GITHUB_RUN_ATTEMPT", "1")
    report.update(commit=f"https://github.com/{repo}/commit/{revision}",
                  run=f"https://github.com/{repo}/actions/runs/{run}/attempts/{attempt}" if run else None,
                  ref=os.environ.get("GITHUB_REF_NAME"), xcode=tool("xcodebuild", "-version"),
                  iosSDK=tool("xcrun", "--sdk", "iphoneos", "--show-sdk-version"),
                  createdUTC=datetime.now(timezone.utc).isoformat())
    (out / "BUILD-INFO").write_text(json.dumps(report, indent=2) + "\n", encoding="utf-8")
    instructions = (ROOT / "Scripts/INSTALL.txt").read_text(encoding="utf-8")
    header = "摘存 ClipFlow {} ({}) · iPhone / iPad · iOS {}+\n{}\n\n".format(
        report["version"], number, report["minimumOS"], report["commit"])
    (out / "INSTALL.txt").write_text(header + instructions, encoding="utf-8")
    files = [ipa, out / "BUILD-INFO", out / "INSTALL.txt"]
    (out / "SHA256SUMS").write_text("".join(f"{digest(p.read_bytes())}  {p.name}\n" for p in files), encoding="ascii")


if __name__ == "__main__":
    package(Path(sys.argv[1]), Path(sys.argv[2]), sys.argv[3], sys.argv[4])
