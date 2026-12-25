# 平台验收 · 2026-12-26

本表是产品口径。保留[历史 120 项的地址和字段](platforms/COVERAGE_MATRIX.csv)，旧表的“基础适配已验证”只说明指定样本可归档。编号沿用原表。新增编号从 121 开始。L0 为识别，L1 为资料或摘要，L2 为可阅读的目标内容，L3 和 L4 需要更完整的媒体或授权实测。等级只针对列出的类型，未推断整站能力。

**基线**　沿用 bccbdf0 审计中的 41 个专项直连样本作为候选。对仅有短资料、发布公告或非典型页面的条目继续从严计数。旧表里的附件另取、DOM、历史 HTML、摘录和本人提供均不升级为直连。

**第一轮**　编号 1–120 使用旧表的主样本 URL。直连由 Linux 上的应用核心 PublicWeb 取原页。回放使用已有页面并隔离网络。两者均通过收件、预览、保存、重开、检索和 ZIP 空库恢复。提取方法来自恢复后的 contentRule，正文核对词取正文内的片段。字数含 Markdown 标记。此轮默认不下载图片。失败链接的保存能力不计 L2。

[最新计数和第十、十一批结果](#产品计数)优先于前几批的历史等级。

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
|68|Pinterest|L0 本样本拒收|旧页回放声明另一作品 ID，已验证拒绝错配，保留原链接|
|86|Pixiv|L1 短描述，未验证作品图|仅回放 12，summary，奇诺|
|87|DeviantArt|L1 作品简介，未验证作品图|仅回放 178，summary，artwork by|

## 第3 批 · 问答、视频和游戏

|编号|平台|当前等级与入口|本轮验证或限制|
|---|---|---|---|
|6|知乎|L2 英文回答|直连 801，.RichText.ztext，groundbreaking sci-fi|
|16|西瓜视频|L1 视频摘要|仅回放 84，summary，藻井|
|17|腾讯视频|L1 短说明|仅回放 29，unrecorded，一分钟了解企业微信|
|18|爱奇艺|L2 剧集剧情|直连 79，.episodeIntro-brief，胡适从相识|
|19|优酷|L1 剧集说明|仅回放 95，unrecorded，唐朝诡事录|
|20|芒果TV|L1 节目卡片|仅回放 250，summary，千年文物|
|21|搜狐视频|L1 视频摘要|仅回放 26，summary，宣德青花|
|23|虎扑|L2 主帖|直连 1495，main-post-info 内正文，卡塔尔作为东道主，排除回复|
|26|好游快爆|L2 问答|直连 127，问题与第一条可见署名解答，可移动的方块|
|28|机核|L2 文章|直连 4709，.articlePage_content .story-show .public-DraftEditor-content，画面表现|

## 第4 批 · 新闻、旅行和音频

|编号|平台|当前等级与入口|本轮验证或限制|
|---|---|---|---|
|44|澎湃新闻|L2 报道|直连 5677，div[class^=cententWrapBox__] > div[class^=cententWrap__]，午门展厅|
|48|凤凰新闻|L2 新闻|直连 3799，div[class^=index_articleBox_] > div[class^=index_text_]，神舟二十号|
|55|飞猪|L2 景点指南|直连 2373，.fliggy-geo-article .fliggy-geo-article-body，成人门票|
|58|网易云音乐|L1 歌单短介绍，不含音频|直连 97，p#album-desc-more，街头烟火|
|60|荔枝FM|L2 节目说明|直连 1378，.text-base > .break-words，故事核心|
|74|Telegram|L2 公开频道消息|[直连](https://t.me/s/telegram/251) 420，data-post 匹配，Channel owners，未取私聊或邻帖|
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
|85|NicoNico|L2 视频作品说明|直连 50，VideoObject 作品 URL 匹配，レアな現象，未取视频|
|90|Flickr|L1 图片说明|直连 1007，主图引用与作品号匹配，图片实存 0/1|
|93|SoundCloud|L1 音频卡片|仅回放 130，summary，Apollo 13|
|102|GitLab|L1 项目摘要，缺 README|仅回放 28，summary，Inkscape|
|107|Hashnode|L2 技术文章|直连 6330，.reading-column .prose-reading，writing the code|

## 第六批 · 合并目标清单

80 个候选中 71 个与原表重合。[新增样本](platforms/PRODUCT_INPUTS.tsv)按行对应下表。下列直连仅验证本页，未取后续分页、付费内容或音视频。

|编号|平台|等级|结果|
|---|---|---|---|
|121|财新|L2 公开博客，新闻 L1|[博客](https://fanpusci.blog.caixin.com/archives/214200)直连 12021，#the_content，生命短暂。订阅新闻仅公开开头 213|
|122|虎嗅|L0|预检响应为动态外壳，需用户分享已加载页面|
|123|IT之家|L2|直连 787，#paragraph，顶部的项目资源|
|124|懂球帝|L0|公开页 HTTP 403，停止请求|
|125|游民星空|L2 本页|直连 1162，.Mid2L_con，成王之路|
|126|游侠网|L2 本页|直连 2357，#Content，马来西亚华人|
|127|下厨房|L0|原页请求返回 HTML，食材和步骤未同时取得，保留链接|
|128|央视新闻|L2|直连 559，#content_area，名称征集活动|
|129|Bandcamp|L0|访谈预检为加载提示，专辑说明待验证，不抓取音乐|

## 第七至九批 · 图集、作品和典型页面

|编号|本轮补充|实测范围|
|---|---|---|
|1|小红书 L2 图集|原分享链接直连 53 字符、正文图 9/9 共 165805 字节，公开评论 12 条|
|2|抖音 L2 图集|原分享链接直连 37 字符、正文图 4/4 加封面 1 张共 276120 字节，评论 1 条|
|4|哔哩哔哩 L2 视频说明|[新样本](https://www.bilibili.com/video/BV1eu4y1B7eJ/)直连 257，按 BV 绑定说明，含多级构造，保留视频地址|
|15、61、67、102|目标类型仍未通过|头条文章未取得，YouTube、Reddit 无可用响应，GitLab README 只得项目摘要|

第七批还排除了 Pinterest 错配与 DeviantArt 仅有封面的情况，Flickr 只获引用。两组已保存图集的总图片结果仍为部分取得，未把其他角色、评论配图、清晰度或完整评论计入已验证。第八批爱奇艺、虎扑、好游快爆、Telegram、NicoNico 已更新至各自原行。第九批另验证财新公开博客。访问失败没有推断具体账号权限。

[本轮直连报告](platforms/PRODUCT_RESULTS.jsonl)保留 51 次核心库收件结果，包含 48 个不同来源和失败尝试。countsL2 是对该次样本的人工分级。probe.title 与 body 表示核对词命中，false 不等于无标题。zip 为 true 只代表往返成功，失败输入也可存档。部分报告来自该批修复之前，按最后一条和上表判断。核对词只用于验证，不参与解析。此前网页回放、附件另取和主动输入不混入此文件。

## 产品计数

按编号去重，**129 个入口，80 个有 L2 样本证据，42 个部分或待确认，7 个外部阻塞**。34 个历史来源、上轮 36 个和本轮 10 个编号两两无交集。L2 限于下表或历史记录中确实取得的内容类型。单次结果仍可为“部分取得”，例如只取得详细节目介绍、未保存视频。未在 iOS 上重复验证。

### 第十、十一批 · 2026-12-26

[直连记录](platforms/PRODUCT_ROUND_2.jsonl)含 10 个计入样本与 7 个未达标样本，每个来源选一次实际结果。Linux 上的应用核心通过公开页面、GitLab Issues API 或喜马拉雅公开 RSS 收件，核对平台、目标 ID 和正文内的核对词，预览后落盘，重建 Library，按来源检索，再导出单篇 ZIP 并在独立库验证清单、Markdown、附件顺序及已下载文件字节。记录的 length 含 Markdown 标记。title 表示正文核对词在标题中命中与否。未将离线调试、模拟输入或单独取图计入直连。

|批次|编号和来源|L2 内容与证据|范围和限制|
|---|---|---|---|
|10|20 芒果 TV|作品 ID 与规范页相符，去掉营销前缀的文物节目介绍 196 字符|播放页链接，未下载视频|
|10|21 搜狐视频|GBK 旧版节目页“内容简介”207 字符|排除推荐和排行，未下载视频|
|10|51 大众点评|门店资料及推荐菜 146 字符，核对北平酥香烤鸭|不推断完整地址或点评|
|10|54 马蜂窝|核对攻略与章节双编号，攻略 8834 字符|图片 20 个引用，未取文件|
|10|102 GitLab|[公开议题接口](https://docs.gitlab.com/api/issues/)返回项目和议题编号一致的公开描述 2407 字符，含作者和日期|仅两级项目路径，拒绝保密议题。README 未升级|
|11|52 美团|当前商户相册 20 个菜品图位，核对图注和顺序，实存 20 张不同展示图|仅当前可见相册|
|11|57 喜马拉雅|频道与订阅自链一致，专辑介绍和 12 条有链接的节目目录，1055 字符|不取音频，不将单集日期当专辑日期|
|11|68 Pinterest|同一 Pin 的优先展示图与页面图片相符，实存 106226 字节|只计展示图，不保证原图|
|11|87 DeviantArt|公开作品与主展示图字段一致，实存 244279 字节及作品说明|未验证原图或额外媒体|
|11|109 Steam Community|攻略章节和小节标题 204136 字符|图片 68 个引用，未取文件|

第 12 批为未计入样本。开源中国未取得目标正文，观察者网网络失败，下厨房返回验证页，西瓜视频仅短摘要。IMDb 剧情页、Reddit 自述帖和 Product Hunt 未取得可用响应。保留原链接及已有能力，不把响应失败推定为永久封锁。

### 计数沿革

- 历史直连保留 34 个，按原表的样本类型和日期，仅计文本、作品说明、图注或含实存展示图的景点资料。其中 AllTrails 是公开嵌入页，复测曾失败。名单为 5 微博、9 酷安、22 AcFun、29 即刻、33 V2EX、34 CSDN、35 掘金、37 博客园、38 吾爱破解、42 东方财富、43 36氪、45 网易新闻、47 搜狐新闻、53 携程旅行、62 TikTok、63 X、64 Threads、65 Instagram、73 Mastodon、77 Medium、78 Substack、80 Blogger、81 Vimeo、91 Imgur、92 Spotify、94 Apple Podcasts、95 Goodreads、101 GitHub、103 Stack Overflow、104 Hacker News、106 DEV Community、112 TripAdvisor、117 Wikipedia、120 AllTrails。
- 原 41 项另有 3 个从上轮新实测计入。其余 4 个中，大众点评、喜马拉雅已在第十、十一批以新样本补齐，Product Hunt、Strava 仍待核实。
- 49 个待确认项全部做了离线 HTML 回放。首轮选择 30 个直连，28 个正文核对词命中，23 个计入。补充 5 个后共 28 个计入。新增 9 项中 5 个计入。上轮贡献 3 + 28 + 5 = 36，和历史保留项无重叠。
- 上轮部分或待确认共 52 个，本轮从中提升 10 个。原 52 个包括旧 41 项中 4 个、49 项中 21 个、其余 26 个旧来源和下厨房。旧表中 YouTube、微信公众号和 Reddit 等保留原有回放、补充类型或选文证据。
- 单列 7 项为微信视频号、微信朋友圈、QQ 空间、Discord（只接受本人提供），以及当前被动态页面或访问条件阻塞的虎嗅、懂球帝、Bandcamp。
- 复核时使用表中样本和核对词。核心验证工具 docs/verification/Breadth.swift 的 CLIPFLOW_TRACE_RULE=1 输出匹配依据。用于比较的回放不提交网页或用户材料。
