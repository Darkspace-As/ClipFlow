# 摘存 · ClipFlow

面向 iPhone 和 iPad 的原生内容剪藏工具。把分享、网页、选中文字、截图和文件整理为可搜索的本机资料与可带走的 Markdown 归档。

**平台广度开发分支 `feat/clipflow-platform-breadth-first`，最低 iOS / iPadOS 17。** 从重构分支的 `74d4e0c` 接续。新界面使用收藏、分类、搜索和独立收录按钮，iPad 增加分栏。当前重构通过 Linux Swift 核心回归，未用 Xcode 编译，也未生成新版 IPA。参见[重构范围](docs/rebuild/PRODUCT_SPEC.md)、[状态表](docs/rebuild/STATUS.md)、[本轮验证](docs/rebuild/VALIDATION.md)与[接手说明](docs/rebuild/HANDOFF.md)。

## 产品化进度

[任务看板](docs/PROGRESS.md) · [构建与签名](docs/BUILD.md) · [真实内容等级](docs/PLATFORM_MATRIX.md) · [已知问题](docs/KNOWN_ISSUES.md) · [下一步](docs/ROADMAP.md)

原有 120 个来源与新清单合并后共有 129 个入口，其中 80 个有 L2 样本证据，42 个部分可用或仍待确认，7 个受外部条件限制。以能保存并恢复可读内容的单项样本作为 L2 依据。下列旧记录中的直连次数、链接识别和元数据统计不能换算为 L2。

<details>
<summary>此前 120 项的分批验证记录与限制</summary>


粘贴或分享作品链接即可自动识别，首页保持原有导航。2026-12-25 已登记 120 项，116 项接入网页提取，4 项仅接收主动提供的材料。116 项通过样本解析与核心库归档。其中 90 项主样本有 Swift 直连记录，另有 5 项原页 HTML、18 项历史原站 HTML 和 3 项浏览器 DOM 回放。52 项通过样本仅取得简介等部分内容。文本回放、选文与主动输入单列。微信视频号、朋友圈、QQ 空间和 Discord 仍缺本人授权样本。详情见[平台登记表](docs/platforms/PLATFORM_REGISTRY.md)、[字段矩阵](docs/platforms/COVERAGE_MATRIX.csv)、[限制与降级](docs/platforms/LIMITATIONS.md)和[复核步骤](docs/platforms/BREADTH_FIRST_PLAN.md)。

