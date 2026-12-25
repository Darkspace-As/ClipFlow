"""Local development export. Never dispatch CI, upload, or alter portal profiles."""
import argparse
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

from delivery import check_kit, preflight, publish
from verify_ipa import APP, APP_SETTINGS, SHARE, WIDGET, ROOT, check, digest, verify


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
    container = info.get("ClipFlowICloudContainer")
    if container:
        check("CloudDocuments" in signed.get("com.apple.developer.icloud-services", []),
              "missing signed iCloud Documents capability")
        for prefix in ("icloud", "ubiquity"):
            check(container in signed.get(f"com.apple.developer.{prefix}-container-identifiers", []),
                  f"signed {prefix} entitlement does not contain the configured container")
    return set(profile.get("ProvisionedDevices", []))


def inspect(ipa, directory, team, required_device=None, *, expirations=None):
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
        if expirations is not None:
            expirations[info["CFBundleExecutable"]] = profile["ExpirationDate"].isoformat() + "Z"
        common = devices if common is None else common & devices
    check(common, "profiles have no shared registered device")
    for key in ("CLIPFLOW_IPHONE_DEVICE", "CLIPFLOW_IPAD_DEVICE"):
        if os.getenv(key):
            check(os.environ[key] in common, key + " is not covered by all three profiles")
    if required_device:
        check(required_device in common, "requested device missing from one or more profiles")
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


def device_configuration(settings):
    check(settings.get("CONFIGURATION") == "Release" and settings.get("PLATFORM_NAME") == "iphoneos",
          "expected Release for a physical iOS device")
    check(settings.get("CODE_SIGNING_ALLOWED") != "NO", "signing disabled in local settings")
    bundle = settings["BASE_BUNDLE_ID"]
    check(settings.get("DEVELOPMENT_TEAM") and bundle and bundle != "org.example.clipflow"
          and settings.get("PRODUCT_BUNDLE_IDENTIFIER") == bundle, "Set a registered team and Bundle ID")
    keys = ("BASE_BUNDLE_ID", "CLIP_GROUP", "IPHONEOS_DEPLOYMENT_TARGET", "MARKETING_VERSION")
    config = {key: settings[key] for key in keys}
    config.update({key: settings.get(key, "") for key in APP_SETTINGS.values()})
    cloud = config["CLIPFLOW_ICLOUD_CONTAINER"]
    check(not cloud or cloud.startswith("iCloud."), "Check the iCloud container identifier")
    entitlement_file = ROOT / settings["CODE_SIGN_ENTITLEMENTS"]
    entitlements = plistlib.loads(entitlement_file.read_bytes())
    documents = "CloudDocuments" in entitlements.get("com.apple.developer.icloud-services", [])
    check(bool(cloud) == documents,
          "Configure both the iCloud container and entitlement file, or leave both at their defaults")
    return config


def export_options(settings):
    style = settings.get("CODE_SIGN_STYLE", "Automatic").lower()
    check(style in ("manual", "automatic"), "Unsupported signing style")
    options = dict(method="debugging", destination="export", teamID=settings["DEVELOPMENT_TEAM"],
                   signingStyle=style, manageAppVersionAndBuildNumber=False)
    bundle = settings["BASE_BUNDLE_ID"]
    profiles = {bundle + suffix: settings.get(f"CLIPFLOW_{kind}_PROFILE", "").strip()
                for suffix, kind in [("", "APP"), (".Share", "SHARE"), (".Widget", "WIDGET")]}
    if style == "manual":
        check(all(profiles.values()) and len(set(profiles.values())) == 3,
              "Manual signing requires three distinct development profile names or UUIDs")
        options.update(provisioningProfiles=profiles, signingCertificate="Apple Development")
    else:
        check(not any(profiles.values()), "Set Manual signing or remove the three explicit profile settings")
    return options


