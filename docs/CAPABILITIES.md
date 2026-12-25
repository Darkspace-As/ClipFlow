# 采集能力与样本

当前优先级为 120 个来源的基础剪藏。新增平台按[登记表](platforms/PLATFORM_REGISTRY.md)与[实际字段矩阵](platforms/COVERAGE_MATRIX.csv)核对。下列记录保留既有版本和样本的历史证据，不外推为所有作品支持。

[地区版本和活动专题](platforms/EDITION_CHECKS.jsonl)提升两个来源。猫途鹰中国站景点资料卡与 10 张展示图完成真实直连、重开和导出恢复。NGA 直连只验证活动规则，未取得论坛攻略首楼。当前 90 项主样本直连，8 项另有补充类型直连，18 项仅回放，4 项需本人提供。详见[覆盖矩阵](platforms/COVERAGE_MATRIX.csv)。

[上一轮新作品与官方接口](platforms/PROVIDER_CHECKS.jsonl)共记录 27 个来源的处理结果。21 个新作品链接未取得目标正文。新增的同页作品、作者、采纳回答引用解析仅经构造测试。Trakt 电影与整剧简介仅为临时查询，尚未真实授权验证。详见[接口限制](platforms/LIMITATIONS.md)。

[此前媒体复核](platforms/MEDIA_CHECKS.jsonl)将网页请求、离线回放和图片下载列为三种证据。20 个仅回放平台和 7 类原作品当轮没有新增正文直连通过。可访问的图片附件共恢复 23 个。具体数目见[验证记录](rebuild/VALIDATION.md)。平台身份、结构化内容的测试范围见[限制](platforms/LIMITATIONS.md)。

[上一轮主类型和已加载网页核对](platforms/PAGE_CHECKS.jsonl)覆盖 20 个仅有回放的来源及 7 个补充类型曾直连的来源。Swift 直连数量不变。Trakt 的电影和剧集按作品与季集分别识别，真实历史电影页核对导演、上映日、片长和类型，剧集身份仅做构造测试。CodePen 保留与当前作者和作品一致的地址提示，Yelp 评分和 eBay 报价单独核对。米游社桌面 DOM 回放只保留页面给出的月日。

[原作品、词条和更新文章](platforms/DETAIL_CHECKS.jsonl)轮换 22 个仅回放来源和 6 种原作品。累计 89 个主样本直连，7 个平台另有其他类型直连，共 96 个。Wikipedia 和 Trakt 为 breadth/1.1。小黑盒论坛 dom/2.8 仍仅有 DOM 证据，百度知道 breadth/1.5 由留存原页验证，Dribbble、CodePen breadth/1.4 和 Yelp、eBay breadth/1.3 由历史原站 HTML 验证。实际字段和限制见[本轮说明](platforms/LIMITATIONS.md)。

此前[链接轮换](platforms/LINK_CHECKS.jsonl)复核 24 个仅回放来源及 5 个原作品类型。116 项样本中主样本直连 88 个，另有 6 个来源通过其他类型直连，合计 94 个。Vimeo breadth/1.1 通过官方 oEmbed 取得作品资料，保留上传时间原文。小黑盒/game/1 处理公开游戏分享页。Yelp 与 eBay 为 breadth/1.2，Dribbble、CodePen 为 breadth/1.3，百度知道为 breadth/1.4。五个原作品类型的字段增强仅由留存 HTML 验证，参见[限制说明](platforms/LIMITATIONS.md)。四个仅限本人提供的来源仍无真实授权样本。

此前[分类型复核](platforms/FORMAT_CHECKS.jsonl)及[社区与作品轮换](platforms/PUBLIC_CHECKS.jsonl)保留 116 项原样本，当时主样本直连 87 个，其他类型另有 5 个，按至少一种类型统计共 92 个平台。Yelp 与 eBay 为 breadth/1.1，Dribbble、CodePen、Reddit 为 breadth/1.2，百度知道、观察者网为 breadth/1.3，米游社为 breadth/1.4。新入口的实测链接、图片与原有受限入口见[限制说明](platforms/LIMITATIONS.md)。四个仅限本人提供的来源仍无真实授权样本。

此前[作品与署名复核](platforms/CAPTION_CHECKS.jsonl)后累计 116 项样本闭环，87 项 Swift 直连、29 项仅回放。该轮没有新增直连。快手 breadth/1.6 新增历史移动页说明与独立文件恢复，另单测该旧页经过分享预处理的结果。观察者网 breadth/1.2 补署名和时间，百度知道、Reddit breadth/1.1 分别补指定回答与旧首帖的资料。本人提供 TXT、MD、图片和视频的合成测试不计平台实测。

