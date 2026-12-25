"""Regenerate the public sample matrix from the app definitions and manually reviewed observations."""
import argparse
import csv
import hashlib
import io
import json
import re
from collections import Counter
from pathlib import Path
from urllib.parse import quote, urlsplit

if __package__:
    from .public_samples import history, reserve
else:
    from public_samples import history, reserve

ROOT = Path(__file__).resolve().parents[1]
OUTPUT = ROOT / "docs/platforms"
STATES = "未开始 已识别 基础适配待验证 基础适配已验证 部分可用 需授权 受限阻塞 深度适配完成".split()
HEADER = ("编号 平台 平台ID 域名 短链 默认类型 样本类型 入口 分享接收 链接识别 稳定ID 标题 正文或说明 作者 "
          "发布原文时间 图片引用 实存图片 视频作品链接 原评论实取 Markdown与ZIP 样本 预期关键词 日期 批次 测试方式 "
          "结果 状态 阻塞原因 后续 缺口复查 主动收录验证 主动样本 摘录出处 命中词 选文或坐标字符 附件数 实存字节 主动输入复核日期 主动输入限制与依据 "
          "前轮复查日期 前轮入口 前轮样本 核对词或文件SHA256 前轮分区字数 前轮文档字节 前轮结果与限制 "
          "主证据类型 28项轮换日期 28项轮换地址 历史HTML出处 解压HTML校验SHA256 文件单独导入 订阅地址 订阅校验SHA256 28项轮换结果与限制 "
          "48项复核日期 48项复核前主证据 48项复核路径 48项复核地址 48项回放文件SHA256 48项历史HTML出处 48项独立导入 48项直连与限制 "
          "39项日期 39项前主证据 39项路径 39项地址 39项回放文件SHA256 39项历史HTML出处 39项独立导入 39项直连与限制 "
          "38项日期 38项前主证据 38项路径 38项地址 38项回放文件SHA256 38项历史HTML出处 38项独立导入 38项直连与限制 "
          "37项日期 37项前主证据 37项路径 37项地址 37项附加验证 37项附加出处 37项回放文件SHA256 37项直连与限制 "
          "作品复核日期 作品复核前主证据 作品复核路径 作品复核地址 作品回放SHA256 作品历史HTML出处 作品独立导入 作品直连与限制 "
          "移动复核日期 移动复核前主证据 移动复核路径 移动复核地址 移动回放SHA256 移动附加验证 移动附加出处 移动直连与限制 "
          "嵌入复核日期 嵌入复核前主证据 嵌入复核路径 嵌入复核地址 嵌入回放SHA256 补充实测地址 补充回放SHA256 嵌入直连与限制 "
          "署名复核日期 署名复核前主证据 署名复核路径 署名复核地址 署名回放SHA256 署名历史HTML出处 署名独立导入 署名直连与限制 "
          "平台直连范围 本轮日期 本轮主类型请求 本轮主类型地址 补充直连类型 补充直连样本 补充标题核对 补充正文 补充作者 补充时间 补充图片实存 "
          "补充ZIP与独立导入 补充原页SHA256 本轮辅助回放 本轮直连与限制 "
          "社区轮换日期 社区轮换结果 社区轮换请求 社区轮换原页SHA256 补充回复数 社区轮换说明 "
          "链接核对结果 核对回放SHA256 分类型历史说明 分享入队证据 分享入队地址 分享入队回放SHA256 回放另行联网实存 回放图片字节 回放图片角色").split()
assert len(set(HEADER)) == len(HEADER)
SHARE_TYPES = {"excerpt":"公开选文", "shot":"选文及截图", "file":"选文及文件", "pin":"分享地点坐标"}


def read():
    source = (ROOT / "Sources/ClipCore/PlatformRegistry.swift").read_text(encoding="utf8")
    definitions = {}
    for line in source.splitlines():
        match = re.fullmatch(r"\s*\.init\((\d+, .*)\),", line)
        if match:
            n, *fields = json.loads("[" + match[1] + "]")
            assert n not in definitions and len(fields) == 7
            definitions[n] = fields
    assert list(definitions) == list(range(1, 121))
    assert len(set(x[0] for x in definitions.values())) == 120
    samples, checks = {}, {}
    for path in sorted((OUTPUT / "samples").glob("*.tsv")):
        for line in path.read_text(encoding="utf8").splitlines():
            n, url, key = line.split("\t")
            assert int(n) not in samples
            samples[int(n)] = url, key
    assert set(samples) == set(definitions)
    for path in sorted((OUTPUT / "checks").glob("*.jsonl")):
        for line in path.read_text(encoding="utf8").splitlines():
            record = json.loads(line)
            n = record["number"]
            assert n not in checks and record["platform"] == definitions[n][0]
            assert record["date"] and record["note"]
            assert samples[n] == (record.get("sample", "-"), record.get("expected", "-"))
            if record.get("replayLength") is not None:
                assert record.get("replay") and record.get("saved", 0) > 0 and record["replayLength"] > 0
            if record.get("review"):
                assert record["transport"] in {"html", "offline", "offline-oembed", "oembed", "api", "offline-api", "rendered", "rss", "atom"}
                assert record["zip"] and (record["title"] or record["body"])
                assert record["length"] > 0 and record["result"] in {"部分取得", "已保存"}
            checks[n] = path.stem, record
    assert set(checks) == set(definitions)
    return definitions, samples, checks


def share_reports(folder=None):
    """A local selection does not change the original extraction evidence."""
    definitions, _, checks = read()
    rows = {}
    for line in (OUTPUT / "SHARE_CHECKS.jsonl").read_text(encoding="utf8").splitlines():
        row = json.loads(line)
        n = row["number"]
        assert n not in rows and row["platform"] == definitions[n][0]
        assert row["date"] and row["note"]
        rows[n] = row
        if "report" not in row:
            continue
        item = row["report"]
        assert checks[n][1]["transport"] != "synthetic"
        assert item["number"] == n and item["platform"] == row["platform"]
        assert item["transport"] == ("shared-url" if row["input"] == "pin" else "excerpt")
        assert item["zip"] and item["body"] and item["length"] > 0 and item["network"] is False
        assert item["result"] == "部分取得" and row["expected"] and row["input"] in SHARE_TYPES
        assert row["sample"].startswith(("https://", "http://"))
        assert not row["via"] or row["via"].startswith("https://")
        assert (item["attachments"] > 0) == (item["localBytes"] > 0) == (row["input"] in {"shot", "file"})
        if folder:
            report = folder / f"{n}.json"
            if not report.is_file() or json.loads(report.read_text(encoding="utf8")) != item:
                raise SystemExit(f"Shared input mismatch: {n}")
    if folder:
        print("Local inputs OK:", sum("report" in r for r in rows.values()))
    return rows


ROUND_ROUTES = {"provided":"本人提供 · 模拟", "blocked":"未获原页", "rendered":"实页 DOM 回放",
                "pdf":"Swift 直连 PDF 原件", "readable":"原站公开文本投影回放"}


def round_reports(folder=None):
    """Keep prior observations independent from later HTML and feed results."""
    definitions, _, _ = read()
    # Tencent Video's earlier browser DOM must remain reproducible when the
    # main sample switches to a different mobile video.
    _, checks = embed_reports()
    history = share_reports()
    rows = {}
    for line in (OUTPUT / "ROUND_CHECKS.jsonl").read_text(encoding="utf8").splitlines():
        row = json.loads(line)
        n, route = row["number"], row["route"]
        assert n not in rows and row["platform"] == definitions[n][0]
        assert route in ROUND_ROUTES and row["date"] and row["note"]
        original = checks[n][1]
        assert (route == "provided") == (original["transport"] == "synthetic")
        rows[n] = row
        if route in {"provided", "blocked"}:
            assert "report" not in row
            continue
        item = row["report"]
        assert item["number"] == n and item["platform"] == row["platform"]
        assert item["transport"] == route and item["zip"] and not item["attempted"]
        assert row["sample"].startswith("https://") and row["expected"]
        if route == "pdf":
            assert item["localBytes"] > 0
            assert re.fullmatch("[0-9a-f]{64}",row["expected"]) and item["sha256"] == row["expected"]
            suffix = "live"
        elif route == "readable":
            assert item["length"] > 0 and item["body"]
            assert item["result"] == "部分取得" and row["lines"] > 0
            assert re.fullmatch("[0-9a-f]{64}",row["sourceSHA256"])
            suffix = "text"
        else:
            assert original["review"] and original["transport"] == "rendered"
            assert all(row[k] == original[k] for k in ("sample","expected"))
            assert all(item[k] == original[k] for k in item if k not in ("attempted","saved"))
            suffix = "render"
        if folder:
            file = folder / f"{n}-{suffix}.json"
            if not file.is_file() or json.loads(file.read_text(encoding="utf8")) != item:
                raise SystemExit(f"Round report mismatch: {n}")
            if route == "readable":
                raw = (folder / f"{n}.txt").read_bytes()
                if hashlib.sha256(raw).hexdigest() != row["sourceSHA256"] or len(raw.split(b"\n")) != row["lines"]:
                    raise SystemExit(f"Public text mismatch: {n}")
    assert set(rows) == set(history) and len(rows) == 30
    if folder:
        print("Round reports OK:", sum("report" in r for r in rows.values()))
    return rows


CYCLE_ROUTES = {"direct":"Swift 直连通过", "archive":"历史 HTML 通过", "provided":"仅本人提供",
                "denied":"来源限制访问", "shell":"无正文或验证页", "unavailable":"未取得目标页面",
                "held":"未重试旧限制", "guarded":"地址检查中止", "local":"坐标仅本机"}


SUPPLEMENTS = {
    "raw": ("原页失败对照", "offline", "", "html"),
    "dom": ("实页 DOM 回放", "rendered", "-rendered", "html"),
    "text": ("可见文本回放", "readable", "", "txt"),
    "doc": ("主动 GPX 文件导入", "gpx-file", "", "gpx"),
}


def caption_reports(folder=None):
    return review_rotation("CAPTION", read()[2], 33, 115, folder)


def embed_reports(folder=None):
    _, previous = caption_reports()
    return review_rotation("EMBED", previous, 35, 114, folder)


def mobile_reports(folder=None):
    _, previous = embed_reports()
    return review_rotation("MOBILE", previous, 36, 114, folder)


def work_reports(folder=None):
    _, previous = mobile_reports()
    return review_rotation("WORK", previous, 36, 112, folder)


def path_reports(folder=None):
    _, previous = work_reports()
    return review_rotation("PATH", previous, 37, 112, folder)


def access_reports(folder=None):
    _, previous = path_reports()
    return review_rotation("ACCESS", previous, 38, 111, folder)


def cycle_reports(folder=None):
    # Reconstruct the preceding matrix even if a later sample replaced a primary report.
    _, previous = access_reports()
    return review_rotation("CYCLE", previous, 39, 108, folder)


