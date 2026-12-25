"""Regenerate the public sample matrix from the app definitions and manually reviewed observations."""
import argparse
import csv
import io
import json
import re
from collections import Counter
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
OUTPUT = ROOT / "docs/platforms"
STATES = "未开始 已识别 基础适配待验证 基础适配已验证 部分可用 需授权 受限阻塞 深度适配完成".split()
HEADER = ("编号 平台 平台ID 域名 短链 默认类型 样本类型 入口 分享接收 链接识别 稳定ID 标题 正文或说明 作者 "
          "发布原文时间 图片引用 实存图片 视频作品链接 原评论实取 Markdown与ZIP 样本 预期关键词 日期 批次 测试方式 "
          "结果 状态 阻塞原因 后续 缺口复查 主动收录验证 主动样本 摘录出处 命中词 选文或坐标字符 附件数 实存字节 主动输入复核日期 主动输入限制与依据 "
          "本轮复查日期 本轮入口 本轮样本 核对词或文件SHA256 本轮分区字数 本轮文档字节 本轮结果与限制").split()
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
                assert record["transport"] in {"html", "offline", "offline-oembed", "oembed", "api", "offline-api", "rendered"}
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
    """Only independently reviewed HTML/JSON and real DOM are main-matrix passes."""
    definitions, _, checks = read()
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
            assert "report" not in row and not original.get("review")
            continue
        item = row["report"]
        assert item["number"] == n and item["platform"] == row["platform"]
        assert item["transport"] == route and item["zip"] and not item["attempted"]
        assert row["sample"].startswith("https://") and row["expected"]
        if route == "pdf":
            assert not original.get("review") and item["localBytes"] > 0
            assert re.fullmatch("[0-9a-f]{64}",row["expected"]) and item["sha256"] == row["expected"]
            suffix = "live"
        elif route == "readable":
            assert not original.get("review") and item["length"] > 0 and item["body"]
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
                import hashlib
                raw = (folder / f"{n}.txt").read_bytes()
                if hashlib.sha256(raw).hexdigest() != row["sourceSHA256"] or len(raw.split(b"\n")) != row["lines"]:
                    raise SystemExit(f"Public text mismatch: {n}")
    assert set(rows) == set(history) and len(rows) == 30
    if folder:
        print("Round reports OK:", sum("report" in r for r in rows.values()))
    return rows


def check_replay(folder):
    """Compare offline core output, including failures, without storing source data."""
    _, _, records = read()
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
        if result.get("transport") not in {"offline", "offline-oembed", "offline-api", "rendered"} or result.get("attempted") is not False:
            problems.append(f"{n}: expected replay without image requests")
        for key in ("number", "platform", "kind", "title", "body", "author", "time", "length", "result",
                    "id", "images", "video", "comments", "zip"):
            # Saved image paths replace remote URLs in inline Markdown.
            expected = row.get("replayLength", row[key]) if key == "length" else row[key]
            if result.get(key) != expected:
                problems.append(f"{n}: {key} mismatch")
        tested += 1
    if problems:
        raise SystemExit("\n".join(problems))
    print(f"Replay OK: {tested} samples")


