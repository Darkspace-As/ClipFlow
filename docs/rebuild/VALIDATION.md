# 验证记录 · 2026-12-25

## 地区站点与活动专题 · 基线 f461cf8

[27 项复核](../platforms/EDITION_CHECKS.jsonl)覆盖此前 20 个仅回放平台和 7 类目标作品。15 个来源试取 21 个新页面地址。另有一次对已公开返回正文的 NGA 活动页复取和一次 CodePen 订阅检查。对地址校验未通过或仍缺许可的项目未发起正文请求。保留原始失败记录，不把本地修复后的解析结果倒填到联网报告。

- 直连新增 2 个来源。其中主类型新增 1 个。猫途鹰中国站武侯祠景点资料卡有地点、外文名和分类，10 张展示图片共 1,555,245 字节，随 Markdown ZIP 恢复到独立库并核对顺序和字节。未验证完整游记或评论。上海博物馆首次仅获推广文字，修复后的资料只计同轮 HTML 回放。
- NGA 新增补充类型。公开活动首次未识别内联日期，修复后经 Swift 联网重取同一公开页，HTML 哈希一致，成功归档 187 字符的六条规则。活动日期未写成发布时间。另两份活动规则仅在离线回放时通过。论坛首楼仍待直连。
- 原先七类作品的目标正文新增 0。CodePen 早期官方 RSS 路径实测返回 403。Trakt 剧集页面只有默认宣传语，未计作简介。已加载页面保留真实简介的分支通过构造测试。Yelp 等许可限制见[限制记录](../platforms/LIMITATIONS.md)。没有新增 DOM、文本回放、主动提供或账号授权记录。
- Swift 6.1.2 / Linux 下 Debug 和 Release 各 227 项单测，均无失败。16 批隔离对照共 196 例，本轮占 15 例。114 份既有样本回放和 22 份文件导入复核通过。第 3 至 21 轮本地证据检查、矩阵生成一致性、3 项 Python 地址预检测试通过。旧主样本仍可复测。
- W3C 公开文章经七个独立进程完成接收、预览、保存、隔离网络后搜索、ZIP 导出、独立库恢复和重开。正文 17,746 字符，实存图片 1/2。分享临时文件交接 80 件、工程静态检查、Swift 语法解析及预处理脚本语法检查通过。Windows / WSL 缺少完整 Xcode，Apple 检查脚本退出 2。未执行 iOS 编译、模拟器和真机分享测试。

## 新作品与官方接口 · 基线 5093db1

[21 个此前未记录的地址](../platforms/PROVIDER_CHECKS.jsonl)来自 18 个平台。Swift 探针初次请求实测采用上轮核心库及只在本地留存响应的观察版本。本轮修改后使用网络隔离探针重放原始响应，不二次请求受限地址。每个失败条目仍通过预览、保存、重开、平台搜索、Markdown ZIP 导出与独立资料区恢复。作品正文新增直连 **0**。未用标题、搜索摘要或引用方文章填充正文。

- 8 份 HTML 分别为快手作品未找到、小黑盒空容器、微信公众号验证、米游社加载页、Chiphell 脚本、腾讯新闻不存在页、QQ 音乐站名和 Dribbble 验证页。保留长度及 SHA-256，离线对照均未保存错误正文。
- 另外 13 次没有可用页面。贴吧、NGA、雪球、Behance、Trakt、CodePen、Tripadvisor 和 eBay 受限。百度知道无法核实跳转。腾讯新闻 2 次服务错误，观察者网 1 次服务错误、1 次网络失败。未重试相同作品。
- YouTube、Facebook、Reddit、Google Maps、Etsy 地址检查中止。Quora、Fandom、IMDb、Yelp 商户沿用限制。本轮无新增 DOM、文本回放、本人输入或附件联网验证。前轮 23 个图片文件仍只算附件。
- Linux Swift 6.1.2 调试与发行配置各 224 项测试通过。W3C 文章另经七个进程验证，正文 17746 字符，图片 1/2，导出、独立恢复及本地文件字节核对通过。W3C 不计入目标来源。
- 114 份主样本回放、22 份独立 HTML 导入和 15 批 181 次断网对照通过。各套检查有重复来源，不累计为平台数。三个样本预检测试、矩阵与各批收据复核通过。
- 项目、资源、脚本语法和 Swift 前端解析通过。分享回调模拟的 80 个文件及失效临时地址、取消和超限测试通过。七类作品的 JSON-LD 引用、Trakt 请求与响应检查使用构造数据。没有 Trakt Client ID，未向接口发请求。[官方条件与取舍](../platforms/LIMITATIONS.md)另列。
- `bash Scripts/check-apple.sh` 因无完整 Xcode 返回 2。iOS 链接、真机、签名、Safari 扩展、实际界面和 IPA 未执行，115 授权和云端往返未执行。

## 新公开样本和图片附件 · 基线 db91423

[27 个来源](../platforms/MEDIA_CHECKS.jsonl)覆盖 20 个仅回放来源与 7 种主作品。本轮 23 个页面地址里有 22 个新地址，1 个 CodePen 旧址复测。Swift 实测共 19 个来源、23 次页面请求，0 个新正文直连通过。5 个主机预检中止、3 个来源沿用限制，另有本人材料入口 4 个未访问。CodePen 官方 JSON 示例单独请求返回 403。没有把 oEmbed 探针、搜索摘要、转载或主动输入当成直连通过。

