# 采集能力与样本

核对日期 2026-12-24。国内四个适配器 dom/2.1，其他网页 dom/1.2，本机输入 local/1。本文把实际 HTTP 观测、输入结构测试和平台授权分开。已验证只指列明的测试条件。页面缺失、访问控制与权限未开通不推断为平台整体不可用。

|来源|正文与元数据|图片与视频|评论、回复和分页|样本或限制|
|---|---|---|---|---|
|普通网页|已验证一篇公开文章的标题、正文及 Markdown 往返。时间、作者按页面可用字段部分支持|真实取得 1/2 张，视频仅链接|带标识的 DOM 或结构化数据部分支持，回复关系测试通过，无线上翻页|[W3C 文章](https://www.w3.org/Provider/Style/URI.html)，Linux Swift 真实请求|
|小红书|部分支持。移动分享页实取正文、作者、时间和 ID|九张展示图和头像实存，未取得站点图标。实况图仅保存静态图|实取 4 条一级评论和 8 条回复，未接分页|其他短链仍有 App 提示或返回首页的情况|
|酷安|部分支持。公开动态取得正文、作者和相对时间|配图、头像实际落盘，支持失败补采|识别页面总数。评论内容和父子关系仅合成输入，未接分页|一条公开动态通过正文与归档验证，一条图文仅要求扫码|
|小黑盒|部分支持。分享页 link_id 可为数字或 12 位十六进制。支持限定帖子区域的 HTML|文章内图和帖子图集，封面单列|带标识的评论或回复节点，未接分页|macOS WebKit 三个公开样本中一篇取得正文并恢复。作者、时间与回复仅合成输入通过|
|抖音|部分支持。移动分享页实测短链图集、视频说明、作者和时间|四张展示图实存，视频保留作品页链接与封面，未取音视频流|前 N 模式实取一条公开页面附带的评论，回复仅合成测试，无线上分页|三条作品已存并在空库恢复。没有完整性保证|
|YouTube|watch、youtu.be、shorts、embed 标识，说明与元数据按输入可用性|缩略图、用户提供字幕或本地文件|官方接口需项目与额度，本版未接|[样本](https://www.youtube.com/watch?v=jNQXAC9IVRw)首次短超时探测未完成，实际 Swift 请求取得 160 字符描述、作者、时间字段和两个图片引用，未确认完整正文|
|X/Twitter|status ID 和已加载的 tweet 节点|可见图片，视频仅链接|会话搜索需权限，未接|[样本](https://x.com/jack/status/20)在公开 HTML 中只见错误壳|
|Instagram/Reels|p、reel、tv 路径、独立 article 或经元数据匹配的说明|输入页图片或封面|专业账号接口需授权，未接|[Instagram 帖子](https://www.instagram.com/p/DeJ28eTxo4s/)取得 1,568 字符说明、作者、时间与两个图片引用。显示 1,115 条评论，实际取得 0 条。Reels 未实测|
|Facebook|posts、videos、reel 中的数字 ID 和已加载的消息|输入页图片或封面|Page 接口需授权，未接|[Facebook 帖子](https://www.facebook.com/NASA/posts/1637283811100322)取得 179 字符描述、页面作者及两个图片引用，时间留空|
|用户文件|文本、Markdown、HTML、截图、PDF、字幕与本地视频|原件和顺序保留。Vision 识别待真机|支持归档原评论关系恢复|两份同名测试 PNG 验证临时原件失效后仍可导出和重新打开。没有用户图片样本|

## dom/2.1 · 2026-12-24 公开页面及补采

使用 [9fbe3df](https://github.com/Darkspace-As/ClipFlow/commit/9fbe3df) 的应用代码，Linux Swift 6.1.2。启用图片和前 50 条模式，真实 HTTP 请求不携带浏览器会话。每份归档在独立资料区恢复并核对内容。

|样本|本轮取得|边界|
|---|---|---|
|[小红书移动短链](https://xhslink.com/o/3XsMXiGpArk)|正文 53 字符，作者、发布时间、9/9 张展示图、头像，实取 12 条评论含 8 条回复|页面显示总数 148，仍有后续。未使用未验证的游标。站点图标失败。只取页面提供的静态图片|
|[酷安动态](https://www.coolapk.com/feed/75606989)|正文 368 字符、作者、相对时间、1 张配图和头像，两个文件均通过类型与文件头检查|显示 142 条评论，实取 0 条。没有精确发布时间，未推测日期或请求未提供的原图|
|[小黑盒分享页](https://api.xiaoheihe.cn/v3/bbs/app/api/web/share?link_id=104629720)|保留链接和编号。已按公开移动页的样式规则增加 bbs-link-article-content、hb-article、作者、图集和子回复识别|匿名静态请求仍无正文。已加载网页的测试与静态请求分开记录，详见[验收](ACCEPTANCE.md)|

### 小黑盒动态网页 · macOS WebKit

[原生检查 51608637489](https://github.com/Darkspace-As/ClipFlow/actions/runs/51608637489) 按[探针固定顺序](../Tests/CoreTests/RenderedPageTests.swift)请求三个实际分享页。先用临时会话加载原页，再用应用内同一份 Preprocess.js 提取标记，交给 Library 生成预览。

|样本|观测|
|---|---|
|[104629720](https://www.xiaoheihe.cn/bbs/post_share?link_id=104629720)|限定等待时间内未取得可处理的页面快照|
|[7b35719116f7](https://www.xiaoheihe.cn/bbs/post_share?link_id=7b35719116f7)|取得 8,552 字节预处理标记，未识别到正文区域|
|[65ea71f5262c](https://www.xiaoheihe.cn/bbs/post_share?link_id=65ea71f5262c)|预处理标记 31,987 字节，取得 3,415 个 Markdown 字符及 7 个图片引用。已保存、导出 ZIP、在新库恢复并比对正文及帖子编号。作者、发布时间缺失，取得 0 条评论|

本轮动态页面验证关闭图片下载，不推断原图数量或文件可用性。探针在 Mac 上直接调用 WebKit 和应用核心。iOS 用户确认提取、登录页、折叠内容及真实 iPhone 操作仍需独立验证。

小红书只在当前笔记 ID 与页面提供的严格 JSON 对象相符且没有访问提示时使用该对象。评论需同一笔记 ID、可用状态、评论 ID 和文字。回复按明确的目标 ID 或嵌套父项记录，剔除重复项和异常循环。仅页面节点模式在这份静态笔记中获得 0 条，补采时切到前 N 后才取得上述 12 条。分享短链仍是原始来源，跳转新增的访问参数不会复制到笔记规范链接或评论来源。

## dom/2.0 · 2026-12-24 早期公开页面实测

应用代码 696c3ed，Linux Swift 6.1.2。通过 [Swift 探针](verification/SamplePages.swift)使用应用内的 PublicWeb、收件箱、解析器、附件保存和归档路径。选择下载图片及前 50 条评论，无登录、无接口凭据。每条都导出 ZIP，在独立资料区恢复并检查清单、来源、正文、作者、时间文本、附件顺序与路径、评论正文及父标识。空页只验证来源保留。表内长度为 Swift Markdown 字符数，包含链接标记。

|公开输入|实际取得|未取得或限制|
|---|---|---|
|[小红书短链一](https://xhslink.com/o/1WiQ1QI6Uc0)|经过带笔记 ID 的详情地址，保留 ID 和原始短链|跳至仅限 App 查看页。无正文、作者、时间、评论和图片|
|[小红书短链二](https://xhslink.com/o/ucIF2FWBjX)|保留原始短链|落到首页，不采用首页推荐或把短码当作笔记 ID|
|[酷安动态](https://www.coolapk.com/feed/75606989)|正文 368 字符、作者、相对时间文本、评论总数 142|没有精确发布时间。配图请求得到 HTML，头像仅 HTTP。两项未保存，原评论 0 条|
|[酷安图文](https://www.coolapk.com/feed/75206532)|原始网址和 ID|页面仅引导扫码，没有正文|
|[小黑盒十六进制 ID](https://api.xiaoheihe.cn/v3/bbs/app/api/web/share?link_id=7b35719116f7) 与 [数字 ID](https://api.xiaoheihe.cn/v3/bbs/app/api/web/share?link_id=104629720)|两条均保留来源及 ID|移动分享页没有可提取的静态正文，未执行站点脚本|
|[抖音图集](https://v.douyin.com/G8Oggg_IXMA/)|说明 37 字符，作者和发布时间，四张图按序落盘，另有头像和封面。前 N 模式原评论实取 1 条，页面显示总数 1|站点图标失败。未取得翻页依据，未声明全部评论|
|[抖音视频短链](https://v.douyin.com/qpMfgM5vbuY/) 与 [作品直链](https://www.douyin.com/video/7718001160468619766)|分别取得 30、43 字符的说明，作者、发布时间、封面和头像|页面分别显示 4,686 条和 1 条，实际均为 0 条。网站图标未保存，视频仅作品链接|

国内网页请求使用 ClipFlow 自身的 iOS 移动客户端标识。抖音无查询参数的标准作品直链使用公开移动分享路径，有查询参数的原始地址继续保留。只解析页面里与作品 ID 一致的严格 JSON 数据。视频播放地址、音乐、会话字段和完整路由对象不进入结构化结果。用户提交的分享附文独立展示，未取得正文时可作标题提示。相对时间不推算日期，编辑时间不填入发布时间。

九条样本中四条取得正文或作品说明。其余五条仅保留来源信息。样本会随时间、地区和授权状态变化，不代表平台全面可用。没有登录态、签名绕过或自动翻页。上述数据对应早期版本，最新复测见 dom/2.1。

## 早期样本与国际平台

dom/1.2 曾访问[小红书直链](https://www.xiaohongshu.com/discovery/item/601a87f50000000001000a07)、[酷安动态](https://www.coolapk.com/feed/75305814)、[小黑盒旧版地址](https://api.xiaoheihe.cn/maxnews/app/share/detail/2587132)和上面的抖音作品直链。分别遇到页面失效、访问受限、维护与脚本空壳。国际样本的图片只统计引用，未开下载。

Instagram 样本的 main 中有 14 个时间节点。旧规则会提取 23,950 字符及 24 个图片引用。现已移除社交页面全局 main 兜底，匹配帖子说明所在的单一时间容器。视频上传时间与发布时间独立保存，缩略图与视频链接分别建模。

## 评论和来源规则

默认不取评论。当前可见模式读取本次标记中含可识别 ID 和正文的节点，不等同于屏幕视口。前 N 与授权内继续可额外使用页面公开结构化数据。请求预算、去重、游标循环与停止原因在 Comments.collect 处理，当前 DOM 适配器只提交一次输入，未取得的评论不补写。优先采用显式父 ID，其次使用直接嵌套的带标识评论祖先，不按相邻楼层猜测，热评不当全部。作者串文、引用、附件字段可随已有归档恢复，平台自动分类待实现。

各站现有适配器只处理用户提交的输入和可访问页面。手动重采按稳定 ID 或 URL 保存新版本，删除仅作用于选定本机版本，允许导出用户有权归档的资料。未接入的 API 数据不进入永久库。后续逐个实施授权范围、刷新、撤销、删除及导出策略，禁止把平台返回的所有数据默认放入网盘。

- YouTube Data API 的 [commentThreads.list](https://developers.google.com/youtube/v3/docs/commentThreads/list) 与 [comments.list](https://developers.google.com/youtube/v3/docs/comments/list) 分别处理评论串与回复，使用 pageToken。公开请求需项目凭据及额度，受限数据需对应授权。[字幕下载](https://developers.google.com/youtube/v3/docs/captions/download)需相应编辑权限。按[开发者政策](https://developers.google.com/youtube/terms/developer-policies)区分授权数据、例外、刷新和删除期限，涉及 30 天检查的类别必须执行。没有任意音视频下载或长期云归档能力。
- X [近期和全量搜索](https://docs.x.com/x-api/posts/search/introduction)需开发者项目和相应访问级别。conversation_id 仅标识会话，父子关系需核对引用字段。近期窗口、受保护账号及计费范围限制可见结果。删除、受保护状态与再分发规则待接入前复核。
- [Instagram 评论](https://developers.facebook.com/documentation/instagram-platform/comment-moderation)面向授权专业账号的媒体和回复。Instagram Login 需要 instagram_business_basic 与 instagram_business_manage_comments，第三方账号服务涉及 Advanced Access。按媒体权限与授权状态刷新或删除，不预设可读取任意公开 Reels。
- [Facebook Pages](https://developers.facebook.com/documentation/pages-api/posts) 使用 Page 令牌和页面任务权限，按字段核实 pages_read_engagement、pages_read_user_content 及应用审核。不得外推到个人时间线、受限帖子或任意留言。接入前需实现撤权与数据删除。