def review_rotation(name, checks, total, reviewed, folder):
    definitions, samples, _ = read()
    rows = {}
    before = checks.copy()

    def compare(key, report):
        assert report["number"] == n and report["platform"] == row["platform"] and report["zip"]
        if folder and json.loads((folder / (key + ".json")).read_bytes()) != report:
            raise SystemExit(f"{name} report mismatch: {key}")

    def verify_source(key, source, extension="html"):
        assert source["bytes"] > 0 and re.fullmatch("[0-9a-f]{64}", source["sha256"])
        if folder:
            data = (folder / (key + "." + extension)).read_bytes()
            if len(data) != source["bytes"] or hashlib.sha256(data).hexdigest() != source["sha256"]:
                raise SystemExit(f"{name} input mismatch: {key}")

    for line in (OUTPUT / f"{name}_CHECKS.jsonl").read_text(encoding="utf8").splitlines():
        row = json.loads(line)
        n, route = row["number"], row["route"]
        assert n not in rows and row["platform"] == definitions[n][0]
        assert route in CYCLE_ROUTES and row["date"] and row["note"]
        rows[n] = row
        batch, primary = checks[n]
        prior = row.get("previous", primary)
        before[n] = batch, prior
        assert prior["platform"] == row["platform"] and prior["number"] == n
        assert bool(prior.get("review")) == (row["priorStatus"] == "基础适配已验证") == (row["before"] != "未通过")
        assert (route == "provided") == (prior["transport"] == "synthetic")
        if route in {"archive","shell","unavailable","denied"}:
            assert row.get("probes")
        for probe in row.get("probes", []):
            assert re.fullmatch(str(n) + "[a-z]?", probe["key"]) and probe["sample"].startswith("https://")
            compare(probe["key"] + "-live", probe["report"])
            failed = probe["report"]
            assert not failed["body"]
            if name == "CYCLE":
                assert not failed["title"]
            else:
                # A keyword may match the hostname in a failed preview (e.g. "trail").
                assert failed["result"] == "失败" and failed["length"] == 0 and not failed["saved"]
        if name == "CAPTION":
            assert (route == "archive") == (n == 3) and route != "direct"
            assert ("refresh" in row) == (n in {49, 50, 67})
            if n == 3:
                assert not prior.get("review") and primary["note"] == row["note"]
                assert primary["author"] and primary["time"] and primary["video"] and primary["id"]
                assert primary["length"] == 56 and primary["result"] == "部分取得"
                assert primary["images"] == 1 and not primary["saved"]
                assert any(p["sample"] == row["sample"] for p in row["probes"])
                derived = row["derivedDOM"]
                assert derived["parent"] == row["archive"]["sha256"]
                assert derived["network"] is False and derived["pageScripts"] is False
                assert (derived["sample"], derived["expected"]) == samples[n]
                verify_source("3-rendered", derived)
                view = derived["report"]
                compare("3-rendered", view)
                assert view["transport"] == "rendered" and view["length"] == 52
                assert view["body"] and view["author"] and view["video"] and view["id"]
                assert not view["time"] and not view["images"] and not view["attempted"]
            if "refresh" in row:
                # Same public HTML, better metadata. Preserve earlier asset receipts
                # and the original evidence class without relabelling a live failure.
                source, doc = row["refresh"], row["document"]
                result = source["report"]
                assert samples[n] == (source["sample"], source["expected"])
                assert row["sample"] == source["sample"] + (".html" if n == 50 else "")
                assert row["expected"] == source["expected"]
                verify_source(str(n), source)
                compare(str(n) + "-raw", result)
                compare(str(n) + "-doc", doc)
                assert result["transport"] == prior["transport"] == "offline" and prior["review"]
                assert not result["saved"] and not result["attempted"] and result["body"]
                assert result["length"] == prior.get("replayLength", prior["length"])
                assert primary == dict(prior, author=result["author"], time=result["time"],
                                       date=row["date"], note=row["note"])
                assert result["author"] == (n != 67) and result["time"]
                assert all(primary[k] == v for k,v in result.items() if k not in {"attempted","saved","length"})
                assert doc == dict(result, transport="html-file", network=False, sha256=source["sha256"])
                if n == 50:
                    assert [p["report"]["id"] for p in row["probes"]] == [False, True]
                continue
        if name == "EMBED":
            assert (route == "direct") == (n in {17, 120}) and route != "archive"
            assert ("negative" in row) == (n == 17) and ("second" in row) == (n == 120)
            if n in {17, 120}:
                assert primary["date"] == row["date"] and primary["note"] == row["note"]
                assert primary["id"] and primary["result"] == "部分取得" and not primary["time"]
            if n == 17:
                assert prior["transport"] == "rendered"
                assert primary["video"] and primary["title"] and primary["author"]
                assert primary["saved"] == primary["images"] == 1
                failed = row["negative"]["beforeFix"]
                compare("17b-live", failed)
                assert failed["transport"] == "html" and not failed["length"] and failed["video"]
                assert not row["negative"]["report"]["video"]
            if n == 120:
                assert not prior.get("review") and row["recheck"] == "guarded"
                extra = row["second"]
                assert extra["sample"] != row["sample"]
                verify_source("120x", extra)
                compare("120x-pic", extra["report"])
                compare("120x-raw", extra["replay"])
                assert extra["replay"] == dict(extra["report"],transport="offline",attempted=False)
                for trial in (row, extra):
                    assert trial["sample"].startswith("https://www.alltrails.com/widget/trail/")
                    card = trial["report"]
                    assert card["id"] and card["body"] and card["length"] > 0 and card["result"] == "部分取得"
                    assert card["transport"] == "html" and card["attempted"] and not card["images"]
                    assert not any(card[key] for key in ("author","time","video","saved","comments"))
            if n == 3:
                assert len(row["probes"]) == 2
                assert all(p["report"]["id"] and p["report"]["transport"] == "html" for p in row["probes"])
        if name == "MOBILE":
            assert (route == "direct") == (n == 45) and route != "archive"
            assert ("negative" in row) == (n == 120)
            if n == 45:
                assert all(primary[k] for k in ("title","author","time","id"))
                assert primary["images"] == primary["saved"] == 3
                assert primary["date"] == row["date"] and primary["note"] == row["note"]
            assert set(row.get("supplement", {})) == {3: {"share"}, 120: {"kml"}}.get(n, set())
            for mode, evidence in row.get("supplement", {}).items():
                assert evidence["repository"] and evidence["path"] and re.fullmatch("[0-9a-f]{40}", evidence["commit"])
                extra = evidence["report"]
                compare(f"{n}-{mode}", extra)
                assert extra["network"] is False and not extra["attempted"] and not extra["saved"]
                assert extra["title"] and not extra["id"] and not extra["video"]
                if mode == "share":
                    verify_source(f"{n}-share", evidence, "txt")
                    assert not extra["body"] and not extra["length"] and extra["transport"] == "share-text"
                    assert extra["result"] == "已跳过"
                else:
                    verify_source(str(n), evidence, "kml")
                    assert extra["body"] and extra["transport"] == "kml-file" and extra["result"] == "部分取得"
                    assert extra["sha256"] == evidence["sha256"]
        if name == "WORK":
            # Do not promote a short-link redirect, file hash or error page to a direct result.
            assert (route == "archive") == (n in {39, 41}) and route != "direct"
            assert ("negative" in row) == (n in {39, 50})
            if n == 3:
                assert len(row["probes"]) == 3
                for work in row["probes"][1:]:
                    assert work["sample"].startswith("https://v.kuaishou.com/")
                    assert work["report"]["id"] and work["report"]["transport"] == "html"
            if n in {39, 41}:
                assert primary["date"] == row["date"] and primary["note"] == row["note"]
                assert all(primary[k] for k in ("title", "author", "time", "id"))
                assert primary["images"] == (8 if n == 39 else 0)
                assert not primary["comments"] and not primary["saved"]
                assert all(row["document"][k] == v for k,v in row["report"].items() if k != "transport")
        if name == "PATH":
            expected = {3: {"raw", "dom"}, 27: {"dom"}, 39: {"raw"}, 41: {"text"}, 120: {"doc"}}
            assert set(row.get("supplement", {})) == expected.get(n, set())
            assert (route == "direct") == (n == 57)
            for mode, evidence in row.get("supplement", {}).items():
                _, transport, tag, ext = SUPPLEMENTS[mode]
                verify_source(str(n) + tag, evidence, ext)
                extra = evidence["report"]
                compare(f"{n}-{mode}", extra)
                assert extra["transport"] == transport and not extra["attempted"] and not extra["saved"]
                assert extra["body"] == bool(extra["length"]) == (n not in {3, 39})
                if mode == "doc":
                    assert extra["network"] is False and extra["sha256"] == evidence["sha256"]
                    assert not extra["id"] and extra["result"] == "部分取得"
                    assert evidence["path"].endswith(".gpx") and re.fullmatch("[0-9a-f]{40}",evidence["commit"])
                else:
                    assert evidence["sample"] == row["probes"][0]["sample"]
                if mode == "text":
                    assert extra["author"] and extra["time"] and extra["result"] == "部分取得" and not extra["comments"]
                if not extra["body"]:
                    assert extra["result"] == "失败" and not extra["images"]
            if n == 108:
                endpoint = row["endpoint"]
                assert endpoint["status"] == 403 and endpoint["url"].startswith("https://codepen.io/api/oembed/")
                if folder:
                    assert (folder / "108.json.log").read_text().split() == ["codepen.io", "403", "text/html", str(endpoint["bytes"])]
        if name == "ACCESS" and n == 3:
            # An original press release and a repost excerpt are supplementary.
            # Neither can satisfy the short video row.
            assert not primary.get("review") and "report" not in row
            for key in ("article", "excerpt"):
                tag = f"{n}-{key}"
                extra = row[key]
                assert re.match(r"https://ir\.kuaishou\.com/(zh-hans/)?news-releases/", extra["sample"])
                verify_source(tag, extra)
                offline = extra["report"]
                compare(tag + "-raw", offline)
                assert offline["body"] and offline["kind"] == "文章" and not offline["video"]
                assert offline["transport"] == "offline" and not offline["attempted"] and not offline["saved"]
                if key == "article":
                    live = extra["direct"]
                    compare(tag + "-pic", live)
                    assert live["transport"] == "html" and live["result"] == "已保存"
                    assert all(live[k] == v for k,v in offline.items() if k not in {"transport","attempted"})
                else:
                    assert offline["result"] == "部分取得" and "direct" not in extra
        if "negative" in row:
            rejected = row["negative"]
            verify_source(str(n) + "-negative", rejected)
            compare(str(n) + "-negative", rejected["report"])
            assert rejected["report"]["result"] == "失败" and not rejected["report"]["length"]
        if route not in {"direct","archive"}:
            assert "previous" not in row and "report" not in row
            continue
        assert primary["review"] and primary["replay"] and "previous" in row
        assert samples[n] == (row["sample"], row["expected"])
        result = row["report"]
        assert result["body"] and result["length"] and all(primary[k] == v for k,v in result.items())
        if name == "ACCESS":
            assert primary["date"] == row["date"] and primary["note"] == row["note"]
            assert result["id"] and result["author"] and result["time"]
            if n == 62:
                assert result["video"] and result["saved"] == result["images"] == 1
            if n == 88:
                assert result["result"] == "部分取得" and result["images"] == 9 and not result["saved"]
        podcast = name == "PATH" and n == 57
        if podcast:
            assert result["author"] and result["id"] and result["title"] and not result["time"]
            assert result["saved"] == result["images"] == 1 and result["result"] == "部分取得"
            assert row["source"]["feed"] == row["sample"] + ".xml"
            assert prior["transport"] == "rendered" and primary["note"] == row["note"]
        verify_source(str(n), row.get("source") or row["archive"], "xml" if podcast else "html")
        offline = row.get("replay", result)
        compare(str(n) + "-raw", offline)
        assert offline["transport"] == ("offline-feed" if podcast else "offline")
        assert not offline["attempted"] and not offline["saved"]
        assert offline["length"] == primary.get("replayLength", result["length"])
        if route == "direct":
            assert result["transport"] == ("rss" if podcast else "html") and result["attempted"]
            compare(str(n) + "-pic", result)
            assert all(result[k] == v for k,v in offline.items() if k not in {"length","attempted","saved","transport"})
        else:
            source, doc = row["archive"], row["document"]
            assert source["path"] and source["repository"] and re.fullmatch("[0-9a-f]{40}",source["commit"])
            compare(str(n) + "-doc", doc)
            assert doc["transport"] == "html-file" and doc["network"] is False
            assert doc["sha256"] == source["sha256"] and doc["body"] and doc["length"] == result["length"]
    assert set(rows) == {n for n,(_,item) in before.items()
                         if not item.get("review") or item["transport"] not in {"html","api","oembed","rss","atom"}}
    assert len(rows) == total and sum(bool(r[1].get("review")) for r in before.values()) == reviewed
    if folder:
        print(name, "OK:",len(rows),"sources,",sum(len(r.get("probes",[])) for r in rows.values()),"unsuccessful probes")
    return rows, before


