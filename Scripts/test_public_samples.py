"""Offline checks for the verification tool, not live platform samples."""
import unittest

from Scripts.public_samples import reserve, work_key


class PublicSamplesTests(unittest.TestCase):
    def test_aliases_and_tracking_do_not_reopen_a_work(self):
        for first, other in (
            ("xiaoheihe.cn/app/bbs/link/555", "www.xiaoheihe.cn/bbs/post_share?link_id=555"),
            ("www.ebay.com/itm/old-title/12345", "ebay.com/itm/12345?ref=9"),
            ("codepen.io/kai/details/AbCd", "codepen.io/editor/kai/pen/AbCd/?utm_campaign=test"),
            ("ebay.co.uk/itm/new/12345", "www.ebay.com/itm/12345"),
            ("tripadvisor.cn/Attraction_Review-g1-d2-Reviews-A.html", "tripadvisor.com/Attraction_Review-g1-d2-Reviews-B.html"),
            ("app.trakt.tv/shows/test", "trakt.tv/shows/test/"),
            ("www.chiphell.com/thread-123-2-3.html", "www.chiphell.com/forum.php?mod=viewthread&tid=123"),
            ("news.qq.com/rain/a/20261225A111", "view.inews.qq.com/a/20261225A111?from=mobile"),
            ("guancha.cn/tech/2024_12_20_987321_s.shtml", "www.guancha.cn/tech/2024_12_20_987321.shtml"),
        ):
            with self.subTest(first=first):
                known = {}
                reserve(known, "https://" + first, "earlier")
                with self.assertRaisesRegex(ValueError, "repeats earlier"):
                    reserve(known, "https://" + other, "new")

    def test_distinct_same_day_articles_and_topic_keys_survive(self):
        for base, suffixes in (
            ("https://www.guancha.cn/tech/2026_12_20_", ("524321.shtml", "524323.shtml")),
            ("https://bbs.nga.cn/read.php?tid=", ("1", "2")),
            ("https://news.qq.com/a/20150505/", ("038731.htm", "038732.htm")),
            ("https://mp.weixin.qq.com/s?__biz=abc&mid=1&idx=", ("4", "5")),
        ):
            self.assertNotEqual(*(work_key(base + value) for value in suffixes))

    def test_unsafe_input_is_not_recorded(self):
        known = {}
        for url in ("http://example.org/a", "https://user@example.org/a", "file:///not-a-work"):
            with self.assertRaises(ValueError):
                reserve(known, url, "candidate")
        self.assertFalse(known)
