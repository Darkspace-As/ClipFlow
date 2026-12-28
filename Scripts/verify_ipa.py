"""Read back ClipFlow's unsigned device IPA. Python 3 standard library only."""
import argparse
import hashlib
import json
import plistlib
import re
import stat
import struct
import uuid
from pathlib import Path, PurePosixPath
from zipfile import ZipFile

ROOT = Path(__file__).resolve().parents[1]
APP = "Payload/ClipFlow.app/"
SHARE = APP + "PlugIns/ClipFlowShare.appex/"
WIDGET = APP + "PlugIns/ClipFlowWidget.appex/"
APP_SETTINGS = {"DriveAppID": "DRIVE_APP_ID", "ClipFlowTraktClientID": "CLIPFLOW_TRAKT_CLIENT_ID",
                "ClipFlowICloudContainer": "CLIPFLOW_ICLOUD_CONTAINER"}


def check(ok, message):
    if not ok:
        raise ValueError(message)


def digest(data):
    return hashlib.sha256(data).hexdigest()


def version(value):
    return (value >> 16, (value >> 8) & 255, value & 255)


def device_binary(binary, minimum, signed=False):
    # Thin arm64 only, as selected by the candidate builder. Mach-O constants
    # from Apple's mach-o/loader.h. An arm64 simulator has platform 7, not 2.
    magic, cpu, _, kind, count, size, _, _ = struct.unpack_from("<8I", binary)
    check((magic, cpu, kind) == (0xfeedfacf, 0x0100000c, 2), "expected arm64 MH_EXECUTE")
    offset, end = 32, 32 + size
    check(end <= len(binary) and 0 < count <= size // 8, "invalid load command region")
    builds = []
    build_uuid = None
    signatures = 0
    for _ in range(count):
        cmd, length = struct.unpack_from("<II", binary, offset)
        check(length >= 8 and offset + length <= end, "invalid Mach-O command")
        if cmd == 0x1b:  # LC_UUID identifies the matching crash symbols.
            check(length == 24 and build_uuid is None, "invalid LC_UUID")
            build_uuid = str(uuid.UUID(bytes=binary[offset + 8:offset + 24])).upper()
        if cmd == 0x1d:
            signatures += 1
        if cmd == 0x32:  # LC_BUILD_VERSION
            check(length >= 24, "invalid LC_BUILD_VERSION")
            platform, minos, sdk = struct.unpack_from("<III", binary, offset + 8)
            check(platform == 2, "Mach-O platform is not iOS device")
            check(version(minos) == minimum, "Mach-O minimum OS mismatch")
            builds.append(".".join(map(str, version(sdk))))
        offset += length
    check(signatures == int(signed), "unexpected LC_CODE_SIGNATURE count")
    check(offset == end and len(builds) == 1, "missing or ambiguous LC_BUILD_VERSION")
    check(b"XCTest.framework/" not in binary, "linked test framework")
    return {"arch": "arm64", "LC_BUILD_VERSION": "iOS (2)", "sdk": builds[0],
            "uuid": build_uuid, "bytes": len(binary), "sha256": digest(binary)}


def check_app_permissions(info):
    for key in ("NSCameraUsageDescription", "NSPhotoLibraryAddUsageDescription", "NSFaceIDUsageDescription"):
        check(isinstance(info.get(key), str) and info[key].strip() and "$(" not in info[key],
              f"missing or unresolved app permission purpose: {key}")


def check_runtime_settings(info, settings):
    # Config/Local.xcconfig is intentionally not versioned. A commit match
    # alone must not permit installing a kit exported with another configuration.
    for field, setting in APP_SETTINGS.items():
        check(info.get(field, "") == settings.get(setting, ""),
              f"{field} differs from current settings. Preserve the old kit and rebuild.")
    check(any("clipflow" in item.get("CFBundleURLSchemes", []) for item in info.get("CFBundleURLTypes", [])),
          "missing clipflow URL scheme")


def check_document_handling(info):
    expected = {"net.daringfireball.markdown", "public.plain-text", "public.zip-archive", "com.adobe.pdf"}
    types = {kind for doc in info.get("CFBundleDocumentTypes", [])
             if doc.get("CFBundleTypeRole") == "Viewer" and doc.get("LSHandlerRank") == "Alternate"
             for kind in doc.get("LSItemContentTypes", [])}
    check(expected <= types and info.get("LSSupportsOpeningDocumentsInPlace") is True,
          "missing Files document handlers")
    check(any(item.get("UTTypeIdentifier") == "net.daringfireball.markdown" and
              {"md", "markdown"} <= set(item["UTTypeTagSpecification"]["public.filename-extension"])
              for item in info.get("UTImportedTypeDeclarations", [])), "missing Markdown file extensions")
    check(info.get("UIFileSharingEnabled") and info.get("LSSupportsOpeningDocumentsInPlace"), "Files integration missing")


def source_settings():
    config = (ROOT / "Config/Project.xcconfig").read_text(encoding="utf-8")
    settings = dict(re.findall(r"^(\w+)\s*=[ \t]*(.*)$", config, re.M))
    project = (ROOT / "ClipFlow.xcodeproj/project.pbxproj").read_text(encoding="utf-8")
    for target in ("ClipFlow", "ClipFlowShare", "ClipFlowWidget"):
        release = next(line for line in project.splitlines() if "/* " + target + "Release */" in line)
        path = "Widget/ClipFlowWidget.entitlements" if target == "ClipFlowWidget" else "Config/ClipFlow.entitlements"
        expected = path
        if target == "ClipFlow":
            check(settings.get("CLIPFLOW_APP_ENTITLEMENTS") == path, "default app signing template")
            check(settings.get("CLIPFLOW_ICLOUD_CONTAINER") == "", "iCloud must be opt-in")
            expected = '"$(CLIPFLOW_APP_ENTITLEMENTS)"'
        check(f"CODE_SIGN_ENTITLEMENTS = {expected};" in release, target + " entitlements")
        template = plistlib.loads((ROOT / path).read_bytes())
        check(template["com.apple.security.application-groups"] == ["$(CLIP_GROUP)"], target + " App Group template")
        if target == "ClipFlowWidget":
            check(template["com.apple.developer.default-data-protection"] == "NSFileProtectionComplete",
                  "widget lock-screen protection template")
    return settings


def verify(path, revision, number, *, development=None):
    config = source_settings()
    signed = development is not None
    if signed:
        config.update(development)
    identifier = config["BASE_BUNDLE_ID"]
    group = config["CLIP_GROUP"].replace("$(BASE_BUNDLE_ID)", identifier)
    minimum = config["IPHONEOS_DEPLOYMENT_TARGET"]
    marketing = config["MARKETING_VERSION"]
    check(re.fullmatch("[0-9a-f]{40}", revision) and re.fullmatch("[1-9][0-9]*", number), "build provenance")
    check(group.startswith("group.") and "$" not in group, "group identifier")
    metadata = {"revision": revision, "configuration": "Release", "sdk": "iphoneos",
                "destination": "generic/platform=iOS", "signing": "unsigned", "installable": False,
                "version": marketing, "build": number, "minimumOS": minimum,
                "appGroupRequested": group, "appGroupGrant": "not signed or verified",
                "drive115": "unconfigured", "executables": {}}
    if signed:
        metadata.update(signing="development (pending codesign verification)", drive115="unconfigured")
    script = (ROOT / "Share/Preprocess.js").read_bytes().replace(b"\r\n", b"\n")
    with ZipFile(path) as archive:
        entries = archive.namelist()
        check(len(entries) == len(set(n.casefold() for n in entries)), "duplicate entries")
        for entry in entries:
            included = entry.startswith(APP) or (signed and (entry in ("Payload/", APP + "PlugIns/") or entry.startswith("SwiftSupport/")))
            check(included and "\\" not in entry and ".." not in PurePosixPath(entry).parts, entry)
            check(not stat.S_ISLNK(archive.getinfo(entry).external_attr >> 16), "symbolic link")
            check(not re.search(r"(?i)(\.xctest|uitests|xctest|simulator|\.debug\.dylib|__preview|\.p12)", entry), entry)
            if not signed:
                check(not re.search(r"(?i)(_codesignature|\.mobileprovision)", entry), entry)
            if "PlugIns/" in entry and not (signed and entry == APP + "PlugIns/"):
                check(entry.count("PlugIns/") == 1 and entry.startswith((SHARE, WIDGET)), "unexpected plugin")
        check(archive.testzip() is None, "IPA CRC")
        # Inventory what actually shipped. Presence does not attest compliance.
        manifests = sorted(n for n in entries if n.endswith("/PrivacyInfo.xcprivacy"))
        for manifest in manifests:
            check(isinstance(plistlib.loads(archive.read(manifest)), dict), f"invalid {manifest}")
        metadata["privacyManifests"] = manifests
        for base, name, suffix, kind in [(APP, "ClipFlow", "", "APPL"), (SHARE, "ClipFlowShare", ".Share", "XPC!"),
                                         (WIDGET, "ClipFlowWidget", ".Widget", "XPC!")]:
            info = plistlib.loads(archive.read(base + "Info.plist"))
            required = {"CFBundleIdentifier": identifier + suffix, "CFBundleExecutable": name,
                        "CFBundlePackageType": kind, "CFBundleShortVersionString": marketing,
                        "CFBundleVersion": number, "MinimumOSVersion": minimum, "GroupIdentifier": group,
                        "ClipFlowRevision": revision, "ClipFlowConfiguration": "Release",
                        "DTPlatformName": "iphoneos", "CFBundleSupportedPlatforms": ["iPhoneOS"]}
            for key, value in required.items():
                check(info.get(key) == value, f"{name} {key}: {info.get(key)!r} != {value!r}")
            check(info["DTSDKName"].startswith("iphoneos"), "wrong SDK")
            check(sorted(info["UIDeviceFamily"]) == [1, 2], "iPhone and iPad required")
            if base in (APP, SHARE):
                check(archive.read(base + "Preprocess.js").replace(b"\r\n", b"\n") == script and script, "Preprocess.js")
            executable = archive.getinfo(base + name)
            check(executable.external_attr >> 16 & 0o111, "missing executable permission")
            details = device_binary(archive.read(executable), tuple(map(int, (minimum + ".0").split(".")[:3])), signed)
            metadata["executables"][name] = dict(details, bundleID=identifier + suffix,
                                                path=base + name, families=["iPhone", "iPad"])
            if base == SHARE:
                ext = info["NSExtension"]
                check(ext["NSExtensionPointIdentifier"] == "com.apple.share-services", "share services")
                check(ext["NSExtensionPrincipalClass"] == "ClipFlowShare.ShareViewController", "principal class")
                attrs = ext["NSExtensionAttributes"]
                check(attrs["NSExtensionJavaScriptPreprocessingFile"] == "Preprocess", "share preprocessing")
                expected_rules = plistlib.loads((ROOT / "Share/Info.plist").read_bytes())["NSExtension"]["NSExtensionAttributes"]
                check(attrs["NSExtensionActivationRule"] == expected_rules["NSExtensionActivationRule"],
                      "share activation rules differ from source")
            elif base == WIDGET:
                ext = info["NSExtension"]
                check(ext["NSExtensionPointIdentifier"] == "com.apple.widgetkit-extension", "widget point")
                check("NSExtensionPrincipalClass" not in ext, "unexpected widget principal class")
                metadata["widgetDataProtectionRequested"] = "NSFileProtectionComplete"
            else:
                if signed:
                    if info.get("DriveAppID"):
                        metadata["drive115"] = "configured, authorization not verified"
                else:
                    check(not info.get("DriveAppID"), "unexpected 115 configuration")
                check_runtime_settings(info, config)
                check_app_permissions(info)
                check_document_handling(info)
                check(archive.getinfo(APP + "Assets.car").file_size > 0, "empty asset catalog")
                icons = []
                for key in ("CFBundleIcons", "CFBundleIcons~ipad"):
                    primary = info[key]["CFBundlePrimaryIcon"]
                    check(primary.get("CFBundleIconName") == "AppIcon", key)
                    icons.extend(primary.get("CFBundleIconFiles", []))
                pngs = [n for n in entries if n.endswith(".png") and any(n.startswith(APP + i) for i in icons)]
                check(pngs and all(archive.read(n).startswith(b"\x89PNG\r\n\x1a\n") for n in pngs), "missing app icons")
                metadata["iconFiles"] = pngs
                check(archive.read(APP + "THIRD_PARTY_NOTICES.md").replace(b"\r\n", b"\n") ==
                      (ROOT / "THIRD_PARTY_NOTICES.md").read_bytes().replace(b"\r\n", b"\n"), "license notices")
    check(len({item["sdk"] for item in metadata["executables"].values()}) == 1,
          "mixed SDKs across the app and extensions")
    metadata["preprocessSHA256"] = digest(script)
    metadata["ipa"] = {"name": path.name, "bytes": path.stat().st_size, "sha256": digest(path.read_bytes())}
    return metadata


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("ipa", type=Path)
    parser.add_argument("--revision", required=True)
    parser.add_argument("--build", required=True)
    args = parser.parse_args()
    print(json.dumps(verify(args.ipa, args.revision, args.build), indent=2))
