"""Check source membership and app extension wiring. Does not compile or sign iOS."""
import plistlib
import re
from xml.etree import ElementTree

from verify_ipa import ROOT, source_settings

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
source_settings()
for target, directory in [("ClipFlow", "App"), ("ClipFlowShare", "Share"),
                          ("ClipFlowWidget", "Widget"), ("ClipFlowUITests", "UITests")]:
    expected = {p.relative_to(ROOT).as_posix() for p in (ROOT / directory).rglob("*.swift")}
    if target == "ClipFlowWidget":
        expected.add("App/LaunchIntent.swift")
    actual = phases(target, "PBXSourcesBuildPhase")
    require(actual == expected, f"{target} membership differs: {actual ^ expected}")
    if directory != "UITests":
        info = plistlib.loads((ROOT / directory / "Info.plist").read_bytes())
        require(info["GroupIdentifier"] == "$(CLIP_GROUP)", target + " app group mismatch")
    print(f"{target} · {len(actual)} Swift files")
require(phases("ClipFlow", "PBXCopyFilesBuildPhase") == {"ClipFlowShare.appex", "ClipFlowWidget.appex"},
        "check embedded extensions")
for target in ("ClipFlow", "ClipFlowShare"):
    require("Share/Preprocess.js" in phases(target, "PBXResourcesBuildPhase"), "missing Preprocess.js")
require("App/Assets.xcassets" in phases("ClipFlow", "PBXResourcesBuildPhase"), "missing assets")
print("PASS · scheme, sources, embedded products, groups and resources")