DIRECT_ROUTES = {"direct":"Swift 直连通过", "archive":"历史 HTML 通过", "text":"原站文本投影",
                 "shell":"无正文页面", "unavailable":"未取得页面", "guarded":"地址检查未通过",
                 "held":"沿用原有限制，未重试", "coordinate":"仅本地坐标", "provided":"仅本人提供"}

def direct_reports(folder=None):
    """One row per non-direct source at 933cd38. A saved error card is not a pass."""
    definitions, _, _ = read()
    _, checks = cycle_reports()
    rows = {}

    def compare(stem, key, report):
        assert report["number"] == n and report["platform"] == row["platform"] and report["zip"]
        if folder:
            actual = json.loads((folder / f"{stem}-{key}.json").read_text(encoding="utf8"))
            if report != actual:
                raise SystemExit(f"Direct report mismatch: {stem} {key}")

    for line in (OUTPUT / "DIRECT_CHECKS.jsonl").read_text(encoding="utf8").splitlines():
        row = json.loads(line)
        n, route = row["number"], row["route"]
        assert n not in rows and row["platform"] == definitions[n][0]
        assert route in DIRECT_ROUTES and row["note"] and row["date"] and row["priorStatus"] in STATES
        assert (row["before"] != "未通过") == (row["priorStatus"] == "基础适配已验证")
        rows[n] = row
        primary = checks[n][1]
        prior = row.get("previous", primary)
        assert prior["platform"] == row["platform"] and prior["number"] == n
        assert bool(prior.get("review")) == (row["priorStatus"] == "基础适配已验证")
        assert not prior.get("review") or prior["transport"] in {"rendered","offline","offline-oembed","offline-api"}
        assert (route == "provided") == (prior["transport"] == "synthetic")
        for control in row.get("controls",[]):
            assert re.fullmatch(str(n) + "[a-z]?",control["key"])
            assert control["sample"].startswith("https://") and control["expected"]
            compare(control["key"], "live", control["report"])
            assert not control["report"]["body"] and not control["report"]["title"]
        if route not in {"direct","archive","text"}:
            assert not row.get("report") and "previous" not in row
            if route in {"shell", "unavailable", "guarded"}:
                assert row.get("controls"), f"Missing failed probe for {n}"
            continue
        result = row["report"]
        assert row["expected"] and row["sample"].startswith("https://")
        assert result["length"] > 0 and result["result"] in {"部分取得","已保存"}
        if route == "text":
            assert "previous" not in row and result["body"] and result["transport"] == "readable"
            assert result["result"] == "部分取得" and not result["attempted"]
            compare(n,"text",result)
            ext = "txt"
        else:
            assert primary["review"] and primary["replay"] and "previous" in row
            assert (primary["sample"],primary["expected"]) == (row["sample"],row["expected"])
            assert result["body"] or (result["title"] and result["saved"] > 0)
            assert all(primary[k] == v for k,v in result.items())
            ext = "html"
            if route == "direct":
                assert result["transport"] in {"html","rss","atom"}
                compare(n,"pic" if result["attempted"] else "live",result)
                if result["transport"] != "html":
                    ext = "xml"
                replay = row["replay"]
                compare(n,"xml" if ext == "xml" else "raw",replay)
                assert not replay["attempted"] and not replay["saved"]
                assert replay["transport"] == ("offline-feed" if ext == "xml" else "offline")
                assert replay["length"] == primary.get("replayLength",result["length"])
                assert all(result[k] == v for k,v in replay.items()
                           if k not in {"length","attempted","saved","transport"})
            else:
                archive = row["archive"]
                assert archive["repository"] and archive["path"] and re.fullmatch("[0-9a-f]{40}",archive["commit"])
                assert result["transport"] == "offline" and not result["attempted"]
                compare(n,"html",result)
                doc = row["document"]
                compare(n,"doc",doc)
                assert doc["network"] is False and doc["transport"] == "html-file" and doc["body"]
                assert doc["sha256"] == archive["sha256"] and doc["length"] == result["length"]
        source = row.get("archive") or row["source"]
        assert re.fullmatch("[0-9a-f]{64}",source["sha256"]) and source["bytes"] > 0
        if folder:
            data = (folder / f"{n}.{ext}").read_bytes()
            if len(data) != source["bytes"] or hashlib.sha256(data).hexdigest() != source["sha256"]:
                raise SystemExit(f"Direct input mismatch: {n}.{ext}")
    assert len(rows) == 48 and sum(r["priorStatus"] == "基础适配已验证" for r in rows.values()) == 34
    assert set(rows) == {n for n,(_,item) in checks.items()
                         if not item.get("review") or item["transport"] not in {"html","api","oembed","rss","atom"}
                         or n in rows and rows[n]["route"] == "direct"}
    if folder:
        print("Direct audit OK:", len(rows), "sources,", sum(r["route"] == "direct" for r in rows.values()), "direct")
    return rows


def rotation_reports(folder=None, *, recent=None):
    """Independent evidence from the 28 gaps at 54b8140, including failed controls."""
    definitions, _, _ = read()
    _, checks = cycle_reports()
    if recent is None:
        recent = direct_reports()
    rows = {}
    for line in (OUTPUT / "ROTATION_CHECKS.jsonl").read_text(encoding="utf8").splitlines():
        row = json.loads(line)
        n = row["number"]
        assert n not in rows and row["platform"] == definitions[n][0] and row["note"] and row["date"]
        rows[n] = row
        for key, ext, mode, method in [("archive", "html", "raw", "offline"), ("feed", "xml", "xml", "offline-feed")]:
            if key not in row:
                continue
            source = row[key]
            if key == "archive":
                assert re.fullmatch("[0-9a-f]{40}", source["commit"]) and source["repository"] and source["path"]
            else:
                assert source["url"].startswith("https://")
            assert re.fullmatch("[0-9a-f]{64}", source["sha256"]) and source["bytes"] > 0
            report = source["report"]
            assert report["number"] == n and report["platform"] == row["platform"]
            assert report["transport"] == method and not report["attempted"] and report["zip"]
            assert report["body"] and report["length"] > 0
            if folder:
                data = (folder / f"{n}.{ext}").read_bytes()
                if len(data) != source["bytes"] or hashlib.sha256(data).hexdigest() != source["sha256"]:
                    raise SystemExit(f"Source mismatch: {n}.{ext}")
                if json.loads((folder / f"{n}-{mode}.json").read_text(encoding="utf8")) != report:
                    raise SystemExit(f"Rotation report mismatch: {n} {mode}")
        if document := row.get("document"):
            assert document["transport"] == "html-file" and document["network"] is False
            assert document["sha256"] == row["archive"]["sha256"] and document["zip"]
            assert all(document[k] == row["archive"]["report"][k] for k in
                       ("number","platform","kind","title","body","author","time","id","result","comments"))
            if folder and json.loads((folder / f"{n}-doc.json").read_text(encoding="utf8")) != document:
                raise SystemExit(f"Document mismatch: {n}")
        direct = row.get("direct")
        if direct:
            assert direct["number"] == n and direct["platform"] == row["platform"]
            if direct["transport"] in {"rss", "atom"}:
                assert all(v == direct[k] for k,v in row["feed"]["report"].items() if k != "transport")
            else:
                assert not direct["body"]
            if folder and json.loads((folder / f"{n}-live.json").read_text(encoding="utf8")) != direct:
                raise SystemExit(f"Direct report mismatch: {n}")
        latest = recent.get(n,{}).get("previous", checks[n][1])
        assert bool(row.get("review")) == bool(latest.get("review"))
        if row.get("review"):
            assert (latest["sample"],latest["expected"]) == (row["sample"], row["expected"])
            report = direct if latest["transport"] in {"rss", "atom"} else row["archive"]["report"]
            assert all(latest[k] == v for k,v in report.items()) and report["body"]
    assert set(rows) == set(round_reports()) - {17,111}
    if folder:
        print("Rotation OK:", len(rows), "sources,", sum("archive" in r for r in rows.values()), "HTML,",
              sum("feed" in r for r in rows.values()), "XML,", sum("document" in r for r in rows.values()), "files")
    return rows


def check_replay(folder):
    """Compare offline core output, including failures, without storing source data."""
    _, _, records = read()
    changes = detail_reports()
    problems = []
    tested = 0
    for n, (_, row) in records.items():
        if not row.get("replay"):
            continue
        path = folder / f"{n}.json"
        if not path.is_file():
            problems.append(f"{n}: missing")
            continue
        result = json.loads(path.read_text(encoding="utf8"))
        expected_transport = {"rss":"offline-feed", "atom":"offline-feed", "oembed":"offline-oembed",
                              "api":"offline-api", "rendered":"rendered"}.get(row["transport"])
        if result.get("transport") not in {"offline", "offline-oembed", "offline-api", "rendered", "offline-feed"} or result.get("attempted") is not False:
            problems.append(f"{n}: unexpected replay environment")
        if expected_transport and expected_transport != result.get("transport"):
            problems.append(f"{n}: expected replay without image requests")
        for key in ("number", "platform", "kind", "title", "body", "author", "time", "length", "result",
                    "id", "images", "video", "comments", "zip"):
            # Saved image paths replace remote URLs in inline Markdown.
            expected = row.get("replayLength", row[key]) if key == "length" else row[key]
            if n == 50 and key == "length":
                expected = changes[n]["replay"][key]
            if result.get(key) != expected:
                problems.append(f"{n}: {key} mismatch")
        tested += 1
    if problems:
        raise SystemExit("\n".join(problems))
    print(f"Replay OK: {tested} samples")


def review_fields(review):
    historical_page = review.get("archive")
    link = ""
    if historical_page:
        link = f"https://github.com/{historical_page['repository']}/blob/{historical_page['commit']}/{quote(historical_page['path'])}"
    attempts = [review["sample"]] if review.get("sample") else []
    attempts.extend(p["sample"] for p in review.get("probes",[]) if p["sample"] not in attempts)
    attempts.extend(review[k]["sample"] for k in ("article","excerpt") if k in review)
    source = historical_page or review.get("refresh") or review.get("source", {})
    return [review.get("date",""),review.get("before",""),CYCLE_ROUTES.get(review.get("route"),""),
            " ".join(attempts),source.get("sha256",""),link,"自动识别且原件恢复" if review.get("document") else "",
            review.get("note","")]


