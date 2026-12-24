# 采集能力与样本

核对日期 2026-12-24。网页适配器 dom/1.2，本机输入 local/1。本文把实际 HTTP 观测、输入结构测试和平台授权分开。已验证只指列明的测试条件。页面缺失、访问控制与权限未开通不推断为平台整体不可用。

|来源|正文与元数据|图片与视频|评论、回复和分页|样本或限制|
|---|---|---|---|---|
|普通网页|已验证一篇公开文章的标题、正文及 Markdown 往返。时间、作者按页面可用字段部分支持|真实取得 1/2 张，视频仅链接|带标识的 DOM 或结构化数据部分支持，回复关系测试通过，无线上翻页|[W3C 文章](https://www.w3.org/Provider/Style/URI.html)，Linux Swift 真实请求|
|小红书|explore、discovery/item 提取 ID，detail-desc 或笔记节点部分支持|可见轮播和 OG 封面，未验证原图|带标识评论节点，父 ID 需页面提供，分页未支持|[样本](https://www.xiaohongshu.com/discovery/item/601a87f50000000001000a07)返回页面不见了，样本暂时失效。正文与父子回复仅合成页面|
|酷安|feed ID、feed-detail、feed-message 或结构化数据|输入页图片或封面，视频仅链接|reply-item 等带标识节点，分页未支持|[公开分享样本](https://www.coolapk.com/feed/75305814?s=YjJkYjhjYWUyYmY2ZTUwZzZiMGZhNDE4ega1673)普通请求 403，在线未通过。Schema.org 用例为合成输入|
|小黑盒|分享详情路径或 link_id，文章和帖子节点|输入页图片或封面|仅通用标识节点，无线上分页|[样本](https://api.xiaoheihe.cn/maxnews/app/share/detail/2587132)返回维护提示，暂时失效|
|抖音|video/note ID 和已加载说明节点|可见图集、封面或视频链接|部分 DOM 规则，回复与分页未实测|[样本](https://www.douyin.com/video/7718001160468619766)仅脚本，未取得正文|
|YouTube|watch、youtu.be、shorts、embed 标识，说明与元数据按输入可用性|缩略图、用户提供字幕或本地文件|官方接口需项目与额度，本版未接|[样本](https://www.youtube.com/watch?v=jNQXAC9IVRw)首次短超时探测未完成，实际 Swift 请求取得 160 字符描述、作者、时间字段和两个图片引用，未确认完整正文|
|X/Twitter|status ID 和已加载的 tweet 节点|可见图片，视频仅链接|会话搜索需权限，未接|[样本](https://x.com/jack/status/20)在公开 HTML 中只见错误壳|
|Instagram/Reels|p、reel、tv 路径、独立 article 或经元数据匹配的说明|输入页图片或封面|专业账号接口需授权，未接|[Instagram 帖子](https://www.instagram.com/p/DeJ28eTxo4s/)取得 1,568 字符说明、作者、时间与两个图片引用。显示 1,115 条评论，实际取得 0 条。Reels 未实测|
|Facebook|posts、videos、reel 中的数字 ID 和已加载的消息|输入页图片或封面|Page 接口需授权，未接|[Facebook 帖子](https://www.facebook.com/NASA/posts/1637283811100322)取得 179 字符描述、页面作者及两个图片引用，时间留空|
|用户文件|文本、Markdown、HTML、截图、PDF、字幕与本地视频|原件和顺序保留。Vision 识别待真机|支持归档原评论关系恢复|两份同名测试 PNG 验证临时原件失效后仍可导出和重新打开。没有用户图片样本|

八条社交样本经 [Swift 探针](verification/SamplePages.swift)请求并保存，全部核对原始 URL。关闭图片下载时仅统计引用，含图标和封面，不能推断原图数量。评论测试只请求当前页面有明确标识的节点。小红书、小黑盒、抖音和 X 返回失败，酷安正文未取得，另外三条均标为部分取得。页面随地区、登录与时间变化，此处只记录当次观测。

Instagram 样本的 main 中有 14 个时间节点。旧规则会提取 23,950 字符及 24 个图片引用。现已移除社交页面全局 main 兜底，匹配帖子说明所在的单一时间容器。视频上传时间与发布时间独立保存，缩略图与视频链接分别建模。

小红书和抖音短链接只走常规 HTTPS 跳转，测试覆盖混合文本拆分，尚无真实短链成功样本。以上社交网络均未达到平台级已验证。无登录 Cookie、私有接口或签名绕过。静态页面以外优先用 Safari 当前可用内容。截图 OCR 单独标注。远程视频不会作为已下载附件。正文、图片、视频与评论各有结果。

## 评论和来源规则

默认不取评论。当前可见模式读取本次标记中含可识别 ID 和正文的节点，不等同于屏幕视口。前 N 与授权内继续可额外使用页面公开结构化数据。请求预算、去重、游标循环与停止原因在 Comments.collect 处理，当前 DOM 适配器只提交一次输入，未取得的评论不补写。父 ID 缺失不推断，热评不当全部。作者串文、引用、附件字段可随已有归档恢复，平台自动分类待实现。

各站现有适配器只处理用户提交的输入和可访问页面。手动重采按稳定 ID 或 URL 保存新版本，删除仅作用于选定本机版本，允许导出用户有权归档的资料。未接入的 API 数据不进入永久库。后续逐个实施授权范围、刷新、撤销、删除及导出策略，禁止把平台返回的所有数据默认放入网盘。

- YouTube Data API 的 [commentThreads.list](https://developers.google.com/youtube/v3/docs/commentThreads/list) 与 [comments.list](https://developers.google.com/youtube/v3/docs/comments/list) 分别处理评论串与回复，使用 pageToken。公开请求需项目凭据及额度，受限数据需对应授权。[字幕下载](https://developers.google.com/youtube/v3/docs/captions/download)需相应编辑权限。按[开发者政策](https://developers.google.com/youtube/terms/developer-policies)区分授权数据、例外、刷新和删除期限，涉及 30 天检查的类别必须执行。没有任意音视频下载或长期云归档能力。
- X [近期和全量搜索](https://docs.x.com/x-api/posts/search/introduction)需开发者项目和相应访问级别。conversation_id 仅标识会话，父子关系需核对引用字段。近期窗口、受保护账号及计费范围限制可见结果。删除、受保护状态与再分发规则待接入前复核。
- [Instagram 评论](https://developers.facebook.com/documentation/instagram-platform/comment-moderation)面向授权专业账号的媒体和回复。Instagram Login 需要 instagram_business_basic 与 instagram_business_manage_comments，第三方账号服务涉及 Advanced Access。按媒体权限与授权状态刷新或删除，不预设可读取任意公开 Reels。
- [Facebook Pages](https://developers.facebook.com/documentation/pages-api/posts) 使用 Page 令牌和页面任务权限，按字段核实 pages_read_engagement、pages_read_user_content 及应用审核。不得外推到个人时间线、受限帖子或任意留言。接入前需实现撤权与数据删除。