[米游社公开文章](https://www.miyoushe.com/ys/article/31967411)直连只返回加载页，桌面浏览器正常访问后先后保存 2 份 DOM。滚动前 4 处正文图只有 1 个地址，滚动后有 4 个，另有封面。缺失 3 处时，正文保存、图片部分取得，摘要和 Markdown 列出缺口。复测核对作者、账号、原始日期、最后编辑日和图片顺序。未新增文本回放或本人材料验证。

|正文来源|正文图、封面及缩略图恢复|文件字节|
|---|---|---:|
|小黑盒历史 DOM|封面 1、缩略图 3|302401|
|米游社新 DOM|正文图 4、封面 1|1089571|
|百度知道历史 HTML|正文图 6|281379|
|Dribbble 历史 HTML|正文图 6、封面 1|5596782|
|Yelp 历史 HTML|封面 1|73937|
|CodePen、Trakt 历史 HTML|两张均未取得|0|

仅附件联网。正文图、封面与缩略图合计 23/25 个文件，7344070 字节，逐个恢复后与源库比对。23 个 SHA-256 各异。eBay 的 HTTP 图片未请求。头像、图标不在本表分母中，全部图片状态见收据 imageResult。未提交 HTML、个人浏览数据或图片文件。CodePen 作品、Yelp 商户、Trakt 电影和 eBay 商品仍只取得介绍或局部资料。

Windows、WSL Linux Swift 6.1.2。构建途中改动源码使初次 Release 构建失效，并发构建遇到 SwiftPM 数据库锁。结束并发写入后在最终代码上依次重跑。

- Debug 与 Release 各 219 项通过，W3C 七进程核对断网重开、搜索、ZIP、笔记、独立恢复及 1/2 个已取得图片。
- `direct.py --media` 30 例网络隔离比较通过，含 8 份无正文页面、9 份已加载网页、1 份历史 DOM 及 6 份 HTML 的两种输入。前 13 批另外 143 例通过。114 份主样本回归、22 份 HTML 原件导入对照及历次收据校验通过，集合有重叠。
- 工程配置、Swift 语法、分享预处理 JS、Shell 语法及 80 份有序临时文件的分享输入模拟通过。保留 ZIPFoundation 资源警告。Apple 检查脚本退出 2，缺 Xcode 与 iOS SDK。未执行 iOS 构建、Safari 真机分享或 iPad 验收。

## 20 个仅回放平台与 7 类原作品

从 `c739158` 接续。应用逻辑及验证工具见 `c846f7a`、`62e206a`，证据和矩阵见 `eded958`。Windows、WSL Swift 6.1.2 和 Edge Chromium 159.0.4402.78。仅本地执行。

- [21 份 Swift 联网收据](../platforms/PAGE_CHECKS.jsonl)涉及 19 个来源，8 份页面无目标正文，13 次未取得可用响应。另有 6 个来源未通过公共地址检查，2 个沿用限制。未新增主类型直连。4 个本人材料入口未请求。未把失败后的来源 ZIP 算成内容成功。
- 桌面浏览器实际打开米游社 [79329515](https://www.miyoushe.com/ys/article/79329515)，取得分享预处理后的 DOM。断网入队得到 2,074 个 Markdown 字符，含作者、账号、原始月日和两张图片引用。未推断年份。小黑盒新链接仍无可核实正文。
- 另有 8 份离线投影，其中 1 份来自留存小黑盒实页 DOM，7 份来自历史 HTML。小黑盒 2,037 字符，百度知道指定回答 3,415 字符，Dribbble 3,676 字符。Trakt 电影简介、CodePen 作品说明、Yelp 商户地址、eBay 商品介绍分别 292、154、38、292 字符，均按部分取得处理。Trakt 更新文章另有 10,364 字符。9 例共用实际已加载网页校验与入队、预览、持久化、重开、Markdown 与 ZIP 恢复。只核对图片引用。未新增文本回放或本人输入验证。
- `python -B docs/verification/visible.py --channel msedge` 运行合成的字段保留与泄露反例。可选本地收据目录可复核 8 份投影哈希。该工具需要 Python Playwright 及 Chromium 浏览器，不是应用依赖。未提交网页原件或浏览器数据。
- `python -B docs/verification/direct.py <本轮目录> <Linux探针> --pages` 断网核对 30 例，含 8 份拒收对照、9 份已加载页、1 份历史 DOM、6 份原始 HTML 各走回放及单文件导入。此前 12 批另有 113 个比较通过。主样本 114 份离线回归、22 份 HTML 原件导入对照通过。矩阵和历次收据核对通过，运行 `python -B Scripts/platforms.py --check-pages <本轮目录>` 可核对本轮输入字节与报告。上述集合有重叠。
- Swift Debug 与 Release 各 217 项通过。W3C 文章七进程测试核对搜索、归档、独立恢复、笔记和已取得的 1/2 个图片附件。分享输入模拟通过 80 份有序临时文件及异常路径。工程静态检查、Swift 源码语法、Shell 与 JS 语法检查通过。ZIPFoundation 的 PrivacyInfo.xcprivacy 仍有 SwiftPM 资源警告。
- Apple 检查脚本返回 2，环境缺完整 Xcode 和 iOS SDK。App、扩展、小组件构建，Safari 实机分享与 iPad 验收均未执行。未触发远端构建。

## 22 个仅回放平台与 6 类原作品

基线 `32852b4`，提取及样本校验 `0938299`、`a875fe4`，矩阵及工具 `bed9f0f`。实测环境为 Windows 和 WSL Linux Swift 6.1.2。见[来源及收据](../platforms/DETAIL_CHECKS.jsonl)和[降级记录](../platforms/LIMITATIONS.md)。

- 21 个来源共 26 个不同地址进入实际 Swift 探针。6 个来源地址预检中止，1 个沿用检索限制。4 个需本人提供的入口未请求。首次 Wikipedia 直连通过正文与 ZIP，后续含图任务超时、复查地址中止，未把下载中的临时文件算作成功。Trakt 单篇由 153 字符的摘要改为实际正文，入库后 7,748 字符，6 张图片全部按字节恢复。无图回放保留长网址，正文 10,364 字符。
- 更新后 25 项隔离比较通过。包含 10 份初始响应，其中 8 份未形成正文，另两份为 Trakt 更新及 Wikipedia 词条。其余包括一份小黑盒 DOM 和七份 HTML 的两种导入。小黑盒首轮断言误把标题短语当作正文，改为分别检查标题、作者、原帖话题和正文特有语句。未新增真实 iOS DOM 证据。
- 114 份主样本回放通过。22 份既有独立导入中 21 份报告不变。百度指定回答移除展开按钮和外围空白后由 3,424 变为 3,415 字符，原件摘要不变。前 11 轮隔离比较 88 项通过，旧页面比较仅对同一摘要的该回答使用新长度。各批输入有重叠，不按次数增加平台计数。
- Debug 和 Release 各 216 项通过。W3C 文章七进程接收、预览、保存、离线搜索、导出、独立库恢复和重开通过。正文 17,746 字符，实存图片 1/2。仍有 ZIPFoundation 隐私清单资源警告。
- 矩阵校验、项目结构、Swift 语法、分享扩展模拟传递 80 个临时文件、Safari JS 及 shell 语法通过。Apple 检查退出 2，缺 Xcode 与 iOS SDK。iOS 编译、真机、系统分享及 115 授权未执行。

## 视频作品、游戏资料与五类原作品

基线 `1038183`。Windows 和 WSL Linux Swift 6.1.2。[逐来源证据](../platforms/LINK_CHECKS.jsonl)与[复核步骤](../platforms/BREADTH_FIRST_PLAN.md)对应 `9038d2d`。

- 24 个仅回放平台加 5 个原作品类型。其中 21 个来源共 23 个不同输入地址进入 Swift 联网探针，6 个来源在地址预检查中止，2 个保留已有检索限制。Vimeo 与小黑盒游戏资料分别保存首测及改动后的联网结果，不重复计数。四个本人提供入口未请求。
- 两份直连结果分别核对预览、持久化、重开、检索、分类、Markdown、ZIP、独立库恢复和附件字节。Vimeo 实存 1/1，另取同一官方响应做断网复核。小黑盒实存 12/12，同次 HTML 额外验证独立文件导入。五种原作品仅复核留存页面，联网未取得目标正文。
- 断网对照通过本轮 13 项、前两轮 10 和 8 项。另通过 114 项主样本回放、22 份原有独立文件导入。新 CLI 样本选择核对了小黑盒独立导入和 Vimeo JSON 回放。矩阵全量检查通过。
- Debug 与 Release 各 212 项通过。W3C 文章七进程检查通过，联网预览、保存 17,746 字符和 1/2 图片，隔离网络后搜索、导出、在独立资料区恢复并重开。保留 ZIPFoundation 的 PrivacyInfo.xcprivacy 资源警告。
- 工程静态检查、Swift 语法解析、Safari JS 和 shell 语法、分享扩展临时附件 80 项模拟通过。Apple 环境检查退出码 2，缺 Xcode 和 iOS SDK。iOS 编译、模拟器、签名、真机、Safari 实际分享和 115 授权未执行。

## 社区内容及原作品复查

基线 `9aa6315`，功能提交 `ec76762`，验证工具与样本 `32fd6c6`。Windows 与 WSL Linux Swift 6.1.2。详见[逐来源收据](../platforms/PUBLIC_CHECKS.jsonl)和[限制](../platforms/LIMITATIONS.md)。

- 26 个仅回放来源加 3 个原作品。初查 22 个不同输入地址，含 4 个入口页，覆盖 20 个来源。Yelp 与 eBay 各自修复后重新联网，核对响应、预览、分类、持久化、搜索、导出、独立资料区恢复和实际附件字节。其余 9 个来源仅检查地址或记录检索限制。4 个需本人材料的平台未发起请求。
- 断网完成 114 份主样本回放和 22 份原有独立 HTML 导入，后者与上轮结果一致。另通过本轮 10 项和上轮 8 项隔离比较。首轮复核中回答文件用了无后缀地址，另两项把站点图标算入作品图片。改用文件实际声明的 .html 地址，并独立核对设计图片和 Pen 缩略图，保留全部附件的来源与字节检查。
- Debug 和 Release 分别 209 项通过。7 进程检查通过，联网接收、预览、保存 W3C 文章 17,746 字符，图片实存 1/2。隔离网络后搜索、导出、恢复、重开成功。ZIPFoundation 仍提示隐私清单资源声明警告。
- 工程检查、Swift 语法、Safari JS 与 shell 语法、80 个临时附件模拟传递通过。Apple 检查返回 2，缺少 Xcode 和 iOS SDK。iOS 构建、真机、系统分享、WebKit 交互及 115 账号未执行。测试未改变工作流。

## 29 项回放来源轮换与分类型直连

基线 `7be41af`，功能提交 `7d168d7`、`f41c9b9`，矩阵与复核工具 `a7659c7`。日期为 2026-12-25，Windows 及 WSL Linux Swift 6.1.2。见[分类型收据](../platforms/FORMAT_CHECKS.jsonl)和[复核方法](../platforms/BREADTH_FIRST_PLAN.md)。

- 29 个主样本均保留。6 个来源共 11 个不同输入地址进入应用联网探针，包含 8 个未取得目标正文的主类型输入、3 个补充类型。后者另外保存修复后的联网结果。8 个来源在地址检查中止，15 个来源沿用原有限制。其余 4 个仅限本人提供的来源不在此次请求中。
- 知道日报由 81 字描述改为完整目标节点，实存封面与正文图 8/8。Dribbble Stories 由 242 字描述改为文章正文，实存 5/5。CodePen Radio 由无法确认 Pen 身份改为节目简介和作品链接，未取源码与音频。三项经过 Swift 预览、保存、重新打开、搜索、Markdown ZIP 导出和独立资料区恢复，逐文件核对已保存附件字节。
- 隔离网络下 8 项分类型比较通过，包含 3 份同次原页、3 份文件独立导入、1 份米游社历史 DOM 与 1 份 Reddit 官方 JSON。新 CLI 的知道日报文件结果与收据一致。另复核 114 份主样本回放和 22 份已有 HTML 独立导入，贴吧时间字段延续此前改善。历史文本回放和主动输入只校验收据，未计作直连。
- Debug 204 项通过。Release 首次运行时 W3C 没有返回文章，1 个测试 3 条断言失败。未改代码、断言或开关，原样重跑 204 项通过，取得 17,746 字符、图片 1/2。7 进程测试通过，接收、预览、保存完成后在隔离网络执行搜索、导出、恢复和重开。仍有 ZIPFoundation 隐私清单资源声明警告。
- 工程结构、scheme、资源、plist、权限配置、Apple 目标 Swift 语法、Safari JS 语法与 80 个临时附件传递检查通过。Apple 脚本明确返回 2，无 Xcode 或 iOS SDK。iOS 编译、模拟器、系统分享、真机及 115 实账号未执行。

## 33 项轮换、历史作品与本人提供材料

基线 `9e16124`，功能提交 `081f585`、`5fa68c8`、`120dfb1`，证据 `1d074a8`。环境为 Windows 和 WSL Linux Swift 6.1.2。复核方法见[广度计划](../platforms/BREADTH_FIRST_PLAN.md)。

- [复核表](../platforms/CAPTION_CHECKS.jsonl)共 33 项。3 个平台的 5 个不同作品地址产生 6 份无正文收据，未新增直连。快手两个移动地址提示作品未找到，同编号原址也未取到目标。米游社只有外壳，百度知道同址修复后识别出答案编号，仍无法确认跳转。7 项因地址检查停止，19 项未重复请求目标内容。4 个仅本人提供来源缺真实材料。
- 快手历史移动原页在给定链接和不预填网址两条路径均恢复 56 字说明、作者、作品时间、封面引用与视频原址，未下载媒体。对同一历史文件另用 Edge 159.0.4402.78 拦截导航、本地返回原件、断网并用 CSP 禁止站点脚本，执行本仓库 Preprocess.js。取得 52 字可见节点文本，未带出脚本、分享参数和播放器地址。改写可见说明并伪造编号时未输出编号。仅为旧页派生 DOM。
- 观察者网、百度知道、Reddit 回放核对署名或时间。9 次隔离比较、114 份主样本回放、22 份不预填网址的 HTML 原件导入通过。22 份原件哈希和正文命中已核对，贴吧时间字段比早期收据多一项，沿用前轮改进。往期 17 份主动输入等收据仅复核一致性。
- 四个主动来源以合成 TXT、MD 和无效编码文件检查收件后删除临时文件、断网预览、原附件顺序与字节、ZIP 恢复和搜索。未访问私人页面，未记为真实平台成功。
- Debug、Release 各 200 项零失败。W3C 联网得到 17,746 字符、图片 1/2。另在断网下通过 7 个独立进程核对收件、预览、保存、搜索、导出、独立库恢复和重开。ZIPFoundation 仍有隐私清单资源声明警告。
- 项目结构、共享 scheme、plist、权限配置、Apple 目标 Swift 语法、JS 语法和 Swift 6 分享临时附件测试通过，含 80 份有序文件。Apple 检查因无 Xcode 和 iOS SDK 返回 2。iOS 编译、系统分享、模拟器、真机和 115 实账号未执行。

## 35 项轮换、公开路线嵌入页与视频资料卡

基线 `bb6cbda`。功能见 `a7dfd05`、`57bb13d`、`c40fb36`，报告和校验工具见 `9e332bd`。详见[逐项证据](../platforms/EMBED_CHECKS.jsonl)、[限制与来源](../platforms/LIMITATIONS.md)和[复核命令](../platforms/BREADTH_FIRST_PLAN.md)。

- 8 个平台进行了联网测试，共 12 个不同地址。核对 3 个成功地址、8 份无正文报告和 1 份另存的腾讯视频错误响应。新增腾讯视频移动作品与 AllTrails 公开路线直连，两条路线计同一来源。8 个平台首轮地址检查未通过，15 个沿用此前限制或暂无新条件，4 个仅接收授权输入。本轮无新增历史 HTML、浏览器 DOM、文本投影或主动材料通过。
- AllTrails 首次直连通过。复测公共地址检查未过，严格模式缺少内容，复测时的 shell 重定向将先前两个报告文件截空。两份首轮 JSON 从当次终端原始输出恢复，未将复测改记为成功。原页 SHA256 与首次记录一致，断网重新解析、标题和地点核对、搜索及 ZIP 恢复通过。随后增加独占创建报告的选项，实测同路径二次运行返回 9，原文件字节不变。
- Linux Swift 6.1.2 Debug、Release 各 195 项零失败。W3C 联网测试取得 17,746 字符、图片 1/2，另以隔离网络跨 7 进程核对接收、预览、保存、搜索、导出、独立恢复和重开。114 份回归报告与矩阵一致，含快手失败对照。19 份独立 HTML 导入与原件恢复通过，贴吧较历史报告多识别一个时间字段。本轮 4 份输入在隔离网络逐份核对通过。
- SwiftPM 仍提示 ZIPFoundation 隐私清单资源声明。项目、plist、Safari 脚本、App、Widget、分享扩展、UI 测试语法和 80 份有序附件的 Swift 6 分享回调模拟通过。无 Xcode 和 iOS SDK，Apple 检查退出 2。未执行 iOS 编译、签名、模拟器、真机、IPA 或真实 115 验收。

## 移动新闻、快手分享附文和 AllTrails 路线文件

从 `7ce5d76` 接续，功能提交 `095be12`、`31f7918`、`5ba4cfa`、`c8c4fb0`，本批证据 `608ad8f`。详见[逐项结果](../platforms/MOBILE_CHECKS.jsonl)、[样本出处与限制](../platforms/LIMITATIONS.md)及[复核命令](../platforms/BREADTH_FIRST_PLAN.md)。

- 36 个来源中，9 个进入 Swift 联网模式。按不同地址计 12 个样本，网易新闻 1 个通过，其余 11 份探针报告未取得目标正文，含地址检查中止。其他来源有 6 个在预检停止，17 个沿用此前限制，4 个缺本人材料。没有新 DOM 或网页文本投影。累计 114 个闭环中，85 个有直连证据，29 个仅有回放。
- 网易移动页直连恢复 3/3 图片，带相对路径的 Markdown 为 2,077 字符，同次 HTML 离线重放保留远程路径，为 2,317 字符。快手转引附文仅测试输入，不计自动解析。AllTrails 公开 KML 文件恢复且字节一致，历史首页错配路线被拒收。以上 4 份输入均在隔离网络中重跑并比对。
- WSL Linux Swift 6.1.2 最终 Debug、Release 各 192 项零失败。联网 W3C 文章取得 17,746 字符，图片实存 1/2。另在隔离网络中跨 7 个进程跑通接收、预览、保存、搜索、ZIP、独立资料区恢复和重开，核对笔记及附件字节。SwiftPM 仍提示 ZIPFoundation 的隐私清单未声明为资源。
- 113 份离线回归与预期一致，包含 112 个已通过样本和快手失败对照。另验 19 份独立 HTML 文件导入、搜索和原件恢复。贴吧比历史记录多识别一个时间字段。矩阵生成与历轮证据复核通过。
- App、分享扩展、Widget 和 UI 测试做了 Swift 语法检查。工程结构、plist、Safari 脚本、Swift 6 分享回调模拟通过，含 80 份有序附件、临时 URL 和取消。无 Apple SDK，Apple 检查返回 2。未执行 Xcode 编译、签名、模拟器、真机分享、IPA 打包及 115 实网验收。

## 36 项轮换与历史单帖导入

基线 `bdb2cef`。解析修复见 `9be7577`、`56b69fb`，证据和校验工具见 `5905cf6`。详见[逐项结果](../platforms/WORK_CHECKS.jsonl)、[样本出处和限制](../platforms/LIMITATIONS.md)及[复核步骤](../platforms/BREADTH_FIRST_PLAN.md)。

- 公开链接核对覆盖 19 个来源的 21 个样本，含地址检查中止和无正文响应。没有新增直连通过。两条快手短链取得作品 ID，作品不可用。新补充的 Chiphell、雪球证据均为历史原站 HTML。没有新增浏览器 DOM、文本投影或本人输入验证。
- Swift 6.1.2、WSL Linux，Debug 和 Release 各 187 项测试零失败。联网 W3C 样本有 17,746 字符，图片 1/2 落盘。七个独立进程在断网环境中逐步完成接收、预览、保存、搜索、导出、独立恢复、重开和附件字节比对。
- 113 份离线回归报告与矩阵一致，包含 112 个通过样本和快手失败对照。19 份不预填网址的 HTML 导入与原件恢复通过，既有贴吧样本仍多出一个时间字段。本轮两份原页、两份独立导入和两份错误页做了 6 次隔离网络比对。另测一份 Chiphell 论坛公告，导入和恢复通过，未增加平台数。核对全部既有轮换、分区、主动输入报告。
- App、分享扩展、Widget、UI 测试完成 Swift 语法检查。项目结构、plist、Safari 脚本语法和 Swift 6 分享回调模拟通过，覆盖 80 份有序附件、取消和临时 URL。未安装 Xcode，Apple 检查退出码 2。iOS 编译、签名、模拟器、真机分享与 IPA 均未执行。

## 37 项轮换与频道、页面、路线文件验证

以 `77da2c0` 为基线。播客 RSS 见 `6f9e56c`，GPX 见 `d7b521b`，分区和作品定位见 `7aa5d77`，[逐项证据](../platforms/PATH_CHECKS.jsonl)见 `f68143c`。详见[限制](../platforms/LIMITATIONS.md)和[命令](../platforms/BREADTH_FIRST_PLAN.md)。

- Windows、WSL Linux、Swift 6.1.2。CLIPFLOW_LIVE 启用后 Debug、Release 各 183 项零失败，含 W3C 真实文章。七进程测试核对 17,746 字符、1/2 落盘图片、搜索、重开、笔记、Markdown ZIP、独立恢复与字节一致性。ZIPFoundation 的 PrivacyInfo.xcprivacy 未处理警告仍在。
- 喜马拉雅专辑公开 RSS 直连与封面 1/1 恢复通过。14 个无正文响应保留输入，CodePen oEmbed 的 403 单列。Chrome 使用无登录临时会话，限制站点范围，禁用媒体，米游社公开 DOM 回放通过，快手为错误对象。未将两者当作直连。雪球专栏仅做原站文本投影，AllTrails 仅本机 GPX 文件输入。
- 断网比对七份不同类型输入，另有 112 份回归报告（110 个已通过主样本和两个失败对照）。17 个独立 HTML 文件均还原原件，旧贴吧文件仍仅多出首楼时间。矩阵核对本批 37 项、历次 38、39、48、28 项以及 11 份分区和原件、17 份主动输入报告。将临时 GPX 副本追加一个字节，或更改专辑主证据的实存数、获取途径、日期标志，均正确拒绝。
- Safari 脚本语法、工程检查、plist、App、扩展、Widget 和 UI 测试 Swift 语法通过。Swift 6 扩展回调模拟覆盖 80 份有序文件、临时 URL、取消、数量限制和 Safari 字段。Apple 检查因无 Xcode 与 iOS SDK 退出 2。未执行 iOS 构建、模拟器、设备、真实分享、IPA 和 115 验收。未改数据库、云端授权和工作流。

## 38 项轮换与原件比对

基线 `48999c6`，代码 `79ef041`，[矩阵与证据](../platforms/ACCESS_CHECKS.jsonl) `1901a93`。验证覆盖核心库和本机工具。操作方法见[复核步骤](../platforms/BREADTH_FIRST_PLAN.md)，逐站范围见[限制说明](../platforms/LIMITATIONS.md)。

- Swift 6.1.2，WSL Linux。开启 CLIPFLOW_LIVE 后，Debug、Release 各 177 项，零跳过、零失败。W3C 文章 17,746 字符，图片 1/2。七个独立进程完成收件、预览、保存、断网搜索、导出、跨库恢复和重开，核对个人笔记与实存附件。ZIPFoundation 仍有 PrivacyInfo.xcprivacy 资源警告。
- TikTok 公开作品直连与 1/1 封面恢复通过。Behance 历史原站 HTML 回放和文件导入通过。快手官网公告直连与摘录回放分列，短视频未通过。10 个未命中记录含地址检查中止。未新增实页 DOM、文本投影或真实本人输入通过项。
- 禁网回归比对 112 份，其中 110 份是已通过样本，另 2 份为快手和 Chiphell 失败对照。累计闭环中小红书和抖音没有本次离线回放。另核对 17 份独立 HTML 导入，全部搜索与原件还原通过。16 份报告完全相同，旧贴吧文件新增首楼时间，延续前轮已核对的差异。
- `direct.py` 分别通过 6、9、12 个断网比对。矩阵脚本核对本批 38 项、旧批 39、48、28 项、11 份分区及原件和 17 份主动输入报告。内存副本中把 TikTok 实存数改为零或将 Behance 回放改写成直连，均按预期拒绝。各组有重合，不相加计入平台数。
- Safari 预处理脚本语法、工程结构、plist、App、分享扩展、小组件与 UI 测试 Swift 语法检查通过。Swift 6 回调模拟核对 80 份有序文件、临时 URL、取消、数量限制和 Safari 字段。无 Xcode 和 iOS SDK，Apple 检查退出 2。未执行 iOS 编译、模拟器、真机、真实 Safari 分享、IPA 或 115 联测。

## 39 项广度轮换与独立文件验证

以 `b94f1b9` 为基线，代码见 `4d5d81a`、`335020f`，矩阵与[逐项记录](../platforms/CYCLE_CHECKS.jsonl)见 `b3bc697`。[限制与来源](../platforms/LIMITATIONS.md)和[复查命令](../platforms/BREADTH_FIRST_PLAN.md)区分网站请求、文件与回放。未改动数据库、归档版本、115 或工作流。

- Windows 和 WSL，Linux Swift 6.1.2。初次单测默认跳过 1 项外网测试，显式启用 CLIPFLOW_LIVE 后 Debug 与 Release 均执行 173 项，零跳过、零失败。ZIPFoundation 仍提示 PrivacyInfo.xcprivacy 未处理。单独用 7 个进程验证 W3C 文章，正文 17,746 字符，1/2 图片落盘，断网搜索、个人笔记、ZIP 导出、独立恢复与实存字节核对通过。
- 微博头条文章 Swift 直连，发布账号、时间、正文和 11/11 图片经 ZIP 恢复。另一篇受限文章被拒。QQ 音乐、TripAdvisor、CodePen 的历史原页回放和独立导入通过。核对原件字节、作者或账号字段及恢复后的搜索。误配的雪球行情页被拒。未新增 DOM、可见文本或本人分享通过项。
- 网络隔离回放主样本与失败对照 111 份，本轮断网比对 9 次，上轮断网比对 12 次，三者有重叠。另复跑前期 13 个 HTML 独立导入，全部还原，12 个报告相同。旧贴吧文件唯一变化是新增识别首楼时间，经原页核对为 2022-10-02 23:02，未修改历史报告。矩阵脚本比对 39、48、28 项各轮记录、11 份分区和原件报告、17 份主动输入报告。分别改动临时副本中的文件字节和命中字段，两次均按预期报错。
- Swift 6 扩展回调模拟覆盖 80 份有序文件、临时 URL、取消、Safari 字段和数量限制。Safari 预处理 JavaScript 语法、工程结构、plist、App、扩展、小组件与 UI 测试源码语法检查通过。缺少 Xcode 和 iOS SDK，Apple 检查入口返回 2。未执行 iOS 构建、Safari 实际分享、设备、模拟器、IPA 及真实 115 验收。

## 48 项复核与归档恢复

以 `933cd38` 为基线，代码见 `bdc1cbc`、`aa41899` 和 `24c464a`。[逐项记录](../platforms/DIRECT_CHECKS.jsonl)及验证脚本见 `79df9ea`。样本、统计和边界见[当前限制](../platforms/LIMITATIONS.md)和[复查步骤](../platforms/BREADTH_FIRST_PLAN.md)。未变更数据库、归档格式、115 配置或工作流。

- Linux Swift 6.1.2，Debug 和 Release 各 168 项，均零失败。ZIPFoundation 仍提示未处理 PrivacyInfo.xcprivacy。7 个独立进程复测 W3C 真实文章，正文 17,746 字符，断网重开、搜索、个人笔记、Markdown、ZIP 和独立恢复通过，实际保存的 1/2 图片字节一致。
- 本轮 9 项 Swift 直连归档通过，含 1 项作者 RSS。LOFTER 的 24 张配图均实存并还原。另测贴吧历史首帖与文件原件、Behance 可见文本。30 条未命中对照包含安全检查提前中止和无正文页面，未当作成功或都算作网站响应。另有来源只复核旧记录，没有重复访问。
- 使用网络命名空间隔离重跑 109 份主样本和失败对照，逐项核对结果。另用 `docs/verification/direct.py` 对新输入执行 12 次断网比对，覆盖本轮 9 项直连的离线对照及上述 3 份独立证据，两组有重叠。矩阵脚本比较本轮 48 项记录、前轮 28 项记录、11 份分区与文件报告和 17 份主动输入报告。历史报告没有全部重新采集。篡改临时副本中失败对照的正文命中结果，脚本按预期拒绝。
- App、扩展、小组件、UI 测试源文件语法检查、plist、工程结构与 Safari 预处理脚本语法检查通过。Swift 6 分享回调模拟覆盖 80 份附件、临时 URL、Safari 字段和取消。当前 Windows + WSL 无 Xcode，Apple 检查入口因环境返回 2。iOS 编译、模拟器、系统分享、Safari、真机、IPA 与真实 115 均未执行。

## 28 项轮换、公开订阅与独立文件导入

从 `54b8140` 接续，实施见 `aa6b48c`、`91052e2` 和 `2f74d90`。[28 项证据](../platforms/ROTATION_CHECKS.jsonl)记录公开样本与受限原因，[分组、边界和复查命令](../platforms/BREADTH_FIRST_PLAN.md)说明本地文件命名和核对流程。没有变更已有数据库、归档版本或工作流。

- Windows + WSL，Linux Swift 6.1.2。最终 Debug 和 Release 各执行 162 项，失败 0。SwiftPM 沿用 ZIPFoundation 的 PrivacyInfo.xcprivacy 未处理资源警告。W3C 公开文章经 7 个独立进程收件、预览、保存、断网搜索、导出、恢复和读取，正文 17,746 字符、个人笔记和实际图片 1/2 字节一致。未把未取得的另一张图计为成功。
- Swift PublicWeb 实际取得 Product Hunt Atom 对应条目，断网重放同份公开条目，核对说明、发布者、时间和恢复结果。Medium 在本机域名解析安全检查处停止，单独取得的 RSS 仅断网解析，无应用直连通过记录。订阅未命中、重复、跨站、私密查询和含 DTD 的模拟输入按预期被拒。
- 14 份公开历史原站 HTML 经 `unshare --net` 断网执行，预览、保存、重新读取、Markdown ZIP、独立恢复和恢复后关键词搜索通过。人工复核 13 份有实质内容，贴吧只有话题和表情。另在 13 份文件上只传入附件，不预填网址，解析出的来源和原 HTML 字节恢复通过。NGA 文件缺绝对网址，仅测试携带链接回放。公众号的原文件声明带额外校验参数，首次逐字匹配失败，改为核实同一主机、路径、作品 ID 并完整保留文件声明，复跑通过。直接运行 `breadth.sh 11` 的文件模式通过，混入联网开关退出 2。
- 108 份主样本禁网重跑和一致性检查通过，包含原本失败的输入。复跑 17 份主动收录和 8 份文本投影。前轮 11 份报告另行核对，含 2 个浏览器快照和 1 份原有 PDF 报告。仅添加一个字节的微博临时副本在 `--check-rotation` 被拒收。矩阵、登记表和输入清单均可重生成。各组重叠，不能直接相加。
- Node 语法、桌面 Chrome 合成页面预处理、Swift 6 分享回调及 80 文件顺序、工程资源、plist、权限清单和四组 iOS 源码语法检查通过。无 Apple SDK，`Scripts/check-apple.sh` 退出 2。Xcode 构建、真实 Safari 分享、模拟器、设备、IPA 和 115 实网验收均未执行。

## 原站页面与可见分区复核（前轮）

2026-12-25，基线 `6c374f7`，核心提交至 `2089c9d`。Windows 及 WSL Swift 6.1.2。见[各平台证据](../platforms/ROUND_CHECKS.jsonl)及[限制](../platforms/LIMITATIONS.md)。

- 92 项通过主样本口径。新增腾讯视频、Google Maps 的同址 Chrome 可见 DOM，Swift 预览、保存、重开、平台搜索、Markdown ZIP 和独立恢复均通过。腾讯封面 1/1 恢复。Swift 直接联网累计仍为 71 项。
- 8 份公开原站页面的纯文本投影经自动定位与断网归档，保留部分可用。Etsy 从受限转为部分可用。原件直连另有 1 份雪球 PDF，2,600,023 字节，恢复散列与先前取得的独立原件一致。测试机用 pypdf 确认 157 页、未加密、第 5 页可读。没有使用该文本作自动解析结果。
- 98 份主样本禁网回放、17 份独立主动输入和 11 份本轮报告核验通过，三组可重叠，不累加。修改临时副本中的 Etsy 文本会触发校验失败。命令行混合输入被拒。首次重复使用正在构建的目录遇锁，串行执行成功。
- Swift Debug 与 Release 各 154 项通过。公开 W3C 文章 17,746 字符，图片实存 1/2，7 个进程完成收件至独立恢复、离线搜索与附件比对，快照 `BA01CEFB-8790-4D4B-9037-6F1692F6AADE`。ZIPFoundation 在 Linux 有未处理隐私清单警告。
- 浏览器预处理合成样本 PASS。Swift 6 回调、临时文件和 80 附件顺序模拟通过。四个私人来源仅模拟。iOS 目标语法、工程与资源、plist 和签名能力文件静态检查通过。`Scripts/check-apple.sh` 因无完整 Xcode 返回 2。iOS 编译、手机和平板、Safari 扩展、PDFKit 和 Quick Look、115 实授未执行。未生成 IPA。

## 30 项主动收录复查

基线 `eed9590`，功能检查点 `69335c3`。本轮 Windows 与 WSL Linux Swift 6.1.2，2026-12-25。工作流未修改。原平台样本 90 项通过的口径不变，另有 17 项部分可用、9 项受限、4 项无本人材料。复查结果见[逐项证据](../platforms/SHARE_CHECKS.jsonl)和[样本边界](../platforms/LIMITATIONS.md)。

- 以公开页面真实可见的选文、明确标原帖的转载或介绍、公开文件和官方地图链接为输入。测试者自行选段，无私人会话。16 项选文、1 项地图链接均在隔离网络的 Swift 进程中经过收件、预览、保存、重开、平台检索、ZIP、独立恢复、正文关键词搜索和清单核对。直连微博进入访客系统，贴吧为 403，公众号遇验证码，未继续请求。未把搜索摘要作为样本。
- 常州大学所展示的微博截图 116,857 字节，手动选文，保留截图角色。雪球公开 PDF 2,600,023 字节，pypdf 核对 157 页，取第 5 页术语，原件按文档存放。逐份比较磁盘原件和恢复后的内容。原件未入库到 Git。快手帮助文章额外直取及断网回放 232 字符，短视频仍未取得。
- `python -B Scripts/platforms.py --check-shared` 对 17 份报告通过，`--check-replay` 对原 98 份报告通过。临时副本将微博附件字节数改成 0，工具拒收第 5 项。使用 breadth.sh 复跑微博选文截图和 Google Maps 明确坐标样本。旧样本不反复联网。
- Debug 及 Release 各 147 项通过，含 4 项 SharedEvidenceTests。核对选文中多个网址、失效临时文件、重复保护、同帖边界、旧 HTTP 原址仅升级 HTTPS 浏览、验证码与空页降级。Linux ZIPFoundation 仍有 PrivacyInfo.xcprivacy 资源提示。
- 七进程回归 1904、1905、1916、1921、1926、1931、1936，W3C 文章 17,746 字符，图片实存 1/2，断网搜索及导出、空库恢复、笔记、附件字节通过。快照 `41B335FD-D0C1-434B-B4EC-FD88A9BDA41C`。
- 桌面 Chrome 本地合成页预处理（含只返回选区）、Node 语法、Swift 6 分享回调模拟、四组 Apple 目标 Swift 语法、plist、工程检查通过。Apple 环境检查退出 2。Xcode 构建、WKWebView 实机同帖提取、Safari 分享、Vision、iPhone 与 iPad UI、IPA 和真实 115 均未执行。

## 39 项缺口复查（历史）

在 `feat/clipflow-platform-breadth-first` 从 `af807d2df9ebfbde1bd1bf4f327cb600c2532117` 接续，功能提交 `13d8348146a006e97142f70aed49a41b453ac323`。平台验证记录保留各自的采集路径，未重新联网抓取全部 120 项。

- 9 项新增真实样本闭环。Swift 联网通过哔哩哔哩、今日头条、芒果 TV、开源中国、Imgur、X 和 Stack Overflow。另用无登录的桌面 Chrome 加载米游社与喜马拉雅公开页，限制为站点页面和必要静态资源及数据请求，不下载音视频或执行验证码。用 Share/Preprocess.js 提取可见内容，交给 Swift 回放。具体字段、文章类型和限制见[分项记录](../platforms/LIMITATIONS.md)。Reddit 公开卡片和 Google Maps 地点标签仅记部分可用。
- Linux Swift 6.1.2 在 WSL 中用 `CLIPFLOW_LIVE=1` 运行 Debug 与 Release 各 143 项，均通过。含 15 项 BreadthTests，含主动输入四来源的离线 ZIP 往返、跨帖拒收、追踪参数过滤、API 响应归属与退避、模拟商品和地点字段。ZIPFoundation 仍提示 Linux 未处理 PrivacyInfo.xcprivacy。开发中修复了地图查询参数含加号时 URLComponents 编码崩溃。调整嵌入脚本测试，避免将 description 中的字母误认为脚本标签。
- 用 `unshare --net` 逐项重新执行 98 份可复用真实输入，含失败和部分内容。保存、重开、按平台搜索、导出、独立恢复及清单校验均执行。没有重新请求图片。关闭图片时正文保留线上 URL，6 项的长度不同于替换为本地相对路径后的长度。另存 replayLength。新增 `python3 Scripts/platforms.py --check-replay 报告目录` 对 98 份输入的字段比对通过。复制报告并将第 63 项作者改为缺失，负测正确报告对应字段差异。98 是含失败的回放总数，90 是累计通过平台数。
- `CLIPFLOW_OFFLINE=1 CLIPFLOW_LIVE=1 bash docs/verification/restart.sh` 通过。最终七个进程 1794、1795、1806、1811、1816、1821、1826。W3C 文章 17,746 字符，图像文件 1/2。断网检索、Markdown ZIP、空库恢复、再次打开、笔记和附件字节一致。快照 `319EB767-1CC9-4C4B-AA64-7159D9AED971`。
- `python3 Scripts/check_project.py`、矩阵生成检查、Node 语法检查、桌面 Chrome 中 docs/verification/preprocess.html 合成快照、四组 Swift Apple 目标语法、plist 与工程检查、分享提供者回调模拟通过。Apple 构建检查退出 2，缺 Xcode 与 SDK。iOS 编译、模拟器、签名、真机、系统 Safari 和 115 授权均未执行。

## 120 平台广度分支初次验证（历史）

基线 `74d4e0c8f9752f9e2b4c6b2cab4ee73901c86a3f`，功能提交 `4d814402f86f5668698500c01fda45fa15f7c15d`。在 Windows 上用 WSL Swift 6.1.2 x86_64 执行。没有 Xcode、模拟器或 Apple SDK。未生成新 IPA 和真机截图，未触发远端打包。未做真实 115 验收。

- Debug 和 Release 的 `CLIPFLOW_LIVE=1 swift test` 分别通过 134 项，含 6 项 BreadthTests。构建仍有 ZIPFoundation 在 Linux 下的 PrivacyInfo.xcprivacy 资源提示。一次 Release 编译与测试源修改重叠，SwiftPM 拒绝构建，等源码稳定后重跑成功。
- [逐批检查](../platforms/checks/)中有 116 个真实链接和 4 个仅主动提供的模拟入口。81 个通过[基础样本标准](../platforms/BREADTH_FIRST_PLAN.md)，其中 64 个有 Swift 联网闭环，16 个为真实 HTML 输入，1 个为官方 oEmbed 响应。通过的 81 项中有 33 项仅取得描述或结构化摘要。其余也未验证全量。25 个平台实存 69 个图片附件并比对恢复字节。
- 各批在开发期间依次执行，未反复请求全部网站。对留在本机的 96 份公开响应或已渲染页面用 `unshare --net` 复核，校对平台、内容类别、题名和正文关键词、作者时间存在性、ID、采集结果、图片引用数、视频链接、评论数及 ZIP。校验期间发现优酷非免费条目被全量拒绝。修正为仅保留公开作品卡片，再次断网复核该样本，96 项记录与最终对应字段一致。两个成功的国内短链按实际联网落地记录。回放不重做图片请求。完整 HTML 未进仓库。
- `python3 Scripts/platforms.py --check` 通过。核对登记表、TSV 和逐批 JSONL，包含没有内容的失败条目。用 TikTok 真实 HTML 试跑 `docs/verification/breadth.sh 62`，恢复 81 字符、作者、时间字段和封面引用。
- `CLIPFLOW_OFFLINE=1 CLIPFLOW_LIVE=1 bash docs/verification/restart.sh` 最终七个进程 2754、2755、2766、2771、2776、2781、2786。W3C 正文 17,746 字符，图片 1/2，后四步隔离网络，搜索、ZIP、独立库恢复、重开、笔记和附件字节一致。快照 `6ABB0C04-1443-4509-B33C-3F15DF682D32`。
- `python3 Scripts/check_project.py`、`node --check Share/Preprocess.js`、plist 与工程语法、四组 Swift iOS 目标语法、分享回调模拟均通过。80 个文件、回调后失效的 URL、取消及 Safari 字段经过模拟。Apple 构建检查按预期退出 2，未执行 iOS 编译与真机分享。下一次在 Mac 上先执行 `bash Scripts/check-apple.sh`。

## 上一阶段重构记录

本次实现从 `953d224d5ca02f08e979c3f89e0a5d6bf57882f3` 开始。本轮从 `aa42caa2901233b0e9d46d743a436ac31615d6ea` 续作，最后一次代码提交为 `a6240a4a880ce27a64c46aa90274db51f8c6912f`。工作站为 Windows、PowerShell 与 WSL x86_64，Linux Swift 6.1.2。部署目标沿用项目的 iOS / iPadOS 17.0。未获得本次重构的 Xcode 构建、IPA、模拟器、真机或界面截图。

## 本地执行结果

|检查|结果及边界|
|---|---|
|SwiftPM Debug + CLIPFLOW_LIVE=1|128 项通过，0 失败。仅 Swift Package 和 XCTest，可替换客户端的 115 测试不包含正式账号。|
|SwiftPM Release + CLIPFLOW_LIVE=1|128 项通过，0 失败。ZIPFoundation 0.9.21 在 Linux 报 PrivacyInfo.xcprivacy 为未处理资源。|
|七进程回归|从 W3C 取得 Cool URIs don't change，正文计数 17,746，图片 1/2，评论未请求。进程 545、546、559 接收、预览、保存。575、580、585、590 分别在独立无外网命名空间检索、导出 ZIP、恢复到新库、重新打开。恢复快照 01BA21C2-F56C-4EB4-BF8B-F26AA6DFE0DB。Markdown、笔记、资源次序和实际本机附件逐字节一致。未保存的另一张图片仍标缺失。|
|分享接收回调|Swift 6 严格并发与警告视作错误，79 个文件表示与 1 个回调后即删除的文件 URL 按序提交，第 81 项拒绝，Safari 选区、链接、预处理 HTML、缺失输入和取消通过。使用模拟 NSItemProvider，不证明系统扩展已启动。|
|Swift 前端语法|App、Share、Widget、UITests 对 arm64-apple-ios17.0 进行 -parse。没有加载 Apple SDK，无法证明 API 类型、可用性或运行行为。|
|工程与配置|check_project.py 核对 scheme、29 个主应用源文件、分享源文件、2 个组件源文件（含共享 OpenIntent）、UI 测试、扩展嵌入、App Group、资源和签名模板。plutil 检查工程、三个 Info.plist、三份 entitlements（含可选 iCloud 模板）通过。候选脚本 bash -n 通过，未产出 IPA。|
|同步|两个临时资料区与一个普通交换目录。检查关闭时零访问、用户图保留、精简升级完整、独立编辑、延迟事件、过期选择、损坏包、重试、删除隔离和同时间排序。分类定义独立授权、同名、并发编辑与删除、恢复、缺失定义文件、改名中断时暂停交换通过。真实 iCloud、Keychain 与文件提供器未执行。|
|播放、专注与分类|播放 ID、UTF-16 朗读边界、恢复偏好、筛选优先级、过期回调、分类修订、备份及恢复已有分类通过。新增测试覆盖单位脉冲与静音、采样断点、时间戳、Focus 超时和迟到回调、分类子树改名及恢复对手动修改的保护。均为核心逻辑。|
|网页|node --check 通过。Windows Playwright 1.56.0 使用 WebKit 26.0 和 Chrome 159 在断网页面中内联生产脚本，执行 [预处理样本](../verification/preprocess.html) 通过。小红书与酷安真实联网、小黑盒浏览器回放及历史补采记录见[能力表](../CAPABILITIES.md)。真实小红书和酷安翻页均未通过验证。|
|iOS 编译风险|按 Apple 接口核对 NSItemProvider、WKNavigationDelegate、SwiftUI 的 refreshable 与键盘入口，拆分部分 SwiftUI 表达式。用临时模拟声明对 PostBrowser 做 Swift 5 类型检查。四组源码通过 -parse -warnings-as-errors。check-apple.sh 返回 2，未执行 Apple SDK 类型检查、链接或安装。|
|新增交互与数据|MagicCommandsTests 核对旧键兼容、动作槽、草稿安全、方向和窗口比例坐标。ReadingTests 核对简介、封面、编辑冲突、顺序与 ZIP 还原。界面均未运行。|
|采集边界|PostCaptureTests 检查超时、迟到回调、取消、回退短文、延迟多段、锁定评论与整页验证。浏览器合成页覆盖超过 5,000,000 字节时移除完整评论区、正文仍过大时拒收。真实小黑盒当次验证页未通过。|
|过程记录|分享模拟提供者旧签名返回 Void，更新为与 Apple 一致的 Progress 后扩测。临时 URL 初次被设为第 81 项，命中实际容量限制。改用第 80 项验证复制，并保留超限拒收断言。浏览器版本不匹配及独立下载遇空间不足后，使用与已有 WebKit 匹配的驱动复测。|

范围见 [STATUS](STATUS.md)。公开网页网络测试使用 [W3C 原文](https://www.w3.org/Provider/Style/URI.html)。未对接口返回、成功分享弹窗或生成本地副本作云端验收推断。未使用其他聊天中存放的材料。

### Linux 复现

```sh
python3 -B Scripts/check_project.py
swiftc -parse -target arm64-apple-ios17.0 App/*.swift
swiftc -parse -target arm64-apple-ios17.0 Widget/*.swift App/LaunchIntent.swift
swiftc -parse -target arm64-apple-ios17.0 Share/*.swift UITests/*.swift
plutil -lint -- ClipFlow.xcodeproj/project.pbxproj App/Info.plist Share/Info.plist Widget/Info.plist Config/ClipFlow.entitlements Config/ClipFlow-iCloud.entitlements Widget/ClipFlowWidget.entitlements
bash -n Scripts/build-candidate.sh
bash -n Scripts/check-apple.sh
bash docs/verification/share-transfer.sh
export CLIPFLOW_SCRATCH="$(mktemp -d)"
CLIPFLOW_LIVE=1 swift test --scratch-path "$CLIPFLOW_SCRATCH" -j 5
CLIPFLOW_LIVE=1 CLIPFLOW_OFFLINE=1 bash docs/verification/restart.sh
```

最后一条需要允许子进程执行 unshare --net 的 Linux 环境、SwiftPM 6.1 布局、zlib 与首次获取依赖的网络。不调整主机网络。

公开页面样本复现命令如下，仅在允许访问和保存样本时执行。`CLIPFLOW_HTML_FILE` 只读取指定文件，另加 `CLIPFLOW_HTML_IMAGES=1` 才允许按其中的图片地址发请求。没有把浏览器配置、临时页面、下载文件和带参数的资源地址加入仓库。

```sh
CLIPFLOW_IMAGES=1 CLIPFLOW_COMMENTS=first bash docs/verification/pages.sh \
  https://xhslink.com/o/3XsMXiGpArk https://www.coolapk.com/feed/65399983 \
  'https://www.xiaoheihe.cn/bbs/post_share?link_id=65ea71f5262c' https://v.douyin.com/G8Oggg_IXMA/
CLIPFLOW_REPAIR=images bash docs/verification/pages.sh https://www.coolapk.com/feed/65399983
CLIPFLOW_REPAIR=comments bash docs/verification/pages.sh https://xhslink.com/o/3XsMXiGpArk
CLIPFLOW_REPAIR=html bash docs/verification/pages.sh https://xhslink.com/o/3XsMXiGpArk
```

离线逐段复核时，准备本机允许保存的预处理 HTML 和独立预期文本。每行按阅读顺序放一个可见正文片段。构建 SamplePages 后只运行下列程序可避免再次联网。计数以含字母、数字或汉字的有效行为准，忽略标点、空白，缺段或顺序不对返回 3。该核对仅覆盖指定可见文本。样本未纳入仓库。

```sh
CLIPFLOW_HTML_FILE="$HTML" CLIPFLOW_BODY_CHECK="$TEXT" CLIPFLOW_COMMENTS=first \
  unshare --net "$CLIPFLOW_SCRATCH/SamplePages" "$POST_URL"
```

重放 dom/2.7 时仅使用已有的 5 份小黑盒预处理 DOM。隔离浏览器禁网、禁脚本与外部资源，去除可执行节点和事件属性后复制正文节点。重新调用 Preprocess.js 的 checkArticle 模式，将结果交给上述离线核对程序。两种浏览器分别对同一批样本完成 99 项顺序匹配，不能按 10 个不同来源计数。

## Apple 平台未执行的验收

在 macOS 本地打开项目或执行下列命令。使用 xcodebuild 自带的设备列表选实际存在的 iPhone 和 iPad，各跑一轮。默认配置可先禁用签名做模拟器检查。Liquid Glass 分支需要支持该 API 的 SDK 与 Swift 6.2 或更新编译器。旧系统保留材质或不透明回退。

```sh
bash Scripts/check-apple.sh
xcodebuild -list -project ClipFlow.xcodeproj
xcodebuild -project ClipFlow.xcodeproj -scheme ClipFlow -showdestinations
DEVICE="$(xcrun simctl list devices available -j | python3 -c 'import sys,json; print(next(d["udid"] for k,ds in reversed(list(json.load(sys.stdin)["devices"].items())) if ".iOS-" in k for d in ds if d["name"].startswith("iPhone")))')"
xcodebuild -project ClipFlow.xcodeproj -scheme ClipFlow -sdk iphonesimulator \
  -destination "platform=iOS Simulator,id=$DEVICE" -derivedDataPath DerivedData/Local \
  CODE_SIGNING_ALLOWED=NO test
# 另用干净目录，不带 Config/Local.xcconfig 和旧的 DerivedData/Candidate
bash Scripts/build-candidate.sh
```

1. 新库粘贴文章、预览、保存、退出、飞行模式重开、搜索、读图、导出目录及 ZIP。到全新资料区还原，核对文章末尾、personal.md、楼中楼、图片、视频实际文件。导入旧库前先留独立副本。
2. 设备验证主应用、分享扩展和组件的三个标识、描述文件、同一 App Group 与 Widget 的 NSFileProtectionComplete。Safari 选区、照片多图、扩展被终止、后台收件、相机、OCR、低电量重试与相册拒权。无相同 App Group 时确认降级提示。
3. iPad 宽窄分屏、硬件键盘、拖入、横屏。逐页录入真实截图并关联原图。验证深色、取色、动态字体、VoiceOver、减少透明度与动效、沉浸手势、播放不自启、超长图和 PDF 全文完整。
4. 实机核对控制中心、快捷指令、Spotlight、应用锁、各类组件及范围撤销，测试权限拒绝和调度延迟。检查规则试运行、历史回滚、冲突、低磁盘、断电恢复及旧数据副本。
5. 仅经用户选定和授权测试 Obsidian、iCloud Drive、Notion、flomo 与系统分享。115 需获批 AppID、官方权限与可用设备，执行扫码、刷新、续传、清单最后提交、取回并核对清单哈希和新库打开。证据单列，不与本机测试合并。

6. iCloud Documents 需在主应用绑定同一有效容器，在两个独立测试库启用。交替开关网页图，测试飞行模式下双方改笔记、迟到事件、明确选版、账号切换、进程终止和缓存释放。检查本机原件与另端笔记。登录或容器不可用时确认暂停。单独授权分类定义，测试同名冲突、删除与离线编辑冲突、选版恢复和关闭授权。
7. 系统设置添加摘存专注过滤器，检查手动优先与解除、投屏遮挡。播放器检查隐私暂停、耳机断开、声线缺失、重启不自播。播放已导入的本机单音轨视频，开关频谱后拖动，验证静音、低电量、切后台及遮挡时的行为。UI 测试包含文本保存重启和空文件夹重启，均未执行。

8. 在 iPad 分屏、横屏和大字号下验证 Magic Button 自由拖动、贴边、斜扫、四个快捷位、模块开关、分类接收和正文编辑防误触。测试键盘与旁白。编辑简介并切换封面后再采集新版本，检查原件和旧版本选择。
9. 在真实 iOS WebKit 验证小黑盒页面切换、验证页停止、手动取消、评论限额及超时恢复。若来源给出可访问的下一页，逐页记录实取新增、重复、直接父 ID、停止原因与 ZIP 还原结果。

## 本轮核对的接口依据

- [NSItemProvider 文件回调](https://developer.apple.com/documentation/foundation/nsitemprovider/loadfilerepresentation(fortypeidentifier:completionhandler:))、[加载分享项](https://developer.apple.com/documentation/foundation/nsitemprovider/loaditem(fortypeidentifier:options:completionhandler:))、[下拉刷新](https://developer.apple.com/documentation/swiftui/view/refreshable(action:))、[按键处理](https://developer.apple.com/documentation/swiftui/view/onkeypress(_:phases:action:))、[切换控制](https://developer.apple.com/documentation/swiftui/environmentvalues/accessibilityswitchcontrolenabled)。
- [导航提交](https://developer.apple.com/documentation/webkit/wknavigationdelegate/webview(_:didcommit:))、[执行客户端脚本](https://developer.apple.com/documentation/webkit/wkwebview/callasyncjavascript(_:arguments:in:in:completionhandler:))、[内容规则](https://developer.apple.com/documentation/webkit/wkcontentruleliststore/compilecontentrulelist(foridentifier:encodedcontentrulelist:completionhandler:))。

- [App Intent 前台模式](https://developer.apple.com/documentation/appintents/intentmodes/foreground(_:))、[Intent 描述](https://developer.apple.com/documentation/appintents/appintent/description)、[当前专注过滤器](https://developer.apple.com/documentation/appintents/setfocusfilterintent/current)、[捕获场景信号](https://developer.apple.com/documentation/swiftui/environmentvalues/isscenecaptured)、[元数据查询状态](https://developer.apple.com/documentation/foundation/nsmetadataquery/isstarted)。
- [AVAssetReader](https://developer.apple.com/documentation/avfoundation/avassetreader)、[轨道输出](https://developer.apple.com/documentation/avfoundation/avassetreadertrackoutput)、[PCM 排列](https://developer.apple.com/documentation/avfaudio/avlinearpcmisnoninterleaved)、[读取缓冲区](https://developer.apple.com/documentation/coremedia/cmblockbuffercopydatabytes(_:atoffset:datalength:destination:))。

- [iCloud 服务配置](https://developer.apple.com/documentation/xcode/configuring-icloud-services)、[账号标识](https://developer.apple.com/documentation/foundation/filemanager/ubiquityidentitytoken)、[容器](https://developer.apple.com/documentation/foundation/filemanager/url(forubiquitycontaineridentifier:))、[文件协调](https://developer.apple.com/documentation/foundation/nsfilecoordinator/coordinate(writingitemat:options:error:byaccessor:))、[元数据变化](https://developer.apple.com/documentation/foundation/nsnotification/name-swift.struct/nsmetadataquerydidupdate)、[驱逐本机缓存](https://developer.apple.com/documentation/foundation/filemanager/evictubiquitousitem(at:))。
- [专注模式过滤器](https://developer.apple.com/documentation/appintents/setfocusfilterintent)、[当前设置](https://developer.apple.com/documentation/appintents/setfocusfilterintent/current)、[场景录制](https://developer.apple.com/documentation/swiftui/environmentvalues/isscenecaptured)、[滚动定位](https://developer.apple.com/documentation/swiftui/view/scrollposition(id:anchor:))、[系统朗读](https://developer.apple.com/documentation/avfaudio/avspeechsynthesizer)、[语音特征](https://developer.apple.com/documentation/avfaudio/avspeechsynthesisvoice/voicetraits)、[禁止影片外部引用](https://developer.apple.com/documentation/avfoundation/avassetreferencerestrictions/forbidall)。

- [Apple 自定义液态玻璃](https://developer.apple.com/documentation/swiftui/applying-liquid-glass-to-custom-views)、[分栏](https://developer.apple.com/documentation/swiftui/navigationsplitview)、[控制中心与共享 Intent](https://developer.apple.com/documentation/widgetkit/creating-controls-to-perform-actions-across-the-system)、[WidgetKit 更新约束](https://developer.apple.com/documentation/widgetkit/keeping-a-widget-up-to-date)。
- [Vision 识别](https://developer.apple.com/documentation/vision/vnrecognizetextrequest)、[本机句向量](https://developer.apple.com/documentation/naturallanguage/nlembedding/sentenceembedding(for:))、[Core Spotlight](https://developer.apple.com/documentation/corespotlight/cssearchableindex)、[本机认证](https://developer.apple.com/documentation/localauthentication/lacontext)、[目录授权](https://developer.apple.com/documentation/uikit/providing-access-to-directories)。
- [Notion Markdown](https://developers.notion.com/guides/data-apis/working-with-markdown-content)、[创建页面](https://developers.notion.com/reference/post-page)、[flomo URL Scheme](https://help.flomoapp.com/advance/api.html)。针对 Notion 的请求指定 2026-12-01、markdown_version v2。flomo 只打开填写内容的应用，飞书和 Apple 备忘录走系统分享，由系统和对方应用决定是否可用。
