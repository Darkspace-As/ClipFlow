# ClipFlow 第一轮平台登记表

数据来自 [平台注册表](../../Sources/ClipCore/PlatformRegistry.swift)、[样本清单](samples/)和[逐批记录](checks/)。执行 python Scripts/platforms.py 重新生成。独立平台按固定编号计一次。详见[验证口径](BREADTH_FIRST_PLAN.md)和[字段矩阵](COVERAGE_MATRIX.csv)。

登记 120 项，网页提取实现 116 项，另有 4 项仅主动提供。基础样本闭环 116 项，其中主样本 Swift 直接联网 90 项，主样本回放 26 项。部分可用 0 项，受限阻塞 0 项。实存正文图、封面或缩略图的来源 33 项，共 123 个已恢复的图片附件。状态只代表列出的样本，实机分享另验。

[29 项轮换](FORMAT_CHECKS.jsonl)、[社区及作品复查](PUBLIC_CHECKS.jsonl)、[链接复核](LINK_CHECKS.jsonl)与[原作品复核](DETAIL_CHECKS.jsonl)另核对[补充内容类型](FORMAT_INPUTS.tsv)。Vimeo 和 Wikipedia 主样本改为直连，猫途鹰景点见下方新记录。另有 8 个平台的其他类型直连通过，实存及恢复 38 个图片附件。按至少一种内容类型计算，有 98 个平台具备直连证据，18 个仅有回放，4 个仍需本人提供。小黑盒游戏资料、知道日报文章、Dribbble Stories、Trakt 更新文章、CodePen Radio 简介、Yelp 社区指南、eBay 社区讨论和 NGA 活动规则分别独立于论坛帖、问答、设计稿、影视详情、Pen 作品、商户、商品页及论坛帖。

[公开作品与分享入队](PAGE_CHECKS.jsonl)单列 27 个来源的上一轮检查。21 次 Swift 直连均未取到目标正文。新取米游社桌面 DOM 1 份、既有实页 DOM 1 份、历史 HTML 离线投影 7 份通过已加载网页入队与恢复。没有增加直连数。

[新链接与图片复核](MEDIA_CHECKS.jsonl)前轮轮换 20 个仅回放平台和 7 种主作品。23 次 Swift 页面请求均未取得目标正文。另用回放来源中的公开图片链接实测下载、导出和独立恢复，共 23 个正文图、封面和缩略图。最后三列单列这些附件，不计入正文直连数。米游社同帖滚动前后两份桌面 DOM 只计一个来源。

[新作品与官方接口复核](PROVIDER_CHECKS.jsonl)前轮在 27 项中对 18 个平台发起 21 次新作品请求。8 个 HTML 未取得目标正文并经过断网反例复查，其他请求未取得可用页面。5 个平台地址检查中止，4 个沿用公开访问限制。分享入队与回放图片列保留历史证据。Trakt 可选接口仅实现临时查看，[配置与限制](LIMITATIONS.md)另列。没有增加作品直连计数。

[本轮跨地区与专题页检查](EDITION_CHECKS.jsonl)共 21 个新链接。中国站武侯祠景点页直连取得资料卡，正文与 10 张展示图经过独立资料区恢复。NGA 的论坛帖仍受限，同一活动规则页修复日期标签后直连复核通过，只计补充类型。上海博物馆的字段修正只经原始 HTML 断网回放。CodePen 早期官方 RSS 入口未返回可用订阅。

[主动输入复核](SHARE_CHECKS.jsonl)覆盖 30 个缺口，16 个真实选文或附件来源、1 个地点分享链接通过本机断网往返。这些历史输入不计入网页提取通过数，同一平台后续如有独立原页验证，按主样本单计。批次通过数只计算原网页、已加载页面或官方接口。

回放主证据分为原页 HTML 5 项、第三方测试库历史原站 HTML 18 项、实页 DOM 3 项和官方 JSON 0 项。基础闭环中的 52 项仅取得介绍、摘要等部分正文。这里的“已验证”指样本提取与归档，不能据此推算当前直连可用率。