此前[嵌入页与作品分享](platforms/EMBED_CHECKS.jsonl)新增 AllTrails 公开路线简介与腾讯视频移动作品资料直连，当时累计 115 项核心闭环，87 项 Swift 直连，28 项仅回放。快手与 AllTrails 为 breadth/1.5，腾讯新闻为 breadth/1.2，腾讯视频与 QQ 音乐为 breadth/1.1。两条快手短链仅得到作品 ID，QQ 音乐仅补充分享链接识别。

[移动页与输入](platforms/MOBILE_CHECKS.jsonl)新增网易新闻移动文章直连，正文图片实存与 ZIP 恢复 3/3。腾讯新闻和观察者网补充作品身份校验，三站为 breadth/1.1。快手分享附文和 AllTrails 首页拒收为 breadth/1.4，路线文件为 kml/1。当时累计 114 项核心闭环，85 项 Swift 直连，29 项仅回放。

[上轮 36 项复核](platforms/WORK_CHECKS.jsonl)新增 Chiphell 首楼和雪球单帖历史 HTML 恢复，快手新增两个分享路径，AllTrails 和米游社补充路线及移动端作品 ID。当时快手、Chiphell、雪球、米游社与 AllTrails 网页为 breadth/1.3。

[37 项复核](platforms/PATH_CHECKS.jsonl)新增喜马拉雅公开专辑 RSS 直连，米游社另测一份 DOM。雪球单帖的原站可见文本回放和 AllTrails 的离线 GPX 输入单列。喜马拉雅为 rss/1，GPX 文件为 gpx/1。[38 项复核](platforms/ACCESS_CHECKS.jsonl)将 TikTok 从回放升级到公开直连，Behance 新增历史原页文件验证。快手官网原创公告与短视频分开核对。TikTok、Behance 和 Discord 的解析记录使用 breadth/1.1，其他广度适配沿用 breadth/1。[39 项复核](platforms/CYCLE_CHECKS.jsonl)新增微博头条文章直连及 QQ 音乐、TripAdvisor、CodePen 历史 HTML 归档。[48 项复核](platforms/DIRECT_CHECKS.jsonl)将好游快爆、Threads、Snapchat、Medium、Pixiv、Spotify、Apple Podcasts 和 Strava 从回放升级为 Swift 直连，新增 LOFTER 专题直连和贴吧历史首楼。Behance 补测第二份可见文本投影，未计入网页通过数。[28 项复核](platforms/ROTATION_CHECKS.jsonl)记录 Product Hunt Atom 与历史原站 HTML 样本。历史样本不说明当前平台可直连。[此前轮换](platforms/ROUND_CHECKS.jsonl)的 8 份可见文本投影和 1 个雪球 PDF，以及 13 份 HTML 文件单独导入均独立列证，不重复计入主样本。详见[复查结果](platforms/LIMITATIONS.md)与[主动输入证据](platforms/SHARE_CHECKS.jsonl)。评论深度和分页留待基础覆盖之后。

核对日期 2026-12-24 至 25 日（UTC+8）。小红书、酷安和小黑盒 dom/2.7，抖音 dom/2.3，其他网页 dom/1.2，本机输入 local/1。本文把实际 HTTP 观测、输入结构测试和平台授权分开。已验证只指列明的测试条件。页面缺失、访问控制与权限未开通不推断为平台整体不可用。

重构期间已联网复测 W3C 和国内四个来源。国际来源沿用基线记录。错误壳与不可访问页仅保存链接和已取得的片段，需授权的评论接口未验证。dom/2.4 新增可选同图 srcset 宽度与页面明确提供的变体宽度选择。仅使用已有 HTTPS 地址，未改造签名或推导原图。RecoveryTests 构造样本通过，真实高清变体未验证。