def install_candidate(out, revision, settings, config, device):
    # Only the verified export is eligible. Never install an .app taken from
    # the build directory, and never uninstall an existing copy or erase data.
    ipa, report = check_kit(out, revision)
    check(report["signing"] == "Apple Development", "A signed development kit is required")
    with tempfile.TemporaryDirectory(prefix="ClipFlow-install-") as tmp:
        package = Path(tmp) / "local.ipa"
        shutil.copyfile(ipa, package)
        verified = verify(package, revision, settings["CURRENT_PROJECT_VERSION"], development=config)
        check(verified["ipa"]["sha256"] == report["ipa"]["sha256"], "IPA changed before installation")
        extracted = Path(tmp) / "readback"
        inspect(package, extracted, settings["DEVELOPMENT_TEAM"], required_device=device)
        check(preflight(signed=True) == revision, "checkout changed before installation")
        for operation, destination in [(("install", "app"), extracted / APP),
                                       (("process", "launch"), config["BASE_BUNDLE_ID"])]:
            command = ["xcrun", "devicectl", "device", *operation, "--device", device, destination]
            try:
                subprocess.run(command, check=True, timeout=240, capture_output=True)
            except (subprocess.SubprocessError, OSError):
                raise ValueError(f"Device {operation[-1]} failed. Check pairing, Developer Mode and "
                                 "the unlocked device in Xcode. The signed IPA is preserved.") from None
            print("devicectl completed:", " ".join(operation))
        print("Check the launch screen and Safari share manually on the device.")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--install-on", choices=["iphone", "ipad"],
                        help="Install and launch the current checked development kit on the specified device")
    args = parser.parse_args()
    device = None
    if args.install_on:
        key = "CLIPFLOW_" + args.install_on.upper() + "_DEVICE"
        device = os.getenv(key, "").strip()
        check(re.fullmatch(r"[0-9a-fA-F]{8}-[0-9a-fA-F]{16}|[0-9a-fA-F]{40}", device),
              f"Set {key} to the registered device UDID, not a device name")
    check(sys.platform == "darwin" and shutil.which("xcodebuild"), "Requires macOS and full Xcode")
    revision = preflight(signed=True)
    subprocess.run([sys.executable, "-B", "Scripts/check_project.py"], cwd=ROOT, check=True, timeout=60)
    out = ROOT / "DerivedData" / ("Device-" + revision[:12])
    check(device or not out.exists(), "Preserve or move the existing device kit first")
    command = ["xcodebuild", "-project", "ClipFlow.xcodeproj", "-scheme", "ClipFlow",
               "-configuration", "Release", "-sdk", "iphoneos", "-destination", "generic/platform=iOS",
               "ARCHS=arm64", "ONLY_ACTIVE_ARCH=NO", "ENABLE_TESTABILITY=NO", "CLIPFLOW_REVISION=" + revision]
    targets = json.loads(read(*command, "-showBuildSettings", "-json"))
    settings = next(t["buildSettings"] for t in targets if t["target"] == "ClipFlow")
    config = device_configuration(settings)
    team = settings["DEVELOPMENT_TEAM"]
    options_plist = export_options(settings)
    if device and out.exists():
        return install_candidate(out, revision, settings, config, device)
    help_text = subprocess.run(["xcodebuild", "-help"], capture_output=True, text=True, timeout=60, check=True)
    check("debugging" in (help_text.stdout + help_text.stderr), "Xcode must support the debugging export method")
    with tempfile.TemporaryDirectory(prefix="ClipFlow-device-") as tmp:
        base = Path(tmp)
        options = base / "ExportOptions.plist"
        options.write_bytes(plistlib.dumps(options_plist))
        archive, exported = base / "ClipFlow.xcarchive", base / "local"
        # Keep the diagnostic bundle even when a Swift, linker or signing
        # failure aborts the archive. No intermediate IPA enters the kit.
        out.parent.mkdir(parents=True, exist_ok=True)
        diagnostics = Path(tempfile.mkdtemp(prefix=f"Build-{revision[:12]}-", dir=out.parent))
        result = diagnostics / "Archive.xcresult"
        print("Private archive diagnostics:", result, flush=True)
        subprocess.run([*command, "-resultBundlePath", result, "-archivePath", archive, "archive"],
                       cwd=ROOT, check=True, timeout=2700)
        subprocess.run(["xcodebuild", "-exportArchive", "-archivePath", archive,
                        "-exportPath", exported, "-exportOptionsPlist", options], cwd=ROOT, check=True, timeout=600)
        ipa, = exported.glob("*.ipa")
        report = verify(ipa, revision, settings["CURRENT_PROJECT_VERSION"], development=config)
        expirations = {}
        count = inspect(ipa, base / "readback", team, expirations=expirations)
        report.update(profileExpirationsUTC=expirations, earliestProfileExpiryUTC=min(expirations.values()),
                      commit=f"https://github.com/Darkspace-As/ClipFlow/commit/{revision}")
        report.update(signing="Apple Development", appGroupGrant="confirmed on all three targets",
                      registeredDeviceCount=count, deviceTested=False, xcode=read("xcodebuild", "-version").decode().strip(),
                      createdUTC=datetime.now(timezone.utc).isoformat())
        report.pop("installable")  # Eligibility does not establish actual installation.
        with publish(out, revision, signed=True) as stage:
            shutil.copyfile(ipa, stage / ipa.name)
            save_symbols(archive, stage, report["executables"])
            report["iosSDK"] = read("xcrun", "--sdk", "iphoneos", "--show-sdk-version").decode().strip()
            (stage / "BUILD-INFO").write_text(json.dumps(report, indent=2) + "\n", encoding="utf8")
            (stage / "INSTALL.txt").write_text(f"摘存 {report['version']} ({report['build']}) · iOS {report['minimumOS']}+\n"
                                             f"{report['commit']}\n描述文件最早到期时间 {report['earliestProfileExpiryUTC']}\n"
                                             "仅供描述文件覆盖的测试设备。使用 Xcode 的 Devices and Simulators 安装。"
                                             "请实测 Safari 分享、离线阅读和导出。请勿公开分发含设备授权信息的文件。\n", encoding="utf8")
            files = [ipa.name, "BUILD-INFO", "INSTALL.txt"]
            (stage / "SHA256SUMS").write_text("".join(f"{digest((stage / name).read_bytes())}  {name}\n" for name in files), encoding="utf8")
            subprocess.run(["shasum", "-a", "256", "-c", "SHA256SUMS"], cwd=stage, check=True, timeout=120)
        print(out)
    if device:
        install_candidate(out, revision, settings, config, device)


if __name__ == "__main__":
    try:
        main()
    except (KeyError, StopIteration, ValueError, OSError, subprocess.SubprocessError) as exc:
        sys.exit(f"Local device export stopped: {exc}")