def format_reports(folder=None):
    """Measure additional formats without replacing the original work samples."""
    _, _, checks = read()
    rows = {}

    def receipt(key, result):
        assert result["number"] == n and result["platform"] == row["platform"] and result["zip"]
        if folder and json.loads((folder / f"{key}.json").read_bytes()) != result:
            raise SystemExit(f"Format receipt mismatch: {key}")

    def verify(file, item):
        assert item["bytes"] > 0 and re.fullmatch("[0-9a-f]{64}", item["sha256"])
        if folder:
            data = (folder / file).read_bytes()
            if len(data) != item["bytes"] or hashlib.sha256(data).hexdigest() != item["sha256"]:
                raise SystemExit(f"Format input mismatch: {file}")

    for row in map(json.loads, (OUTPUT / "FORMAT_CHECKS.jsonl").read_text(encoding="utf8").splitlines()):
        n = row["number"]
        primary = checks[n][1]
        assert n not in rows and row["primary"] == primary["sample"] and primary["review"]
        assert row["platform"] == primary["platform"] and row["date"] and row["note"]
        route = row["route"]
        assert route in {"direct", "guarded", "held", "unavailable", "shell"}
        assert row["hostCheck"] == ("guarded" if route == "guarded" else "eligible")
        assert (route == "direct") == ("report" in row) == (n in {50, 89, 108})
        assert bool(row.get("probes")) == (route not in {"guarded", "held"})
        rows[n] = row
        for p in row.get("probes", []):
            assert re.fullmatch(f"{n}[ab]", p["key"]) and p["sample"].startswith("https://")
            failed = p["report"]
            receipt(p["key"] + "-live", failed)
            assert failed["result"] == "失败" and not failed["length"] and not failed["saved"]
        if "historical" in row:
            previous = row["historical"]
            name = f"{n}-supplement"
            verify(name + (".html" if n == 27 else ".json"), previous)
            receipt(name if n == 27 else name + "-result", previous["report"])
            expected = {27: ("rendered", True), 67: ("offline-oembed", False)}[n]
            assert (previous["report"]["transport"], previous["report"]["body"]) == expected
        if route != "direct":
            continue
        old, live, raw, doc = row["beforeFix"], row["report"], row["replay"], row["document"]
        assert old["sample"] == row["sample"] != primary["sample"]
        assert old["report"]["transport"] == "html" and live["kind"] != primary["kind"]
        receipt(old["key"] + "-live", old["report"])
        receipt(f"{n}-pic", live)
        receipt(f"{n}-raw", raw)
        receipt(f"{n}-doc", doc)
        verify(f"{n}.html", row["source"])
        assert live["transport"] == "html" and live["attempted"] and live["id"] and live["time"]
        assert live["body"] and live["length"] > 0 and live["result"] in {"已保存","部分取得"}
        assert raw["transport"] == "offline" and not raw["attempted"] and not raw["saved"]
        assert all(live[k] == v for k,v in raw.items() if k not in {"transport","length","attempted","saved"})
        assert doc == dict(raw, transport="html-file", sha256=row["source"]["sha256"], network=False)
        assert live["saved"] == live["images"] == {50: 8, 89: 5, 108: 0}[n]
        assert live["author"] == (n != 108) and (live["result"] == "部分取得") == (n == 108)
    assert {n for n,r in rows.items() if "historical" in r} == {27, 67}
    assert set(rows) == {n for n,(_,r) in checks.items() if r.get("review") and
                         r["transport"] in {"rendered","offline","offline-oembed","offline-api"}}
    if folder:
        print("Formats OK:",len(rows),"sources,",sum("report" in r for r in rows.values()),"additional formats")
    return rows


def public_reports(folder=None):
    """Validate new routes independently of the frozen primary and editorial captures."""
    previous = format_reports()
    rows = {}
    if folder:
        hosts = dict(line.split() for line in (folder / "hosts.log").read_text().splitlines())

    def receipt(key, value):
        assert value["number"] == n and value["platform"] == row["platform"] and value["zip"]
        if folder and json.loads((folder / f"{key}.json").read_bytes()) != value:
            raise SystemExit(f"Public capture mismatch: {key}")

    for row in map(json.loads, (OUTPUT / "PUBLIC_CHECKS.jsonl").read_text(encoding="utf8").splitlines()):
        n, route = row["number"], row["route"]
        old = previous[n]
        assert n not in rows and row["platform"] == old["platform"] and row["before"] == old["before"]
        assert row["host"] == urlsplit(old["primary"]).hostname and row["note"] and row["date"]
        assert route in {"held", "guarded", "discovery", "unavailable", "direct"}
        assert row["hostCheck"] == ("guarded" if route == "guarded" else "eligible")
        if folder:
            assert hosts[row["host"]] == row["hostCheck"]
        rows[n] = row
        probes = row.get("probes", [])
        assert bool(probes) == (route not in {"held","guarded"})
        for p in probes:
            assert re.fullmatch(f"{n}[ab]", p["key"]) and p["sample"].startswith("https://")
            receipt(p["key"]+"-first", p["report"])
            assert p["scope"] in {"work","discovery","beforeFix"}
            if p["scope"] == "work":
                assert route == "unavailable" and p["report"]["result"] == "失败" and not p["report"]["body"]
            if p["scope"] == "discovery":
                assert urlsplit(p["sample"]).path == "/"
            if p["scope"] == "beforeFix":
                assert route == "direct" and p["sample"] == row["sample"] and not p["report"]["id"]
        if "card" in row:
            assert n == 108 and row["card"]["status"] == 403
            if folder:
                assert (folder / "card.log").read_text().split()[:2] == ["403", "text/html"]
        assert (route == "direct") == ("report" in row)
        if "source" not in row:
            assert route != "direct"
            continue
        source = row["source"]
        assert row["sample"].startswith("https://") and source["bytes"] and re.fullmatch("[0-9a-f]{64}",source["sha256"])
        if folder:
            data = (folder / f"{n}.html").read_bytes()
            assert len(data) == source["bytes"] and hashlib.sha256(data).hexdigest() == source["sha256"]
        raw, doc = row["replay"], row["document"]
        receipt(f"{n}-raw",raw)
        receipt(f"{n}-doc",doc)
        assert raw["transport"] == "offline" and not raw["attempted"] and not raw["saved"]
        assert raw["body"] and raw["id"] and raw["length"] > 0
        assert doc == dict(raw, transport="html-file", sha256=source["sha256"], network=False)
        if route != "direct":
            assert n in {50,89,108} and row["sample"].removesuffix(".html") == old["primary"]
            continue
        live = row["report"]
        receipt(f"{n}-live",live)
        if folder:
            assert (folder / f"{n}-live.html").read_bytes() == data
        assert "report" not in old and any(p["scope"] == "beforeFix" for p in probes)
        assert live["transport"] == "html" and live["attempted"] and live["result"] == "已保存"
        assert live["time"] and live["author"] and live["saved"] == live["images"]
        assert (live["kind"],live["images"],live["comments"]) == {113:("文章",7,0),115:("讨论",0,4)}[n]
        assert all(live[k] == v for k,v in raw.items() if k not in {"transport","length","attempted","saved"})
    assert rows.keys() == previous.keys()
    assert {n for n,r in rows.items() if "source" in r} == {50,89,108,113,115}
    assert {n for n,r in rows.items() if "report" in r} == {113,115}
    if folder:
        print("Public checks OK:",len(rows),"sources, 2 additional direct formats, 3 historical originals")
    return rows


def link_reports(folder=None):
    """Keep video, game and original-work receipts separate from earlier editorial samples."""
    origins = format_reports()
    previous = public_reports()
    hosts = dict(line.split() for line in (folder / "hosts.log").read_text().splitlines()) if folder else {}
    rows = {}

    def verify(key, data):
        assert data["platform"] == row["platform"] and data["number"] == n and data["zip"]
        if folder and json.loads((folder / f"{key}.json").read_bytes()) != data:
            raise SystemExit(f"Link capture mismatch: {key}")

    for row in map(json.loads, (OUTPUT / "LINK_CHECKS.jsonl").read_text(encoding="utf8").splitlines()):
        n, route = row["number"], row["route"]
        assert n not in rows and row["date"] and row["note"]
        assert all(row[k] == previous[n][k] for k in ("host","before","platform"))
        assert route in {"primary","direct","guarded","held","unavailable"}
        assert row["hostCheck"] == ("guarded" if route == "guarded" else "eligible")
        if folder:
            assert hosts[row["host"]] == row["hostCheck"]
        rows[n] = row
        probes = row.get("probes", [])
        assert bool(probes) == (route not in {"guarded","held"})
        assert len({p["sample"] for p in probes}) == len(probes)
        for p in probes:
            assert re.fullmatch(f"{n}[ab]", p["key"]) and p["sample"].startswith("https://")
            verify(p["key"]+"-first", p["report"])
            assert p["scope"] == ("beforeFix" if p["key"] == "10b" else "work")
            if route != "primary":
                assert p["report"]["result"] == "失败" and not p["report"]["body"]
        assert ("report" in row) == (route in {"primary","direct"})
        if "source" not in row:
            assert "report" not in row
            continue
        source, replay = row["source"], row["replay"]
        assert source["bytes"] > 0 and re.fullmatch("[0-9a-f]{64}",source["sha256"])
        assert replay["body"] and replay["id"] and replay["length"] and not replay["saved"] and not replay["attempted"]
        verify(f"{n}-raw", replay)
        if folder:
            raw = (folder / (f"{n}.json" if n == 81 else f"{n}.html")).read_bytes()
            assert source == dict(bytes=len(raw),sha256=hashlib.sha256(raw).hexdigest())
        if n == 81:
            assert replay["transport"] == "offline-oembed" and replay["video"] and replay["author"]
            assert row["sample"] == origins[n]["primary"] == probes[0]["sample"]
            assert row["endpoint"] == "https://vimeo.com/api/oembed.json?url=" + quote(row["sample"], safe="")
            assert probes[0]["report"] == dict(replay,transport="oembed")
            if folder:
                assert (folder / "card.log").read_text().split()[:3] == ["200","application/json",str(len(raw))]
        else:
            assert replay["transport"] == "offline"
            verify(f"{n}-doc", row["document"])
            assert row["document"] == dict(replay,transport="html-file",network=False,sha256=source["sha256"])
        if route == "unavailable":
            assert row["sample"].removesuffix(".html") == origins[n]["primary"]
            continue
        assert (n,route) in {(81,"primary"),(10,"direct")} and replay["title"]
        if n == 10:
            assert row["sample"] != origins[n]["primary"] and row["sample"] == probes[-1]["sample"]
            assert replay["kind"] == "游戏" and not replay["video"]
            if folder:
                assert raw == (folder / "10-live.html").read_bytes()
        verify(f"{n}-live", row["report"])
        assert row["report"] == dict(replay,transport="oembed" if n==81 else "html",
                                     attempted=True,saved=replay["images"])
        assert replay["images"] == (1 if n==81 else 12) and replay["result"] == "部分取得"
    assert rows.keys() == previous.keys()
    assert {n for n,r in rows.items() if "source" in r} == {10,50,81,89,108,113,115}
    assert {n for n,r in rows.items() if "report" in r} == {10,81}
    if folder:
        print("Link checks OK:",len(rows),"sources, 1 main and 1 additional live, 5 offline originals")
    return rows