|来源|正文与元数据|图片与视频|评论、回复和分页|样本或限制|
|---|---|---|---|---|
|普通网页|已验证一篇公开文章的标题、正文及 Markdown 往返。时间、作者按页面可用字段部分支持|真实取得 1/2 张，视频仅链接|带标识的 DOM 或结构化数据部分支持，回复关系测试通过，无线上翻页|[W3C 文章](https://www.w3.org/Provider/Style/URI.html)，Linux Swift 真实请求|
|小红书|部分支持。移动分享页实取正文、作者、时间和 ID|九张展示图、头像和一张评论图实存，未取得站点图标。实况图仅保存静态图|实取 4 条主楼、8 条回复，含回复的回复。单页文件补采实测，多页仅合成测试|其他短链仍有 App 提示或返回首页的情况|
|酷安|部分支持。动态和长图文取得正文、作者和时间文本|实存正文图、封面与头像，支持失败补采|识别总数，原评论、楼中楼与翻页仅合成输入|基线另有 4 条可读，评论区引导打开 App|
|小黑盒|部分支持。WebKit 已验证长文和图文、作者、主页、可见时间文本|展示图、正文图、封面、头像和图标分别落盘|已实取带编号评论及部分回复，无自动翻页|基线 WebKit 8 个分享地址有 6 个取到正文，限测试期间，缺少年份时不推算日期|
|抖音|部分支持。移动分享页实测短链图集、视频说明、作者和时间|四张展示图实存，视频保留作品页链接与封面，未取音视频流|前 N 模式实取一条公开页面附带的评论，回复仅合成测试，无线上分页|三条作品已存并在空库恢复。没有完整性保证|
|YouTube|watch、youtu.be、shorts、embed 标识，说明与元数据按输入可用性|缩略图、用户提供字幕或本地文件|官方接口需项目与额度，本版未接|[样本](https://www.youtube.com/watch?v=jNQXAC9IVRw)首次短超时探测未完成，实际 Swift 请求取得 160 字符描述、作者、时间字段和两个图片引用，未确认完整正文|
|X/Twitter|status ID 和已加载的 tweet 节点|可见图片，视频仅链接|会话搜索需权限，未接|[样本](https://x.com/jack/status/20)在公开 HTML 中只见错误壳|
|Instagram/Reels|p、reel、tv 路径、独立 article 或经元数据匹配的说明|输入页图片或封面|专业账号接口需授权，未接|[Instagram 帖子](https://www.instagram.com/p/DeJ28eTxo4s/)取得 1,568 字符说明、作者、时间与两个图片引用。显示 1,115 条评论，实际取得 0 条。Reels 未实测|
|Facebook|posts、videos、reel 中的数字 ID 和已加载的消息|输入页图片或封面|Page 接口需授权，未接|[Facebook 帖子](https://www.facebook.com/NASA/posts/1637283811100322)取得 179 字符描述、页面作者及两个图片引用，时间留空|
|用户文件|文本、Markdown、HTML、截图、PDF、字幕与本地视频|原件和顺序保留。Vision 识别待真机|支持归档原评论关系恢复|两份同名测试 PNG 验证临时原件失效后仍可导出和重新打开。没有用户图片样本|

## dom/2.7 · 2026-12-25 午间复测（UTC+8）

|来源|本轮证据|未通过的环节|
|---|---|---|
|小黑盒|独立 Chrome 159 访问 [65ea71f5262c](https://www.xiaoheihe.cn/bbs/post_share?link_id=65ea71f5262c)，约 0.72 秒文档可交互，2.58 秒出现验证，停止该站联网测试。此前五份页面在 Windows WebKit 26 和 Chrome 159 禁网、禁脚本载入后，分别重跑预处理和 Swift ZIP 往返。下表相同的 50、7、22、9、11 个片段，两次均按序命中 99/99|本轮未取得新正文，无法推算线上成功率或证明 iOS WKWebView 运行通过|
|小红书|[移动短链](https://xhslink.com/o/3XsMXiGpArk) 实取 53 字符、9/9 正文图、头像、1 张评论图，图标缺失。显示 148，实取 12，含 8 条回复，最深两层。另试短链 8mOLDsWz87g、8GqargIxrko、3j3HmTlxerN、21DKXV988zp 均转到 404|移动短链仅一页，无可验证的续页地址|
|酷安|[65399983](https://www.coolapk.com/feed/65399983) 与 [19388706](https://www.coolapk.com/feed/19388706) 分别实取 972 和 882 字符、6/6 与 10/10 正文图，显示 556 和 70 条评论，实取均为 0。另试 14640271、62323332 得扫码引导，69209897、53836371 的公开 HTML 无可确认的评论行|真实原评论、楼中楼和连续翻页仍未核实|

小红书及酷安的三个可读样本均只请求一页，无续页标记，实存附件、评论和正文在独立资料区从 ZIP 恢复。模拟输入覆盖同编号回复补父关系、同级评论区核对、嵌套引用和歧义链接排除、已存评论不占新增预算、页码倒退、重复置顶与丢失的临时文件。实际连续翻页需要原帖给出的真实后页。手动选取多个已展开页面并不代表有可自动访问的分页接口。

## dom/2.6 · 2026-12-25 · 公开页和可见正文回放

Windows Chrome 159 独立会话，未导入登录态。WSL Swift 6.1.2 的 SamplePages 对以下三页使用前 N 条模式并实际取图。每页只发生一次评论页面读取，均未返回可信的续页地址。三份归档在新库恢复，并核对正文、评论 ID、回复层级和评论图片引用。

|样本|正文与图片|实取评论与限制|
|---|---|---|
|[小红书短链](https://xhslink.com/o/3XsMXiGpArk)|53 字符，作者和发布时间，9/9 正文图。另有头像和评论图，图标失败|实取 4 主楼、8 回复，最深两层，页面显示 148。第一楼仅附带 3/26 回复。未导入不可见状态的行。访客桌面页另遇登录提示|
|[酷安 65399983](https://www.coolapk.com/feed/65399983)|972 字符、6/6 正文图，共 7 个文件|实取 0，显示 556|
|[酷安 19388706](https://www.coolapk.com/feed/19388706)|882 字符、10/10 正文图，共 12 个文件|实取 0，显示 70|

酷安另用浏览器滚动检查 19388706、[25701508](https://www.coolapk.com/feed/25701508)、[60219117](https://www.coolapk.com/feed/60219117)、[31460259](https://www.coolapk.com/feed/31460259)，分别显示 70、80、159、147，只有引导打开 App 的控件。新支持同帖评论直属链接、日期、父回复、分页页脚及多页去重，证据限输入结构测试。小红书遇到只有内部游标、楼层未完整返回时保留部分结果。两站真实第二页未验证，需要可访问的同帖连续页面，或用户授权导出的 HTML 验证文件补采。后者仅能证明文件导入。

### 小黑盒逐段核对

八个公开地址首轮六个出现正文，五个保存了预处理 DOM。[9ed3728e0ba2](https://www.xiaoheihe.cn/bbs/post_share?link_id=9ed3728e0ba2) 同时存在空评论提示，采样工具当时跳过保存，未计入回放。[104629720](https://www.xiaoheihe.cn/bbs/post_share?link_id=104629720) 出现验证弹层，[7b35719116f7](https://www.xiaoheihe.cn/bbs/post_share?link_id=7b35719116f7) 无可读正文。重访八页均出现验证，已停止联网重试。既有 104629720 快照回放保留来源，正文为零。此前 WebKit 的成功率仅供对照。

断网后从五份预处理 DOM 的正文容器按节点顺序取可见文字，排除游戏卡、平台图标和操作控件。独立提取的 99 个含文字或数字的片段全部在 ZIP 恢复后的 Markdown 中按顺序命中。这个检查忽略标点、空白和格式，不能发现浏览器尚未加载的内容。下表字符计数包含 Markdown 和远程图片链接，本轮未下载这些图片。

|帖子|Markdown 字符|有序文字片段|正文图引用|评论实取 / 显示|其中回复|
|---|---:|---:|---:|---:|---:|
|[65ea71f5262c](https://www.xiaoheihe.cn/bbs/post_share?link_id=65ea71f5262c)|2037|50/50|3|3/8|0|
|[981772cbd935](https://www.xiaoheihe.cn/bbs/post_share?link_id=981772cbd935)|382|7/7|1|5/13|2|
|[1c6072b69a17](https://www.xiaoheihe.cn/bbs/post_share?link_id=1c6072b69a17)|648|22/22|1|4/4|1|
|[869072aeae04](https://www.xiaoheihe.cn/bbs/post_share?link_id=869072aeae04)|467|9/9|6|1/1|0|
|[7218728742c8](https://www.xiaoheihe.cn/bbs/post_share?link_id=7218728742c8)|210|11/11|0|3/45|1|

五份都有作者。四份有发布时间原文，1c6072b69a17 只有编辑提示，均未推断完整发布日期。首尾段、同帖相邻区块、加载中、空评论、异帖排除与验证中止另有 PostCaptureTests。实时 WebKit 受网络、授权和加载时序影响，仍需设备复测。

## dom/2.5 重构分支复测 · 2026-12-25

Windows Chrome 159 独立临时上下文与 WSL Swift 6.1.2。公开请求未导入账号。使用 SamplePages，前 N 条模式、下载图片。所有样本都从 ZIP 还原到独立目录，核对正文、附件角色与字节、评论 ID 和父子关系。失败样本只验证来源仍可恢复。计数为此次返回值，图片列只计正文图。

|页面|取得的正文、作者与时间|正文图|评论（含回复）|
|---|---|---|---|
|[小红书移动短链](https://xhslink.com/o/3XsMXiGpArk)|53 字符，作者和可解析发布时间|9/9，另有头像和一张评论图，图标失败|12/148，含 8 条回复，最深两层回复|
|[酷安](https://www.coolapk.com/feed/65399983)|972 字符，作者和页面时间文本|6/6，共 7 个图片文件|0/556，只见 App 入口|
|[小黑盒长文](https://www.xiaoheihe.cn/bbs/post_share?link_id=65ea71f5262c)|静态返回空壳。Chrome 加载后经 Preprocess.js 取得 1,626 字符、作者和时间文本|3/3，全部图片角色共 6 个|3/8|
|[小黑盒图文](https://www.xiaoheihe.cn/bbs/post_share?link_id=981772cbd935)|同一预处理方式取得 382 字符、作者和时间文本|1/1，另有两张评论图等，共 5 个|5/13，含 2 条回复|
|[小黑盒数字 ID](https://www.xiaoheihe.cn/bbs/post_share?link_id=104629720)|Chrome 仍无可确认正文，仅保存来源|0|0，总数未知|
|[抖音图集](https://v.douyin.com/G8Oggg_IXMA/)|37 字符，作者和可解析发布时间|4/4，另有头像和封面，图标失败|取到 1 条，页面显示 1 条|

另测酷安 [75606989](https://www.coolapk.com/feed/75606989) 与 [35549599](https://www.coolapk.com/feed/35549599)，分别显示 142、149 条，实取均为 0。以上页面均没有可信的下一页链接。未推算缺失年份。Chrome 导出 DOM 不能证明 iOS WebKit 生命周期与导航通过。

RepairPage 另起进程模拟首次图片断网，酷安 65399983 经真实下载补回 7 个文件。小红书从仅可见的 0 条，分别经公开网页重读、测试程序保存的单个公开 HTML 副本补到 12 条及一张评论图。后一种只读文件取得评论，评论分页请求数为 0。两条路径都保留原快照和笔记并通过 ZIP 恢复。桌面笔记数据、酷安三层留言和公开翻页、同页多个小黑盒内容区仍只有构造输入。不得将页面展示数量记录为已取齐。

## dom/2.3 · 2026-12-25 实际页面与楼中楼

### 小黑盒

[首轮 macOS WebKit](https://github.com/Darkspace-As/ClipFlow/actions/runs/51630773891/job/159589239316)使用与应用相同的提取操作，从启动临时浏览器后立即开始等候。计数为每篇尝试读取快照的次数。八篇的第一次采样均在加载。下表列出首轮结果，前五篇沿用上一批地址。保存成功的记录均核对 ZIP 恢复、正文、作者和主页、时间原文、评论关系、附件路径和文件头。图片总数包含头像和图标，字符数为归档 Markdown 长度。没有根据月日补写年份。

|分享链接|首轮采样和正文|实存图片文件|评论实取 / 其中回复 / 显示总数|
|---|---|---|---|
|[104629720](https://www.xiaoheihe.cn/bbs/post_share?link_id=104629720)|28 次，重载 1 次仍无正文|—|—|
|[7b35719116f7](https://www.xiaoheihe.cn/bbs/post_share?link_id=7b35719116f7)|8 次，页面提示不可用|—|—|
|[65ea71f5262c](https://www.xiaoheihe.cn/bbs/post_share?link_id=65ea71f5262c)|10 次，1,626 字符|3 张正文图和封面，共 6 个|3 / 0 / 8|
|[981772cbd935](https://www.xiaoheihe.cn/bbs/post_share?link_id=981772cbd935)|9 次，382 字符|1 张图，共 3 个|5 / 2 / 13|
|[1c6072b69a17](https://www.xiaoheihe.cn/bbs/post_share?link_id=1c6072b69a17)|8 次，648 字符，只有编辑时间|1 张图，共 3 个|4 / 1 / 4|
|[869072aeae04](https://www.xiaoheihe.cn/bbs/post_share?link_id=869072aeae04)|9 次，467 字符|6 张图，共 8 个|1 / 0 / 1|
|[7218728742c8](https://www.xiaoheihe.cn/bbs/post_share?link_id=7218728742c8)|8 次，210 字符|封面，共 3 个|3 / 1 / 45|
|[9ed3728e0ba2](https://www.xiaoheihe.cn/bbs/post_share?link_id=9ed3728e0ba2)|8 次，77 字符|图标和头像，共 2 个|0 / 0 / 未知|

6 篇共实存 25 个图片文件，含 11 张正文图或图集展示图、2 张封面及 12 个图标与头像。读到 16 条评论，其中 4 条回复。5 篇提供发布月日，1 篇提供编辑时间提示。没有完整发布时间。空白与不可用提示都没有被归档为正文。自动化检查能确认来自指定帖子的非空正文和附件在恢复前后一致，未逐段对照原始页面全文。

[第二轮 macOS WebKit](https://github.com/Darkspace-As/ClipFlow/actions/runs/51632184196/job/159593957915) 在 831fe3d 取得同样 6 篇，正文长度、评论和回复计数分别一致。启用评论图片后，981772cbd935 另存 2 张、7218728742c8 另存 1 张。此轮 28 个图片文件均恢复并核对文件头。上表保留首轮数字。

[第三轮 macOS WebKit](https://github.com/Darkspace-As/ClipFlow/actions/runs/51633370192/job/159597919263) 在 3f182fd 重现第二轮结果。三轮核对到相同的 6 个编号，各篇归档正文长度、评论数、回复数和页面显示总数一致。第三轮 104629720 在预算内采样 27 次仍为空，7b35719116f7 第 6 次出现不可用提示。两者都收到 200 响应，无法据此判断可否取得正文。

### 酷安和小红书

Linux Swift 6.1.2 使用应用的匿名 HTTPS 客户端，设置为开启图片并取前 50 条评论。下列页面各发起一次评论所在页面请求，均无可靠下一页链接。保存后逐份在新资料区恢复 ZIP，与 WebKit 结果分别记录。

|公开输入|Markdown 和图片|原评论|
|---|---|---|
|[酷安 65399983](https://www.coolapk.com/feed/65399983)|972 字符，6 张正文图，7 个图片文件|显示 556，实取 0|
|[酷安 35549599](https://www.coolapk.com/feed/35549599)|1,633 字符，15 张正文图，17 个图片文件|显示 149，实取 0|
|[酷安 19388706](https://www.coolapk.com/feed/19388706)|882 字符，10 张正文图，12 个图片文件|显示 70，实取 0|
|[酷安 25701508](https://www.coolapk.com/feed/25701508)|13,498 字符，5 张正文图，7 个图片文件|显示 80，实取 0|
|[小红书九图笔记](https://xhslink.com/o/3XsMXiGpArk)|53 字符，9 张展示图、头像和一张评论图片。图标失败|显示 148，实取 12，含 8 条回复。最深有两层回复|

- 检查的 12 个酷安公开页面中，4 个可读，有作者和时间原文。热评区只提供打开 App 的入口。另 4 个返回扫码提示，4 个返回 HTTP 400。[扫码例](https://www.coolapk.com/feed/64901917)只验证原地址和帖子编号的归档恢复。酷安带编号的原评论、纯图片楼层、直接回复和跨页续采仍只有合成测试。
- 14 个小红书短链中，上述笔记可读。其余落到错误页或首页。可读笔记含 5 个主楼记录，排除 1 个非正常状态后保留 4 个，按 targetComment 确认直接回复对象。文件补采使用同一网页携带的笔记编号核对。来源标明还有更多，未使用内部游标请求其他内容。
- macOS 的三轮 WebKit 复测未能读取三个酷安地址与小红书笔记的滚动页面。第三轮同时做了匿名 HTTP 对照，也未取得可解析的页面。Linux 端的实取条数不能用于说明 macOS 的滚动分页可用。
- [验收记录](ACCEPTANCE.md)区分真实匿名 HTTP、WebKit、跨进程 HTML 导入、替换传输与尚无实页证据的行为。多屏滚动、同一页再次读取和拿到第二页不同编号评论需要分别判断。

## dom/2.2 · 2026-12-24 公开页面与补采

以下是使用 Linux Swift 6.1.2 的匿名 HTTP 结果。开启图片保存和前 50 条评论，逐份保存、导出、在新资料区导入并核对清单、顺序和关系。字符数指含相对路径的 Markdown。

|样本|正文与图片|评论|
|---|---|---|
|[酷安动态](https://www.coolapk.com/feed/75606989)|368 字符、作者和相对时间。配图、头像共 2/2 个文件|显示 142，取得 0|
|[酷安长图文一](https://www.coolapk.com/feed/60219117)|4,776 字符、作者、日期原文。9 张正文图、封面和头像共 11/11 个文件|显示 159，取得 0|
|[酷安长图文二](https://www.coolapk.com/feed/31460259)|4,091 字符、作者、日期原文。27 张正文图、封面和头像共 29/29 个文件。内文表情保留替代文字|显示 147，取得 0|
|[酷安扫码页示例](https://www.coolapk.com/feed/73628374)|仅保留来源和编号|无可读评论|
|[小红书笔记](https://xhslink.com/o/3XsMXiGpArk)|53 字符、作者、时间、9 张展示图和头像。站点图标失败|显示 148，实取 12 条含 8 条回复。没有可核验的公开分页链接|
|[小黑盒数字编号](https://api.xiaoheihe.cn/v3/bbs/app/api/web/share?link_id=104629720)|静态请求只有网页外壳，保留来源和编号|未取得|

共检查 28 个不同的酷安公开动态地址。除上述 3 个有正文外，另 25 个在本轮返回扫码提示。可读页面的热评区只提供打开 App 的入口。所存图片按页面给出的版本下载，不从文件名推导更高分辨率的地址。相对时间和仅含日期的时间没有被转成具体时刻。

评论解析在合成页面验证酷安带编号的热评、评论永久链接、回复指向，小红书主楼与同级回复容器，以及逐页选择的合并。跟随公开数字页码、暂停后续采、去重与跨页父子关系使用替换传输验证。没有任何一个真实样本验证了公开自动翻页或登录态分页。小红书的页面数据表明还有更多评论，不使用其内部游标推断请求方式。

### 同组 5 个小黑盒地址 · macOS WebKit

[初测](https://github.com/Darkspace-As/ClipFlow/actions/runs/51615983596/job/159539681653)在 dom/2.1 区分页面是否显示内容和解析器是否识别。对照 [59fb729](https://github.com/Darkspace-As/ClipFlow/actions/runs/51617295564/job/159544106787) 与 [be5148c](https://github.com/Darkspace-As/ClipFlow/actions/runs/51618858453/job/159549359390)，使用临时浏览器进入分享页，等待并滚动已加载内容，调用与 App 相同的预处理及归档代码。表中所有成功项包含作者、作者主页、ZIP 导出、独立资料区恢复、清单及实际图片文件头校验。字符数受资源路径变更影响，不能用它推断完整度。

|真实分享页|初测|59fb729，12 月 24 日|be5148c 首次，12 月 25 日|
|---|---|---|---|
|[65ea71f5262c](https://www.xiaoheihe.cn/bbs/post_share?link_id=65ea71f5262c)|识别长文，无作者与时间|1,626 字符，发布时间原文为月日，正文图 3、封面 1、图标 1、头像 1，评论 3|没有取得快照|
|[981772cbd935](https://www.xiaoheihe.cn/bbs/post_share?link_id=981772cbd935)|已显示图文，未提取|367 字符，发布时间原文为月日，展示图、图标、头像各 1，评论 5|没有取得快照|
|[1c6072b69a17](https://www.xiaoheihe.cn/bbs/post_share?link_id=1c6072b69a17)|已显示图文，未提取|576 字符，展示图、图标、头像各 1，评论 4|576 字符，3 个文件恢复，保留编辑时间原文，未填发布时间。实取 4 条含 1 条回复，页面显示 4 条|
|[104629720](https://www.xiaoheihe.cn/bbs/post_share?link_id=104629720)|无可识别正文|仍无正文|仍无正文|
|[7b35719116f7](https://www.xiaoheihe.cn/bbs/post_share?link_id=7b35719116f7)|显示空状态|仍无正文|仍无正文|

[be5148c 第二次实页复测](https://github.com/Darkspace-As/ClipFlow/actions/runs/51618858453/job/159565685079)恢复为 3/5。三个成功样本的正文长度和图片角色与 59fb729 一致。65ea71f5262c 的长文区域共含 11 个 img 节点，排除商品卡和标签后可见独立正文图 3 张，全部保存。3 篇均有作者和主页，前两篇只有月日，第三篇只有编辑时间提示。没有推断完整发布时间。

|同一提交第二次复测|实存图片文件|实取评论（含回复）|回复|页面显示|
|---|---:|---:|---:|---:|
|65ea71f5262c|6/6|3|0|8|
|981772cbd935|3/3|5|2|13|
|1c6072b69a17|3/3|4|1|4|

初测固定样本 1/5，首次改版复测 3/5，最新代码两次分别为 1/5 和 3/5。两次未拿到快照的记录不等同于已知原因的页面拒绝。探针取到任意一篇并校验通过即可通过在线测试，不能把绿色结果当成所有页面均可取得。原来三条样本中仍只有 65ea71f5262c 取得过正文，新增两条用来验证图文版式。所有数字限于测试时可取得的内容，未覆盖 iOS Safari 或登录状态。未使用站点私有接口。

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

九条样本中四条取得正文或作品说明。其余五条仅保留来源信息。样本会随时间、地区和授权状态变化，不代表平台全面可用。没有登录态、签名绕过或自动翻页。上述数据对应早期版本，最新复测见 dom/2.2。

## 早期样本与国际平台

dom/1.2 曾访问[小红书直链](https://www.xiaohongshu.com/discovery/item/601a87f50000000001000a07)、[酷安动态](https://www.coolapk.com/feed/75305814)、[小黑盒旧版地址](https://api.xiaoheihe.cn/maxnews/app/share/detail/2587132)和上面的抖音作品直链。分别遇到页面失效、访问受限、维护与脚本空壳。国际样本的图片只统计引用，未开下载。

Instagram 样本的 main 中有 14 个时间节点。旧规则会提取 23,950 字符及 24 个图片引用。现已移除社交页面全局 main 兜底，匹配帖子说明所在的单一时间容器。视频上传时间与发布时间独立保存，缩略图与视频链接分别建模。

## 评论和来源规则

默认不取评论。当前可见模式读取本次标记中含可识别 ID 和正文的节点，不等同于屏幕视口。前 N 与授权内继续可额外使用页面公开结构化数据。请求预算、去重、游标循环与停止原因在 Comments.collect 处理，小红书与酷安的公开评论页另由 CommentPages.swift 限制同帖链接、请求预算与续采。只有用户主动选择才会合并临时网页中的多次快照。未取得的评论不补写。优先采用直接回复目标及显式父 ID，其次使用嵌套或主楼容器中可核验的带标识评论，不按相邻楼层猜测，热评不当全部。作者串文、引用、附件字段可随已有归档恢复，平台自动分类待实现。

各站现有适配器只处理用户提交的输入和可访问页面。手动重采按稳定 ID 或 URL 保存新版本，删除仅作用于选定本机版本，允许导出用户有权归档的资料。未接入的 API 数据不进入永久库。后续逐个实施授权范围、刷新、撤销、删除及导出策略，禁止把平台返回的所有数据默认放入网盘。

- YouTube Data API 的 [commentThreads.list](https://developers.google.com/youtube/v3/docs/commentThreads/list) 与 [comments.list](https://developers.google.com/youtube/v3/docs/comments/list) 分别处理评论串与回复，使用 pageToken。公开请求需项目凭据及额度，受限数据需对应授权。[字幕下载](https://developers.google.com/youtube/v3/docs/captions/download)需相应编辑权限。按[开发者政策](https://developers.google.com/youtube/terms/developer-policies)区分授权数据、例外、刷新和删除期限，涉及 30 天检查的类别必须执行。没有任意音视频下载或长期云归档能力。
- X [近期和全量搜索](https://docs.x.com/x-api/posts/search/introduction)需开发者项目和相应访问级别。conversation_id 仅标识会话，父子关系需核对引用字段。近期窗口、受保护账号及计费范围限制可见结果。删除、受保护状态与再分发规则待接入前复核。
- [Instagram 评论](https://developers.facebook.com/documentation/instagram-platform/comment-moderation)面向授权专业账号的媒体和回复。Instagram Login 需要 instagram_business_basic 与 instagram_business_manage_comments，第三方账号服务涉及 Advanced Access。按媒体权限与授权状态刷新或删除，不预设可读取任意公开 Reels。
- [Facebook Pages](https://developers.facebook.com/documentation/pages-api/posts) 使用 Page 令牌和页面任务权限，按字段核实 pages_read_engagement、pages_read_user_content 及应用审核。不得外推到个人时间线、受限帖子或任意留言。接入前需实现撤权与数据删除。
