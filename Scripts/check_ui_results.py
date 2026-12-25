"""Read the requested UI cases back from a local xcresult, not the build log."""
import json
import re
import subprocess
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]


def check_cases(tree):
    source = (ROOT / "UITests/ClipFlowUITests.swift").read_text(encoding="utf8")
    required = set(re.findall(r"\bfunc\s+(test\w+)\s*\(\s*\)", source))
    if not required:
        raise ValueError("No UI tests found in the target")
    passed = set()

    def visit(node):
        if node.get("nodeType") == "Test Case":
            name = node.get("name", "")
            if node.get("result") != "Passed":
                raise ValueError(f"UI case did not pass: {name}")
            passed.update(re.findall(r"\btest\w+\b", name))
        for child in node.get("children", []):
            visit(child)

    for node in tree["testNodes"]:
        visit(node)
    if required - passed:
        raise ValueError(f"Missing successful UI cases: {sorted(required - passed)}")
    return sorted(required)


def main(bundle, revision):
    tool = ["xcrun", "xcresulttool"]
    raw = subprocess.check_output([*tool, "get", "test-results", "tests", "--path", bundle], timeout=90)
    cases = check_cases(json.loads(raw))
    attachments = bundle.with_suffix(".attachments")
    subprocess.run([*tool, "export", "attachments", "--path", bundle, "--output-path", attachments],
                   timeout=180, check=True)
    images = []
    for entry in attachments.rglob("*"):
        if not entry.is_file():
            continue
        with entry.open("rb") as f:
            head = f.read(16)
        if head.startswith((b"\x89PNG\r\n\x1a\n", b"\xff\xd8\xff")) or head[4:11] == b"ftyphei":
            images.append(entry.relative_to(attachments).as_posix())
    if not images:
        raise ValueError(f"UI ran but no image attachments exported. Inspect {bundle}")
    report = dict(revision=revision, simulatorFamily=bundle.stem, deviceTested=False,
                  passed=cases, imageAttachments=sorted(images))
    output = bundle.with_suffix(".ui.json")
    output.write_text(json.dumps(report, indent=2) + "\n", encoding="utf8")
    print(f"{output}: {len(cases)} UI cases passed, {len(images)} images in {attachments}")


if __name__ == "__main__":
    try:
        main(Path(sys.argv[1]), sys.argv[2])
    except (KeyError, ValueError, OSError, subprocess.SubprocessError) as exc:
        sys.exit(f"Check the local xcresult: {exc}")