def render():
    definitions, samples, checks = read()
    result = io.StringIO()
    out = csv.writer(result, lineterminator="\n")
    out.writerow(HEADER)
    stats, groups = Counter(), {}
    followups = share_reports()
    rounds = round_reports()
    inputs, probes = [], []
    registry = []
    for n, (platform, name, domains, short, kind, pattern, selectors) in definitions.items():
        url, key = samples[n]
        batch, row = checks.get(n, ("", {}))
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
        stats["直接"] += int(ok and method in {"html", "oembed", "api"})
        stats["图片"] += int(row.get("saved", 0) > 0)
        stats["已恢复图片"] += row.get("saved", 0)
        groups.setdefault(batch, []).append((name, ok))
        transport = {"html":"Swift 联网", "offline":"公开 HTML 回放", "offline-oembed":"官方 JSON 回放",
                     "rendered":"浏览器公开页面预处理回放", "api":"Swift API 联网", "offline-api":"官方 API JSON 回放",
                     "oembed":"Swift oEmbed 联网", "unavailable":"Swift 请求未取得 HTML",
                     "synthetic":"模拟主动分享", "":"未测"}.get(method, "网络失败")
        if row.get("replay"):
            transport += " + 断网复核"
        def yn(field):
            return ("有" if row.get(field) else "无") if real else "未测"
        entry = "主动输入" if private else "网页或主动输入"
        sample = row.get("note", "")
        retry = "已加载页或授权样本" if not ok else "主题扩样及完整度"
        if row.get("attempted") and row["saved"] < row["images"]:
            retry = "复核失败配图"
        if private:
            retry = "本人自愿提供文字或文件"
        observed = "关键词命中" if row.get("title") else "未核实或未命中"
        receipt = "文字模拟" if private else "链接收件"
        line = [f"{n:02}", name, platform, domains or "无", short or "未单列", kind, row.get("kind","—"),
                entry, receipt if row else "待测", "手动标明" if n == 13 else "规则已测", yn("id"),
                observed if real else "未测", f'{row["result"]} {row["length"]} 字符' if real else "未测",
                yn("author"), yn("time"), row.get("images","未测"),
                row["saved"] if row.get("attempted") else "未测", yn("video"), row.get("comments","未测"),
                "恢复核对通过" if row.get("zip") else "未单测", url, key, row.get("date","—"), batch,
                transport, sample if ok else ("输入已保留" if row else "待实测"), status, "" if ok else sample, retry, row.get("followup", "")]
        line.extend([route_name + " · 断网恢复通过" if report else ("缺真实材料" if shared else ""),
                     shared.get("sample",""), shared.get("via") or "", shared.get("expected",""),
                     report.get("length",""), report.get("attachments",""), report.get("localBytes",""),
                     shared.get("date",""), shared.get("note","")])
        line.extend([current.get("date",""), ROUND_ROUTES.get(route,""), current.get("sample",""),
                     current.get("expected",""), probe.get("length","") if route == "readable" else "",
                     probe.get("localBytes","") if route == "pdf" else "", current.get("note","")])
        assert len(line) == len(HEADER)
        out.writerow(line)
        route = pattern.replace("|", r"\|") or "查询参数或保留网址"
        registry.append(f"|{n:02}|{name} |{platform}|{domains or '手动指定'}|{short or '—'}|{kind}|{status}|"+chr(96)+route+chr(96)+"|")
    intro = f"""# ClipFlow 第一轮平台登记表

数据来自 [平台注册表](../../Sources/ClipCore/PlatformRegistry.swift)、[样本清单](samples/)和[逐批记录](checks/)。执行 python Scripts/platforms.py 重新生成。独立平台按固定编号计一次。详见[验证口径](BREADTH_FIRST_PLAN.md)和[字段矩阵](COVERAGE_MATRIX.csv)。

登记 {len(definitions)} 项，网页提取实现 {sum(url != '-' for url, _ in samples.values())} 项，另有 {stats['需授权']} 项仅主动提供。基础样本闭环 {stats['基础适配已验证']} 项，其中 Swift 直接联网 {stats['直接']} 项，真实输入回放 {stats['基础适配已验证'] - stats['直接']} 项。部分可用 {stats['部分可用']} 项，受限阻塞 {stats['受限阻塞']} 项。实存正文图、封面或缩略图的来源 {stats['图片']} 项，共 {stats['已恢复图片']} 个已恢复的图片附件。状态只代表列出的样本，实机分享另验。

[主动输入复核](SHARE_CHECKS.jsonl)覆盖 {len(followups)} 个缺口，{stats['excerpt']} 个真实选文或附件来源、{stats['shared-url']} 个地点分享链接通过本机断网往返。这些历史输入不计入网页提取通过数，同一平台后续如有独立原页验证，按主样本单计。批次通过数只计算原网页、已加载页面或官方接口。

[最近轮换](ROUND_CHECKS.jsonl)另有 {stats['readable']} 项原站公开文本投影与 {stats['pdf']} 项 PDF 原件实测，保持部分可用。文本投影不验证客户端取页或页面 DOM，文档恢复不验证帖子正文。原始测试与本轮路径分列，同一平台不重复计数。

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
    return {"ROUND_INPUTS.tsv":"\n".join(probes)+"\n", "SHARE_INPUTS.tsv":"\n".join(inputs)+"\n", "COVERAGE_MATRIX.csv":result.getvalue(), "PLATFORM_REGISTRY.md":intro+"\n".join(registry)+"\n"}


if __name__ == "__main__":
    parser = argparse.ArgumentParser()
    parser.add_argument("--check", action="store_true")
    parser.add_argument("--check-replay", type=Path, metavar="DIR", help="compare one offline probe JSON per recorded replay")
    parser.add_argument("--check-shared", type=Path, metavar="DIR", help="compare offline selection and location reports")
    parser.add_argument("--check-round", type=Path, metavar="DIR", help="compare text projections, DOM replays and original PDF receipt")
    args = parser.parse_args()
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
