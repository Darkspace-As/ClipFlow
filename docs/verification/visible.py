"""Exercise the share preprocessor on pinned UTF-8 fixtures, without networking.
Uses Playwright Chromium. No origin script, stylesheet or iframe may load.
This checks a DOM derived from saved HTML, never a live Safari capture.
"""
import argparse
import hashlib
import json
from pathlib import Path

from playwright.sync_api import sync_playwright

ROOT = Path(__file__).resolve().parents[2]


def project(browser, html, url):
    js = (ROOT / "Share/Preprocess.js").read_text(encoding="utf8")
    context = browser.new_context(offline=True, service_workers="block")
    page = context.new_page()
    try:
        def route(handler):
            if handler.request.url != url or not handler.request.is_navigation_request():
                return handler.abort()
            handler.fulfill(status=200, content_type="text/html; charset=utf-8",
                            headers={"Content-Security-Policy": "default-src 'none'; style-src 'unsafe-inline'; "
                                     "base-uri 'none'; form-action 'none'; sandbox allow-same-origin",
                                     "Cache-Control": "no-store"}, body=html)
        context.route("**/*", route)
        page.goto(url, wait_until="domcontentloaded")
        result = page.evaluate("() => {" + js + """
            let projection;
            ExtensionPreprocessingJS.run({completionFunction(value){projection=value}});
            return projection
        }""")
        assert result["url"] == url and result["html"] and not result["selection"]
        return result["html"].encode()
    finally:
        context.close()


def controls(browser):
    # Negative cases are synthetic. No capture evidence is recorded.
    card = b"""<meta name=csrf-token content=SECRET><form><input value=SECRET></form>
        <script>document.body.innerText="SECRET"</script>
        <div class=biz-page-header><div itemprop=aggregateRating>
        <meta itemprop=ratingValue content=4.5><meta itemprop=ratingValue content=SECRET></div></div>"""
    yelp = project(browser, card, "https://www.yelp.com/biz/sample")
    assert b'content="4.5"' in yelp and b"SECRET" not in yelp
    assert b"4.5" not in project(browser, card, "https://example.org/biz/sample")
    item = b"""<div id=mainContent><form action=/SECRET><input value=SECRET>
        <div id=vi-mskumap-none><span id=prcIsum itemprop=price content=1.99></span>
        <span itemprop=priceCurrency content=SECRET></span></div>
        <div id=vi-itm-cond itemprop=itemCondition><input value=SECRET></div></form></div>"""
    saved = project(browser, item, "https://www.ebay.com/itm/12345")
    assert b"1.99" in saved and b"SECRET" not in saved and b"<form" not in saved
    assert b"1.99" not in project(browser, item, "https://www.ebay.com/my/account")
    pen = b"""<link rel=alternate type="application/json+oembed"
        href="https://codepen.io/api/oembed?url=https://codepen.io/ada/pen/abc&amp;format=json">"""
    page = "https://codepen.io/ada/details/abc"
    assert b"oembed" in project(browser, pen, page)
    for changed in [pen.replace(b"ada", b"other"), pen.replace(b"abc", b"xyz"),
                    pen.replace(b"json\">", b"json&amp;token=SECRET\">")]:
        assert b"oembed" not in project(browser, changed, page)
    post = b'<article class=pt-entry-page data-pt-id=1234567890abcdef12345678 data-pt-entry-page=1234567890abcdef12345679></article>'
    assert b"data-pt" not in project(browser, post, "https://roadmap.trakt.tv/changelog/test")


def check(browser, folder):
    data = ROOT / "docs/platforms/PAGE_CHECKS.jsonl"
    count = 0
    for row in map(json.loads, data.read_text(encoding="utf8").splitlines()):
        for case in row.get("pages", []):
            if "input" not in case:
                continue  # newly loaded DOM has no saved precursor
            source = case["input"]
            html = (folder / source["file"]).read_bytes()
            assert hashlib.sha256(html).hexdigest() == source["sha256"]
            actual = project(browser, html, case["sample"])
            assert hashlib.sha256(actual).hexdigest() == case["sha256"], case["file"]
            count += 1
    assert count == 8
    print("Matched offline projections:", count)


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("folder", type=Path, nargs="?", help="Optional pinned local inputs")
    parser.add_argument("--channel", help="Installed Chromium channel, e.g. msedge")
    args = parser.parse_args()
    with sync_playwright() as playwright:
        client = playwright.chromium.launch(channel=args.channel, headless=True)
        try:
            controls(client)
            print("Synthetic controls passed with Chromium", client.version)
            if args.folder:
                check(client, args.folder)
        finally:
            client.close()
