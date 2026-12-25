"""Local development export. Never dispatch CI, upload, or alter portal profiles."""
import json
import os
import plistlib
import re
import shutil
import subprocess
import sys
import tempfile
from datetime import datetime, timezone
from pathlib import Path

from delivery import preflight, publish
from verify_ipa import APP, SHARE, WIDGET, ROOT, check, digest, verify


def read(*args):
    return subprocess.check_output(args, cwd=ROOT, timeout=180)


def validate_grants(info, signed, profile, team):
    bundle, group = info["CFBundleIdentifier"], info["GroupIdentifier"]
    check(profile["ExpirationDate"] > datetime.now(timezone.utc).replace(tzinfo=None), "expired profile")
    check(team in profile["TeamIdentifier"], "wrong profile team")
    allowed = profile["Entitlements"]
    identity = signed["application-identifier"]
    check(identity == allowed["application-identifier"] and identity.split(".", 1)[-1] == bundle,
          "expected an explicit App ID matching the executable and profile")
    for attributes in (signed, allowed):
        check(attributes.get("com.apple.developer.team-identifier") == team, "team mismatch")
        check(attributes.get("get-task-allow") is True, "development signing required")
        check(group in attributes.get("com.apple.security.application-groups", []), "missing App Group")
    if info["CFBundleExecutable"] == "ClipFlowWidget":
        check(signed.get("com.apple.developer.default-data-protection") == "NSFileProtectionComplete",
              "missing widget data protection")
    return set(profile.get("ProvisionedDevices", []))


def inspect(ipa, directory, team):
    # Inspect the package actually exported, not the pre-export .xcarchive.
    subprocess.run(["ditto", "-x", "-k", ipa, directory], check=True, timeout=180)
    common = None
    for relative in (APP, SHARE, WIDGET):
        bundle = directory / relative
        subprocess.run(["codesign", "--verify", "--strict", bundle], check=True, timeout=60)
        signed = plistlib.loads(read("codesign", "--display", "--entitlements", "-", "--xml", bundle))
        profile = plistlib.loads(read("security", "cms", "-D", "-i", bundle / "embedded.mobileprovision"))
        info = plistlib.loads((bundle / "Info.plist").read_bytes())
        devices = validate_grants(info, signed, profile, team)
        common = devices if common is None else common & devices
    check(common, "profiles have no shared registered device")
    for key in ("CLIPFLOW_IPHONE_DEVICE", "CLIPFLOW_IPAD_DEVICE"):
        if os.getenv(key):
            check(os.environ[key] in common, key + " is not covered by all three profiles")
    return len(common)


def save_symbols(archive, stage, executables):
    """Keep verified dSYMs local to the private development kit, outside Payload."""
    for name, details in executables.items():
        bundle = "ClipFlow.app" if name == "ClipFlow" else name + ".appex"
        source = archive / "dSYMs" / (bundle + ".dSYM")
        binary = Path("Contents/Resources/DWARF") / name
        try:
            check(details["uuid"] and (source / binary).is_file(), "missing symbols or UUID")
            output = read("xcrun", "dwarfdump", "--uuid", source / binary).decode()
            found = re.findall(r"UUID:\s*([0-9a-fA-F-]+)\s+\(arm64\)", output)
            check([item.upper() for item in found] == [details["uuid"]], "dSYM UUID mismatch")
        except (ValueError, OSError, subprocess.SubprocessError):
            # A device export remains usable for testing. Never hand off incorrect symbols.
            details["symbols"] = None
            print(f"Warning: no matching local arm64 dSYM for {name}", file=sys.stderr)
            continue
        destination = stage / "Symbols" / source.name
        shutil.copytree(source, destination)
        details["symbols"] = {"path": destination.relative_to(stage).as_posix(),
                              "dwarfSHA256": digest((destination / binary).read_bytes())}


