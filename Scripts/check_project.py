"""Check source membership and app extension wiring. Does not compile or sign iOS."""
import plistlib
import re
from xml.etree import ElementTree

from verify_ipa import ROOT, check_app_permissions, check_document_handling, source_settings

project = ROOT / "ClipFlow.xcodeproj"
text = (project / "project.pbxproj").read_text(encoding="utf-8")
ids = re.findall(r"^\s*([A-F0-9]{24}) (?:/\* .*? \*/ )?= (.*)$", text, re.M)
objects = dict(ids)


def require(condition, message):
    if not condition:
        raise SystemExit(message)


def field(key, name):
    match = re.search(r"\b" + name + r" = (.*?);", objects[key])
    require(match, key + " missing " + name)
    return match[1].strip('"')


def references(key, name):
    return re.findall(r"\b[A-F0-9]{24}\b", field(key, name))


def phases(name, kind):
    target = next(key for key, line in ids if "isa = PBXNativeTarget;" in line and field(key, "name") == name)
    names = []
    for phase in references(target, "buildPhases"):
        if field(phase, "isa") == kind:
            names += [field(field(build, "fileRef"), "path") for build in references(phase, "files")]
    require(len(set(names)) == len(names), name + " duplicates " + kind)
    return set(names)


require(len(ids) == len(objects), "duplicate Xcode object")
scheme = ElementTree.parse(project / "xcshareddata/xcschemes/ClipFlow.xcscheme")
for ref in scheme.findall(".//BuildableReference"):
    require(field(ref.get("BlueprintIdentifier"), "name") == ref.get("BlueprintName"), "invalid scheme reference")
for action, config in (("TestAction","Debug"), ("LaunchAction","Debug"), ("ArchiveAction","Release")):
    require(scheme.find(action).get("buildConfiguration") == config, "wrong " + action + " configuration")
archived = [entry.find("BuildableReference").get("BlueprintName")
            for entry in scheme.findall(".//BuildActionEntry") if entry.get("buildForArchiving") == "YES"]
require(archived == ["ClipFlow"], "archive scheme must select only the app and its target dependencies")
source_settings()
cloud = plistlib.loads((ROOT / "Config/ClipFlow-iCloud.entitlements").read_bytes())
require(cloud.get("com.apple.security.application-groups") == ["$(CLIP_GROUP)"], "iCloud App Group")
require(cloud.get("com.apple.developer.icloud-services") == ["CloudDocuments"], "iCloud service")
for suffix in ("icloud", "ubiquity"):
    key = f"com.apple.developer.{suffix}-container-identifiers"
    require(cloud.get(key) == ["$(CLIPFLOW_ICLOUD_CONTAINER)"], "missing iCloud configuration")
for target, directory in [("ClipFlow", "App"), ("ClipFlowShare", "Share"),
                          ("ClipFlowWidget", "Widget"), ("ClipFlowUITests", "UITests")]:
    expected = {p.relative_to(ROOT).as_posix() for p in (ROOT / directory).rglob("*.swift")}
    if target == "ClipFlowWidget":
        expected.add("App/LaunchIntent.swift")
    actual = phases(target, "PBXSourcesBuildPhase")
    require(actual == expected, f"{target} membership differs: {actual ^ expected}")
    if directory != "UITests":
        info = plistlib.loads((ROOT / directory / "Info.plist").read_bytes())
        if directory == "App":
            check_app_permissions(info)
            check_document_handling(info)
            require(info.get("ClipFlowICloudContainer") == "$(CLIPFLOW_ICLOUD_CONTAINER)", "app iCloud key")
        require(info["GroupIdentifier"] == "$(CLIP_GROUP)", target + " app group mismatch")
    native = next(key for key, line in ids if "isa = PBXNativeTarget;" in line and field(key, "name") == target)
    if directory == "App":
        dependencies = {field(field(ref, "target"), "name") for ref in references(native, "dependencies")}
        require({"ClipFlowShare","ClipFlowWidget"} <= dependencies, "missing extension build dependency")
        copies = [phase for phase in references(native, "buildPhases")
                  if field(phase, "isa") == "PBXCopyFilesBuildPhase"]
        require(len(copies) == 1 and field(copies[0], "dstSubfolderSpec") == "13", "expected PlugIns destination")
    if directory != "UITests":
        profile = {"App": "APP", "Share": "SHARE", "Widget": "WIDGET"}[directory]
        for config in references(field(native, "buildConfigurationList"), "buildConfigurations"):
            require(f'"PROVISIONING_PROFILE_SPECIFIER[sdk=iphoneos*]" = "$(CLIPFLOW_{profile}_PROFILE)";'
                    in objects[config], f"{target} must use its own device profile")
        products = set(references(native, "packageProductDependencies"))
        linked = {field(item, "productRef") for phase in references(native, "buildPhases")
                  if field(phase, "isa") == "PBXFrameworksBuildPhase" for item in references(phase, "files")}
        modules = {field(ref, "productName") for ref in products}
        required = {"ClipCore", "Intake"} if directory == "App" else {"Intake"}
        require(products == linked and modules == required, f"{target} package links: {modules}")
    print(f"{target} · {len(actual)} Swift files")
require(phases("ClipFlow", "PBXCopyFilesBuildPhase") == {"ClipFlowShare.appex", "ClipFlowWidget.appex"},
        "check embedded extensions")
for target in ("ClipFlow", "ClipFlowShare"):
    require("Share/Preprocess.js" in phases(target, "PBXResourcesBuildPhase"), "missing Preprocess.js")
require("App/Assets.xcassets" in phases("ClipFlow", "PBXResourcesBuildPhase"), "missing assets")
print("PASS · scheme, sources, embedded products, groups and resources")
