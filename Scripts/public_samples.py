"""Offline preflight for public sample rotation. Never resolve URLs or follow links here."""
import argparse
import json
import re
from pathlib import Path
from urllib.parse import parse_qsl, urlsplit

ROOT = Path(__file__).resolve().parents[1] / "docs/platforms"


def work_key(url):
    parsed = urlsplit(url)
    host = (parsed.hostname or "").lower().removeprefix("www.")
    path = parsed.path.rstrip("/")
    if parsed.scheme not in ("http", "https") or not host or parsed.username is not None:
        raise ValueError("invalid public sample")
    query = [(k, v) for k, v in parse_qsl(parsed.query) if not k.startswith("utm_")]
    # Deliberately conservative. A new slug, view, tracking code or host alias
    # for a known work is not a fresh opportunity to fetch it.
    def param(name):
        return next((v for k, v in query if k == name), "")
    for hosts, pattern, field in (
        (("xiaoheihe.cn", "api.xiaoheihe.cn"), r"/(?:app/bbs/link|bbs/post_share|bbs/link)(?:/([\w-]+))?", "link_id"),
        (("kuaishou.com", "v.m.chenzhongtech.com"), r"/(?:short-video|fw/photo|fw/long-video)/([\w-]+)", "photoId"),
        (("bbs.nga.cn", "nga.178.com", "ngabbs.com"), r"/read\.php", "tid"),
        (("tieba.baidu.com", "tieba.baidu.cn"), r"/p/(\d+)", "kz"),
        (("miyoushe.com", "m.miyoushe.com"), r"/\w+/article/(\d+)", ""),
        (("zhidao.baidu.com",), r"/question/(\d+)", ""),
        (("chiphell.com",), r"/thread-(\d+)", "tid"),
        (("dribbble.com",), r"/shots/(\d+)", ""),
        (("codepen.io",), r"/(?:editor/)?[^/]+/(?:pen|full|details|embed|debug)/([\w-]+)", ""),
        (("ebay.com", "m.ebay.com", "ebay.co.uk", "ebay.de", "ebay.ca", "ebay.com.au"),
         r"/itm/(?:[^/]+/)?(\d+)$", "item"),
        (("behance.net",), r"/gallery/(\d+)", ""),
        (("tripadvisor.com", "tripadvisor.co.uk", "tripadvisor.cn", "tripadvisor.jp"), r"/[^/]+-d(\d+)-", ""),
        (("news.qq.com", "new.qq.com", "view.inews.qq.com"), r"/(?:rain/)?a/([\w-]+)$", ""),
        (("xueqiu.com",), r"/\d+/(\d+)", ""),
        (("youtube.com", "m.youtube.com", "youtu.be"), r"/(?:shorts/|live/|embed/)?([\w-]{11})$", "v"),
        (("y.qq.com", "i.y.qq.com"), r"/(?:n/ryqq/|n/yqq/)?album(?:Detail)?/(\w+)", "albummid"),
    ):
        if host in hosts:
            match = re.match(pattern, path)
            value = (match and match.groups() and match[1]) or (field and param(field))
            if value:
                return hosts[0], value
    if host == "mp.weixin.qq.com" and path == "/s":
        return host, path, param("__biz"), param("mid"), param("idx")
    if host == "m.guancha.cn":
        host = "guancha.cn"
    article = re.search(r"/\d{4}_\d{2}_\d{2}_(\d+)(?:_(?:\d+|s))?\.s?html?$", path)
    if host == "guancha.cn" and article:
        return host, article[1]
    if host in ("media-og.trakt.tv", "app.trakt.tv", "og.trakt.tv"):
        host = "trakt.tv"
    return host, path, tuple(sorted((k, v) for k, v in query if k in ("id", "p", "aid", "post_id", "link_id", "tid")))


def history(exclude=None):
    known = {}
    def add(value):
        if isinstance(value, list):
            for child in value:
                add(child)
        elif isinstance(value, dict):
            for child in value.values():
                add(child)
        elif isinstance(value, str) and value.startswith(("https://", "http://")):
            known.setdefault(work_key(value), file.name)

    for file in sorted(ROOT.rglob("*")):
        # The top-level *_INPUTS tables are generated from the receipts.
        # Do not let a report reject its own generated row on the next run.
        if exclude is not None and file.parent == ROOT and file.name.endswith("_INPUTS.tsv"):
            continue
        if file == exclude or file.suffix not in (".jsonl", ".tsv"):
            continue
        for line in file.read_text(encoding="utf-8-sig").splitlines():
            if line.strip():
                add(json.loads(line) if file.suffix == ".jsonl" else line.split("\t"))
    return known


def reserve(known, sample, label):
    if not sample.startswith("https://"):
        raise ValueError("new samples require HTTPS")
    key = work_key(sample)
    if key in known:
        raise ValueError(f"{label} repeats {known[key]}")
    known[key] = label


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description="Check new public HTTPS works against recorded inputs, without HTTP.")
    parser.add_argument("urls", nargs="+")
    args = parser.parse_args()
    seen = history()
    for index, sample in enumerate(args.urls, 1):
        try:
            reserve(seen, sample, f"sample {index}")
        except ValueError as exc:
            parser.error(str(exc))
    print(f"{len(args.urls)} candidate(s) absent from recorded inputs. Check access policy and PublicWeb separately.")