[前轮记录](ROUND_CHECKS.jsonl)中的 8 项原站公开文本投影与 1 项 PDF 原件单列，不充抵帖子正文。[28 项轮换](ROTATION_CHECKS.jsonl)保留 28 个缺口的限制、历史样本仓库与版本、字节数、校验值及两种订阅的复核结果。跨批次共 22 个来源有[只导入 HTML 文件](DOCUMENT_INPUTS.tsv)的断网测试，未预填原文网址，恢复后核对原件字节。每个来源只计一种主证据。

[48 项直连复核](DIRECT_CHECKS.jsonl)覆盖前轮 14 个缺口与 34 个回放来源，新增 9 项 Swift 直连，另有 1 项历史原站 HTML 和 1 项可见文本投影。文本不计入通过。主证据以各自的样本为准，先前图片实存结果不转记到新的直连报告。另测了一份不同的贴吧首楼 HTML，独立文件导入及原件恢复通过。

[39 项轮换](CYCLE_CHECKS.jsonl)覆盖此前 12 项缺口和 27 项回放。新增 1 项 Swift 直连和 3 项历史原站 HTML 独立文件导入。历史输入、可见文本、主动提供和受限页不计入直连。限制、失败对照及复查命令见[轮换说明](BREADTH_FIRST_PLAN.md)。

[38 项复核](ACCESS_CHECKS.jsonl)覆盖此前 9 项缺口和 29 项回放。TikTok 从原页回放升级到直连，Behance 新增历史 HTML 与独立文件恢复。快手公告直连和转载摘录单列，短视频仍缺有效原页。未重发的旧限制与新请求分列记录。

[37 项轮换](PATH_CHECKS.jsonl)从 8 个缺口和 29 个回放来源继续。喜马拉雅专辑新增公开 RSS 直连。米游社另测一份 DOM，雪球原站文本回放、AllTrails 的 GPX 文件导入和快手、Chiphell 的失败对照均单独记录。

[36 项轮换](WORK_CHECKS.jsonl)从 8 项缺口和 28 个回放来源继续。Chiphell 首楼、雪球单帖新增历史原站 HTML 和独立文件恢复，当前直连仍失败。快手的两条短链仅确认跳转及作品 ID。未将回放、主动文件或分享附文升级为直连。

[移动页与文件复核](MOBILE_CHECKS.jsonl)覆盖 6 项缺口和 30 个回放来源。网易新闻移动文章新增 Swift 直连，恢复 3 张图片。快手附文与 AllTrails KML 只计主动输入，历史首页只作拒收对照。其余来源的请求失败、地址检查和未重试分别列出。

[35 项嵌入与分享页复核](EMBED_CHECKS.jsonl)从 6 项缺口和 29 项回放继续。腾讯视频移动分享页和 AllTrails 公开路线嵌入页新增直连资料卡。两条路线只计一个平台，复测时地址检查中止。快手两条短链仍未取得作品。微信视频号、朋友圈、QQ 空间、Discord 仍需本人提供。

[33 项作品与署名复核](CAPTION_CHECKS.jsonl)从 5 项缺口和 28 项回放继续。快手新增历史原站 HTML 回放，当前直连未通过。观察者网、百度知道和 Reddit 原页补充署名或时间，原有联网与图片实存记录不变。四个仅主动提供的来源仍缺本人授权材料。

## 批次

