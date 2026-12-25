# 第一轮限制与降级

2026-12-25 的固定样本有 **90/120** 个基础闭环。Swift 直接联网 71 个，含 69 个网页、1 个 X 官方 oEmbed 和 1 个 Stack Exchange API。其余 19 个来自 16 份既有公开页面、Vimeo 官方 JSON，以及新加载的米游社、喜马拉雅页面。34 个通过样本只取得了说明、卡片或部分资料。图片引用和已落盘文件分列，27 个来源合计 73 个已恢复图片附件。统计覆盖不同批次，受作品、地区、网络和客户端影响。

## 从 af807d2 的 39 个缺口继续

[矩阵](COVERAGE_MATRIX.csv)末列记录这 39 项的复查，保留原批次编号。旧作品和失败证据见该提交的 samples 和 checks，更新样本通过不意味着原来失败的地址已恢复。

|新增通过|核对到的内容|范围限制|
|---|---|---|
|哔哩哔哩|公开 BV 页标题、发布者、发布时间、作品页和两项图片附件|本例简介是原作者给出的链接，排除推荐和播放统计。原验证码作品未通过|
|今日头条、开源中国|官方创作者指南及开源运营指南，后者含多节和 23 个图像引用|未证实普通新闻或个人博客。头条更新只记修改时间|
|芒果 TV|节目介绍、缩略图引用和视频作品页|没有保存缩略图文件，站点图标不算封面|
|X|公开帖子文字、作者、日期，标题从文字开头取得|未取图片文件或评论|
|Imgur|公开社区相册 49 个有序静图引用及图注、作者和时间|本例未尝试下载原图，不解析音轨或动画|
|Stack Overflow|问题正文、代码、署名、时间和许可链接|未取回答|
|米游社、喜马拉雅|Chrome 中公开可见页面经分享脚本预处理，再用 Swift 保存和恢复。前者有两项实图，后者有声音简介和时间|两站初始 HTML 均不足，未验证 iOS Safari。喜马拉雅三张图未实存，未下载音频|

## 仍有 30 个来源未通过

- **部分可用 2**。Reddit 官方嵌入响应只含标题、作者与社区，Swift 联网没有取得帖子。Google Maps 只保留分享网址里的地点名或搜索词，未取得地点详情。两者均未计入通过。
- **需本人提供 4**。微信视频号、微信朋友圈、QQ 空间、Discord 仅回归了模拟主动分享，无本人授权的真实样本。可在粘贴文字开头加“【微信朋友圈】”“【微信视频号】”“【QQ空间】”“【Discord】”等明确标签。正文中的网址将保留为文字，不自动另行抓取。无来源的截图或文件按本机资料保存。
- **受限阻塞 24**。快手、微博、百度贴吧、微信公众号、腾讯视频、NGA、LOFTER、Chiphell、雪球、QQ 音乐、Quora、Medium、Behance、Dribbble、IMDb、Trakt、Product Hunt、CodePen、TripAdvisor、Yelp、eBay、Etsy、Fandom、AllTrails。微博为访客系统，公众号跳到验证页，贴吧和 NGA 返回 403。部分来源只复查了公开检索限制。不能据此推断停服或必须登录。受限来源的模拟或规则测试未改为真样本通过。

遇限时保留网址与分享附文，支持重试或从 Safari 分享确有权查看的文字与已加载页面，或自行提供文件、截图。短链仅能在真实落地后确认最终作品。t.cn、url.cn 等通用跳转域不会被提前当作某个作品来源。Mastodon 为列明实例，WordPress、Substack 等未登记的自定义域名继续走网页兜底。Google Maps 仅部分域名与路径，地图空壳不当作地点说明。链接样本与识别测试不保证每个子域、历史地址或短链仍然可用。

## 数据范围与网络

非免费作品只保留明确放在页面头部的公开视频卡片，不读取受限正文、播放地址或评论。按[公开卡片协议](https://ogp.me/)和[节目元数据定义](https://schema.org/PodcastEpisode)处理可见说明。公开作品可尝试 [TikTok oEmbed](https://developers.tiktok.com/doc/embed-videos/) 和 [Vimeo oEmbed](https://developer.vimeo.com/api/oembed/videos)。仅对无查询、无片段的标准视频地址启用，不执行嵌入脚本。TikTok 本例 oEmbed 无可用说明，验证用的是 HTML 里的同 ID 公开数据。[Telegram](https://core.telegram.org/widgets/post) 仅对公开频道作品链接启用请求。Snapchat 只自动请求公开 Spotlight 路径。音乐和视频只处理文字、封面与链接，未下载音视频。没有调用需密钥的评论接口。

[X oEmbed](https://docs.x.com/x-for-websites/oembed-api) 与 [Reddit 嵌入](https://support.reddithelp.com/hc/en-us/articles/360043033532-How-do-I-embed-a-Reddit-post-or-comment-in-an-article-or-other-publication) 使用[公开服务登记](https://oembed.com/providers.json)中的端点。仅发送标准帖子地址，丢弃已知社交分享追踪参数，其他查询或片段不进入嵌入请求。核对服务名、帖子身份、署名或所属社区。Reddit 短格式帖子可直接请求公开卡片，完整 slug 路径优先读取原帖，访问失败或挑战页不会触发后续卡片请求。

[Stack Exchange 单题](https://api.stackexchange.com/docs/questions-by-ids)仅发送数字问题 ID，使用 withbody。按[请求限制](https://api.stackexchange.com/docs/throttle)在进程内串行准入，同题一分钟内不重复调用，遵守响应 backoff 和额度耗尽信号。保留问题链接、署名、原许可和格式变换提示。购物、地点、电影及专辑的补充字段依据 [Product](https://schema.org/Product)、[PostalAddress](https://schema.org/PostalAddress)、[Movie](https://schema.org/Movie)、[MusicAlbum](https://schema.org/MusicAlbum)。[地图搜索参数](https://developers.google.com/maps/documentation/urls/get-started)与地点详情分开。站点条款、许可和可见范围各异，以上不构成第三方内容可永久保存或分发的保证。

网络层限制 HTTPS、端口、重定向和域名边界，逐跳预查 DNS，拒绝回环、内网、链路本地等地址。不读取登录会话。预查和 URLSession 的实际解析分离，无法保证在 DNS 重绑定或代理改写时获得相同地址。Linux 测试机使用代理解析，跨站跳转、IPv6 环境和 Apple 本地网络权限仍需设备核验。

本轮没有取得新授权、115 AppID、真机安装或商店验收。未更改云端配置或工作流。新旧平台名称变化可能使历史“网页”与当前带平台标识的同一链接形成两个条目。现有身份、笔记、附件与旧快照不做批量重写。