def detail_reports(folder=None):
    """Follow the remaining primary URLs without replacing earlier evidence."""
    previous = link_reports()
    originals = format_reports()
    hosts = dict(line.split() for line in (folder / "hosts.log").read_text().splitlines()) if folder else {}
    records = {}
    def compare(key, receipt):
        assert receipt["number"] == n and receipt["platform"] == row["platform"] and receipt["zip"]
        if folder and json.loads((folder / f"{key}.json").read_bytes()) != receipt:
            raise SystemExit(f"Detail capture mismatch: {key}")

    for row in map(json.loads, (OUTPUT / "DETAIL_CHECKS.jsonl").read_text(encoding="utf8").splitlines()):
        n, route = row["number"], row["route"]
        assert n not in records and row["date"] and row["note"]
        assert all(row[key] == previous[n][key] for key in ("host","platform","before"))
        records[n] = row
        assert route in {"primary","direct","guarded","held","unavailable"}
        assert row["hostCheck"] == ("guarded" if route == "guarded" else "eligible")
        if folder:
            assert hosts[row["host"]] == row["hostCheck"]
        probes = row.get("probes",[])
        assert bool(probes) == (route not in {"held","guarded"})
        assert len({p["sample"] for p in probes}) == len(probes)
        for p in probes:
            key, first = p["key"], p["report"]
            assert re.fullmatch(f"{n}[a-d]",key) and p["sample"].startswith("https://")
            compare(key+"-first", first)
            if "control" in p:
                saved = p["control"]
                check = saved["report"]
                compare(key+"-control",check)
                assert check["transport"] == "offline" and not check["attempted"] and not check["saved"]
                if key in {"100d","117a"}:
                    assert check == row["replay"]
                else:
                    assert check["result"] == "失败" and not check["body"] and not check["length"]
                if folder:
                    data = (folder / f"{key}-first.html").read_bytes()
                    assert len(data) == saved["bytes"] and hashlib.sha256(data).hexdigest() == saved["sha256"]
            if p["scope"] in {"discovery","beforeFix"}:
                assert n == 100 and not first["id"] and first["result"] == "部分取得"
            elif route != "primary":
                assert p["scope"] in {"work","news","article","forum"}
                assert first["result"] == "失败" and not first["body"]
        assert ("report" in row) == (route in {"primary","direct"})
        if "source" not in row:
            assert not row.get("report")
            continue
        source, raw = row["source"], row["replay"]
        assert source["bytes"] and re.fullmatch("[0-9a-f]{64}",source["sha256"])
        assert raw["id"] and raw["body"] and raw["length"] and not raw["attempted"] and not raw["saved"]
        compare(f"{n}-raw",raw)
        if folder:
            data = (folder / ("10-rendered.html" if n == 10 else f"{n}.html")).read_bytes()
            assert source == dict(bytes=len(data),sha256=hashlib.sha256(data).hexdigest())
        if n == 10:
            assert raw["transport"] == "rendered" and "document" not in row and raw["comments"] == 3
        else:
            assert raw["transport"] == "offline"
            compare(f"{n}-doc",row["document"])
            assert row["document"] == dict(raw,transport="html-file",network=False,sha256=source["sha256"])
        if route == "unavailable":
            assert row["sample"].removesuffix(".html") == originals[n]["primary"]
            if n != 10:
                assert source == previous[n]["source"]
                # Preserve earlier measurements. The expansion label and its
                # whitespace were part of the old Zhidao extraction.
                old = previous[n]["replay"]
                assert raw == (dict(old,length=3415) if n == 50 else old)
            continue
        live = row["report"]
        assert live["transport"] == "html" and live["result"] == "已保存" and live["body"] and live["id"]
        if route == "primary":
            assert n == 117 and row["sample"] == originals[n]["primary"] == probes[0]["sample"]
            assert probes[0]["report"] == live == dict(raw,transport="html")
            assert live["title"] and not live["attempted"] and not live["saved"]
            timed, denied = row["rechecks"]
            assert timed["exit"] == 124 and timed["images"] and timed["sha256"] == source["sha256"]
            assert denied["result"] == "guarded" and denied["exit"] == 7
            if folder:
                assert data == (folder / "117a-first.html").read_bytes() == (folder / "117-live.html").read_bytes()
        else:
            assert n == 100 and row["sample"] != originals[n]["primary"]
            assert any(p["sample"] == row["sample"] and p["scope"] == "beforeFix" for p in probes)
            assert live["author"] and live["time"] and live["kind"] == "文章"
            assert live["attempted"] and live["saved"] == live["images"] == 6
            assert live == dict(raw,transport="html",attempted=True,saved=6,length=live["length"])
            compare("100-live",live)
            if folder:
                assert data == (folder / "100-live.html").read_bytes()
    assert set(records) == {n for n,r in previous.items() if r["route"] != "primary"}
    controls = {p["key"] for r in records.values() for p in r.get("probes",[]) if "control" in p}
    assert controls == {"10a","10b","11a","27a","39a","59a","89a","100c","100d","117a"}
    assert {n for n,r in records.items() if "source" in r} == {10,50,89,100,108,113,115,117}
    assert {n for n,r in records.items() if "report" in r} == {100,117}
    if folder:
        print("Details OK:",len(records),"sources, 1 main and 1 supplemental live, 5 HTML and 1 DOM comparison")
    return records


def page_reports(folder=None, previous=None, *, media=False, providers=False):
    """Public GETs and offline queue projections have independent receipts."""
    if previous is None:
        previous = page_reports(media=True) if providers else page_reports() if media else detail_reports()
    hosts = dict(line.split() for line in (folder / "hosts.log").read_text().splitlines()) if folder else {}
    records, totals = {}, Counter()

    def compare(key, result):
        assert result["number"] == n and result["platform"] == row["platform"] and result["zip"]
        if folder and json.loads((folder / f"{key}.json").read_bytes()) != result:
            raise SystemExit(f"Page receipt mismatch: {key}")

    def check_file(source, filename):
        assert source["file"] == filename and re.fullmatch("[0-9a-f]{64}", source["sha256"])
        if folder:
            data = (folder / filename).read_bytes()
            assert len(data) == source["bytes"] and hashlib.sha256(data).hexdigest() == source["sha256"]

    dataset = "PROVIDER_CHECKS.jsonl" if providers else "MEDIA_CHECKS.jsonl" if media else "PAGE_CHECKS.jsonl"
    if providers:
        known = history(exclude=OUTPUT / dataset)
        if folder:
            providers_checked = dict(line.split() for line in (folder / "provider-hosts.log").read_text().splitlines())
            assert providers_checked["graph.facebook.com"] == "guarded"
    for row in map(json.loads, (OUTPUT / dataset).read_text(encoding="utf8").splitlines()):
        n = row["number"]
        assert n not in records and row["date"] and row["note"]
        assert all(row[key] == previous[n][key] for key in ("host","platform","before"))
        records[n] = row
        if folder:
            assert hosts[row["host"]] == row["hostCheck"]
        assert row["hostCheck"] in {"eligible","guarded"}
        held = {76,97,113,118} if providers else {76,113,118} if media else {76,118}
        route = "guarded" if row["hostCheck"] == "guarded" else "held" if n in held else "unavailable"
        assert row["route"] == route and "report" not in row
        probes = row.get("probes", [])
        assert bool(probes) == (route == "unavailable")
        assert len({p["sample"] for p in probes}) == len(probes)
        for index, probe in enumerate(probes):
            key, result = probe["key"], probe["report"]
            if providers:
                reserve(known,probe["sample"],key)
                assert probe["scope"] == "work" and probe["expected"]
                assert key == f"{n}{chr(97 + index)}"
                assert not result["attempted"] and not result["saved"] and not result["images"]
                assert ("control" in probe) == (result["transport"] == "html")
            else:
                assert re.fullmatch(f"{n}[ab]", key) and probe["sample"].startswith("https://")
            compare(key+"-first", result)
            assert result["transport"] in ({"html","unavailable","network-1"} if providers else {"html","unavailable"})
            assert not result["body"]
            assert result["result"] == "失败" and not result["length"] and not result["saved"]
            totals["live"] += 1
            if result["transport"] == "html":
                control = probe["control"]
                check_file(control, key+"-first.html")
                compare(key+"-control", control["report"])
                assert control["report"]["transport"] == "offline" and not control["report"]["length"]
                assert not control["report"]["body"] and control["report"]["result"] == "失败"
                totals["rejected"] += 1
        if "source" in row:
            source = row["source"]
            check_file(source, "10-rendered.html" if n == 10 else f"{n}.html")
            compare(f"{n}-raw", row["replay"])
            assert row["replay"]["transport"] == ("rendered" if n == 10 else "offline")
            assert row["replay"]["body"] and row["replay"]["id"]
            if n != 100 or media:
                assert source["sha256"] == previous[n]["source"]["sha256"]
                assert row["replay"] == previous[n]["replay"]
            if n != 10:
                doc = row["document"]
                assert doc["transport"] == "html-file" and not doc["network"] and doc["sha256"] == source["sha256"]
                assert doc["body"] and doc["length"] == row["replay"]["length"]
                compare(f"{n}-doc", doc)
        for index, page in enumerate(row.get("pages", [])):
            receipt = page["report"]
            key = "100-update-visible" if index else f"{n}-visible"
            if n == 27:
                key = "27scroll-browser" if index else "27a-browser"
            check_file(page, key+".html")
            compare(key, receipt)
            assert receipt["entry"] == "enqueuePage" and receipt["transport"] == "rendered"
            assert receipt["body"] and receipt["id"] and not receipt["network"] and not receipt["saved"]
            if n == 27:
                assert page["kind"] == "browserDOM" and "input" not in page and page["sample"] == probes[0]["sample"]
            else:
                expected = previous[n] if index else row
                assert not index or n == 100 and index == 1
                assert page["kind"] == ("archivedDOM" if n == 10 else "archivedHTML")
                assert page["input"]["sha256"] == expected["source"]["sha256"]
                assert page["sample"] == expected["sample"].replace("http://","https://")
                assert page["expected"] == expected["expected"]
                check_file(page["input"],"100-update.html" if index else row["source"]["file"])
            totals[page["kind"]] += 1
        if media and n == 27:
            first, scrolled = [page["report"] for page in row["pages"]]
            assert first["inline"] == 1 and first["unloaded"] == 3 and first["imageResult"] == "部分取得"
            assert scrolled["inline"] == 4 and scrolled["unloaded"] == 0
        if media and n == 108:
            endpoint = row["oembed"]
            assert endpoint["status"] == 403 and endpoint["mime"] == "text/html"
            if folder:
                assert (folder / "pen-check.log").read_text().split() == ["403","text/html",str(endpoint["bytes"])]
        if "attachments" in row:
            # The HTML or DOM was supplied locally. Only the asset requests
            # were online, regardless of how many file hashes were verified.
            assert media
            data = row["attachments"]
            origin = row["pages"][-1] if n == 27 else row["source"]
            assert data["input"] == origin["sha256"]
            receipt = data["report"]
            compare(f"{n}-images",receipt)
            assert receipt["attempted"] and receipt["body"] and receipt["id"]
            assert receipt["transport"] == ("rendered" if n in {10,27} else "offline")
            reference = origin["report"] if n == 27 else row["replay"]
            assert receipt["images"] == reference["images"] and not reference["saved"]
            files = receipt["files"]
            assert len(files) == len({f["order"] for f in files}) == receipt["saved"] <= receipt["images"]
            assert receipt["saved"] == sum(1 for f in files if f["order"] >= 0)
            assert receipt["unloaded"] == 0
            for file in files:
                assert file["role"] in {"image","thumbnail","cover"} and 0 < file["bytes"] <= 20 << 20
                assert re.fullmatch("[0-9a-f]{64}",file["sha256"])
            totals["files"] += len(files)
    assert set(records) == {n for n,r in previous.items() if r["route"] != "primary"}
    if not providers:
        assert {n for n,r in records.items() if "source" in r} == {10,50,89,100,108,113,115}
    if providers:
        assert totals == Counter(live=21,rejected=8)
        assert Counter(row["route"] for row in records.values()) == Counter(unavailable=18,guarded=5,held=4)
        assert all(not {"attachments","source","pages","replay"}.intersection(r) for r in records.values())
        if folder:
            print("Provider checks OK: 27 sources, 21 new works, 8 rejected HTML controls, 0 new direct bodies")
    elif media:
        assert {n for n,r in records.items() if "attachments" in r} == {10,27,50,89,100,108,113}
        files = totals.pop("files")
        samples = [probe["sample"] for row in records.values() for probe in row.get("probes",[])]
        assert len(set(samples)) == len(samples)
        saved = [file for row in records.values() for file in row.get("attachments",{}).get("report",{}).get("files",[])]
        assert len({file["sha256"] for file in saved}) == files == 23
        assert sum(file["bytes"] for file in saved) == 7344070
        assert totals == Counter(live=23, rejected=8, browserDOM=2, archivedDOM=1, archivedHTML=6)
        if folder:
            print("Media OK:",len(records),"sources, 23 live negatives, 9 queued DOM checks,",files,"restored images")
    else:
        assert totals == Counter(live=21, rejected=8, browserDOM=1, archivedDOM=1, archivedHTML=7)
        if folder:
            print("Pages OK:", len(records), "sources, 21 live negatives, 8 controls and 9 offline queue checks")
    return records