按平台统计，98 个来源至少有一种内容经过 Swift 直连、保存、重开与 ZIP 恢复，18 个仅有回放。本轮[猫途鹰中国站景点](https://www.tripadvisor.cn/Attraction_Review-g297463-d508982-Reviews-Wuhou_Memorial_Temple-Chengdu_Sichuan.html)取得武侯祠地址、外文名、分类和 10 张展示图。[NGA 活动](https://nga.178.com/misc/event/20260305reverse/index.html)取得 6 条公开规则。详见[本轮记录](docs/platforms/EDITION_CHECKS.jsonl)。

NGA 论坛帖、小黑盒论坛帖、百度知道问答、Dribbble 设计稿、Trakt 影视详情、CodePen 作品、Yelp 商户及 eBay 商品仍需验证直连。八种[补充内容](docs/platforms/FORMAT_INPUTS.tsv)与主类型分别统计。[此前复核](docs/platforms/DETAIL_CHECKS.jsonl)的 Wikipedia 英文词条直连只核对了 36 张配图引用，Trakt 更新文章恢复 6/6 张图片。

[此前 27 项检查](docs/platforms/PAGE_CHECKS.jsonl)中未新增直连通过。米游社取得了一份新的桌面浏览器 DOM。另用留存样本核对小黑盒等七类作品和 Trakt 更新文章。9 例均通过已加载网页入队、预览、保存、重开和 ZIP 导入，图片只核对引用。详见[验证记录](docs/rebuild/VALIDATION.md)。

[此前公开链接与图片复核](docs/platforms/MEDIA_CHECKS.jsonl)记录 23 次 Swift 页面请求，未增加正文直连通过数。米游社滚动前缺 3 张图，应用现在会显示未加载位置数，保留已取得的正文。用可访问的公开图片链接实际下载，在 5 个回放来源完成 23 个文件的 ZIP 导出、独立恢复和逐字节核对。详见[矩阵](docs/platforms/COVERAGE_MATRIX.csv)末三列。

[前轮新作品](docs/platforms/PROVIDER_CHECKS.jsonl)覆盖 18 个平台的 21 个新地址，未新增可直连正文。七类作品支持按同页 JSON-LD 引用定位目标，新增腾讯新闻失效页识别。Trakt 单片与整剧简介可选接入，默认关闭，临时查看数据不进入归档。见[官方接口限制与配置](docs/platforms/LIMITATIONS.md)和[验证结果](docs/rebuild/VALIDATION.md)。

快手短视频已在一份历史移动页中恢复作品说明、作者、时间、封面引用和原链接。本轮新增的体育视频短链提示作品未找到，视频与音乐未下载。若有权保存的内容只有文字或附件，可从“导入”选择“本人提供的内容”，指定上述四个来源之一。TXT、MD 按纯文本收录，原件随 ZIP 导出。不会访问私密页面或跟随附件里的链接。

可以粘贴 [AllTrails 公开嵌入链接](https://www.alltrails.com/widget/trail/canada/british-columbia/dunn-peak)或含该地址的分享代码，保存可核实的路线简介、区域与类型。普通路线详情页仍受限，嵌入页也可能因地址检查失败而暂不可用。路线轨迹需另行导入。[腾讯视频移动分享页](https://m.v.qq.com/x/m/play?vid=p3353dbvy6v)可保存标题、上传者、上传日期、封面与作品链接。样本没有可用的作品简介，未下载视频。

如果已有合法保存的原站 HTML，可直接导入文件。应用会识别文件声明的来源，保留原件，无法判断时可从已有条目的来源页补充 HTML。仅需离线导入时关闭图片下载。公开订阅支持按作品匹配 Product Hunt 发布说明与 Medium 作者文章。喜马拉雅可粘贴公开播客的专辑地址，例如[毛朋友电台](https://www.ximalaya.com/album/53996048)，自动核对 RSS 频道后保存专辑简介、作者和可用封面，不下载音频。单集链接仍按具体页面处理。LOFTER 可从公开专题提取导语、分节和作品链接，个人帖可能需要登录。微博公开头条文章和网易号移动文章已验证正文与多图直连。TikTok 样本可直接收录作品说明、作者、时间、原链接和封面，没有下载音视频。快手短链实测可跳转并取得作品 ID。样本提示作品未找到时，单链接的有效分享附文可保留为预览标题，正文状态单独标明。Chiphell 和雪球新增历史首楼及单帖 HTML 导入验证。仅当来源提供真实图片文件后才能离线看图。Behance 项目、贴吧、QQ 音乐专辑、CodePen 作品说明与 TripAdvisor 景点地址已验证对应历史 HTML 文件导入，网页直连仍未通过。

可从「导入」选择 GPX 1.1 单路线或单轨迹，也可选择 KML 2.2 的单条折线路线。8 MiB、10 万点以内的有效文件可在本机生成点数、分段与估算距离。文件有对应的 AllTrails 导出标记时归到该平台。摘要不显示坐标，原文件随 ZIP、备份和用户选择的归档一起保存，分享前请确认位置隐私。

遇到只显示登录提示或空页面的链接，可在收录页点「导入 → 原文网址与选文」。单独填写原帖网址，粘贴有权保存的文字。来自转载或介绍页时可再填摘录出处，也可附上 PDF 或多张图片。截图可单独标记。主动选文只创建一个本机任务，保留文字内的网址，预览中会注明非全文。在来源与补采页，符合条件的公开单帖可用临时浏览器打开，手动提取正文或只保存选中段落。需要 Safari 登录态时请在 Safari 本身分享可见内容。

无公开网址时，可在「导入 → 本人提供的内容」选择微信视频号、微信朋友圈、QQ 空间或 Discord。可以只提供文字、只选本机附件，也可以一起保存。不请求文字内的网址，不读取账号或邀请。来源由本人指定。此入口已做模拟测试，未用本人私密材料验收。

[最近 30 项复查](docs/platforms/ROUND_CHECKS.jsonl)新增腾讯视频和 Google Maps 两份真实浏览器页面回放。另有 8 份原站公开文本投影经分区解析，1 份雪球公开 PDF 直连并按字节恢复，均单列部分可用。[前轮的 17 个主动输入](docs/platforms/SHARE_CHECKS.jsonl)保留原证据，选文、转载、手动输入均不计入自动提取。

</details>

## 改造前的基线与历史验证

已实现原生 App 与分享扩展、公开页面提取、Safari 当前页面预处理、图片 OCR、收件箱与版本快照、搜索、目录和 ZIP 往返。115 有正式接口适配代码和可替换的测试服务，尚未完成真实授权及上传验收。社交平台按可访问输入逐项提取，未验证完整平台覆盖。测试范围见[验收记录](docs/ACCEPTANCE.md)。

[3e01cab 原生构建与 UI 测试通过](https://github.com/Darkspace-As/ClipFlow/actions/runs/51641732549/job/159625822694)。Xcode 26.6 构建了主应用、分享扩展与 UI 测试。分享扩展原有的两条并发警告已消失。iPhone 17 Pro 模拟器上通过了文本收件、预览、保存、重启与重读。Linux Swift Release 联网回归通过 53 项。上轮小黑盒 8 个固定地址经三轮 macOS WebKit 复测，每轮取得相同的 6 篇。小红书已验证两层回复与评论配图。酷安样本仅见评论计数，两站真实分页均待验证。设备分享、OCR 和 115 真实授权仍需验收。

## 旧版 iPhone / iPad 候选 0.1.0（1），不含本轮改动

[下载完整交付包](https://github.com/Darkspace-As/ClipFlow/actions/runs/51641732737/artifacts/17790399397) · [仅下载 ClipFlow-unsigned.ipa](https://github.com/Darkspace-As/ClipFlow/actions/runs/51641732737/artifacts/17790923308) · [构建记录](https://github.com/Darkspace-As/ClipFlow/actions/runs/51641732737) · [签名与复测说明](docs/DEVICE_CANDIDATE.md)

**未签名，不能直接安装。** 已从 [3e01cab](https://github.com/Darkspace-As/ClipFlow/commit/3e01cab3867475d46689eee0d58956826e2cdbd0) 构建 Release 真机包，主应用与扩展均为 iOS 设备平台，需用各自匹配的描述文件重签并授权同一 App Group。完整包包含 IPA、SHA256SUMS、BUILD-INFO 与 INSTALL.txt。下载需登录 GitHub，保留 30 天，至北京时间 2027 年 1 月 24 日凌晨 2 时 24 分。115 待配置，本机功能可以独立测试。

## 启动

直接打开已提交的 `ClipFlow.xcodeproj`，选择共享 scheme **ClipFlow** 和 iPhone 或 iPad 模拟器。无需额外工程生成工具。需要支持 Swift 6.0 的 Xcode 和 iOS SDK。仓库 CI 实测使用 Xcode 26.6。SDK 与编译器支持时，iOS 26 的保存按钮使用原生玻璃效果，减少透明度和旧系统使用标准按钮。

第一次构建需要访问 Swift Package 依赖。以下命令在 macOS 仓库根目录执行。

```sh
git switch feat/clipflow-platform-breadth-first
# 干净检出且没有 Config/Local.xcconfig 时，生成未签名设备包并运行模拟器 UI 用例
bash Scripts/check-apple.sh --ipa --ui
xcodebuild -list -project ClipFlow.xcodeproj
xcodebuild -project ClipFlow.xcodeproj -scheme ClipFlow \
  -sdk iphonesimulator -destination 'generic/platform=iOS Simulator' \
  -configuration Debug -derivedDataPath DerivedData CODE_SIGNING_ALLOWED=NO build
swift test
```

### 签名与共享

在 Apple 开发者账户为主应用、.Share 分享扩展、.Widget 小组件和同一个 App Group 配置能力。复制下列格式到本地忽略的 `Config/Local.xcconfig` 并替换示例值。三个目标继承项目配置，检查 Signing & Capabilities。仓库默认标识仅用于开发。未指定团队或 115 凭据。

```xcconfig
BASE_BUNDLE_ID = org.example.clipflow
CLIP_GROUP = group.$(BASE_BUNDLE_ID)
DEVELOPMENT_TEAM =
DRIVE_APP_ID =
```

- 真机将 BASE_BUNDLE_ID 换成注册的标识，DEVELOPMENT_TEAM 填入开发团队 ID。两个扩展自动追加 `.Share` 和 `.Widget`。小组件需要 Data Protection 的 NSFileProtectionComplete。CLIP_GROUP 需与已注册的组完全一致。
- 共享空间不可用时主应用会提示仅本机运行，仍可测试粘贴、文件及恢复。分享与快捷指令需要正确配置共享空间。修改标识前先导出已有资料。
- 115 需要[正式接入条件](docs/STORAGE_115.md)。应用不需要 AppSecret 或 Python。不要把账号、令牌或签名文件放进仓库。

### 选用 iCloud 同步

默认构建不申请云盘权限。本机收录、播放和 ZIP 恢复均可独立使用。要验证跨设备同步，请为主应用注册并启用 iCloud Documents，关联已授权的容器及描述文件。在 `Config/Local.xcconfig` 增加下面两行，将第一行改成自己的实际容器标识，保留原 App Group。

```xcconfig
CLIPFLOW_ICLOUD_CONTAINER = iCloud.<已注册的容器标识>
CLIPFLOW_APP_ENTITLEMENTS = Config/ClipFlow-iCloud.entitlements
```

使用相同账号和容器的设备分别在「设置 → 数据连接 → iCloud 云盘同步」确认开启。先用独立测试库，确认历史版本、私人笔记、导入照片和其他附件都允许传输。网页图片需另行开启。「同步分类定义和智能筛选」也需按账号单独确认，包含名称、条件、关键词、隐藏状态和已同步定义的删除记录。可在冲突列表选版、为重名定义换名或恢复已删除定义。收藏回收与永久删除只影响本机。账号变化后需重新同意。云端写入、系统上传确认与另一设备取回分别核对。真实签名和双设备验收尚未执行。

## 第一次剪藏

1. 从分享面板选择「摘存」。iPad 分屏时，主应用会在前台监听新收件，也可在「收录」下拉刷新。手动输入时，点独立加号，在收录框粘贴 [W3C 测试文章](https://www.w3.org/Provider/Style/URI.html)。Safari 可同时提供当前页面和选中文字。普通分享链接不会携带登录状态。主应用支持一次加入多条链接。快捷指令可搜索「将链接或文字加入摘存」。
2. 打开摘存后，已完成提取的预览可以先保存，其他任务继续排队。设置可切换图片和评论模式。文件入口可选多图、截图、TXT、Markdown、HTML、PDF、本机视频和字幕。原始图片保留，识别结果可编辑。只导入有权保存的材料。
3. 点入预览，核对缺失、标题、收藏夹、标签和用户补充，再保存到本机。断网重启后到「搜索」查找。默认重新采集会另存快照，同一条目可在阅读页切换保存版本。
4. 在「来源、版本与补采 → 校验离线内容」核对正文、原评论和本地附件。若本机附件丢失，可用同一版本的单篇 ZIP 补回，已存在的文件不会被覆盖。阅读页可导出 Markdown 目录或 ZIP。恢复时，从「文件」单独分享一份摘存 ZIP 给摘存，在收件箱确认「校验并恢复到本机」。也可从「收录 → 导入 → 恢复单篇、批量 ZIP 或单篇目录」选择原件。
5. 配置 115 后在设置中扫码并选定目录。在预览时勾选上传或从阅读页排队。任务页可暂停、重试与取回核验。重新扫码后请确认目标目录并重新排队，旧任务不会沿用新授权。上传会包含笔记、标签、来源参数及实际附件，请先确认范围。

从「文件」用摘存打开 Markdown、TXT、PDF 或摘存 ZIP。应用会先复制到收件箱，原件保持不变。直接打开、拖放或分享的 ZIP 需要在收件箱确认恢复。若同一快照的本地文件缺失，可在单篇 ZIP 上选择「只补回缺失附件」，保留已有附件和个人笔记。

普通导入时，可在「照片、视频、Markdown 等文件」一次选择 Markdown、配图和配套附件。富文本预览可点开本地图片。支持同名唯一的相对图片引用，例如 `![图](assets/夏%20日.png)`。远程图片只保留链接，未匹配的会提示，原始 Markdown 与所选图片随归档保存。

多选可导出或归档到 115。收藏页的「视图与筛选 → 导出 Markdown ZIP」可导出当前列表、文件夹筛选结果或全部可见收藏。解压后打开 index.md。整批恢复可直接选择原始 ZIP，支持旧版编号目录包。只恢复一篇时选择解压后对应文章的目录。恢复前会校验全包，已有收藏不会因重复导入覆盖本机笔记。需要保留所有版本和隐藏记录时使用整库备份。

### 新界面与归档

- 「分类 → 管理分类」可建立空文件夹、标签组和智能筛选。各分类的布局与排序可单独设置，也能恢复默认值。删除分类定义保留原收藏及标签。「批量改名与恢复」可预览文件夹或标签及其下级路径的影响范围，含归档，跳过隐藏与回收站。中断后回到此处继续，完成后可恢复最近一批。
- 「阅读 → 编辑收藏」可写卡片简介，并从当前版本已落盘的图片选封面。简介可搜索。选封面只改卡片排列，图集、附件和正文保持原顺序。换到不含该附件的版本会回退到默认预览。
- 「设置 → Magic Button」支持工具栏、自由悬浮和左右贴边。按住拖动可调位置，长按松开可展开菜单。每个场景可以分别设定手势、四个动作槽和菜单模块。进入正文编辑后只提供草稿相关操作。
- 「阅读 → 更多」可朗读正文或加入播放队列。打开本机视频后点播放。设置中的「阅读与播放」可调整声线、语速、进度环及恢复开关。恢复条目不会自动播放。打开「本地视频频谱」后，播放已导入的单音轨视频时可查看首声道的 16 个频带。默认关闭，低电量或离开播放界面时暂停分析。
- 「设置 → 情景模式」显示摘存专注过滤器和自动条件。系统专注模式添加过滤器后，可指定遮挡、夜间、节省流量或参与条件组合。手动情景优先。回到前台时短暂遮挡，读取失败时保留上次生效的过滤器。

- 侧栏进入回顾、统计、星标、图库、摘录、回收站、自动化和设置。长按收藏即可整理，详情页用浮动工具条切换目录、排版、摘录和沉浸。收录框输入 `/` 可查看命令。支持同一收藏的个人编辑保护和版本切换。
- 设置按外观浏览、阅读播放、收录整理、快捷自动化、数据连接、帮助关于分组。剪贴板主动检查、系统搜索、组件共享、自动备份和 URL 调用默认关闭。允许 URL 调用后，存入操作仍需要本机钥匙串令牌。
- 单条和批量导出含 Markdown、真实本地附件和校验清单。新版单条格式为 v2，仍可读 v1。整库备份另含全部版本、回收站和个人资料。**备份是明文 ZIP，请妥善保管。** 恢复保留已有数据。更多边界见[格式说明](docs/ARCHIVE_FORMAT.md)。
- 通过文件选择器手动写入 Obsidian 或 iCloud Drive 副本需要可写目录，独立于上述同步。Notion 需要自行授权，flomo、备忘录、飞书仅交接给目标应用。连接验收状态见[状态表](docs/rebuild/STATUS.md)。

### 国内分享链接

- 抖音支持移动分享页、短链和无查询参数的作品直链。图集按页面给出的顺序保存。视频保留说明、作者、封面与作品页链接。评论默认关闭，选择「前 N 条」后才会读取页面附带的结构化评论。「当前可见」只读已加载的评论节点。
- 小红书移动分享页支持当前笔记正文、作者、时间、按序展示图和页面附带的部分评论及回复。实测一条九图笔记可离线恢复。仅限 App 查看或失效的短链保留来源和已确认的内容编号。
- 酷安公开动态和长图文可保存正文、作者、日期原文、封面、文内图片与头像。两篇长图文已实存 9 张和 27 张正文图。需要扫码的动态只能保留来源。来源显示的评论总数与实际取得的评论分开统计。
- 小黑盒原始链接常返回脚本外壳。未取得正文时，可主动点「加载小黑盒原帖并提取正文」。网页要求验证时停止自动尝试。在预览或阅读页点「打开原网页并手动提取」，等长文或图文出现，展开正文并滚动到需要的图片，点「提取全文」。应用会核对原帖编号，等正文与图片列表连续稳定后新建预览。若评论区需登录或过大，页面会优先保留可读正文，并注明缺失。仍在加载时保留原请求，临时中断最多自动重载一次。仍未成功时可点「重新加载原帖」。作者、主页、发布时间按页面提供的内容保存，缺少年份或时刻时保留时间原文。这个入口也支持小红书、酷安的部分来源，使用单独的临时网页会话。
- 预览里可用「为此链接补充 HTML，另建预览」选择自己有权保存的 UTF-8 网页，原任务保留。也可在 Safari 打开能阅读的页面再分享，或导入截图进行识别。分享附文、用户补充与原文分开展示。
- 只有实际保存的图片能离线打开。页面显示的评论总数与已取得的条数分开统计。各平台的[样本和限制](docs/CAPABILITIES.md)列出真实结果。

### 补采失败图片与评论

在预览或阅读页找到「补采」。以下操作都会另建收件箱预览，确认保存后生成新版本，保留旧快照与个人资料。临时副本会额外占用磁盘空间。

- **失效图片**　点「重试并更新失效图片」。旧链接仍失败时，会读取同帖公开页面，核对图片角色和文件标识。也可以自行打开原网页，选择「用本页更新失效图片」。无法唯一对应的图片会提示失败，已经保存或主动跳过的附件不会重下。
- **公开评论**　在设置开启评论，选择「从原文补采评论与回复」。小红书和酷安的「前 N 条」「授权内继续」可跟随原帖明确提供的公开评论下一页链接，默认含首页最多 3 页，可设置 1 到 8 页。有经核验的后续链接时，点「继续上次评论分页」。没有可靠链接就停止。目前实测公开页面未提供这种链接。
- **已展开的楼中楼**　小红书、酷安有原帖编号且已开启评论时，可在临时网页逐次展开或翻页，点「添加本页评论」。在前 N 条或授权范围模式下，网页明确提供唯一可信的同帖翻页链接且未超预算时，可点「打开原帖提供的下一页」。检查页面后再次添加。核对新增与重复条数，再点「合并到新预览」。提交前仅临时保留，关闭即丢弃。合并有编号的文字或图片评论，重复编号保留旧文。来源明确标出的回复对象优先于按位置推定的主楼。阅读页和 comments.md 分别显示实取与来源回复数。
- **保存过的网页**　选择「从同帖 HTML 补采评论」，可选多份含同帖编号或规范网址的 UTF-8 HTML，每份最大 5 MiB。「当前可见」只取页面节点。「前 N 条」还可读小红书文件附带的同帖评论。导入时不运行脚本、不跟随分页链接。开启图片保存后会请求已识别的配图。酷安仅返回总数或引导打开 App 时，无法从这些提示恢复评论。

## 验证与开发

在 Xcode 选择 ClipFlow scheme，启动 iPhone 模拟器，按 ⌘U 执行 ClipFlowUITests。它会录入并保存一条仅含测试数字的本机快照，终止并重新启动应用后检查阅读页标题。请在专用测试模拟器运行。

在 macOS 或带 Swift 6.1 和 zlib 开发文件的 Linux 运行 `swift test`。实际网络测试单独启用，不将文章内容提交到仓库。

```sh
CLIPFLOW_LIVE=1 swift test
# Linux Swift 6.1 的跨进程重启验证
bash docs/verification/restart.sh
# 仅在确认有权保存公开材料时显式启用图片和前 N 条评论
CLIPFLOW_IMAGES=1 CLIPFLOW_COMMENTS=first bash docs/verification/pages.sh 'https://xhslink.com/o/3XsMXiGpArk'
# 三个独立进程验证图片、评论补采和 ZIP 恢复
CLIPFLOW_REPAIR=images bash docs/verification/pages.sh 'https://www.coolapk.com/feed/75606989'
CLIPFLOW_REPAIR=comments bash docs/verification/pages.sh 'https://xhslink.com/o/3XsMXiGpArk'
# 提交同帖 HTML 后删除临时文件，重启并核对评论、楼层及配图
CLIPFLOW_REPAIR=html bash docs/verification/pages.sh 'https://xhslink.com/o/3XsMXiGpArk'
# 模拟旧地址不可用，等待 75 秒后重新读取实际笔记，检查展示图地址是否轮换及保存
CLIPFLOW_REPAIR=rotated bash docs/verification/pages.sh 'https://xhslink.com/o/3XsMXiGpArk'
# macOS 上通过临时 WebKit 会话复测八条小黑盒样本、静态图片，以及酷安和小红书评论区
CLIPFLOW_WEBKIT_LIVE=1 swift test --filter RenderedPageTests
```

|文档|内容|
|---|---|
|[产品范围](docs/PRD.md)|优先级和交付标准|
|[工程结构](docs/ARCHITECTURE.md)|数据目录、隐私与依赖版本|
|[适配能力](docs/CAPABILITIES.md)|逐来源样本、日期和实际限制|
|[归档格式](docs/ARCHIVE_FORMAT.md)|清单、附件与导入边界|
|[115](docs/STORAGE_115.md)|授权、传输与验收条件|
|[验收记录](docs/ACCEPTANCE.md)|已运行的检查和待测风险|
|[接手说明](docs/HANDOFF.md)|分支、阻塞与下一步|
|[第三方许可](THIRD_PARTY_NOTICES.md)|随 Apple 应用使用的 Swift Package 许可|