|批次|平台|通过数|
|---|---|---|
|01|快手、哔哩哔哩、微博、知乎、百度贴吧、豆瓣、YouTube、TikTok、X、Threads、Instagram、Reddit|12/12|
|02|小红书、抖音、酷安、小黑盒、微信公众号、微信视频号、微信朋友圈、QQ空间、Facebook、Pinterest、Snapchat、Vimeo|9/12|
|03|今日头条、西瓜视频、腾讯视频、爱奇艺、优酷、芒果TV、Tumblr、LinkedIn、Bluesky、Mastodon、Telegram、Discord|11/12|
|04|搜狐视频、AcFun、虎扑、NGA玩家社区、TapTap、好游快爆、Quora、Medium、Substack、WordPress、Blogger、Dailymotion|12/12|
|05|米游社、机核、即刻、LOFTER、简书、少数派、Twitch、Kick、NicoNico、Pixiv、DeviantArt、Behance|12/12|
|06|V2EX、CSDN、掘金、开源中国、博客园、吾爱破解、Dribbble、Flickr、Imgur、Spotify、SoundCloud、Apple Podcasts|12/12|
|07|Chiphell、什么值得买、雪球、东方财富、36氪、澎湃新闻、Goodreads、Letterboxd、IMDb、MyAnimeList、AniList、Trakt|12/12|
|08|网易新闻、腾讯新闻、搜狐新闻、凤凰新闻、观察者网、百度知道、GitHub、GitLab、Stack Overflow、Hacker News、Product Hunt、DEV Community|12/12|
|09|大众点评、美团、携程旅行、马蜂窝、飞猪、小宇宙、Hashnode、CodePen、Steam Community、itch.io、Google Maps、TripAdvisor|12/12|
|10|喜马拉雅、网易云音乐、QQ音乐、荔枝FM、Yelp、Amazon、eBay、Etsy、Wikipedia、Fandom、Strava、AllTrails|12/12|

## 网址分派

域名按完整标签匹配。共享域名可再限定路径。短链列只表示独立规则，常规子域和站内短路径也可匹配。没有列出不表示平台没有短链。表达式只用于提取身份，查询参数、租户作用域和具体类型由代码另行判断。未匹配身份时保留完整网址。规则测试不证明线上短链仍然有效。

