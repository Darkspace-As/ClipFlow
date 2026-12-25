# 平台验收 · 2026-12-26

本表是产品口径。保留[历史 120 项的地址和字段](platforms/COVERAGE_MATRIX.csv)，旧表的“基础适配已验证”只说明指定样本可归档。编号沿用原表。新增编号从 121 开始。L0 为识别，L1 为资料或摘要，L2 为可阅读的目标内容，L3 和 L4 需要更完整的媒体或授权实测。等级只针对列出的类型，未推断整站能力。

**基线**　沿用 bccbdf0 审计中的 41 个专项直连样本作为候选。对仅有短资料、发布公告或非典型页面的条目继续从严计数。旧表里的附件另取、DOM、历史 HTML、摘录和本人提供均不升级为直连。

**本轮**　编号 1–120 使用旧表的主样本 URL。直连由 Linux 上的应用核心 PublicWeb 取原页。回放使用已有页面并隔离网络。两者均通过收件、预览、保存、重开、检索和 ZIP 空库恢复。提取方法来自恢复后的 contentRule，正文核对词取正文内的片段。字数含 Markdown 标记。此轮默认不下载图片。失败链接的保存能力不计 L2。

## 第一批 · 图书、长文、节目与作品

|编号|平台|当前等级与入口|验证结果或限制|
|---|---|---|---|
|8|豆瓣|L2 图书介绍|直连 185，#link-report .intro，1860年|
|32|少数派|L2 正文|直连 10506，.article-body，广义的词|
|56|小宇宙|L2 单集说明|直连 2735，.sn-content article，大航海时代|
|109|Steam Community|L1 创意工坊|本次直连未取得，旧页回放 527，.workshopItemDescription|
|110|itch.io|L2 游戏说明|直连 1119，.formatted_description，climb|
|114|Amazon|L2 图书商品介绍|直连 889，#bookDescription_feature_div，stirring adventure|
|99|AniList|L2 动画简介|直连 848，.description-wrap，10-year-old|
|96|Letterboxd|L2 电影梗概|直连 283，.review.body-text，Mankind was born|
|98|MyAnimeList|L2 动画简介|直连 836，作品介绍节点，spoiled|
|54|马蜂窝|L1 酒店专题摘要|直连 101，.summary，未取得普通游记|

## 第2 批 · 社交、社区和视觉作品

|编号|平台|当前等级与入口|本轮验证或限制|
|---|---|---|---|
|25|TapTap|L2 动态|直连 555，work:taptap，属性怎么堆|
|31|简书|L2 随笔|直连 1602，div[role=main] section > article，白墙黛瓦|
|40|什么值得买|L2 评测|直连 2153，.detail-article article.J_article，重力底盘|
|69|Tumblr|L2 公开长帖|直连 3939，[data-timeline-id^=peepr-posts-] article，Near the center|
|71|LinkedIn|L2 公开动态|直连 259，work:linkedin，around the Moon|
|72|Bluesky|L2 单帖|直连 355，work:bluesky，deep dives|
|70|Snapchat|L1 短视频说明，直连未取得|仅回放 212，schema，pink lighting|
|68|Pinterest|L1 图片描述，未验证原图|仅回放 297，summary，mesmerizing beauty|
|86|Pixiv|L1 短描述，未验证作品图|仅回放 12，summary，奇诺|
|87|DeviantArt|L1 作品简介，未验证作品图|仅回放 178，summary，artwork by|

## 第3 批 · 问答、视频和游戏

|编号|平台|当前等级与入口|本轮验证或限制|
|---|---|---|---|
|6|知乎|L2 英文回答|直连 801，.RichText.ztext，groundbreaking sci-fi|
|16|西瓜视频|L1 视频摘要|仅回放 84，summary，藻井|
|17|腾讯视频|L1 短说明|仅回放 29，unrecorded，一分钟了解企业微信|
|18|爱奇艺|L1 剧集卡片|仅回放 128，summary，觉醒年代|
|19|优酷|L1 剧集说明|仅回放 95，unrecorded，唐朝诡事录|
|20|芒果TV|L1 节目卡片|仅回放 250，summary，千年文物|
|21|搜狐视频|L1 视频摘要|仅回放 26，summary，宣德青花|
|23|虎扑|L1 帖子摘要|仅回放 65，summary，预选赛将于|
|26|好游快爆|L1 回答核对未命中|仅回放 62，.artCon > .content，不采信|
|28|机核|L2 文章|直连 4709，.articlePage_content .story-show .public-DraftEditor-content，画面表现|

## 第4 批 · 新闻、旅行和音频

