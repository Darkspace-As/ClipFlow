"""Check downloaded unsigned kit against a checkout without executing its binaries."""
import argparse
import json
from pathlib import Path
import plistlib
import struct
import sys
import tempfile
import zlib
from zipfile import ZipFile, ZipInfo

sys.path.insert(0, str(Path(__file__).resolve().parents[2] / "Scripts"))
from verify_ipa import APP, SHARE, verify, check, digest  # noqa: E402


def icon_size(png):
    # Xcode can optimize the PNGs with a CgBI chunk before IHDR.
    offset, chunks, pixels = 8, [], []
    check(png.startswith(b"\x89PNG\r\n\x1a\n"), "icon signature")
    width, height, bits, color = 0, 0, 0, 0
    while offset < len(png):
        size, name = struct.unpack_from(">I4s", png, offset)
        data = png[offset+8:offset+8+size]
        expected, = struct.unpack_from(">I", png, offset+8+size)
        check(zlib.crc32(name + data) == expected, "icon CRC")
        if name == b"IHDR":
            width, height, bits, color = struct.unpack_from(">IIBB", data)
        if name == b"IDAT":
            pixels.append(data)
        offset += 12 + size
        chunks.append(name)
    check(chunks[-1] == b"IEND" and 0 < width == height <= 1024 and bits == 8 and color in (2, 6), "icon format")
    length = height * (1 + width * (4 if color == 6 else 3))
    decoder = zlib.decompressobj(-15 if b"CgBI" in chunks else 15)
    raw = decoder.decompress(b"".join(pixels), length + 1)
    check(decoder.eof and len(raw) == length, "icon data")
    return width


def as_simulator(data):
    # Change only LC_BUILD_VERSION.platform on an in-memory test copy.
    result = bytearray(data)
    offset = 32
    for _ in range(struct.unpack_from("<I", data, 16)[0]):
        command, size = struct.unpack_from("<II", data, offset)
        if command == 0x32:
            struct.pack_into("<I", result, offset + 8, 7)
            return result
        offset += size
    raise ValueError("Missing device build command")


def negative_tests(ipa, revision, build):
    with ZipFile(ipa) as source, tempfile.TemporaryDirectory() as temporary:
        changes = {
            "arm64 simulator main": (APP + "ClipFlow", as_simulator),
            "arm64 simulator extension": (SHARE + "ClipFlowShare", as_simulator),
            "missing share executable": (SHARE + "ClipFlowShare", None),
            "missing Safari script": (SHARE + "Preprocess.js", None),
            "missing asset catalog": (APP + "Assets.car", None),
            "wrong group": (SHARE + "Info.plist",
                            lambda b: plistlib.dumps(dict(plistlib.loads(b), GroupIdentifier="group.invalid"))),
            "debug configuration": (APP + "Info.plist",
                                    lambda b: plistlib.dumps(dict(plistlib.loads(b), ClipFlowConfiguration="Debug"))),
        }
        temp = Path(temporary) / "test.ipa"
        for label, (target, mutate) in changes.items():
            with ZipFile(temp, "w") as test:
                for name in source.namelist():
                    data = source.read(name)
                    if name == target:
                        if mutate is None:
                            continue
                        data = mutate(data)
                    entry = ZipInfo(name)
                    entry.external_attr = source.getinfo(name).external_attr
                    test.writestr(entry, data)
            try:
                verify(temp, revision, build)
            except (ValueError, KeyError) as error:
                print("REJECTED", label, error)
            else:
                raise ValueError("Control accepted: " + label)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("directory", type=Path)
    parser.add_argument("--revision", required=True)
    parser.add_argument("--run", type=int, required=True)
    parser.add_argument("--build", required=True)
    parser.add_argument("--attempt", type=int, default=1)
    parser.add_argument("--negative-tests", action="store_true")
    args = parser.parse_args()
    folder = args.directory
    ipa = folder / "ClipFlow-unsigned.ipa"
    checksums = "".join(f"{digest((folder / name).read_bytes())}  {name}\n"
                        for name in [ipa.name, "BUILD-INFO", "INSTALL.txt"])
    check((folder / "SHA256SUMS").read_text(encoding="ascii") == checksums, "SHA256SUMS")
    report = json.loads((folder / "BUILD-INFO").read_text(encoding="utf-8"))
    root = "https://github.com/Darkspace-As/ClipFlow"
    check(report["commit"] == f"{root}/commit/{args.revision}", "commit")
    check(report["run"] == f"{root}/actions/runs/{args.run}/attempts/{args.attempt}", "attempt")
    observed = verify(ipa, args.revision, args.build)
    for field, data in observed.items():
        check(report[field] == data, field)
    with ZipFile(ipa) as archive:
        sizes = {icon_size(archive.read(path)) for path in observed["iconFiles"]}
        check({120, 152}.issubset(sizes), "phone and tablet icons")
        print("Icon sizes", sorted(sizes))
    print("PASS", report["run"], report["ipa"])
    if args.negative_tests:
        negative_tests(ipa, args.revision, args.build)


if __name__ == "__main__":
    main()