|编号|平台|ID|域名|短链|默认类型|状态|路径提取|
|---|---|---|---|---|---|---|---|
|01|小红书 |rednote|xiaohongshu.com|xhslink.com|图文|基础适配已验证|`/(?:explore\|discovery/item)/([a-zA-Z0-9]+)(?:/\|$)`|
|02|抖音 |douyin|douyin.com iesdouyin.com|v.douyin.com|视频|基础适配已验证|`^/(?:share/)?(?:video\|note)/([0-9]+)(?:/\|$)`|
|03|快手 |kuaishou|kuaishou.com gifshow.com v.m.chenzhongtech.com/fw/photo v.m.chenzhongtech.com/fw/long-video kphm5nf3.m.chenzhongtech.com/fw/photo|v.kuaishou.com|视频|基础适配已验证|`^/(?:short-video\|photo)/([A-Za-z0-9_-]+)(?=/\|$)`|
|04|哔哩哔哩 |bilibili|bilibili.com|b23.tv bili2233.cn|视频|基础适配已验证|`^/((?:video/(?:BV[A-Za-z0-9]+\|av[0-9]+)\|read/cv[0-9]+\|bangumi/play/ep[0-9]+))(?=/\|$)`|
|05|微博 |weibo|weibo.com weibo.cn|—|帖子|基础适配已验证|`^/(?:detail\|status\|[0-9]+)/([a-zA-Z0-9]+)(?=/\|$)`|
|06|知乎 |zhihu|zhihu.com|—|问答|基础适配已验证|`^/(?:en/)?(question/[0-9]+(?:/answer/[0-9]+)?\|p/[0-9]+\|answer/[0-9]+)(?=/\|$)`|
|07|百度贴吧 |tieba|tieba.baidu.com tieba.com|—|讨论|基础适配已验证|`^/p/([0-9]+)(?=/\|$)`|
|08|豆瓣 |douban|douban.com|—|书影音|基础适配已验证|`^/((?:(?:book\|movie\|music)/)?(?:subject\|review\|note\|group/topic\|doulist)/[0-9]+)(?=/\|$)`|
|09|酷安 |coolapk|coolapk.com coolapk.cn|—|图文|基础适配已验证|`^/feed/([0-9]+)(?:/\|$)`|
|10|小黑盒 |heybox|xiaoheihe.cn heybox.cn|—|图文|基础适配已验证|`/(?:link\|bbs\|share/detail)/([a-fA-F0-9]+)(?:/\|$)`|
|11|微信公众号 |wechat|mp.weixin.qq.com|—|文章|基础适配已验证|`^/s/([A-Za-z0-9_-]+)(?=/\|$)`|
|12|微信视频号 |channels|channels.weixin.qq.com finder.video.qq.com|—|视频|需授权|`查询参数或保留网址`|
|13|微信朋友圈 |moments|手动指定|—|帖子|需授权|`查询参数或保留网址`|
|14|QQ空间 |qzone|qzone.qq.com|—|帖子|需授权|`^/([0-9]+/(?:mood\|blog)/[A-Za-z0-9_-]+)(?=/\|$)`|
|15|今日头条 |toutiao|toutiao.com toutiao.cn|—|新闻|基础适配已验证|`^/(?:article\|i\|group)/?([0-9]+)(?=/\|$)`|
|16|西瓜视频 |ixigua|ixigua.com|v.ixigua.com|视频|基础适配已验证|`^/(?:video/)?([0-9]+)(?=/\|$)`|
|17|腾讯视频 |tencent-video|v.qq.com film.qq.com|—|视频|基础适配已验证|`/([A-Za-z0-9]+)\.html$`|
|18|爱奇艺 |iqiyi|iqiyi.com|iqiyi.cn|视频|基础适配已验证|`^/([va]_[a-zA-Z0-9]+)\.html$`|
|19|优酷 |youku|youku.com|—|视频|基础适配已验证|`/id_([A-Za-z0-9=]+)\.html$`|
|20|芒果TV |mgtv|mgtv.com hunantv.com|—|视频|基础适配已验证|`^/b/([0-9]+/[0-9]+)\.html$`|
|21|搜狐视频 |sohu-video|tv.sohu.com my.tv.sohu.com|—|视频|基础适配已验证|`^/v/([A-Za-z0-9=_-]+)\.html$`|
|22|AcFun |acfun|acfun.cn|—|视频|基础适配已验证|`^/v/(ac[0-9]+)(?=/\|$)`|
|23|虎扑 |hupu|hupu.com|—|讨论|基础适配已验证|`^/([0-9]+)\.html$`|
|24|NGA玩家社区 |nga|nga.cn nga.178.com ngabbs.com|—|讨论|基础适配已验证|`查询参数或保留网址`|
|25|TapTap |taptap|taptap.cn taptap.com|—|游戏|基础适配已验证|`^/(app/[0-9]+\|moment/[0-9]+\|topic/[0-9]+)(?=/\|$)`|
|26|好游快爆 |3839|3839.com 3839app.com|—|游戏|基础适配已验证|`^/(wenda/[0-9]+/[0-9]+)\.htm$`|
|27|米游社 |miyoushe|miyoushe.com mys.mihoyo.com|—|帖子|基础适配已验证|`^/([a-z]+/article/[0-9]+)(?=/\|$)`|
|28|机核 |gcores|gcores.com|—|文章|基础适配已验证|`^/((?:articles\|radios\|videos)/[0-9]+)(?=/\|$)`|
|29|即刻 |jike|okjike.com|—|帖子|基础适配已验证|`^/(?:originalPosts\|originalPost)/([a-f0-9]+)(?=/\|$)`|
|30|LOFTER |lofter|lofter.com|—|图文|基础适配已验证|`^/post/([A-Za-z0-9_]+)(?=/\|$)`|
|31|简书 |jianshu|jianshu.com|—|文章|基础适配已验证|`^/p/([a-f0-9]+)(?=/\|$)`|
|32|少数派 |sspai|sspai.com|—|文章|基础适配已验证|`^/post/([0-9]+)(?=/\|$)`|
|33|V2EX |v2ex|v2ex.com|—|讨论|基础适配已验证|`^/t/([0-9]+)(?=/\|$)`|
|34|CSDN |csdn|csdn.net|—|文章|基础适配已验证|`/article/details/([0-9]+)(?=/\|$)`|
|35|掘金 |juejin|juejin.cn juejin.im|—|文章|基础适配已验证|`^/post/([a-zA-Z0-9]+)(?=/\|$)`|
|36|开源中国 |oschina|oschina.net|osc.cn|文章|基础适配已验证|`/(blog/[0-9]+\|news/[0-9]+)(?=/\|$)`|
|37|博客园 |cnblogs|cnblogs.com|—|文章|基础适配已验证|`^/([^/]+/p/[^/]+)\.html$`|
|38|吾爱破解 |52pojie|52pojie.cn|—|讨论|基础适配已验证|`^/thread-([0-9]+)-1-1\.html$`|
|39|Chiphell |chiphell|chiphell.com|—|讨论|基础适配已验证|`^/thread-([0-9]+)-1-1\.html$`|
|40|什么值得买 |smzdm|smzdm.com|—|商品|基础适配已验证|`^/p/([a-z0-9]+)(?=/\|$)`|
|41|雪球 |xueqiu|xueqiu.com|—|帖子|基础适配已验证|`^/([0-9]+/[0-9]+)(?=/\|$)`|
|42|东方财富 |eastmoney|eastmoney.com|—|新闻|基础适配已验证|`^/a/([0-9]+)\.html$`|
|43|36氪 |36kr|36kr.com|—|新闻|基础适配已验证|`^/(?:zh/)?p/([0-9]+)(?=/\|$)`|
|44|澎湃新闻 |thepaper|thepaper.cn|—|新闻|基础适配已验证|`^/newsDetail_forward_([0-9]+)(?=/\|$)`|
|45|网易新闻 |netease-news|www.163.com news.163.com m.163.com 3g.163.com sports.163.com money.163.com ent.163.com tech.163.com|—|新闻|基础适配已验证|`/article/([A-Z0-9]+)\.html(?=/\|$)`|
|46|腾讯新闻 |tencent-news|news.qq.com new.qq.com view.inews.qq.com|—|新闻|基础适配已验证|`^/(?:rain/a\|a\|k)/([A-Za-z0-9]+)(?=/\|$)`|
|47|搜狐新闻 |sohu-news|sohu.com|—|新闻|基础适配已验证|`^/a/([0-9]+_[0-9]+)(?=/\|$)`|
|48|凤凰新闻 |ifeng|ifeng.com|—|新闻|基础适配已验证|`^/c/([A-Za-z0-9]+)(?=/\|$)`|
|49|观察者网 |guancha|guancha.cn|—|新闻|基础适配已验证|`_([0-9]+)\.shtml$`|
|50|百度知道 |zhidao|zhidao.baidu.com|—|问答|基础适配已验证|`^/question/([0-9]+/answer/[0-9]+(?=(?:\.html)?$)\|[0-9]+\.html$)`|
|51|大众点评 |dianping|dianping.com|—|地点|基础适配已验证|`^/((?:shop\|review)/[A-Za-z0-9]+)(?=/\|$)`|
|52|美团 |meituan|meituan.com|dpurl.cn|地点|基础适配已验证|`^/(?:i/)?(?:meishi\|poi)/(?:album/)?([0-9]+)(?=/\|$)`|
|53|携程旅行 |ctrip|ctrip.com|t.ctrip.cn|旅行|基础适配已验证|`^/(sight/[^/]+/[0-9]+)\.html$`|
|54|马蜂窝 |mafengwo|mafengwo.cn mafengwo.com|mfw.cn|旅行|基础适配已验证|`^/(hotel/feature/[0-9]+/[0-9]+\|(?:i\|poi)/[0-9]+\.html)(?=/\|$)`|
|55|飞猪 |fliggy|fliggy.com alitrip.com market.m.taobao.com/app/trip/rx-fliggy-geo/pages/detail|—|旅行|基础适配已验证|`查询参数或保留网址`|
|56|小宇宙 |xiaoyuzhou|xiaoyuzhoufm.com|—|播客|基础适配已验证|`^/((?:episode\|podcast)/[a-zA-Z0-9]+)(?=/\|$)`|
|57|喜马拉雅 |ximalaya|ximalaya.com|xima.tv|播客|基础适配已验证|`^/((?:sound\|album)/[0-9]+)(?=/\|$)`|
|58|网易云音乐 |netease-music|music.163.com|163cn.tv|音乐|基础适配已验证|`查询参数或保留网址`|
|59|QQ音乐 |qqmusic|y.qq.com music.qq.com|c6.y.qq.com|音乐|基础适配已验证|`/((?:songDetail\|song\|albumDetail)/[a-zA-Z0-9]+)(?=/\|$)`|
|60|荔枝FM |lizhi|lizhi.fm|—|播客|基础适配已验证|`^/((?:voice\|[0-9]+)/[0-9]+)(?=/\|$)`|
|61|YouTube |youtube|youtube.com youtube-nocookie.com|youtu.be|视频|基础适配已验证|`^/(?:shorts/\|embed/\|live/)?([A-Za-z0-9_-]{11})(?=/\|$)`|
|62|TikTok |tiktok|tiktok.com|vm.tiktok.com vt.tiktok.com|视频|基础适配已验证|`^/@[^/]+/(?:video\|photo)/([0-9]+)(?=/\|$)`|
|63|X |x|x.com twitter.com|—|帖子|基础适配已验证|`/status/([0-9]+)(?=/\|$)`|
|64|Threads |threads|threads.net threads.com|—|帖子|基础适配已验证|`/(?:post\|t)/([A-Za-z0-9_-]+)(?=/\|$)`|
|65|Instagram |instagram|instagram.com|instagr.am|图文|基础适配已验证|`/(?:p\|reel\|reels\|tv)/([A-Za-z0-9_-]+)(?=/\|$)`|
|66|Facebook |facebook|facebook.com|fb.watch fb.me|帖子|基础适配已验证|`/(?:posts\|videos\|reel)/([0-9]+)(?=/\|$)`|
|67|Reddit |reddit|reddit.com|redd.it|讨论|基础适配已验证|`/comments/([A-Za-z0-9]+)(?=/\|$)`|
|68|Pinterest |pinterest|pinterest.com pinterest.co.uk pinterest.ca pinterest.jp|pin.it|图片|基础适配已验证|`/pin/(?:[^/]*--)?([0-9]+)(?=/\|$)`|
|69|Tumblr |tumblr|tumblr.com|tmblr.co|图文|基础适配已验证|`^/(?:post\|[^/]+)/([0-9]+)(?=/\|$)`|
|70|Snapchat |snapchat|snapchat.com|t.snapchat.com|视频|基础适配已验证|`^/(?:@[A-Za-z0-9_.-]+/)?spotlight/([A-Za-z0-9_-]+)(?=/\|$)`|
|71|LinkedIn |linkedin|linkedin.com|lnkd.in|帖子|基础适配已验证|`/feed/update/urn:li:activity:([0-9]+)(?=/\|$)`|
|72|Bluesky |bluesky|bsky.app|—|帖子|基础适配已验证|`^/profile/([^/]+/post/[A-Za-z0-9]+)(?=/\|$)`|
|73|Mastodon |mastodon|mastodon.social mastodon.online fosstodon.org mstdn.jp infosec.exchange hachyderm.io|—|帖子|基础适配已验证|`^/@[^/]+/([0-9]+)(?=/\|$)`|
|74|Telegram |telegram|t.me telegram.me|—|帖子|基础适配已验证|`^/(?:s/)?([A-Za-z0-9_]+/[0-9]+)(?=/\|$)`|
|75|Discord |discord|discord.com discordapp.com|discord.gg|讨论|需授权|`^/channels/([0-9]+/[0-9]+/[0-9]+)(?=/\|$)`|
|76|Quora |quora|quora.com|—|问答|基础适配已验证|`查询参数或保留网址`|
|77|Medium |medium|medium.com|link.medium.com|文章|基础适配已验证|`-([a-f0-9]{12})$`|
|78|Substack |substack|substack.com|—|文章|基础适配已验证|`^/p/([^/]+)(?=/\|$)`|
|79|WordPress |wordpress|wordpress.com wordpress.org|wp.me|文章|基础适配已验证|`查询参数或保留网址`|
|80|Blogger |blogger|blogspot.com blogger.com|—|文章|基础适配已验证|`^/([0-9]{4}/[0-9]{2}/[^/]+)\.html$`|
|81|Vimeo |vimeo|vimeo.com|—|视频|基础适配已验证|`^/(?:video/)?([0-9]+)(?=/\|$)`|
|82|Dailymotion |dailymotion|dailymotion.com|dai.ly|视频|基础适配已验证|`^/(?:video/)?(x[A-Za-z0-9]+)(?=/\|$)`|
|83|Twitch |twitch|twitch.tv|clips.twitch.tv|视频|基础适配已验证|`^/((?:videos\|clip)/[A-Za-z0-9_-]+)(?=/\|$)`|
|84|Kick |kick|kick.com|—|视频|基础适配已验证|`^/([^/]+/(?:videos\|clips)/[A-Za-z0-9_-]+)(?=/\|$)`|
|85|NicoNico |niconico|nicovideo.jp|nico.ms|视频|基础适配已验证|`^/(?:watch/)?((?:sm\|so\|nm)[0-9]+)(?=/\|$)`|
|86|Pixiv |pixiv|pixiv.net|pixiv.me|图片|基础适配已验证|`/(?:artworks)/([0-9]+)(?=/\|$)`|
|87|DeviantArt |deviantart|deviantart.com|fav.me|图片|基础适配已验证|`/art/[^/]*-([0-9]+)(?=/\|$)`|
|88|Behance |behance|behance.net|be.net|图片|基础适配已验证|`^/gallery/([0-9]+)(?=/\|$)`|
|89|Dribbble |dribbble|dribbble.com|drbl.in|图片|基础适配已验证|`^/shots/([0-9]+)(?:-\|$)`|
|90|Flickr |flickr|flickr.com|flic.kr|图片|基础适配已验证|`^/photos/[^/]+/([0-9]+)(?=/\|$)`|
|91|Imgur |imgur|imgur.com|—|图片|基础适配已验证|`^/((?:a/\|gallery/)?[A-Za-z0-9_-]+)(?=/\|$)`|
|92|Spotify |spotify|open.spotify.com|spotify.link spoti.fi|音乐|基础适配已验证|`^/(?:intl-[a-z-]+/)?((?:episode\|show\|track\|album\|playlist)/[A-Za-z0-9]+)(?=/\|$)`|
|93|SoundCloud |soundcloud|soundcloud.com|on.soundcloud.com snd.sc|音乐|基础适配已验证|`查询参数或保留网址`|
|94|Apple Podcasts |apple-podcasts|podcasts.apple.com|—|播客|基础适配已验证|`/id([0-9]+)(?=/\|$)`|
|95|Goodreads |goodreads|goodreads.com|goodre.ad|图书|基础适配已验证|`^/book/show/([0-9]+)(?:[.-]\|$)`|
|96|Letterboxd |letterboxd|letterboxd.com|boxd.it|影视|基础适配已验证|`^/film/([^/]+)(?=/\|$)`|
|97|IMDb |imdb|imdb.com|imdb.to|影视|基础适配已验证|`^/title/(tt[0-9]+)(?=/\|$)`|
|98|MyAnimeList |myanimelist|myanimelist.net|—|影视|基础适配已验证|`^/((?:anime\|manga)/[0-9]+)(?=/\|$)`|
|99|AniList |anilist|anilist.co|—|影视|基础适配已验证|`^/((?:anime\|manga)/[0-9]+)(?=/\|$)`|
|100|Trakt |trakt|trakt.tv|—|影视|基础适配已验证|`^/(movies/[a-zA-Z0-9_-]+\|shows/[a-zA-Z0-9_-]+(?:/seasons/[0-9]+(?:/episodes/[0-9]+)?)?)/?$`|
|101|GitHub |github|github.com|git.io|代码|基础适配已验证|`^/([^/]+/[^/]+(?:/(?:issues\|pull\|discussions)/[0-9]+\|/commit/[a-f0-9]+)?)$`|
|102|GitLab |gitlab|gitlab.com|—|代码|基础适配已验证|`^/([^/]+/[^/]+/-/(?:issues\|work_items\|merge_requests)/[0-9]+)(?=/\|$)`|
|103|Stack Overflow |stackoverflow|stackoverflow.com|—|问答|基础适配已验证|`^/(?:questions\|q)/([0-9]+)(?=/\|$)`|
|104|Hacker News |hackernews|news.ycombinator.com|—|讨论|基础适配已验证|`查询参数或保留网址`|
|105|Product Hunt |producthunt|producthunt.com|—|产品|基础适配已验证|`^/((?:products\|posts)/[^/]+)(?=/\|$)`|
|106|DEV Community |devto|dev.to|—|文章|基础适配已验证|`^/([^/]+/[^/]+)(?=/\|$)`|
|107|Hashnode |hashnode|hashnode.com hashnode.dev|—|文章|基础适配已验证|`查询参数或保留网址`|
|108|CodePen |codepen|codepen.io|cdpn.io|代码|基础适配已验证|`^/(?:editor/)?[^/]+/(?:pen\|full\|details)/([A-Za-z0-9]+\|[0-9a-fA-F]{8}-(?:[0-9a-fA-F]{4}-){3}[0-9a-fA-F]{12})(?=/\|$)`|
|109|Steam Community |steam|steamcommunity.com|—|游戏|基础适配已验证|`查询参数或保留网址`|
|110|itch.io |itch|itch.io|—|游戏|基础适配已验证|`^/([^/]+)$`|
|111|Google Maps |google-maps|maps.google.com google.com/maps www.google.com/maps|maps.app.goo.gl goo.gl/maps|地点|基础适配已验证|`查询参数或保留网址`|
|112|TripAdvisor |tripadvisor|tripadvisor.com tripadvisor.co.uk tripadvisor.cn tripadvisor.jp|—|旅行|基础适配已验证|`^/((?:Hotel\|Restaurant\|Attraction)_Review-g[0-9]+-d[0-9]+)-`|
|113|Yelp |yelp|yelp.com|yelp.to|地点|基础适配已验证|`^/biz/([^/]+)(?=/\|$)`|
|114|Amazon |amazon|amazon.com amazon.cn amazon.co.jp amazon.co.uk amazon.ca amazon.de amazon.fr amazon.in amazon.it amazon.es amazon.com.au|amzn.to a.co amzn.asia|商品|基础适配已验证|`/(?:dp\|gp/product)/([A-Z0-9]{10})(?=/\|$)`|
|115|eBay |ebay|ebay.com ebay.co.uk ebay.de ebay.ca ebay.com.au|ebay.us|商品|基础适配已验证|`^/itm/(?:[^/]+/)?([0-9]+)(?=/\|$)`|
|116|Etsy |etsy|etsy.com|etsy.me|商品|基础适配已验证|`/listing/([0-9]+)(?=/\|$)`|
|117|Wikipedia |wikipedia|wikipedia.org|w.wiki|百科|基础适配已验证|`^/wiki/([^?#]+)(?=/\|$)`|
|118|Fandom |fandom|fandom.com wikia.com|—|百科|基础适配已验证|`^/wiki/([^?#]+)(?=/\|$)`|
|119|Strava |strava|strava.com|strava.app.link|运动|基础适配已验证|`^/((?:activities\|routes\|segments)/[0-9]+)(?=/\|$)`|
|120|AllTrails |alltrails|alltrails.com|—|旅行|基础适配已验证|`^/(?:(?:[a-z]{2}(?:-[a-z]{2})?)/)?(?:(?:widget\|explore)/)?trail/([^/?#]+(?:/[^/?#]+)+)/?$`|
