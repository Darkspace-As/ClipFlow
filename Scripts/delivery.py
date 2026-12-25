"""Local candidate provenance and publication. No signing or network operations."""
import json
import plistlib
import subprocess
import sys
import tempfile
from contextlib import contextmanager
from pathlib import Path

from verify_ipa import ROOT, check, digest


def revision():
    def git(*args):
        return subprocess.check_output(["git", *args], cwd=ROOT, timeout=60).decode().strip()
    sha = git("rev-parse", "HEAD")
    check(not git("diff", "--name-only", "HEAD", "--"), "tracked changes in build checkout")
    # Xcode can create these two files on first resolution. Do not relax the
    # check for changes to any tracked files, project settings or Swift source.
    workspace = "ClipFlow.xcodeproj/project.xcworkspace/"
    lock = workspace + "xcshareddata/swiftpm/Package.resolved"
    generated = {workspace + "contents.xcworkspacedata", lock}
    extra = set(git("ls-files", "--others", "--exclude-standard").splitlines()) - generated
    check(not extra, "use a clean checkout, including untracked files")
    if (ROOT / lock).is_file():
        def dependencies(path):
            return {p["identity"]: (p["location"], p["state"]["revision"])
                    for p in json.loads(path.read_text(encoding="utf8"))["pins"]}
        ios = dependencies(ROOT / lock)
        pins = dependencies(ROOT / "Package.resolved")
        check({"swiftsoup", "zipfoundation"} <= ios.keys() and
              all(pins.get(name) == pin for name, pin in ios.items()),
              "Xcode package resolution differs from committed dependencies")
    return sha


def preflight(signed):
    check((ROOT / "Config/Local.xcconfig").is_file() == signed,
          "development requires Config/Local.xcconfig; unsigned requires a checkout without it")
    for target in ["App", "Share", "Widget"]:
        info = plistlib.loads((ROOT / target / "Info.plist").read_bytes())
        check(info["ClipFlowRevision"] == "$(CLIPFLOW_REVISION)" and
              info["ClipFlowConfiguration"] == "$(CONFIGURATION)" and
              info["CFBundleVersion"] == "$(CURRENT_PROJECT_VERSION)" and
              info["GroupIdentifier"] == "$(CLIP_GROUP)", f"{target} delivery settings")
    return revision()


@contextmanager
def publish(directory, sha, signed):
    """Leave no partially verified IPA at a delivery path after a failed build."""
    directory = Path(directory)
    directory.parent.mkdir(parents=True, exist_ok=True)
    check(not directory.exists(), "preserve or move the previous candidate first")
    with tempfile.TemporaryDirectory(prefix=".ClipFlow-", dir=directory.parent) as work:
        stage = Path(work) / "verified"
        stage.mkdir()
        yield stage
        check_kit(stage, sha)
        check(preflight(signed) == sha, "source revision changed while building")
        check(not directory.exists(), "destination changed while building")
        stage.rename(directory)


def check_kit(stage, sha):
    ipa, = stage.glob("*.ipa")
    check(not ipa.is_symlink() and ipa.is_file(), "missing local IPA")
    report = json.loads((stage / "BUILD-INFO").read_text(encoding="utf8"))
    check(report["revision"] == sha and report["ipa"]["name"] == ipa.name and
          report["ipa"]["bytes"] == ipa.stat().st_size and
          report["ipa"]["sha256"] == digest(ipa.read_bytes()), "build report mismatch")
    expected = "".join(f"{digest((stage / name).read_bytes())}  {name}\n"
                       for name in (ipa.name, "BUILD-INFO", "INSTALL.txt"))
    check((stage / "SHA256SUMS").read_text(encoding="ascii") == expected, "kit checksum mismatch")
    return ipa, report


if __name__ == "__main__":
    try:
        print(preflight(signed=False))
    except (ValueError, OSError, KeyError, subprocess.SubprocessError) as exc:
        sys.exit(str(exc))
