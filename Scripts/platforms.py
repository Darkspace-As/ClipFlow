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
          "结果 状态 阻塞原因 后续 缺口复查").split()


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
    registry = []
    for n, (platform, name, domains, short, kind, pattern, selectors) in definitions.items():
        url, key = samples[n]
        batch, row = checks.get(n, ("", {}))
        method = row.get("transport", "")
        private = url == "-"
        real = bool(row) and method != "synthetic"
        ok = row.get("review", False)
        status = "基础适配待验证"
        if private:
            status = "需授权"
        elif ok:
            status = "基础适配已验证"
        elif real:
            status = "部分可用" if row["title"] or row["body"] else "受限阻塞"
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
        assert len(line) == len(HEADER)
        out.writerow(line)
        route = pattern.replace("|", r"\|") or "查询参数或保留网址"
        registry.append(f"|{n:02}|{name} |{platform}|{domains or '手动指定'}|{short or '—'}|{kind}|{status}|"+chr(96)+route+chr(96)+"|")
    intro = f"""# ClipFlow 第一轮平台登记表

数据来自 [平台注册表](../../Sources/ClipCore/PlatformRegistry.swift)、[样本清单](samples/)和[逐批记录](checks/)。执行 python Scripts/platforms.py 重新生成。独立平台按固定编号计一次。详见[验证口径](BREADTH_FIRST_PLAN.md)和[字段矩阵](COVERAGE_MATRIX.csv)。

登记 {len(definitions)} 项，网页提取实现 {sum(url != '-' for url, _ in samples.values())} 项，另有 {stats['需授权']} 项仅主动提供。基础样本闭环 {stats['基础适配已验证']} 项，其中 Swift 直接联网 {stats['直接']} 项，真实输入回放 {stats['基础适配已验证'] - stats['直接']} 项。部分可用 {stats['部分可用']} 项，受限阻塞 {stats['受限阻塞']} 项。实存正文图、封面或缩略图的来源 {stats['图片']} 项，共 {stats['已恢复图片']} 个已恢复的图片附件。状态只代表列出的样本，实机分享另验。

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
    return {"COVERAGE_MATRIX.csv":result.getvalue(), "PLATFORM_REGISTRY.md":intro+"\n".join(registry)+"\n"}


if __name__ == "__main__":
    parser = argparse.ArgumentParser()
    parser.add_argument("--check", action="store_true")
    parser.add_argument("--check-replay", type=Path, metavar="DIR", help="compare one offline probe JSON per recorded replay")
    args = parser.parse_args()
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