def edition_reports(folder=None, previous=None):
    """First HTTP attempt, local projection, and a verified network result are distinct."""
    previous = previous or page_reports(providers=True)
    path = OUTPUT / "EDITION_CHECKS.jsonl"
    known = history(exclude=path)
    records, counts = {}, Counter()
    if folder:
        hosts = dict(line.split() for line in (folder / "hosts.log").read_text().splitlines())

    def receipt(stem, report):
        assert report["zip"] and report["number"] == n and report["platform"] == row["platform"]
        if folder:
            assert json.loads((folder / f"{stem}.json").read_bytes()) == report, stem

    def check_html(source, stem):
        assert source["file"] == stem + ".html" and 0 < source["bytes"] <= 5 << 20
        assert re.fullmatch("[0-9a-f]{64}", source["sha256"])
        if folder:
            data = (folder / source["file"]).read_bytes()
            assert len(data) == source["bytes"] and hashlib.sha256(data).hexdigest() == source["sha256"]

    for row in map(json.loads, path.read_text(encoding="utf8").splitlines()):
        n = row["number"]
        assert n not in records and row["date"] and row["note"]
        assert all(row[k] == previous[n][k] for k in ("host","platform","before"))
        assert row["hostCheck"] in {"guarded","eligible"}
        if folder:
            assert hosts[row["host"]] == row["hostCheck"]
        records[n] = row
        route = row["route"]
        if route in {"guarded","held","feed"}:
            assert "probes" not in row and "verified" not in row
            assert (route == "guarded") == (row["hostCheck"] == "guarded")
            if route == "held":
                assert n in {27,97,113}
            if route == "feed":
                feed = row["feed"]
                reserve(known,feed["sample"],"108-rss")
                assert n == 108 and feed["status"] == 403 and feed["mime"] == "text/html"
                if folder:
                    assert (folder / "feed.log").read_text().split() == ["403","text/html",str(feed["bytes"])]
            continue
        assert row["hostCheck"] == "eligible"
        assert route == {112:"primary",24:"direct"}.get(n,"unavailable")
        assert row.get("verified") == {112:"112b",24:"24e"}.get(n)
        for index, probe in enumerate(row["probes"]):
            key, report = probe["key"], probe["report"]
            assert key == f"{n}{chr(97 + index)}" and probe["expected"]
            assert probe["scope"] == ("event" if n == 24 and "/misc/event/" in probe["sample"] else "work")
            reserve(known,probe["sample"],key)
            counts["first"] += 1
            receipt(key+"-first", report)
            assert report["transport"] in {"html","unavailable","network-1"}
            assert (report["transport"] == "html") == ("control" in probe)
            assert ("checked" in probe) == (key == "24e")
            if key not in {"112a","112b","100a"}:
                assert not report["length"] and report["result"] == "失败"
            if "control" not in probe:
                continue
            control = probe["control"]
            check_html(control, key+"-first")
            replay = control["report"]
            receipt(key+"-control", replay)
            counts["control"] += 1
            assert replay["transport"] == "offline" and not replay["attempted"] and not replay["saved"]
            if key in {"112a","112b","24b","24d","24e"}:
                assert replay["body"] and replay["id"] and replay["result"] == "部分取得"
            else:
                assert not replay["length"] and replay["result"] == "失败"
            if n == 112:
                doc = probe["document"]
                receipt(key+"-doc", doc)
                assert doc == dict(replay, transport="html-file", network=False, sha256=control["sha256"])
                assert replay["images"] == 10 and not replay["comments"] and not replay["time"]
            if key != row.get("verified"):
                continue
            if key == "24e":
                source = probe["checked"]
                check_html(source,key+"-checked")
                receipt(key+"-checked",source["report"])
                receipt("24f-control",source["replay"])
                assert source["reason"] and source["sha256"] == control["sha256"]
                assert source["replay"] == replay and source["report"] == dict(replay,transport="html")
                report = source["report"]
                assert report["kind"] == "活动" and not report["time"] and not report["comments"]
            else:
                source = control
                files = report["files"]
                assert key == "112b" and report["attempted"] and report["saved"] == report["images"] == 10
                assert report["imageResult"] == "已保存" and not report["unloaded"]
                assert [f["order"] for f in files] == list(range(10))
                assert all(f["role"] == "image" and re.fullmatch("[0-9a-f]{64}",f["sha256"]) for f in files)
                assert len({f["sha256"] for f in files}) == 10 and sum(f["bytes"] for f in files) == 1555245
            assert report["transport"] == "html" and report["result"] == "部分取得"
            assert report["title"] and report["body"] and report["id"] and report["length"] > 0
            row.update(report=report,sample=probe["sample"],expected=probe["expected"],source=source)
    assert set(records) == set(previous)
    assert {n for n,r in records.items() if "report" in r} == {24,112}
    assert counts == Counter(first=21,control=12)
    if folder:
        print("Edition checks OK: 21 new pages, 1 public recapture, 1 feed rejection, 10 restored images")
    return records