|编号|平台|当前等级与入口|本轮验证或限制|
|---|---|---|---|
|44|澎湃新闻|L2 报道|直连 5677，div[class^=cententWrapBox__] > div[class^=cententWrap__]，午门展厅|
|48|凤凰新闻|L2 新闻|直连 3799，div[class^=index_articleBox_] > div[class^=index_text_]，神舟二十号|
|55|飞猪|L2 景点指南|直连 2373，.fliggy-geo-article .fliggy-geo-article-body，成人门票|
|58|网易云音乐|L1 歌单短介绍，不含音频|直连 97，p#album-desc-more，街头烟火|
|60|荔枝FM|L2 节目说明|直连 1378，.text-base > .break-words，故事核心|
|74|Telegram|L1 频道预览|仅回放 299，summary，Channel owners|
|79|WordPress|L2 官方博客文章|直连 3253，#wpblog-post-body，Student plan|
|82|Dailymotion|L2 视频说明|直连 284，div[class^=VideoInfoDescription__descriptionText_]，official open movie|
|83|Twitch|L1 片段摘要|仅回放 95，summary，Flight SMP|
|84|Kick|L1 片段摘要|仅回放 60，summary，kick bounties|

## 第5 批 · 资讯、商户和开发者社区

|编号|平台|当前等级与入口|本轮验证或限制|
|---|---|---|---|
|15|今日头条|L1 平台帮助百科，非普通头条|直连 1160，.xgbk-markdown-body，更受内容品鉴官|
|30|LOFTER|L1 精选聚合，非单篇|仅回放 5194，unrecorded，原创第一|
|36|开源中国|L1 帮助中心，非用户博客|直连 8800，.plan-text，运营源计划|
|52|美团|L1 相册图注，未验证商户内容|直连 193，.pic-cont，北京烤鸭中国汉堡|
|85|NicoNico|L1 说明核对未命中|仅回放 50，work:VideoObject，不采信|
|90|Flickr|L1 图片说明，未验证作品图|仅回放 937，summary，Suggested image credit|
|93|SoundCloud|L1 音频卡片|仅回放 130，summary，Apollo 13|
|102|GitLab|L1 项目摘要，缺 README|仅回放 28，summary，Inkscape|
|107|Hashnode|L2 技术文章|直连 6330，.reading-column .prose-reading，writing the code|

## 第六批 · 合并目标清单

80 个候选中 71 个与原表重合。[新增样本](platforms/PRODUCT_INPUTS.tsv)按行对应下表。下列直连仅验证本页，未取后续分页、付费内容或音视频。

|编号|平台|等级|结果|
|---|---|---|---|
|121|财新|L1|直连公开开头 213 字符，保留部分提示，不推断订阅正文|
|122|虎嗅|L0|预检响应为动态外壳，需用户分享已加载页面|
|123|IT之家|L2|直连 787，#paragraph，顶部的项目资源|
|124|懂球帝|L0|公开页 HTTP 403，停止请求|
|125|游民星空|L2 本页|直连 1162，.Mid2L_con，成王之路|
|126|游侠网|L2 本页|直连 2357，#Content，马来西亚华人|
|127|下厨房|L0|原页请求返回 HTML，食材和步骤未同时取得，保留链接|
|128|央视新闻|L2|直连 559，#content_area，名称征集活动|
|129|Bandcamp|L0|访谈预检为加载提示，专辑说明待验证，不抓取音乐|

## 产品计数

按唯一来源、指定类型的可读内容计数。**129 个入口，61 个有 L2 样本证据**。其余 68 个中，61 个部分完成或待确认，7 个单列外部阻塞。此数不代表 61 个站点的所有格式、图片、评论或 iOS 分享都已验证。

- 历史直连保留 34 个，按原表的样本类型和日期，仅计文本、作品说明、图注或含实存展示图的景点资料。其中 AllTrails 是公开嵌入页，复测曾失败。名单为 5 微博、9 酷安、22 AcFun、29 即刻、33 V2EX、34 CSDN、35 掘金、37 博客园、38 吾爱破解、42 东方财富、43 36氪、45 网易新闻、47 搜狐新闻、53 携程旅行、62 TikTok、63 X、64 Threads、65 Instagram、73 Mastodon、77 Medium、78 Substack、80 Blogger、81 Vimeo、91 Imgur、92 Spotify、94 Apple Podcasts、95 Goodreads、101 GitHub、103 Stack Overflow、104 Hacker News、106 DEV Community、112 TripAdvisor、117 Wikipedia、120 AllTrails。
- 原 41 项中暂缓计入小红书、抖音、B 站、大众点评、喜马拉雅、Product Hunt、Strava。旧样本有短说明、地址、节目或路段字段，图集原件或核心内容不足以在当前标准下确认。
- 原 49 项中，49 项回放、30 项选择性请求，28 项直连核对词命中，23 项计入 L2。另 9 项新入口贡献 4 项。余下 26 个旧来源仍按旧表保留回放或补充类型证据，包括 YouTube、微信公众号和 Reddit。
- 单列 7 项为微信视频号、微信朋友圈、QQ 空间、Discord（只接受本人提供），以及当前被动态页面或访问条件阻塞的虎嗅、懂球帝、Bandcamp。
- 复核时使用表中样本和核对词。旧清单的关键词有些只匹配标题，不能直接用作正文判据。核心验证工具 docs/verification/Breadth.swift 的 CLIPFLOW_TRACE_RULE=1 输出匹配依据。用于比较的回放不提交网页或用户材料。
