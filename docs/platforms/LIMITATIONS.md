# 第一轮限制与降级

2026-12-25 的固定样本得到 81 个基础闭环，覆盖结果受地区、网络、客户端与具体作品影响。64 个采用 Swift 直接请求及核心库处理。17 个采用真实页面或官方数据回放，包括小黑盒、好游快爆、网易新闻、腾讯新闻、观察者网、百度知道、YouTube、TikTok、Threads、Facebook、Snapchat、Vimeo、Pixiv、Spotify、Apple Podcasts、Wikipedia、Strava。小黑盒沿用此前渲染的公开快照。Vimeo 用官方 JSON，其余回放使用公开 HTML。部分样本早期请求成功，随后 WSL 解析出特殊用途 IPv6 地址或返回不支持的响应，按回放记录。观察者网首个链接只含跨站脚本跳转，换用了该站真实文章。

## 仍有 39 个来源未通过

- **部分可用 2**。芒果 TV 只有节目标题与页面地址。Imgur 有相册标题和远程图片地址，缺有效说明与本地图片。
- **需本人提供 4**。微信视频号、微信朋友圈、QQ 空间、Discord 仅做主动输入模拟，无本人授权的真实样本。可在粘贴文字开头加“【微信朋友圈】”“【微信视频号】”“【QQ空间】”“【Discord】”等明确标签。正文中的网址将保留为文字，不自动另行抓取。无来源的截图或文件按本机资料保存。
- **受限阻塞 33**。快手、哔哩哔哩、微博、百度贴吧、微信公众号、今日头条、腾讯视频、NGA、米游社、LOFTER、开源中国、Chiphell、雪球、喜马拉雅、QQ 音乐、X、Reddit、Quora、Medium、Behance、Dribbble、IMDb、Trakt、Stack Overflow、Product Hunt、CodePen、Google Maps、TripAdvisor、Yelp、eBay、Etsy、Fandom、AllTrails。具体响应见[逐行记录](COVERAGE_MATRIX.csv)。B 站遇验证码，微博返回访问者系统，贴吧和 NGA 样本返回 403。X 和 Reddit 公开 HTML 没有目标文本。未取得 HTML 也可能是网络、TLS、重定向、DNS、大小或类型限制，不能由单个样本断言停服或必须登录。

遇限时保留网址与分享附文，支持重试或从 Safari 分享确有权查看的文字与已加载页面，或自行提供文件、截图。短链仅能在真实落地后确认最终作品。t.cn、url.cn 等通用跳转域不会被提前当作某个作品来源。Mastodon 为列明实例，WordPress、Substack 等未登记的自定义域名继续走网页兜底。Google Maps 仅部分域名与路径，地图空壳不当作地点说明。链接样本与识别测试不保证每个子域、历史地址或短链仍然可用。

## 数据范围与网络

非免费作品只保留明确放在页面头部的公开视频卡片，不读取受限正文、播放地址或评论。按[公开卡片协议](https://ogp.me/)和[节目元数据定义](https://schema.org/PodcastEpisode)处理可见说明。公开作品可尝试 [TikTok oEmbed](https://developers.tiktok.com/doc/embed-videos/) 和 [Vimeo oEmbed](https://developer.vimeo.com/api/oembed/videos)。仅向同一来源发送无查询、无片段的标准公开视频地址，不执行返回的 HTML。TikTok 本例 oEmbed 无可用说明，验证用的是 HTML 里的同 ID 公开数据。[Telegram](https://core.telegram.org/widgets/post) 仅对公开频道作品链接启用请求。Snapchat 只自动请求公开 Spotlight 路径。音乐和视频只处理文字、封面与链接，未下载音视频。没有调用需密钥的评论接口。

网络层限制 HTTPS、端口、重定向和域名边界，逐跳预查 DNS，拒绝回环、内网、链路本地等地址。不读取登录会话。预查和 URLSession 的实际解析分离，无法保证在 DNS 重绑定或代理改写时获得相同地址。Linux 测试机使用代理解析，跨站跳转、IPv6 环境和 Apple 本地网络权限仍需设备核验。

本轮没有取得新授权、115 AppID、真机安装或商店验收。未更改云端配置或工作流。新旧平台名称变化可能使历史“网页”与当前带平台标识的同一链接形成两个条目。现有身份、笔记、附件与旧快照不做批量重写。