def render():
    definitions, samples, checks = read()
    result = io.StringIO()
    out = csv.writer(result, lineterminator="\n")
    out.writerow(HEADER)
    stats, groups = Counter(), {}
    followups = share_reports()
    rounds = round_reports()
    cycle, _ = cycle_reports()
    access, _ = access_reports()
    paths, _ = path_reports()
    works, _ = work_reports()
    mobile, _ = mobile_reports()
    embedded, _ = embed_reports()
    captions, _ = caption_reports()
    formats, more = format_reports(), []
    public = public_reports()
    link_checks = link_reports()
    details = detail_reports()
    pages = page_reports(previous=details)
    media = page_reports(previous=pages,media=True)
    providers = page_reports(previous=media,providers=True)
    editions = edition_reports(previous=providers)
    recent = direct_reports()
    rotations = rotation_reports(recent=recent)
    inputs, probes, documents = [], [], []
    registry = []
    for n, (platform, name, domains, short, kind, pattern, selectors) in definitions.items():
        url, key = samples[n]
        batch, row = checks.get(n, ("", {}))
        previous_link = link_checks.get(n, {})
        link = details.get(n, previous_link)
        if link.get("route") == "primary":
            assert row["sample"] == link["sample"] and row["transport"] in {"offline-oembed","offline"}
            row = dict(row, **link["report"], note=link["note"], date=link["date"], followup="")
        edition = editions.get(n,{})
        if edition.get("route") == "primary":
            # Keep the original file case for historical replay. The current
            # matrix must display the newly verified URL, fields and transport.
            assert row["transport"] == "offline" and row["replay"]
            url, key = edition["sample"], edition["expected"]
            row = dict(row, **edition["report"], note=edition["note"], date=edition["date"], followup="")
        method = row.get("transport", "")
        shared = followups.get(n, {})
        report = shared.get("report", {})
        route_name = SHARE_TYPES.get(shared.get("input"), "")
        if report:
            stats[report["transport"]] += 1
            inputs.append("\t".join([str(n), shared["sample"], shared["expected"], shared["input"], shared["via"] or "-"]))
        current = rounds.get(n,{})
        route = current.get("route")
        probe = current.get("report",{})
        if route in {"readable","pdf"}:
            stats[route] += 1
            probes.append("\t".join([str(n),current["sample"],current["expected"],route]))
        private = url == "-"
        real = bool(row) and method != "synthetic"
        ok = row.get("review", False)
        status = "基础适配待验证"
        if private:
            status = "需授权"
        elif ok:
            status = "基础适配已验证"
        elif real:
            status = "部分可用" if row["title"] or row["body"] or report or probe else "受限阻塞"
        assert status in STATES
        stats[status] += 1
        latest = cycle.get(n,{})
        event = recent.get(n,{})
        rotation = rotations.get(n,{})
        archive = rotation.get("archive",{})
        feed = rotation.get("feed",{})
        # One entry per platform, keeping the existing independent file cases
        # stable even if a newer direct result replaces the main sample.
        for document in (rotation, event, latest, access.get(n, {}), works.get(n, {}), captions.get(n, {})):
            if "document" in document:
                documents.append("\t".join([str(n),document["sample"],document["expected"]]))
                break
        fixture = ""
        if archive:
            fixture = f"https://github.com/{archive['repository']}/blob/{archive['commit']}/{quote(archive['path'])}"
        direct = method in {"html","oembed","api","atom","rss"}
        historical = event.get("archive")
        audit = access.get(n,{})
        current_work = works.get(n,{})
        archival = latest.get("archive") or audit.get("archive") or current_work.get("archive") or captions.get(n,{}).get("archive")
        if latest:
            stats["新批" + latest["route"]] += 1
        historical_link = ""
        if historical:
            historical_link = f"https://github.com/{historical['repository']}/blob/{historical['commit']}/{quote(historical['path'])}"
        if event:
            stats["本轮" + event["route"]] += 1
        lane = ("Swift 直连" if direct else "实页 DOM 回放" if method == "rendered" else
                "历史原站 HTML 回放" if archive or historical or archival else "原页 HTML 回放" if method == "offline" else "官方 JSON 回放") if ok else "未通过"
        stats[lane] += 1
        stats["直接"] += int(ok and direct)
        stats["片段"] += int(ok and row["result"] == "部分取得")
        stats["图片"] += int(row.get("saved", 0) > 0)
        stats["已恢复图片"] += row.get("saved", 0)
        groups.setdefault(batch, []).append((name, ok))
        transport = {"html":"Swift 联网", "offline":"公开 HTML 回放", "offline-oembed":"官方 JSON 回放",
                     "rendered":"浏览器公开页面预处理回放", "api":"Swift API 联网", "offline-api":"官方 API JSON 回放",
                     "rss":"Swift RSS 联网", "atom":"Swift Atom 联网", "oembed":"Swift oEmbed 联网", "unavailable":"Swift 请求未取得 HTML",
                     "synthetic":"模拟主动分享", "":"未测"}.get(method, "网络失败")
        if ok and (archive or historical or archival) and not direct:
            transport = "历史原站 HTML 回放"
        if row.get("replay"):
            transport += " + 断网复核"
        def yn(field):
            return ("有" if row.get(field) else "无") if real else "未测"
        entry = "主动输入" if private else "网页或主动输入"
        sample = row.get("note", "")
        retry = "已加载页或授权样本" if not ok else "主题扩样及完整度"
        if ok and not direct:
            retry = "核对新公开原页直连"
        elif row.get("attempted") and row["saved"] < row["images"]:
            retry = "复核失败配图"
        if private:
            retry = "本人自愿提供文字或文件"
        observed = "关键词命中" if row.get("title") else "未核实或未命中"
        if n == 120 and embedded.get(n, {}).get("sample") == url:
            # The search keywords target the overview. The strict offline
            # archive check separately compares each title with its literal value.
            observed = "同次 HTML 恢复后逐字核对"
        if n == 3 and captions.get(n, {}).get("archive"):
            observed = "由可见说明生成"
        receipt = "文字与附件模拟" if private else "链接收件"
        line = [f"{n:02}", name, platform, domains or "无", short or "未单列", kind, row.get("kind","—"),
                entry, receipt if row else "待测", "手动标明" if n == 13 else "规则已测", yn("id"),
                observed if real else "未测", f'{row["result"]} {row["length"]} 字符' if real else "未测",
                yn("author"), yn("time"), row.get("images","未测"),
                row["saved"] if row.get("attempted") else "未测", yn("video"), row.get("comments","未测"),
                "合成材料断网恢复通过" if private else "恢复核对通过" if row.get("zip") else "未单测", url, key, row.get("date","—"), batch,
                transport, sample if ok else ("输入已保留" if row else "待实测"), status,
                (captions.get(n, {}).get("note","") if not direct else "") if ok else sample,
                retry, row.get("followup", "")]
        line.extend([route_name + " · 断网恢复通过" if report else ("缺真实材料" if shared else ""),
                     shared.get("sample",""), shared.get("via") or "", shared.get("expected",""),
                     report.get("length",""), report.get("attachments",""), report.get("localBytes",""),
                     shared.get("date",""), shared.get("note","")])
        line.extend([current.get("date",""), ROUND_ROUTES.get(route,""), current.get("sample",""),
                     current.get("expected",""), probe.get("length","") if route == "readable" else "",
                     probe.get("localBytes","") if route == "pdf" else "", current.get("note","")])
        line.extend([lane,rotation.get("date",""),rotation.get("sample",rotation.get("probe","")),fixture,
                     archive.get("sha256",""),"自动识别且原件恢复" if "document" in rotation else "",
                     feed.get("url",""),feed.get("sha256",""),rotation.get("note","")])
        source = historical or event.get("source",{})
        addresses = [event["sample"]] if "sample" in event else []
        addresses.extend(x["sample"] for x in event.get("controls",[]) if x["sample"] not in addresses)
        line.extend([event.get("date",""),event.get("before",""),DIRECT_ROUTES.get(event.get("route"),""),
                     " ".join(addresses),source.get("sha256",""),historical_link,
                     "自动识别且原件恢复" if "document" in event else "",event.get("note","")])
        line.extend(review_fields(latest))
        line.extend(review_fields(audit))
        entry = paths.get(n,{})
        addresses = [p["sample"] for p in entry.get("probes",[])]
        links, observations, digests = [], [], []
        if source := entry.get("source"):
            addresses.extend([entry["sample"], source["feed"]])
            digests.append(source["sha256"])
            observations.append("公开 RSS 断网复核")
        if endpoint := entry.get("endpoint"):
            addresses.append(endpoint["url"])
        for mode, extra in entry.get("supplement",{}).items():
            digests.append(extra["sha256"])
            observations.append(SUPPLEMENTS[mode][0] + ("通过" if extra["report"]["body"] else "未取得正文"))
            if "repository" in extra:
                links.append(f"https://github.com/{extra['repository']}/blob/{extra['commit']}/{quote(extra['path'])}")
            elif extra["sample"] not in links:
                links.append(extra["sample"])
        line.extend([entry.get("date",""),entry.get("before",""),CYCLE_ROUTES.get(entry.get("route"),""),
                     " ".join(addresses),"、".join(observations)," ".join(links)," ".join(digests),entry.get("note","")])
        line.extend(review_fields(current_work))
        entry = mobile.get(n, {})
        addresses = [p["sample"] for p in entry.get("probes", [])]
        links, observations, digests = [], [], []
        if source := entry.get("source"):
            addresses.append(entry["sample"])
            digests.append(source["sha256"])
            observations.append("同次 HTML 断网回放")
        extras = dict(entry.get("supplement", {}))
        if "negative" in entry:
            extras["negative"] = entry["negative"]
        for key, evidence in extras.items():
            digests.append(evidence["sha256"])
            links.append(f"https://github.com/{evidence['repository']}/blob/{evidence['commit']}/{quote(evidence['path'])}")
            observations.append({"share":"主动分享附文，正文跳过","kml":"主动 KML 文件，原件恢复","negative":"历史首页错页拒收"}[key])
        line.extend([entry.get("date",""),entry.get("before",""),CYCLE_ROUTES.get(entry.get("route"),""),
                     " ".join(addresses)," ".join(digests),"、".join(observations)," ".join(links),entry.get("note","")])
        entry = embedded.get(n, {})
        fields = review_fields(entry)
        control = entry.get("second") or entry.get("negative", {})
        fields[5:7] = [control.get("sample",""),control.get("sha256","")]
        line.extend(fields)
        line.extend(review_fields(captions.get(n, {})))
        current = formats.get(n, {})
        latest = public.get(n, {})
        if latest.get("report"):
            current = latest
        for check in (previous_link, link, edition):
            if check.get("route") == "direct":
                current = check
        observed = current.get("report")
        if current:
            upgraded = edition if edition.get("route") == "primary" else link
            assert current["before"] == (upgraded["before"] if upgraded.get("route") == "primary" else lane)
        if observed:
            more.append("\t".join([str(n),current["sample"],current["expected"]]))
            stats["补充附件"] += observed["saved"]
        scope = "主样本直连" if direct else "仅补充类型直连" if observed else "仅回放" if ok else "需本人提供"
        # The latest work request and the best supplemental capture need
        # not be from the same review (e.g. a merchant vs a city guide).
        link = editions.get(n,link)
        tested = [p for p in link.get("probes", []) if p["scope"] == "work"]
        status_label = {"primary":"主类型直连通过","guarded":"地址检查中止","held":"沿用限制","feed":"仅检查订阅入口"}.get(
            link.get("route"), "主类型未通过" if tested else "")
        line.extend([scope,link.get("date",""),status_label," ".join(p["sample"] for p in tested),
                     current.get("format",""),current.get("sample","")])
        if observed:
            line.extend(["归档标题已核对",f'{observed["result"]} {observed["length"]} 字符',"有" if observed["author"] else "未取",
                         "有" if observed["time"] else "未取",f'{observed["saved"]}/{observed["images"]}',
                         "原件与归档恢复通过",current["source"]["sha256"]])
        else:
            line.extend([""] * 7)
        line.extend([{27:"前轮桌面 DOM 回放",67:"前轮官方 JSON 卡片，无正文"}.get(n,""), link.get("note","")])
        label = {"guarded":"地址检查中止","held":"沿用限制","discovery":"仅检查入口",
                 "unavailable":"未取目标正文","direct":"补充类型直连通过"}.get(latest.get("route"),"")
        line.extend([latest.get("date",""),label," ".join(p["sample"] for p in latest.get("probes",[])),
                     latest.get("source",{}).get("sha256",""),observed["comments"] if observed else "",latest.get("note","")])
        if observed:
            assert not direct and status_label in {"未请求主类型","主类型未通过","沿用限制","地址检查中止","仅检查订阅入口"}
        label = {"guarded":"地址检查中止","held":"沿用限制","primary":"主样本直连通过","feed":"订阅受限",
                 "unavailable":"未取目标正文","direct":"补充类型直连通过"}.get(link.get("route"),"")
        historical = link if link.get("verified") else media.get(n,link)
        line.extend([label,historical.get("source",{}).get("sha256",""),current.get("note","")])
        evidence = media.get(n,{}).get("pages",[])
        kinds = {"browserDOM":"新取桌面 DOM 回放","archivedDOM":"历史实页 DOM 再投影","archivedHTML":"历史 HTML 离线投影"}
        labels = []
        for p in evidence:
            report = p["report"]
            title = kinds[p["kind"]] + " · " + report["kind"] + " · " + report["result"]
            if n == 27:
                title += f' · 正文图地址 {report["inline"]}/{report["inline"]+report["unloaded"]}'
            labels.append(title)
        line.extend([" / ".join(labels),
                     " ".join(p["sample"] for p in evidence), " ".join(p["sha256"] for p in evidence)])
        attachments = media.get(n,{}).get("attachments",{}).get("report")
        if attachments:
            files = attachments["files"]
            counts = Counter(f["role"] for f in files)
            line.extend([f'{len(files)}/{attachments["images"]}', sum(f["bytes"] for f in files),
                         " ".join(f"{label}{counts[k]}" for k,label in [("image","正文图"),("cover","封面"),("thumbnail","缩略图")] if counts[k])])
        else:
            line.extend([""] * 3)
        assert len(line) == len(HEADER)
        out.writerow(line)
        route = pattern.replace("|", r"\|") or "查询参数或保留网址"
        registry.append(f"|{n:02}|{name} |{platform}|{domains or '手动指定'}|{short or '—'}|{kind}|{status}|"+chr(96)+route+chr(96)+"|")
    intro = f"""# ClipFlow 第一轮平台登记表

数据来自 [平台注册表](../../Sources/ClipCore/PlatformRegistry.swift)、[样本清单](samples/)和[逐批记录](checks/)。执行 python Scripts/platforms.py 重新生成。独立平台按固定编号计一次。详见[验证口径](BREADTH_FIRST_PLAN.md)和[字段矩阵](COVERAGE_MATRIX.csv)。

登记 {len(definitions)} 项，网页提取实现 {sum(url != '-' for url, _ in samples.values())} 项，另有 {stats['需授权']} 项仅主动提供。基础样本闭环 {stats['基础适配已验证']} 项，其中主样本 Swift 直接联网 {stats['直接']} 项，主样本回放 {stats['基础适配已验证'] - stats['直接']} 项。部分可用 {stats['部分可用']} 项，受限阻塞 {stats['受限阻塞']} 项。实存正文图、封面或缩略图的来源 {stats['图片']} 项，共 {stats['已恢复图片']} 个已恢复的图片附件。状态只代表列出的样本，实机分享另验。

[29 项轮换](FORMAT_CHECKS.jsonl)、[社区及作品复查](PUBLIC_CHECKS.jsonl)、[链接复核](LINK_CHECKS.jsonl)与[原作品复核](DETAIL_CHECKS.jsonl)另核对[补充内容类型](FORMAT_INPUTS.tsv)。Vimeo 和 Wikipedia 主样本改为直连，猫途鹰景点见下方新记录。另有 {len(more)} 个平台的其他类型直连通过，实存及恢复 {stats['补充附件']} 个图片附件。按至少一种内容类型计算，有 {stats['直接'] + len(more)} 个平台具备直连证据，{stats['基础适配已验证']-stats['直接']-len(more)} 个仅有回放，4 个仍需本人提供。小黑盒游戏资料、知道日报文章、Dribbble Stories、Trakt 更新文章、CodePen Radio 简介、Yelp 社区指南、eBay 社区讨论和 NGA 活动规则分别独立于论坛帖、问答、设计稿、影视详情、Pen 作品、商户、商品页及论坛帖。

[公开作品与分享入队](PAGE_CHECKS.jsonl)单列 27 个来源的上一轮检查。21 次 Swift 直连均未取到目标正文。新取米游社桌面 DOM 1 份、既有实页 DOM 1 份、历史 HTML 离线投影 7 份通过已加载网页入队与恢复。没有增加直连数。

[新链接与图片复核](MEDIA_CHECKS.jsonl)前轮轮换 20 个仅回放平台和 7 种主作品。23 次 Swift 页面请求均未取得目标正文。另用回放来源中的公开图片链接实测下载、导出和独立恢复，共 {sum(len(row["attachments"]["report"]["files"]) for row in media.values() if "attachments" in row)} 个正文图、封面和缩略图。最后三列单列这些附件，不计入正文直连数。米游社同帖滚动前后两份桌面 DOM 只计一个来源。

[新作品与官方接口复核](PROVIDER_CHECKS.jsonl)前轮在 27 项中对 18 个平台发起 21 次新作品请求。8 个 HTML 未取得目标正文并经过断网反例复查，其他请求未取得可用页面。5 个平台地址检查中止，4 个沿用公开访问限制。分享入队与回放图片列保留历史证据。Trakt 可选接口仅实现临时查看，[配置与限制](LIMITATIONS.md)另列。没有增加作品直连计数。

[本轮跨地区与专题页检查](EDITION_CHECKS.jsonl)共 21 个新链接。中国站武侯祠景点页直连取得资料卡，正文与 10 张展示图经过独立资料区恢复。NGA 的论坛帖仍受限，同一活动规则页修复日期标签后直连复核通过，只计补充类型。上海博物馆的字段修正只经原始 HTML 断网回放。CodePen 早期官方 RSS 入口未返回可用订阅。

[主动输入复核](SHARE_CHECKS.jsonl)覆盖 {len(followups)} 个缺口，{stats['excerpt']} 个真实选文或附件来源、{stats['shared-url']} 个地点分享链接通过本机断网往返。这些历史输入不计入网页提取通过数，同一平台后续如有独立原页验证，按主样本单计。批次通过数只计算原网页、已加载页面或官方接口。

回放主证据分为原页 HTML {stats['原页 HTML 回放']} 项、第三方测试库历史原站 HTML {stats['历史原站 HTML 回放']} 项、实页 DOM {stats['实页 DOM 回放']} 项和官方 JSON {stats['官方 JSON 回放']} 项。基础闭环中的 {stats['片段']} 项仅取得介绍、摘要等部分正文。这里的“已验证”指样本提取与归档，不能据此推算当前直连可用率。

[前轮记录](ROUND_CHECKS.jsonl)中的 {stats['readable']} 项原站公开文本投影与 {stats['pdf']} 项 PDF 原件单列，不充抵帖子正文。[28 项轮换](ROTATION_CHECKS.jsonl)保留 {len(rotations)} 个缺口的限制、历史样本仓库与版本、字节数、校验值及两种订阅的复核结果。跨批次共 {len(documents)} 个来源有[只导入 HTML 文件](DOCUMENT_INPUTS.tsv)的断网测试，未预填原文网址，恢复后核对原件字节。每个来源只计一种主证据。

[48 项直连复核](DIRECT_CHECKS.jsonl)覆盖前轮 14 个缺口与 34 个回放来源，新增 {stats['本轮direct']} 项 Swift 直连，另有 {stats['本轮archive']} 项历史原站 HTML 和 {stats['本轮text']} 项可见文本投影。文本不计入通过。主证据以各自的样本为准，先前图片实存结果不转记到新的直连报告。另测了一份不同的贴吧首楼 HTML，独立文件导入及原件恢复通过。

[39 项轮换](CYCLE_CHECKS.jsonl)覆盖此前 12 项缺口和 27 项回放。新增 {stats['新批direct']} 项 Swift 直连和 {stats['新批archive']} 项历史原站 HTML 独立文件导入。历史输入、可见文本、主动提供和受限页不计入直连。限制、失败对照及复查命令见[轮换说明](BREADTH_FIRST_PLAN.md)。

[38 项复核](ACCESS_CHECKS.jsonl)覆盖此前 9 项缺口和 29 项回放。TikTok 从原页回放升级到直连，Behance 新增历史 HTML 与独立文件恢复。快手公告直连和转载摘录单列，短视频仍缺有效原页。未重发的旧限制与新请求分列记录。

[37 项轮换](PATH_CHECKS.jsonl)从 8 个缺口和 29 个回放来源继续。喜马拉雅专辑新增公开 RSS 直连。米游社另测一份 DOM，雪球原站文本回放、AllTrails 的 GPX 文件导入和快手、Chiphell 的失败对照均单独记录。

[36 项轮换](WORK_CHECKS.jsonl)从 8 项缺口和 28 个回放来源继续。Chiphell 首楼、雪球单帖新增历史原站 HTML 和独立文件恢复，当前直连仍失败。快手的两条短链仅确认跳转及作品 ID。未将回放、主动文件或分享附文升级为直连。

[移动页与文件复核](MOBILE_CHECKS.jsonl)覆盖 6 项缺口和 30 个回放来源。网易新闻移动文章新增 Swift 直连，恢复 3 张图片。快手附文与 AllTrails KML 只计主动输入，历史首页只作拒收对照。其余来源的请求失败、地址检查和未重试分别列出。

[35 项嵌入与分享页复核](EMBED_CHECKS.jsonl)从 6 项缺口和 29 项回放继续。腾讯视频移动分享页和 AllTrails 公开路线嵌入页新增直连资料卡。两条路线只计一个平台，复测时地址检查中止。快手两条短链仍未取得作品。微信视频号、朋友圈、QQ 空间、Discord 仍需本人提供。

[33 项作品与署名复核](CAPTION_CHECKS.jsonl)从 5 项缺口和 28 项回放继续。快手新增历史原站 HTML 回放，当前直连未通过。观察者网、百度知道和 Reddit 原页补充署名或时间，原有联网与图片实存记录不变。四个仅主动提供的来源仍缺本人授权材料。

## 批次

|批次|平台|通过数|
|---|---|---|
"""
    for batch, group in sorted(groups.items()):
        names = "、".join(n for n, _ in group)
        intro += f"|{batch or '待测'}|{names}|{sum(int(ok) for _,ok in group)}/{len(group)}|\n"
    intro += """
## 网址分派

域名按完整标签匹配。共享域名可再限定路径。短链列只表示独立规则，常规子域和站内短路径也可匹配。没有列出不表示平台没有短链。表达式只用于提取身份，查询参数、租户作用域和具体类型由代码另行判断。未匹配身份时保留完整网址。规则测试不证明线上短链仍然有效。

|编号|平台|ID|域名|短链|默认类型|状态|路径提取|
|---|---|---|---|---|---|---|---|
"""
    return {"FORMAT_INPUTS.tsv":"\n".join(more)+"\n", "DOCUMENT_INPUTS.tsv":"\n".join(documents)+"\n", "ROUND_INPUTS.tsv":"\n".join(probes)+"\n", "SHARE_INPUTS.tsv":"\n".join(inputs)+"\n", "COVERAGE_MATRIX.csv":result.getvalue(), "PLATFORM_REGISTRY.md":intro+"\n".join(registry)+"\n"}