def main():
    check(sys.platform == "darwin" and shutil.which("xcodebuild"), "Requires macOS and full Xcode")
    revision = preflight(signed=True)
    subprocess.run([sys.executable, "-B", "Scripts/check_project.py"], cwd=ROOT, check=True, timeout=60)
    out = ROOT / "DerivedData" / ("Device-" + revision[:12])
    check(not out.exists(), "Preserve or move the existing device kit first")
    command = ["xcodebuild", "-project", "ClipFlow.xcodeproj", "-scheme", "ClipFlow",
               "-configuration", "Release", "-sdk", "iphoneos", "-destination", "generic/platform=iOS",
               "ARCHS=arm64", "ONLY_ACTIVE_ARCH=NO", "ENABLE_TESTABILITY=NO", "CLIPFLOW_REVISION=" + revision]
    targets = json.loads(read(*command, "-showBuildSettings", "-json"))
    settings = next(t["buildSettings"] for t in targets if t["target"] == "ClipFlow")
    keys = ("BASE_BUNDLE_ID", "CLIP_GROUP", "IPHONEOS_DEPLOYMENT_TARGET", "MARKETING_VERSION")
    config = {k: settings[k] for k in keys}
    team = settings.get("DEVELOPMENT_TEAM")
    check(team and config["BASE_BUNDLE_ID"] != "org.example.clipflow", "Set a registered team and Bundle ID")
    help_text = subprocess.run(["xcodebuild", "-help"], capture_output=True, text=True, timeout=60, check=True)
    check("debugging" in (help_text.stdout + help_text.stderr), "Xcode must support the debugging export method")
    with tempfile.TemporaryDirectory(prefix="ClipFlow-device-") as tmp:
        base = Path(tmp)
        options = base / "ExportOptions.plist"
        options.write_bytes(plistlib.dumps(dict(method="debugging", destination="export", teamID=team,
                                                signingStyle="automatic", manageAppVersionAndBuildNumber=False)))
        archive, exported = base / "ClipFlow.xcarchive", base / "local"
        subprocess.run([*command, "-archivePath", archive, "archive"], cwd=ROOT, check=True, timeout=2700)
        subprocess.run(["xcodebuild", "-exportArchive", "-archivePath", archive,
                        "-exportPath", exported, "-exportOptionsPlist", options], cwd=ROOT, check=True, timeout=600)
        ipa, = exported.glob("*.ipa")
        report = verify(ipa, revision, settings["CURRENT_PROJECT_VERSION"], development=config)
        count = inspect(ipa, base / "readback", team)
        report.update(signing="Apple Development", appGroupGrant="confirmed on all three targets",
                      registeredDeviceCount=count, deviceTested=False, xcode=read("xcodebuild", "-version").decode().strip(),
                      createdUTC=datetime.now(timezone.utc).isoformat())
        report.pop("installable")  # Eligibility does not establish actual installation.
        with publish(out, revision, signed=True) as stage:
            shutil.copyfile(ipa, stage / ipa.name)
            save_symbols(archive, stage, report["executables"])
            report["iosSDK"] = read("xcrun", "--sdk", "iphoneos", "--show-sdk-version").decode().strip()
            (stage / "BUILD-INFO").write_text(json.dumps(report, indent=2) + "\n", encoding="utf8")
            (stage / "INSTALL.txt").write_text("仅供描述文件覆盖的测试设备。使用 Xcode 的 Devices and Simulators 安装。"
                                             "请实测 Safari 分享、离线阅读和导出。请勿公开分发含设备授权信息的文件。\n", encoding="utf8")
            files = [ipa.name, "BUILD-INFO", "INSTALL.txt"]
            (stage / "SHA256SUMS").write_text("".join(f"{digest((stage / name).read_bytes())}  {name}\n" for name in files), encoding="utf8")
            subprocess.run(["shasum", "-a", "256", "-c", "SHA256SUMS"], cwd=stage, check=True, timeout=120)
        print(out)


if __name__ == "__main__":
    try:
        main()
    except (KeyError, StopIteration, ValueError, OSError, subprocess.SubprocessError) as exc:
        sys.exit(f"Local device export stopped: {exc}")
