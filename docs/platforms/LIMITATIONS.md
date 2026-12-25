# 第一轮限制与降级

截至 2026-12-25，固定样本有 **116/120** 个基础闭环，含 52 个简介、摘要或资料卡等部分结果。当前主样本 Swift 直连 90 个，含 84 个网页、X 与 Vimeo 官方 oEmbed、Stack Exchange API、Product Hunt Atom、Medium RSS 和喜马拉雅专辑 RSS。其余来自 5 份原页 HTML、18 份历史原站 HTML、3 份桌面浏览器 DOM。33 个来源合计 123 个图片附件经过 ZIP 恢复核对。统计跨批次，不代表所有链接当下均能访问。

## 2026-12-25 · 地区版本和活动专题

[本轮样本](EDITION_CHECKS.jsonl)的主类型与补充类型分列。主样本中有 26 项仍来自回放，其中 8 个平台另有其他内容直连。98 个来源至少一种内容直连，18 个仅回放，另 4 个等本人主动提供。

- [武侯祠](https://www.tripadvisor.cn/Attraction_Review-g297463-d508982-Reviews-Wuhou_Memorial_Temple-Chengdu_Sichuan.html)来自中国站公开景点页。核对规范地址、地区和景点编号、页头名称，再读页面自带的景点资料。只收页面同时展示的图像尺寸。未核实当前开放时间，不收录游客评价和周边推荐。上海博物馆首次仅得到推广语，修复后的有效资料通过同轮 HTML 回放，不升级为第二次正文直连。
- [NGA 公开活动](https://nga.178.com/misc/event/20260305reverse/index.html)的正文范围是六条规则。只读公开列表及同一活动的名称，不执行网页脚本。活动日期不作为发布时间。论坛攻略帖请求受限，主类型仍依赖历史原页。
- 小黑盒论坛单帖和 QQ 音乐旧专辑页只取得页面框架，Chiphell 评测页只返回脚本。快手体育短链提示作品未找到。百度知道和腾讯新闻旧链接跳转身份无法确认。观察者网和腾讯新闻新链接服务错误。贴吧、雪球、eBay 英区商品访问受限。微信公众号和 Dribbble 要求验证。Trakt 剧集页仅有通用口号。没有请求音乐或执行挑战。
- 按 [CodePen 早期官方 RSS 说明](https://blog.codepen.io/2013/06/24/rss-feeds-now-with-images/)检查热门作品订阅，HTTPS 请求收到 403。该说明不能证明今天仍有可用接口。没有重试此前受限的 oEmbed 或作品链接。Yelp 商户、米游社、IMDb 保留既有许可限制。
- 另外 8 个主机在公共地址检查时中止，详见矩阵。未访问微信视频号、朋友圈、QQ 空间或 Discord。

## 2026-12-25 · 新作品和官方接入条件

[本轮 27 项](PROVIDER_CHECKS.jsonl)包含 21 个新作品链接。检索和外部引用只用于找到作品。5 个主机的地址检查中止，Quora、Fandom、IMDb、Yelp 商户沿用访问或数据使用限制。官方文档只证明接口范围。未使用个人会话、代用密钥、私有端点或验证码脚本。

|来源|适用范围与本轮决定|
|---|---|
|Trakt|[摘要端点](https://developer.trakt.tv/docs/caching-and-fresh-data)可用于单部电影或整部剧的简介。按[主机](https://developer.trakt.tv/docs/api-url)和[请求头](https://developer.trakt.tv/docs/required-headers)要求，使用标准应用的公开 Client ID。遵循[使用政策](https://developer.trakt.tv/docs/api-use-policy)，仅在当前视图显示。|
|Dribbble|[Shots v2](https://developer.dribbble.com/v2/shots/) 按编号查询仅限当前已授权用户自己的作品。无法据此读取其他作者的设计稿。|
|CodePen、Behance|[Pen 嵌入](https://blog.codepen.io/docs/api/oembed/)和[Behance 分享与嵌入](https://help.behance.net/hc/en-us/articles/19288565618971-Guide-Sharing-and-Embedding-Behance-Content)不证明能取得作品说明。未重复调用此前受限的 Pen 接口。|
|Yelp、eBay|[Yelp Places](https://docs.developer.yelp.com/docs/places-faq) 的一般数据缓存最多 24 小时，商户 ID 例外。不能用于无限期归档商户详情。eBay 有[旧商品编号查询](https://developer.ebay.com/api-docs/buy/browse/resources/item/methods/getItemByLegacyId)，尚缺 [Buy API 生产访问](https://developer.ebay.com/api-docs/buy/static/buy-requirements.html)。|
|Facebook、Reddit|[Meta oEmbed Post](https://developers.facebook.com/docs/graph-api/reference/oembed-post) 已取消公开嵌入的令牌要求。页面与 Graph 主机均未通过本地公共地址检查，未调用。未获得 [Reddit 数据访问批准](https://support.reddithelp.com/hc/en-us/articles/42728983564564-Responsible-Builder-Policy)。|
|YouTube、Google Maps|分别受 [YouTube API 数据更新政策](https://developers.google.com/youtube/terms/developer-policies/)和 [Places 缓存与署名规则](https://developers.google.com/maps/documentation/places/web-service/policies)约束。未接入长期离线归档。|
|Tripadvisor、Etsy、IMDb|缺 [Content API 密钥](https://tripadvisor-content-api.readme.io/reference/authentication)及 [IMDb 数据访问条件](https://developer.imdb.com/)。[Etsy 请求规范](https://developers.etsy.com/documentation/essentials/requests/)涉及共享密钥，不嵌入客户端。|
|米游社、小黑盒、百度知道|米游社网页仅有加载提示，查阅[服务协议](https://www.miyoushe.com/planet/agreement)后暂停自动复测，后续先核实许可。小黑盒帖子只给出空容器，百度知道问答跳转无法确认目标。未核实可用于这些作品的正式开放接口。|

### Trakt 临时查看

默认关闭。[注册应用](https://developer.trakt.tv/docs/create-an-app)后，在未跟踪的 `Config/Local.xcconfig` 设置 `CLIPFLOW_TRAKT_CLIENT_ID` 为该应用公开 Client ID。不要填入 Client Secret 或 OAuth 令牌。仅支持无参数的 HTTPS 电影、剧集总页。打开收录预览或阅读器的原帖信息，点「向 Trakt 查询本片简介」。只请求对应作品的扩展资料，禁止重定向、Cookie、凭据存储和 URL 缓存。核对 slug 或数字编号并只展示标题、年份和简介。可取消或重试，关闭面板释放数据。个人编辑、索引、备份、导出和网盘均不引用该响应。移除配置并重新构建即可关闭。

真机需另验身份匹配、网络失败、取消和关闭面板后的数据隔离。启用时帮助页有官方要求的声明，未来如分发还需在商店说明中包含 “ClipFlow uses Trakt but is not endorsed or certified by Trakt.” 本次未创建应用、使用真实凭据或发布。

## 2026-12-25 · 新地址与回放图片

[本轮记录](MEDIA_CHECKS.jsonl)保留 19 个来源的 23 个页面请求。8 份无正文 HTML 做了拒收对照，另外 15 次未取得有效页面。没有新增直连来源。下列结论仅限本次网络条件和样本。

- YouTube、Facebook、Reddit、Behance、Google Maps 在初始公共地址检查中停止。Quora、Fandom、Yelp 商户路径沿用公开访问限制。Etsy 初检可用，实际取页时停止。微信视频号、微信朋友圈、QQ 空间和 Discord 仍仅由本人主动提供。
- 小黑盒分享与论坛入口分别为维护提示和空壳。公众号、Dribbble 遇到验证。Chiphell 帖子和评测均未取得正文。米游社初始 HTML 只有加载页。QQ 音乐只返回站名，未访问音乐、歌词或曲目。快手短链、知道问答跳转未能确认身份。
- 贴吧、NGA、雪球、IMDb、Trakt、CodePen、TripAdvisor、eBay 请求受限。腾讯新闻和观察者网各两个地址请求失败。CodePen 独立测试[官方 oEmbed 文档](https://blog.codepen.io/docs/api/oembed/)的另一公开示例收到 403，没有执行作品或嵌入代码。Trakt 历史引用使用外部编号，未确认其重定向，常规作品与分集按[官方地址格式](https://developer.trakt.tv/docs/website-media-links)识别。
- 小黑盒、米游社、百度知道、Dribbble 与 Yelp 的图片来自历史页面或新取 DOM 的公开资源地址。另两份历史样本的 Trakt 封面和 CodePen 预览图本轮未保存。eBay 旧页声明 HTTP 图片，未请求。外站图片链接的可访问性与原文直连分别计数。
- 结构化采纳回答、CreativeWork 与 SoftwareSourceCode 归属、其他作品干扰、Trakt 分集及 Yelp 细分商户类型属于构造测试。电影演员、整周营业时间、商品品牌和零件号另经原始历史 HTML 校验。未核实这些字段在新版站点的普遍可用性。

## 2026-12-25 · 27 个主类型复查

[请求和回放记录](PAGE_CHECKS.jsonl)保留 21 份 Swift 联网结果，未新增目标正文直连。失败项仍可保存来源，网站恢复后再试。如本人可打开原文，可主动分享已加载页面或选文。

- YouTube、Facebook、Reddit、Behance、Google Maps、Etsy 的主样本主机未通过本环境的公共地址检查。Quora、Fandom 沿用访问限制。8 项均未发起本轮 Swift 请求，不能据此判断站点永久失效。
- 快手提示作品未找到，小黑盒分享页和米游社仅有应用框架，公众号和 Dribbble 要求验证，Chiphell 仅返回脚本框架，QQ 音乐只返回站名，腾讯新闻另一个移动链接显示页面不存在。8 份响应在断网对照中均未写入正文。
- 贴吧、NGA、雪球、IMDb、TripAdvisor、Trakt、CodePen、Yelp、eBay 请求未获可用页面。百度知道的新问题跳转未能核实。腾讯新闻主站及观察者网两篇文章请求失败。没有使用转载、搜索摘要、广告、新闻稿或旧数据填充新请求。
- 小黑盒桌面浏览器跳转至同一帖子，仍未确认目标正文。米游社公开页面能在桌面浏览器加载，本轮只验证其 DOM 回放。七类重点作品的正文或资料仍依赖历史样本。QQ 音乐未请求媒体与歌词。没有访问微信视频号、朋友圈、QQ 空间和 Discord 的私人内容。

## 从 32852b4 接续的 22 个仅回放来源和 6 类原作品

[逐条证据](DETAIL_CHECKS.jsonl)覆盖 28 个来源。其中 21 个进入联网探针。累计 96 个平台曾有至少一种类型直连归档，20 个仍只有回放。七种补充内容保存并恢复图片 38 张。四个本人提供入口均未请求。

|实测内容|归档与限制|
|---|---|
|[Wikipedia 英文词条](https://en.wikipedia.org/wiki/Eiffel_Tower)|首次直连正文 128,083 字符，核对 36 个图片引用，未下载图片。含图复测 275 秒超时，另一轮复查未通过公共地址检查。新增标题与页面许可字段只在相同 HTML 断网复核。页面许可仅针对词条声明，媒体另核实。|
|[Trakt 单篇更新](https://roadmap.trakt.tv/changelog/rocket-trakt-product-update-november-2026)|核对公开单篇的标题、署名、时区、正文末段及 6/6 张图片。影视资料访问受限，旧论坛跳至帮助首页，更新列表只用于发现文章。未将影片或首页计入成功。|

|原作品|本轮请求|隔离核对|
|---|---|---|
|小黑盒论坛|返回空壳，另一篇分享页维护中|既有实页 DOM 保留标题区话题，排除末尾其他话题。核对正文、作者及 3 条可见评论。|
|百度知道问答|跳转后无法确认作品|留存原页去除展开按钮，单独核对问题、指定回答与答主。|
|Dribbble 设计稿|脚本验证或不可用提示|历史 HTML 按同作品和创作者关联配套视频的上传时间，作品发布时间仍未知。|
|CodePen 作品|限制访问|历史 HTML 仅在作者与 Pen 编号均匹配时采用公开作品地址，保留原网址。未执行代码或请求嵌入接口。|
|Yelp 商户|限制访问|历史 HTML 单列页面评分及评价计数，未取得原评论。|
|eBay 商品|限制访问|历史 HTML 核对商品编号、标题与对应卖家主页，去除跟踪参数。|

- 快手、微信公众号、米游社、Chiphell、QQ 音乐只返回落地提示、验证、加载页、脚本或站名。腾讯新闻服务错误，观察者网网络请求失败。贴吧、NGA、雪球、IMDb、TripAdvisor、Etsy 受限。
- YouTube、Facebook、Reddit、Behance、Google Maps 和 Fandom 因主机检查中止，Quora 沿用检索限制。没有提交账号资料或打开私有内容。

## 从 1038183 接续的 24 个仅回放来源和 5 个原作品

[本轮记录](LINK_CHECKS.jsonl)共 29 项。累计 94 个来源至少有一种内容直连通过，22 个仅回放，4 个仍需本人提供。六种补充类型共实存和恢复 32 张图片，与主样本分开统计。

|直连地址|实际恢复|边界|
|---|---|---|
|[Vimeo 作品](https://vimeo.com/1084537)|官方 oEmbed 作品编号、作者及主页、上传时间原文、说明、缩略图 1/1。|只保留作品链接，未下载视频。上传时间未充当发布时间。分享参数与播放器地址仅做合成测试。|
|[小黑盒公开游戏分享页](https://api.xiaoheihe.cn/game/get_game_detail_share/?steam_appid=1238810)|中英文名、部分简介、封面和 11 张截图，图片 12/12。|仅解析公开 HTML，不执行脚本。标识 game/1238810 与论坛独立。论坛攻略没有正文，论坛仍为旧 DOM 证据。|

五类主作品此次均未取得直连正文。百度知道问答返回信息提示，Dribbble 要求脚本或验证，CodePen 作品、Yelp 商户和 eBay 商品访问受限。百度指定回答使用留存原页，后四类分别使用历史原站 HTML 核对。字段包括问题标题与答主、设计者与分享预览图尺寸、Pen 账号和匹配缩略图、商户地址及公开类别和电话、商品编号及成色与页面标价。没有提取 Pen 源码，旧标价不作为当前报价。每份文件均断网检查网址回放与独立导入。

- 快手、微信公众号、米游社、Chiphell、QQ 音乐只返回打开应用、验证、加载页、脚本或站名。腾讯新闻、观察者网返回服务错误。贴吧、NGA、雪球、IMDb、Trakt、TripAdvisor 与 Etsy 访问受限。
- YouTube、Facebook、Reddit、Behance、Google Maps、Wikipedia 主机在公共地址检查时中止。Quora、Fandom 沿用检索限制。均未发起本轮页面请求。
- 公开引文仅用于发现地址。没有把选文、文本投影、主动输入或社区资料计入原作品直连。微信视频号、朋友圈、QQ 空间、Discord 保持本人主动提供。

## 从 9aa6315 接续的 26 个仅回放来源和 3 个原作品

[复核记录](PUBLIC_CHECKS.jsonl)中 20 个来源进入 Swift 请求，8 个在公共地址检查时中止，1 个沿用检索限制。累计至少一种类型有直连归档证据的来源为 92 个，24 个仅回放。5 个额外类型合计保存并恢复 20 张图片。4 个本人提供入口保持原权限边界。

|直连通过的类型|归档核对|未验证范围|
|---|---|---|
|[Yelp 社区指南](https://blog.yelp.com/community/a-yelp-elites-guide-to-comics-conventions-and-collectibles-in-socal/)|按文章归档，核对作者、时间、末段、封面及 6 张正文图。排除分享按钮、署名图及推荐卡片。|商户页仍为历史文件。|
|[eBay 社区问帖](https://community.ebay.com/forum/selling-57920/topic/combined-shipping-questions-470601/)|公开元数据的两个地址与结构化讨论地址一致。核对发帖人、时间、首帖和 4 条回复，标识采用 topic/ 前缀。|商品页仍为历史文件，评论不推断为完整。|

[百度知道问题](https://zhidao.baidu.com/question/418859665.html)跳转未确认，[指定回答](https://zhidao.baidu.com/question/1551795850018152027/answer/4494525567.html)提示不可用。[Dribbble 设计稿](https://dribbble.com/shots/26549684-Calendar-Mobile-App-UI-Kit)返回验证页或不可用提示。[Pen](https://codepen.io/julesforrest/pen/qLpgNB)访问受限，另用 [CodePen 官方 oEmbed 文档](https://blog.codepen.io/docs/api/oembed/)的公开示例独立检查，返回 HTTP 403，未采用替代地址。三份既有原页分别核对答主主页、设计者与 Pen 账号及缩略图，未新增实页 DOM 或源码。

- 百度贴吧、NGA、雪球、Quora、IMDb 和 TripAdvisor 访问受限。快手短链跳转无法核实，小黑盒、微信公众号、米游社和 QQ 音乐未取得目标内容。Trakt 论坛跳转至帮助首页。仅通过外部页面找到的链接不附带转引文本。
- Chiphell、腾讯新闻和观察者网只检查公开入口，分别返回脚本或服务错误。YouTube、Facebook、Reddit、Vimeo、Behance、Google Maps、Etsy 和 Wikipedia 的地址未通过检查。Fandom 保留检索限制。均不计入新增直连。

## 从 7be41af 接续的 29 个回放来源

[本轮记录](FORMAT_CHECKS.jsonl)单列其他内容类型。原有 29 个主样本没有升级，平台中至少一种内容有直连证据的增至 90 个，26 个仍仅回放。补充样本另有 13 个随 ZIP 恢复的图片附件，不改写原样本的图片数。

|平台|本轮通过的范围|未通过或未测|
|---|---|---|
|百度知道|[知道日报文章](https://zhidao.baidu.com/daily/view?id=4076)核对公开文章编号、可见标题、署名、原始日期、封面与 7 张正文图。原始日期未补造时分秒。|[问答页](https://zhidao.baidu.com/question/2265730766473514828.html?qbl=relate_question_6)跳转未能确认。独立回答的 .html 地址只在确认问题和回答编号后与无后缀形式等价。|
|Dribbble|[Stories 文章](https://dribbble.com/stories/2024/06/10/work-in-progress-part-1)核对作者署名、显示日期、正文、封面与 4 张配图。|[Shot](https://dribbble.com/shots/26489961-TheTrail-Travel-App-Hiking-Web-Dashboard)返回验证或不可用页面。|
|CodePen|[Radio 第 353 期](https://blog.codepen.io/2022/02/02/353-with-louis-hoebregts/)保留简介、作品链接、发布时间，按部分取得处理。没有把嘉宾当作者。|[Pen](https://codepen.io/Mamboleoo/pen/ynzCu)限制访问。未获取源码、运行示例、音频、广告或转录。|
|米游社|两个页面均只取得站点外壳。移动分享片段按相同社区和帖子编号生成公开请求地址，保留原分享 URL。历史 DOM 复核作者资料。|浏览器地址检查未过，无新实页 DOM。|
|快手|[公开报道](https://www.tjfsu.edu.cn/2025/0918/c23a10145/page.htm)仅用于发现作品短链。|跳转后确认作品编号，页面提示作品未找到。未采用报道选文。|
|观察者网|新增每日外贸观察内容编号与同页补采入口。|栏目请求失败，另一篇新闻服务错误。|
|Reddit|历史官方 oEmbed JSON 核对公开署名及其主页。|地址检查中止。返回的社区标记不计作原帖正文。|

其余 7 个在地址检查中止的来源为 YouTube、Facebook、Vimeo、Behance、Google Maps、Wikipedia 和 Fandom。15 个来源沿用此前限制，未重复发起目标请求。Windows 的浏览器探针与 WSL 中应用的 Swift 请求分别报告。微信视频号、朋友圈、QQ 空间和 Discord 未请求任何内容。

## 从 9e16124 接续的 5 个缺口与 28 个回放来源

[逐项记录](CAPTION_CHECKS.jsonl)保存 33 项处理结果。本轮只有 3 个平台的 5 个不同地址进入 Swift 作品请求，百度知道同址修复前后各一次。没有新增直连。7 个来源未通过地址检查，19 个保留既有证据，4 个只接收本人提供的材料。

|来源|本轮范围|
|---|---|
|快手|[第三方库保留的原站移动 HTML](https://github.com/CNYYNB/shiying/blob/fcb35489d099f3a3f1d18bb09e51abef2a7ba4b5/手机版/app/src/test/resources/fixtures/ks_video.html) 164139 字节。标题取自说明，时间取自作品毫秒时间戳。只核对封面引用与来源链接。两个移动样本提示作品未找到，同编号桌面链接未取得原页。外部样本不随仓库分发。|
|同一快手旧页的派生输入|Edge 断网，禁止站点脚本。可见说明、署名与作品号一致才输出编号。原状态保留空格，56 字。可见节点拼接后为 52 字，无时间和封面。篡改说明后不传编号。未测真实 Safari。导入原件时文件本身可能含页面参数，分享归档前应核对原件。|
|百度知道、观察者网、Reddit|原样本断网补资料。指定回答的规范地址与无后缀地址同一身份，无法确认线上跳转。新闻时间要求声明、可见时间与日期路径吻合。Reddit 只用匹配可见首帖的时间，隐藏署名留空。原有图片保存数据保留，不算本轮下载。|
|米游社、腾讯新闻、观察者网|另测星穹铁道帖只有外壳。后两站只探查首页，分别返回 HTTP 501、567，未作为作品请求。|
|微信视频号、朋友圈、QQ 空间、Discord|主动材料的 TXT、MD 按 UTF-8 读取，和输入文字合计 2 MiB 以内。超量、空白或不可解码的文件保留原件并提示。合成样本通过不等于已收到获授权的真实材料。|

## 从 bb6cbda 接续的 6 个缺口与 29 个回放来源

[35 项记录](EMBED_CHECKS.jsonl)中 8 个平台进入 Swift 联网探针。下面的结果按实测输入限定。没有新增历史 HTML、DOM、网页文本回放或本人输入成功样本。

|来源|结果与限制|
|---|---|
|AllTrails|根据[官方分享说明](https://support.alltrails.com/hc/en-gb/articles/360019246111-How-to-share-a-trail)和[公开行程中的嵌入链接](https://github.com/drewbranson/drewbranson.github.io/blob/852e561ad34ecee9025532c168d2747aa3678872/Adventures/index.html)，实测 [Dunn Peak](https://www.alltrails.com/widget/trail/canada/british-columbia/dunn-peak) 和 [Skyline Trail](https://www.alltrails.com/widget/trail/canada/alberta/skyline-trail-jasper)。两条路线分别保存 500、439 字符。核对公开可见性、地图对应的路线编号、路径、标题、概览、区域、路线类型与修改时间。未提取轨迹、照片或评论。未用创建时间推算发布时间。随后复测被公共地址检查中止。未把受限详情页转换成其他地址重试。|
|腾讯视频|[公开移动链接示例](https://github.com/lz233/TarnhelmDocument/blob/cdf1fee3e6d47db4c8ec0aa64726ef51b8247422/docs/rules.md)中的[企业微信作品](https://m.v.qq.com/x/m/play?vid=p3353dbvy6v)实测标题、上传者、上传日期、封面和原链接。资料卡 29 字符，封面 1/1，未下载音视频。简介字段为 undefined，已拒收。桌面纪录片页仅加载外壳，另一移动链接的“页面错误”不得生成视频附件。上一份讲座 DOM 与其上传时间、时长继续独立保存。|
|快手|[短链一](https://v.kuaishou.com/KyxWr5WH)和[短链二](https://v.kuaishou.com/JuuRuozy)均取得稳定作品编号。第二条只为实测主机新增 /fw/photo 路径，不接受任意同后缀站点。两页均明确提示作品未找到，未采集说明或视频。|
|腾讯新闻、观察者网|[旧体育报道](https://new.qq.com/omn/20210625/20210625A02WJ800.html)按完整稿件编号通过跳转检查，随后服务错误。观察者网旧版移动报道亦遇服务错误。保留原页回放。|
|微信公众号、百度知道、QQ 音乐|微信文章返回验证或不可用页，问答未核实跳转，专辑分享页仅返回 8 字节。两个专辑移动地址的 ID 规则可离线验证，未取歌词和音频。|

首轮地址检查中止 8 个平台，另 15 个平台沿用此前限制或缺少可核实新样本，详情见矩阵末列。视频号、朋友圈、QQ 空间和 Discord 仍无本人授权输入。临时网页、重定向参数及用户数据均未提交。

## 从 7ce5d76 接续的 6 个缺口与 30 个回放来源

[36 个来源的核对结果](MOBILE_CHECKS.jsonl)保留 1 个直连成功样本和 11 份不成功报告，合计涉及 9 个平台。Google Maps 的公共场馆示例进入探针后未通过地址检查，另 6 个平台在请求前停止。17 个平台沿用过去的访问限制或页面问题。微信视频号、朋友圈、QQ 空间与 Discord 缺少本人提供的真实材料，未探测私有页面。

|来源|结果与边界|
|---|---|
|[网易新闻移动文章](https://m.163.com/dy/article/DJQAO7CH0518EC74.html)|原流程仅取得 84 字符摘要。现读取目标文章节点，排除控件，核对作者、账号、时间、文章编号和末段。3 张图片有本地文件且 ZIP 恢复一致。断网回放同次页面仅有 3 个远程引用。未将再次回放计作另一个来源。|
|[快手短链](https://v.kuaishou.com/JeontTKZ) 和[短视频](https://www.kuaishou.com/short-video/3xhnw2cpzjyq8hu)|前者跳转得到作品标识但提示作品未找到，后者只返回错误响应。另用[公开转引的一条分享文本](https://github.com/Project-Gutenberg/Pincong-data/blob/caf3b9630c3f6bb2f15c47fe1d3e44a724d3d959/site/content/post/d4aa2b802038863adec0f30cab3e36ed.md)验证附文、链接和标题离线保存。只保留原行可见文字与显示的短链，未打开中转链接、未取得视频或原帖正文。此项仅验证主动输入处理。|
|[AllTrails Explore 路线](https://www.alltrails.com/explore/trail/us/colorado/burning-bear-trail)|访问受限。另将[历史首页](https://github.com/seclab-ucr/A4/blob/9ff5af52bc134e6e78c0108d5bac3522b3816028/rendering_stream/html/alltrails.com.html)置于该路线地址下做失败对照，拒绝原会误收的 146 字符站点简介。没有把历史首页当作路线响应。|
|[公开 KML 样本](https://github.com/KirilKaloyanov/vila-ortsevo/blob/1158540cb61ca6693f588489d3a56966b978fb20/src/assets/kml/Ortsevo_-_Avramovo.kml)|另一条路线。导入 16,072 字节文件，提取名称和 410 个点，保留原件，无网页身份。按文件里的生成标记分类，未验证网站归属。格式参考 [AllTrails 导出说明](https://support.alltrails.com/hc/en-us/articles/37230403315476-Downloading-and-exporting-files-from-AllTrails) 和 [KML 文档](https://developers.google.com/kml/documentation/kmlreference)。只支持单个路线地标下的折线或多段折线，不加载外部图标或链接。原件含位置。|
|腾讯新闻、观察者网|移动新闻、桌面新闻与用户专栏请求返回服务错误。离线补验腾讯新闻跨域同篇声明，观察者网专栏的编号规则在请求后新增，留待真实页面复核。|
|小黑盒、腾讯视频、米游社|新增作品均未取得目标正文，保留原 DOM。地图仅用[官方公开场馆示例](https://developers.google.com/maps/documentation/urls/get-started)，未发送用户坐标。|

## 从 bdb2cef 接续的 8 个缺口与 28 个回放来源

[36 项记录](WORK_CHECKS.jsonl)包含 19 个来源的 21 份 Swift 联网模式失败报告，含被地址检查中止的请求。没有新增直连通过。Chiphell、雪球改用已核对的历史原站 HTML，两者均完成不预填 URL 的文件导入、断网搜索、ZIP 恢复及原件字节比对。未在仓库分发页面或外部项目代码。

|来源|本轮取得|未通过的部分|
|---|---|---|
|Chiphell|[中秋帖原页](https://www.chiphell.com/thread-2904948-1-1.html)的[历史 HTML](https://github.com/zzNaLogiczz/oh-my-chh/blob/9b5877fbc352b300edd22d1817295eb570928bef/test/fixtures/excel/thread-2904948.html)核对首楼、署名、时间、1,867 字符和 8 个图片地址。另一份[论坛公告](https://github.com/zzNaLogiczz/oh-my-chh/blob/9b5877fbc352b300edd22d1817295eb570928bef/test/fixtures/excel/thread-detail.html)也通过导入和恢复，不重复计数|[另一个移动帖](https://www.chiphell.com/forum.php?mod=viewthread&tid=2454839&extra=page%3D1&mobile=2)只有 985 字节脚本页。未执行脚本，未下载上述图片|
|雪球|[3D 打印单帖](https://xueqiu.com/9987866486/25985813)的[历史 HTML](https://github.com/fzhougithub/wholelifestocks/blob/4e63bd1d4c27a3358937b65d2804ddd72936426a/www/html/news/VJET/VJET_20140530162637.html)。核对 838 字符可见正文、作者、发布及修改时间。没有将脚本数据当正文|[另一单帖](https://xueqiu.com/4773631814/387658303)仍受限。之前的文本投影和 PDF 单列|
|快手|[公开教程分享记录](https://github.com/TianZaiShuiZhong/PLCT/blob/bf375667ad3bdb245af0e6fd00a80f8b724e778e/report/202512/202512.md)中的[短链一](https://v.kuaishou.com/n77d8GTa)及[短链二](https://v.kuaishou.com/KLnsnWMZ)已分别确认跳转到 photo、long-video 作品路径，失败条目保留作品 ID|两页均为“作品未找到”。[另一个作品地址](https://www.kuaishou.com/short-video/3x63w32fdijfvr9)未返回合格页面。未读取音视频，不用公告替代|
|AllTrails|用公开的 [Explore 链接](https://github.com/melitele/byways/blob/97b5cec842edbd79ff1effc97fa54f6b2f409853/contents/byway/2110.md)与[嵌入路径](https://github.com/drewbranson/drewbranson.github.io/blob/852e561ad34ecee9025532c168d2747aa3678872/Adventures/index.html)核对网址形式，模拟测试同站路线匹配及拒绝跨站和其他路线|[夏威夷路线](https://www.alltrails.com/trail/hawaii/oahu/koko-head-crater-trail)拒绝访问。之前的路线文件仍只计主动导入|

回放组中，贴吧、网易新闻、IMDb、Trakt、TripAdvisor、eBay 和 Fandom 访问受限。腾讯视频、米游社移动页、百度知道、QQ 音乐及 Dribbble 未取得作品正文。腾讯新闻和观察者网返回服务错误。YouTube、Facebook、Reddit、Vimeo、Behance 和 Wikipedia 未通过地址检查。小黑盒、微信公众号、NGA、Quora、CodePen、Yelp 和 Etsy 沿用原有访问记录。Google Maps 坐标仍不外发。视频号、朋友圈、QQ 空间、Discord 仅接收主动提供的内容，本轮未提供真实材料。

## 从 77da2c0 接续的 8 个缺口与 29 个回放来源

[37 项记录](PATH_CHECKS.jsonl)中只有喜马拉雅更换主证据。以下结果按获取途径分列，未把多份输入累加为多个应用。

|来源|本轮结果|边界|
|---|---|---|
|[喜马拉雅专辑](https://www.ximalaya.com/album/53996048)及[频道 RSS](https://www.ximalaya.com/album/53996048.xml)|Swift 直连，核对频道自链接、专辑原址、标题、作者、36 字符简介和封面 1/1。重开和 ZIP 恢复通过|公开频道信息。没有专辑发布日期，不使用最新单集的日期、联系方式或音频。前次单集仍仅 DOM。参见[平台播客同步说明](https://www.ximalaya.com/helper/questionPage?questionId=108)|
|[快手短视频](https://www.kuaishou.com/short-video/3xxs6sh37x2isqa)|Swift 仅收到通用外壳。无登录浏览器预处理后仍为错误对象。两种输入均验证拒收正文|多个短视频卡片的定位、署名、时间和封面仅用构造页面核对|
|[Chiphell 摄影帖](https://www.chiphell.com/thread-2598819-1-1.html)|仅返回 988 字节脚本页，不执行。未取到首楼|楼层标记、帖子编号、作者和时间仅模拟核对|
|[雪球读书笔记](https://xueqiu.com/2109827009/272574185)|Swift 访问被拒。另用公开页面的可见文本投影，核对作者、时间和讨论区前的 4,266 字符|文本回放，不含网页 DOM、评论或图片，不计自动解析通过。未从其他平台补录|
|[AllTrails 路线](https://www.alltrails.com/trail/us/utah/zion-narrows-trail-to-imlay-temple-and-big-spring)|Zion 网页拒绝访问。另用[夏威夷 Koko Crater Trail 公开 GPX](https://github.com/djfan/hawaii2019/blob/b1a92372cbfec3c898c1bab23906a524b8b04345/Trail/Koko%20Crater%20Trail.gpx)核对独立导入、70 个路线点、搜索及 6,980 字节原件恢复|两个不同地点。GPX 仅计主动文件输入，来源来自文件标记，不虚构路线网址。坐标留在原件，估算距离不用于导航。参见[官方导出说明](https://support.alltrails.com/hc/en-gb/articles/37230403315476-Downloading-and-exporting-files-from-AllTrails)|
|[米游社](https://www.miyoushe.com/ys/article/4957262)|直连为站点外壳。桌面浏览器公开加载后运行分享预处理，断网重放 249 字符 Markdown、作者、日期及 2 条图片引用|仅 DOM 回放，未下载图片。主样本不变|

本批 14 个 Swift 未命中记录包括上表五个网页及小黑盒、腾讯视频、NGA、网易新闻、腾讯新闻、Quora、Dribbble、Etsy、Fandom。另核对 [CodePen 官方 oEmbed](https://blog.codepen.io/docs/api/oembed/) 的单个 JSON 入口，HTTP 403 后停止，不执行嵌入内容。YouTube、Facebook、Reddit、Vimeo、Behance 和 Wikipedia 未通过地址检查。其余沿用旧限制，Google Maps 不外发坐标。微信视频号、朋友圈、QQ 空间、Discord 仍缺本人主动提供的真实材料。

以下为历史记录。最新状态见[矩阵](COVERAGE_MATRIX.csv)。

## 从 48999c6 接续的 9 个缺口与 29 个回放来源

[38 项记录](ACCESS_CHECKS.jsonl)保留本轮样本、来源、失败响应的判定和上轮主证据。以下条目在 Linux 核心库核对，实机分享仍待验证。

|来源|本次取得的内容|计数边界|
|---|---|---|
|[TikTok](https://www.tiktok.com/@scout2015/video/6718335390845095173)|Swift 直连取得 81 字符作品说明、作者、账号、发布时间、作品链接，封面 1/1 恢复|原页回放升级为直连，不重复计数。未下载视频或音频|
|[Behance 历史文件](https://github.com/reapexca/indesign-templates-2/blob/71e66a3e14654c3e1d87e1fa50e780b6f333281d/Marzia%20Lookbook/Marzia%20Lookbook%20on%20Behance.htm)|Marzia Lookbook，署名 Rifqi Ali Ridho，页面日期 2016-02-02。介绍和图片标记共 1,130 字符。无预填网址导入、搜索、ZIP 恢复并核对 315,882 字节原件|仅历史原页。8 个项目图引用和 1 个封面引用，图片未落盘。此前文本回放仍单列。另测的当前作品未通过公共地址检查|
|[快手官网公告](https://ir.kuaishou.com/news-releases/news-release-details/kuaishou-becomes-rights-holding-broadcaster-paris-2024-summer/)|Swift 直连取得 5,630 字符公告、署名和日期，排除分发站点图标。另测[转载摘要](https://ir.kuaishou.com/zh-hans/news-releases/news-release-details-57)，仅保留 221 字符摘录|独立文章与第三方摘录均不计为短视频成功。另测作品未取得支持格式的页面|

- **受限 1 项**。Chiphell 评测仅取得 987 字节脚本页。未执行脚本。回放可辨认分页面身份，保留链接，不收录正文。
- **部分可用 3 项**。快手短视频缺可核对的作品说明，雪球专刊和 AllTrails 博客拒绝访问。雪球多帖定位仅做模拟。AllTrails 域名含检索词，失败报告中的标题命中不能证明取得正文。
- **仅本人提供 4 项**。微信视频号、朋友圈、QQ 空间、Discord 均缺实际材料。Discord 模拟输入验证单条消息定位、忽略邻帖、拒绝重复和隐藏消息、不请求图片。导入时仍保留用户提供的原始文件。
- **回放组**。另测的贴吧、Etsy 受限，百度知道未确认重定向，观察者网请求失败，Trakt 跳转通用支持页。YouTube、Facebook、Reddit、Vimeo、Wikipedia、Fandom 因公共地址检查停止。Google Maps 位置未外发，另 16 项没有新的可用条件，未重试相同限制。

以下各节保留当时的记录，当前状态以[矩阵](COVERAGE_MATRIX.csv)的主证据和本轮列为准。

## 从 b94f1b9 接续的 12 个缺口与 27 个回放来源

[39 项记录](CYCLE_CHECKS.jsonl)和[矩阵](COVERAGE_MATRIX.csv)保留本轮与前轮证据。此前仅靠回放的微博新增公开文章直连。3 个此前未达标的来源通过历史 HTML 验证。累计回放主证据因此增加 2 个。以下 4 份样本均核对预览、正文搜索、重开、Markdown ZIP 与独立恢复。

|来源和证据|实测内容|未证实的能力|
|---|---|---|
|微博 · [公开科普文章](https://weibo.com/ttarticle/p/show?id=2309405172454867206381) Swift 直连|头条文章 ID、发布账号、原页日期，11/11 张图保存并逐件核对恢复。相对路径改写后正文 4,819 字符。断网仅保留原引用时为 5,349 字符|当前样本为头条文章。普通帖子仍按此前历史页面记录。受关注限制的对照页未取得正文或图片|
|QQ 音乐 · [历史专辑页](https://github.com/Howardnm/pythonProject_old/blob/e4d18320445c91dfe74d6bfe7b798e04a9e388c5/%E7%88%AC%E8%99%AB/111.html)|专辑名、艺人、发行日期和可见简介 1,514 字符。核对专辑编号与页内标题，排除通用首页地址和推荐列表|新专辑直连仅站名。未下载音频、歌词或图片。仅验证原站资料页|
|TripAdvisor · [历史景点页](https://github.com/TravelGene/Architecture/blob/f5b4e99f80208dbc1d438ddc22f8791f270ed7e8/travelgene/crawler/html/Attraction_Review-g53449-d3206808-Reviews-Hunt_Institute_for_Botanical_Documentation-Pittsburgh_Pennsylvania.html)|用景点编号核对英文原址、名称和 82 字符地址，保留 1 条封面引用。仅离线读原页声明的 HTTP 链接|新景点直连受限，未核对当前地址有效性、营业状态或评论|
|CodePen · [历史详情页](https://github.com/GDG-on-Campus-TIU/gdg-leaderboard/blob/9693623da624d03e3d72c6db81bc63458b445dff/test/test.html)|从原页分享卡取得 154 字符作品说明、账号标识和 1 条缩略图引用。排除省略号占位、编辑器和示例内容|详情页与 Spark 请求均被拒。无代码执行、作品运行或缩略图实存验证|

三份历史原页均额外验证未预填来源的文件导入和原件恢复，未在仓库再分发原文。文件中的程序只作静态标记处理。失败对照包括一份与目标帖子无关的[雪球行情页](https://github.com/641738032/a-stock-news-crawler/blob/c11c7ad063ceeca9d83d26b88195483d992816f4/html_%E9%9B%AA%E7%90%83.html)，不会记入目标正文。

- **受限 1 项**。Chiphell 另一个帖子仍仅返回脚本页。
- **部分可用 4 项**。快手只得到非 HTML 响应，雪球和 AllTrails 拒绝访问，Behance 未通过地址检查。先前公告 PDF、文本投影和选文仍独立保留。
- **仅本人提供 4 项**。微信视频号、微信朋友圈、QQ 空间和 Discord 未收到真实本人输入，未访问私人页面。
- **其余回放来源**。腾讯视频、米游社、喜马拉雅仅有页面外壳。部分新闻链接返回服务错误，部分主机未通过公开地址检查。另有 3 项未重试此前限制，Google Maps 未外发坐标。没有新增浏览器 DOM、可见文本或用户输入通过记录。

## 从 933cd38 接续的 14 个缺口与 34 个回放来源

[48 项记录](DIRECT_CHECKS.jsonl)和[矩阵](COVERAGE_MATRIX.csv)分别列出当前证据、前次结果与未命中样本。9 项新增直连中，8 项已有回放记录，LOFTER 从受限转为公开专题通过。贴吧从部分可用转为历史原页通过。本轮未增加浏览器 DOM 或真机证据。小黑盒旧样本实际来自已渲染页面，更正为 DOM 回放。

|本轮路径|样本和结果|边界|
|---|---|---|
|Swift 直连 · LOFTER|[公开专题](https://www.lofter.com/selection?id=1550101&type=2&urschecked=true)的导语、分节、创作者与作品链接。实存配图 24/24，ZIP 恢复逐件核对|仅专题可见部分。无可靠编辑署名，未将首位作者填作专题作者。个人作品另测转登录。带图探针耗时约 9 分钟，未测 iOS 耗时|
|Swift 直连 · 好游快爆、Threads、Snapchat、Pixiv|问答页题名、署名、时间与首帖图片 1/1。Threads 作者与账号、171 字符说明。Spotlight 说明、作者、时间和 1/2 配图。Pixiv 作品署名和 1 张预览|问答未取得独立文字回答。Threads 这次配图 0/1，旧报告另存。未下载视频，预览图未当作原图|
|Swift 直连 · Medium、Spotify、Apple Podcasts、Strava|Medium 作者订阅中精确匹配单篇，17,042 字符、作者和时间。Spotify 单集说明 891 字符和日期，Apple Podcasts 频道简介与创作者，两个播客各实存封面 1/1。Strava 公开路段名、活动类型、起点与图片 1/1|Medium 这次正常通过公开地址检查，图片 0/9，未确认全文。未请求音频或用户轨迹|
|历史原站 HTML · 百度贴吧|[测试库固定版本](https://github.com/wiky2/mytestproject/blob/e7b79df6304476d76e87f9e8a262f304b30ca312/testforothers/tieba3.html)对应[帖子 3899060428](https://tieba.baidu.com/p/3899060428)。首楼 1,187 字符、署名、原始时间和 6 条图片引用。独立文件导入还原原件|未取得新帖直连。另一个仅话题的旧文件仍保留原结论。测试库未标明许可证，库内只记录出处与摘要校验值，未再分发原页|
|可见文本回放 · Behance|[设计项目](https://www.behance.net/gallery/227761577/studio104-Brand-Identity-Creative-Direction)第二份公开文本，核对标题、作者、日期和 295 字符说明|由外部工具读取可见文字。无实页 DOM、自动获取或图片通过记录|
|仍受限 · 3 项|Chiphell 新帖仅脚本页，QQ 音乐专辑仅站名，TripAdvisor 景点没有可用响应|未运行页面脚本，未取歌词或音频。可在有权限时分享可见内容或保存的原页|
|仍部分可用 · 5 项|快手、雪球、Behance、CodePen、AllTrails 均未直接取得核对目标|快手附文、雪球公告 PDF、Behance 文本与其余选文另计。模拟验证元数据不升级来源|
|仅本人提供 · 4 项|微信视频号、微信朋友圈、QQ 空间、Discord|无真实本人分享样本。未访问私人页面或账号|

本轮还核对了 [SoftwareSourceCode](https://schema.org/SoftwareSourceCode)、[TouristTrip](https://schema.org/TouristTrip)、[VideoObject](https://schema.org/VideoObject) 和 [MusicAlbum](https://schema.org/MusicAlbum) 的字段。模拟输入只检验代码在存在相应标记时如何处理，不推断平台必定提供这些标记。对于受限或未取得的公开页面，保留原始网址与已提供的内容，不将推荐项、用户点评或错误页替代作品。

以下为各轮当时的结果。现状以本节和矩阵中的主证据为准。

## 从 54b8140 接续的 28 项

[逐项记录](ROTATION_CHECKS.jsonl)与[矩阵](COVERAGE_MATRIX.csv)标明来源、结果和复核日期。受限组有 4 项取得历史页面，原 16 项部分可用中有 1 项直连和 9 项历史页面通过。这里没有新增真实浏览器 DOM 或真机证据。历史网页只证明特定布局可离线提取。直接请求的状态码来自另行核对公开入口的普通 HTTP 请求，不据此推断所有用户的访问结果。

|路径|实际验证|限制与下一步|
|---|---|---|
|Swift 直连|[Product Hunt Atom](https://www.producthunt.com/feed) 中的 [Fastdive](https://www.producthunt.com/products/fastdive) 发布说明、发布者和发布时间，正文 55 字符，另核对两种路径恢复结果一致|仅公开列表里的精确产品链接。发布者不是开发团队的身份证明。列表轮换后不保证还在。无评论、配图或完整产品详情验证|
|历史 HTML，原受限组|NGA 首楼，Quora 同题署名回答节选，IMDb 剧情与上映日，Fandom 词条|NGA 需要同时提供来源网址。Quora 没有独立回答 ID。电影和百科页不推断影评作者为原作者。未取得当前页面的直接抓取证据|
|历史 HTML，原部分可用组|微博桌面主帖、公众号文章、Reddit 自述、Medium 文章、Dribbble 设计说明、Trakt 剧情、Yelp 店名和地址、eBay 与 Etsy 商品资料|微博图像为缩略图引用。公众号未核发布时间，Reddit 无作者和时间。Trakt 只还原页面中的评论，未核对分页。Yelp 未核实营业状态，商品资料不代表现价或库存|
|订阅回放|[Medium 作者 RSS](https://medium.com/feed/@pippinlee) 中与历史文章相同的作品，保留署名、发布时间和 9 条图片引用，正文 17,042 字符|独立取回 XML 后在断网环境解析。应用的公开地址检查拒绝本机解析结果，未放宽规则。主证据仍为独立的历史 HTML，未计直连或第二个平台|
|仍部分可用 · 6 项|快手、百度贴吧、雪球、Behance、CodePen、AllTrails|快手仍缺可见作品。贴吧样本的题名与话题可辨，但首楼只有表情与话题。雪球仅有公告 PDF 原件。Behance 公开入口与 CodePen 新格式示例均为 403，AllTrails 仅核对分享方法。保留原有文本和主动输入证据|
|仍受限 · 4 项|LOFTER、Chiphell、QQ 音乐、TripAdvisor|LOFTER 公开入口跳登录，Chiphell 返回 567，QQ 音乐缺可核对的专辑介绍，不取音频或歌词。TripAdvisor 另一个景点页为 403。无会话获取或验证页重试|
|需本人提供 · 4 项|微信视频号、微信朋友圈、QQ 空间、Discord|只有既有模拟输入，没有用户实际样本。未访问私人内容|

订阅按 [Product Hunt 官方说明](https://help.producthunt.com/en/articles/484970-does-product-hunt-have-an-rss-feed)与 [Medium 官方说明](https://help.medium.com/hc/en-us/articles/214874118-Using-RSS-feeds-of-profiles-publications-and-topics)核对。仅普通 HTTPS 作品地址，拒绝端口、查询、片段、订阅跳转、重复目标、非 XML 和超限响应。Medium 核对作者频道、GUID 和条目链接中的文章 ID。Product Hunt 要求完整产品链接，仅读取介绍段。未命中时交回原网页流程。所有订阅内容均按部分取得显示。

另核对 [CodePen 公开链接](https://blog.codepen.io/docs/pens/sharing/)、[AllTrails 分享方法](https://support.alltrails.com/hc/en-us/articles/360019246111-How-to-share-a-trail)与 [Behance 嵌入条件](https://help.behance.net/hc/en-us/articles/19288565618971-Guide-Sharing-and-Embedding-Behance-Content)。仅对 CodePen 增加公开 editor 路径和 UUID 解析。未加载或执行编辑器代码、嵌入脚本或他人的私人作品。

以下各节为历史结果，当前状态以本页开头和矩阵的主证据为准。

## 从 6c374f7 接续的未通过来源

[逐项记录](ROUND_CHECKS.jsonl)与[矩阵](COVERAGE_MATRIX.csv)的前轮列记录此次轮换。此前 13 个缺实样来源中，Etsy 新增原站公开文本投影验证，转为部分可用。原 17 个部分可用来源中两项通过独立浏览器页面样本。其余不重复计数。

|本轮证据|实际取得|限制|
|---|---|---|
|浏览器 DOM 回放 · 2 项|[腾讯视频讲座](https://v.qq.com/x/page/f30703ikxiy.html)的可见标题、上传日期、选中行时长、作品页和实际封面。Google Maps [官方示例地点](https://www.google.com/maps/search/?api=1&query=47.5951518%2C-122.3316393&query_place_id=ChIJKxjxuaNqkFQR3CK6O1HNNqY)的名称、场馆简介和地址|桌面 Chrome 未登录，禁用媒体，使用分享脚本采集同址可见页面。腾讯播放器报错，未取得简介或影片。上传日期非发布时间，不把网页工程团队当发布者。地图未取附近商家、评价、带签名的视口图片。直连初始 HTML 无对应正文|
|原站文本投影 · 8 项|[Etsy](https://www.etsy.com/listing/4490919087/handmade-ceramic-wheel-thrown-mug-blue) 材质和商品说明、eBay 属性、Product Hunt 产品说明、Reddit 首帖、Medium 公开引言、Behance 项目字段、Dribbble 设计说明、Trakt 论坛首段。样本和核对词见[复查清单](ROUND_INPUTS.tsv)|外部读取工具返回的原站页面可见文字，经机械去除行号、链接标记及排版后整份送入核心库。没有手选正文、伪造选择器、读取付费内容或拼接搜索摘要。不计入直连、DOM 或主样本通过。Trakt 论坛旧链接当前跳转，未证实电影页|
|公开 PDF 直取 · 1 项|[雪球公开文档](https://stockn.xueqiu.com/SZ300496/20220823277750.pdf)原件、Markdown 相对路径与恢复字节|不超过 5 MiB 的指定公开文档路径，要求 HTTPS、完整 PDF 响应、同一地址且不带查询或片段。Linux 不运行 PDFKit，未核实 iOS 文字读取或 Quick Look 预览，用户帖仍为 403|
|保留其他部分能力 · 7 项|快手、微博、百度贴吧、微信公众号、CodePen、Yelp、AllTrails|页面壳、跳转、403、验证页或既有访问限制。只保留已有的主动输入证据，不执行作品脚本|
|受限阻塞 · 8 项|NGA、LOFTER、Chiphell、QQ 音乐、Quora、IMDb、TripAdvisor、Fandom|无可核实公开主题、地址变化、挑战或检索受限。规则与合成验证不代表原站通过。QQ 音乐不取音乐或歌词|
|需本人提供 · 4 项|微信视频号、微信朋友圈、QQ 空间、Discord|仅模拟本人指定来源的文字和附件归档，未访问频道、邀请或个人账号|

以下各节按历史批次保留当时的样本和结论。

## 从 af807d2 的 39 个缺口继续

[矩阵](COVERAGE_MATRIX.csv)的缺口复查列记录这 39 项的复查，保留原批次编号。旧作品和失败证据见该提交的 samples 和 checks，更新样本通过不意味着原来失败的地址已恢复。

|新增通过|核对到的内容|范围限制|
|---|---|---|
|哔哩哔哩|公开 BV 页标题、发布者、发布时间、作品页和两项图片附件|本例简介是原作者给出的链接，排除推荐和播放统计。原验证码作品未通过|
|今日头条、开源中国|官方创作者指南及开源运营指南，后者含多节和 23 个图像引用|未证实普通新闻或个人博客。头条更新只记修改时间|
|芒果 TV|节目介绍、缩略图引用和视频作品页|没有保存缩略图文件，站点图标不算封面|
|X|公开帖子文字、作者、日期，标题从文字开头取得|未取图片文件或评论|
|Imgur|公开社区相册 49 个有序静图引用及图注、作者和时间|本例未尝试下载原图，不解析音轨或动画|
|Stack Overflow|问题正文、代码、署名、时间和许可链接|未取回答|
|米游社、喜马拉雅|Chrome 中公开可见页面经分享脚本预处理，再用 Swift 保存和恢复。前者有两项实图，后者有声音简介和时间|两站初始 HTML 均不足，未验证 iOS Safari。喜马拉雅三张图未实存，未下载音频|

## 从 eed9590 接续的 30 项复查

[复查记录](SHARE_CHECKS.jsonl)与[矩阵](COVERAGE_MATRIX.csv)末列分开记录不同入口。表格前半保留原主样本的链接、字段和失败结果。选文为本轮测试者从确实可阅读的公开页面、截图或 PDF 中主动选取的短段落。没有使用用户私人账户。并未从这些站点普遍自动取得原帖，也未实测手机发送方的系统分享界面。

|状态|来源与证据|未取得的内容|
|---|---|---|
|部分可用 · 有原帖链接的转载或介绍|快手、微博、百度贴吧、微信公众号、腾讯视频、Yelp、AllTrails。分别保留原链接及实际摘录出处。微博另有原始截图|未用选文代替原帖直取。截图中的图集没有拆分为原图|
|部分可用 · 公开页选文|Reddit、Medium、Behance、Dribbble、Trakt、Product Hunt、CodePen、eBay。Trakt 使用其论坛，CodePen 代码只作文字|未核实 Reddit 全帖、Trakt 影视详情、平台级附件或评论|
|部分可用 · 文件及位置|雪球公开 PDF 的第 5 页术语与原件。Google Maps 官方坐标与地点 ID 样本|未证明雪球普通帖子可提取，地图没有查询地点名称或详情|
|受限阻塞 · 9 项|NGA、LOFTER、Chiphell、QQ 音乐、Quora、IMDb、TripAdvisor、Etsy、Fandom|未取得可复核的新单篇。公开检索受限、动态验证、商品下架或只有题名及泛介绍均不计通过|
|需本人提供 · 4 项|微信视频号、微信朋友圈、QQ 空间、Discord|只做了主动输入模拟。可在文字开头加“【微信朋友圈】”“【微信视频号】”“【QQ空间】”“【Discord】”，其中的链接不会拆成新网络任务|

### 重点样本

- [四川外国语大学的快手作品介绍](https://news.sisu.edu.cn/cwxw/4e93d3f556fa42748c64229410fea2e3.htm)明确列出了作品链接。另外，[快手帮助页](https://www.kuaishou.com/help/feedback/2718?categoryId=hot)经 Swift 直接联网与 HTML 回放均取得 232 字符的文章。帮助中心与短视频分开，不提高主样本通过数。
- 微博直连跳访客系统，使用[常州大学展示的截图](https://cdzs.cczu.edu.cn/2026/1218/c19488a428566/page.htm)及对应原帖网址，选文手工摘录，未声称 Vision 识别成功。
- 贴吧公开帖返回 403。采用[明确标注原帖的 RIME 转载](https://www.cnblogs.com/meetrice/p/5556238.html)。公众号遇验证码，采用[厦门大学标注原文链接的转载](https://gifts.xmu.edu.cn/info/1039/128361.htm)。
- [Reddit 帖子](https://www.reddit.com/r/swift/comments/roxllw/just_published_my_first_swiftui_library/)的公开页面可读到作者文字，选段在无网络环境投入收件箱。普通 HTML 请求仍未取得正文，另一条官方 oEmbed 只有标题、作者与社区。
- [地图 URL 官方示例](https://developers.google.com/maps/documentation/urls/get-started)仅在明确的 search 参数里同时具有有效坐标、唯一地点 ID 和 api=1 时生成本地坐标卡。视口中心或搜索词不会被当作已核实地点。

遇限时保留网址与分享附文，支持重试或从 Safari 分享确有权查看的文字与已加载页面，或自行提供文件、截图。短链仅能在真实落地后确认最终作品。t.cn、url.cn 等通用跳转域不会被提前当作某个作品来源。Mastodon 为列明实例，WordPress、Substack 等未登记的自定义域名继续走网页兜底。Google Maps 仅部分域名与路径，地图空壳不当作地点说明。链接样本与识别测试不保证每个子域、历史地址或短链仍然可用。

## 数据范围与网络

非免费作品只保留明确放在页面头部的公开视频卡片，不读取受限正文、播放地址或评论。按[公开卡片协议](https://ogp.me/)和[节目元数据定义](https://schema.org/PodcastEpisode)处理可见说明。公开作品可尝试 [TikTok oEmbed](https://developers.tiktok.com/doc/embed-videos/) 和 [Vimeo oEmbed](https://developer.vimeo.com/api/oembed/videos)。仅对无查询、无片段的标准视频地址启用，不执行嵌入脚本。TikTok 本例 oEmbed 无可用说明，验证用的是 HTML 里的同 ID 公开数据。[Telegram](https://core.telegram.org/widgets/post) 仅对公开频道作品链接启用请求。Snapchat 只自动请求公开 Spotlight 路径。音乐和视频只处理文字、封面与链接，未下载音视频。没有调用需密钥的评论接口。

[X oEmbed](https://docs.x.com/x-for-websites/oembed-api) 与 [Reddit 嵌入](https://support.reddithelp.com/hc/en-us/articles/360043033532-How-do-I-embed-a-Reddit-post-or-comment-in-an-article-or-other-publication) 使用[公开服务登记](https://oembed.com/providers.json)中的端点。仅发送标准帖子地址，丢弃已知社交分享追踪参数，其他查询或片段不进入嵌入请求。核对服务名、帖子身份、署名或所属社区。Reddit 短格式帖子可直接请求公开卡片，完整 slug 路径优先读取原帖，访问失败或挑战页不会触发后续卡片请求。

[Stack Exchange 单题](https://api.stackexchange.com/docs/questions-by-ids)仅发送数字问题 ID，使用 withbody。按[请求限制](https://api.stackexchange.com/docs/throttle)在进程内串行准入，同题一分钟内不重复调用，遵守响应 backoff 和额度耗尽信号。保留问题链接、署名、原许可和格式变换提示。购物、地点、电影及专辑的补充字段依据 [Product](https://schema.org/Product)、[PostalAddress](https://schema.org/PostalAddress)、[Movie](https://schema.org/Movie)、[MusicAlbum](https://schema.org/MusicAlbum)。[地图搜索参数](https://developers.google.com/maps/documentation/urls/get-started)与地点详情分开。站点条款、许可和可见范围各异，以上不构成第三方内容可永久保存或分发的保证。

网络层限制 HTTPS、端口、重定向和域名边界，逐跳预查 DNS，拒绝回环、内网、链路本地等地址。不读取登录会话。预查和 URLSession 的实际解析分离，无法保证在 DNS 重绑定或代理改写时获得相同地址。Linux 测试机使用代理解析，跨站跳转、IPv6 环境和 Apple 本地网络权限仍需设备核验。

本轮没有取得新授权、115 AppID、真机安装或商店验收。未更改云端配置或工作流。新旧平台名称变化可能使历史“网页”与当前带平台标识的同一链接形成两个条目。现有身份、笔记、附件与旧快照不做批量重写。
