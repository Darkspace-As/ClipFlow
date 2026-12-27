"""Validate the four-by-four icon catalog before packaging and inside an IPA."""
from pathlib import Path
from zipfile import ZipFile
import hashlib
import json
import plistlib
import re
import struct
import sys

root = Path(__file__).resolve().parents[1]
assets = root / "App/Assets.xcassets"
project = (root / "ClipFlow.xcodeproj/project.pbxproj").read_text()
swift = (root / "App/Appearance.swift").read_text()
names = ["Flow%02d" % i for i in range(16)]
settings = re.findall(r'ASSETCATALOG_COMPILER_ALTERNATE_APPICON_NAMES = "([^"]+)";', project)
assert len(settings) == 2 and all(s.split() == names[1:] for s in settings)
assert re.findall(r'\.init\((\d+),"', swift) == [str(i) for i in range(16)]
for family in ["minimal", "vivid", "pastel", "geometry"]:
    row = next(line for line in swift.splitlines() if "case ." + family + ":" in line)
    assert row.count(".init(") == 4
for preview in (False, True):
    hashes = set()
    for i, name in enumerate(names):
        folder = assets / (name + ".imageset" if preview else (name if i else "AppIcon") + ".appiconset")
        item, = json.loads((folder / "Contents.json").read_text())["images"]
        data = (folder / item["filename"]).read_bytes()
        assert data.startswith(b"\x89PNG\r\n\x1a\n")
        dim = 240 if preview else 1024
        assert struct.unpack(">II",data[16:24]) == (dim,dim)
        assert data[25] in (2,3) and b"tRNS" not in data
        hashes.add(hashlib.sha256(data).digest())
    assert len(hashes) == 16
print("PASS · 4 collections, 16 opaque icons, 16 unique previews, both build configurations")
if len(sys.argv) > 1:
    with ZipFile(sys.argv[1]) as ipa:
        info = plistlib.loads(ipa.read("Payload/ClipFlow.app/Info.plist"))
        for k in ["CFBundleIcons","CFBundleIcons~ipad"]:
            icons = info[k]
            assert icons["CFBundlePrimaryIcon"]["CFBundleIconName"] == "AppIcon"
            assert set(icons["CFBundleAlternateIcons"]) == set(names[1:]), k
            print("PASS ·", k, "primary + 15 alternate icons")