if __name__ == "__main__":
    parser = argparse.ArgumentParser()
    parser.add_argument("--check", action="store_true")
    parser.add_argument("--check-replay", type=Path, metavar="DIR", help="compare one offline probe JSON per recorded replay")
    parser.add_argument("--check-shared", type=Path, metavar="DIR", help="compare offline selection and location reports")
    parser.add_argument("--check-round", type=Path, metavar="DIR", help="compare text projections, DOM replays and original PDF receipt")
    parser.add_argument("--check-rotation", type=Path, metavar="DIR", help="verify historical HTML, XML and probe receipts")
    parser.add_argument("--check-direct", type=Path, metavar="DIR", help="verify the 48-source audit and corresponding probe files")
    parser.add_argument("--check-cycle", type=Path, metavar="DIR", help="verify the 39-source rotation and negative controls")
    parser.add_argument("--check-access", type=Path, metavar="DIR", help="verify the 38-source review and supplementary evidence")
    parser.add_argument("--check-paths", type=Path, metavar="DIR", help="verify the 37-source review with feed, DOM, text and GPX evidence")
    parser.add_argument("--check-works", type=Path, metavar="DIR", help="verify the 36-source review with historical pages and unsuccessful live probes")
    parser.add_argument("--check-mobile", type=Path, metavar="DIR", help="verify mobile probes, shares and route files")
    parser.add_argument("--check-embed", type=Path, metavar="DIR", help="verify mobile video and public trail card evidence")
    parser.add_argument("--check-caption", type=Path, metavar="DIR", help="verify work captions and article metadata receipts")
    parser.add_argument("--check-public", type=Path, metavar="DIR", help="verify new public community formats and historical work comparisons")
    parser.add_argument("--check-links", type=Path, metavar="DIR", help="check video card, game, primary work and access evidence")
    parser.add_argument("--check-formats", type=Path, metavar="DIR", help="verify separate editorial and primary receipts")
    parser.add_argument("--check-details",type=Path,metavar="DIR",help="check original works, changelog and encyclopedia evidence")
    parser.add_argument("--check-pages", type=Path, metavar="DIR", help="verify page checks separately from direct requests")
    parser.add_argument("--check-media", type=Path, metavar="DIR", help="check separate website, DOM and attachment receipts")
    parser.add_argument("--check-providers", type=Path, metavar="DIR", help="check new public samples against history and compare receipts")
    parser.add_argument("--check-editions", type=Path, metavar="DIR", help="verify public event and attraction responses and media hashes")
    args = parser.parse_args()
    if args.check_editions:
        edition_reports(args.check_editions)
    if args.check_providers:
        page_reports(args.check_providers,providers=True)
    if args.check_media:
        page_reports(args.check_media,media=True)
        args.check = True
    if args.check_pages:
        page_reports(args.check_pages)
        args.check = True
    if args.check_details:
        detail_reports(args.check_details)
        args.check = True
    if args.check_links:
        link_reports(args.check_links)
        args.check = True
    if args.check_public:
        public_reports(args.check_public)
        args.check = True
    if args.check_formats:
        format_reports(args.check_formats)
        args.check = True
    if args.check_caption:
        caption_reports(args.check_caption)
        args.check = True
    if args.check_embed:
        embed_reports(args.check_embed)
        args.check = True
    if args.check_mobile:
        mobile_reports(args.check_mobile)
        args.check = True
    if args.check_works:
        work_reports(args.check_works)
        args.check = True
    if args.check_paths:
        path_reports(args.check_paths)
        args.check = True
    if args.check_access:
        access_reports(args.check_access)
        args.check = True
    if args.check_cycle:
        cycle_reports(args.check_cycle)
        args.check = True
    if args.check_direct:
        direct_reports(args.check_direct)
        args.check = True
    if args.check_rotation:
        rotation_reports(args.check_rotation)
        args.check = True
    if args.check_round:
        round_reports(args.check_round)
        args.check = True
    if args.check_shared:
        share_reports(args.check_shared)
        args.check = True
    if args.check_replay:
        check_replay(args.check_replay)
        args.check = True
    for name, text in render().items():
        file = OUTPUT / name
        if args.check:
            if file.read_text(encoding="utf8") != text:
                raise SystemExit("Stale: " + name)
        else:
            file.write_bytes(text.encode("utf8"))
        print(name, "OK")
