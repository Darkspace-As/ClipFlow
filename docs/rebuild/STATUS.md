# 重构覆盖记录

**广度优先接续** · 从 `74d4e0c` 转到 `feat/clipflow-platform-breadth-first`。当前优先 F01、F02、F03、F15，保留既有重构与全部未完成项。原分支阶段记录见下文。

2026-12-25，基线 `953d224`，本轮接续 `aa42caa`，功能提交截至 `a6240a4`。可用材料为[任务正文](PRODUCT_SPEC.md)里的 18 个功能域与 14 条关键行为。独立执行文件、224 条原编号规格、逐图 CSV 和 75 张图缺失，原编号与“图示、入口、整合、既定”分类均外部阻塞。原条目已核对 **0/224**，原图已核对 **0/75**。[索引](SCREEN_TRACEABILITY.csv)仅有列名。这里的域与行为编号沿用本次消息，不换算成 224 条的完成比例。

状态按最小能证明的范围填写。“已有可用”表示沿用有历史证据的路径，“需要重构”表示旧实现存在明确缺口，“缺失”表示未实现，“实现中”表示已有部分行为，“已实现待验证”表示代码已接入但未在所需平台运行，“已验证”只覆盖引用的具体检查，“外部阻塞”注明所缺条件。Swift 测试证据对应 Tests/CoreTests 下同名文件。路径默认在 App 或 Sources/ClipCore 下。详见[验证](VALIDATION.md)。

|编号|状态与已经接入的行为|实现位置|证据和未完成项|
|---|---|---|---|
|F01 收录队列|已有可用的共享收件、附件冻结和预览。新增四个本人指定来源的无网址收录（含 TXT、MD 纯文本和原件恢复，仅合成验证）、独立网址与选文、转载出处、选文附件、手动、粘贴、相机、批量书签、默认位置、仅链接、暂停重试、自动打开，已实现待验证|IntakePage、ClipFlowApp、Sources/Intake/Inbox、Share/ShareViewController|PipelineTests、RebuildTests、80 文件回调、即时失效文件 URL、Safari 字段和取消已模拟验证。缺实机后台唤醒、相机、照片权限、进程终止时序|
|F02 平台解析|实现中。[地区版本和专题](../platforms/EDITION_CHECKS.jsonl)新增武侯祠景点资料卡与十张展示图、NGA 公开活动规则两类直连。论坛帖仍限历史样本。见 PublicDetails、ProviderTests。[此前新作品与接口](../platforms/PROVIDER_CHECKS.jsonl)在 18 个平台试取 21 个新作品，直连新增 0。七类作品同页结构化引用与临时 Trakt 简介通过构造测试，实际接口未配置。腾讯新闻失效页已隔离复查。[新链接与图片复核](../platforms/MEDIA_CHECKS.jsonl)涉及 23 条页面地址，新增正文直连 0 项。前轮 5 个回放来源通过 23 个图片文件的联网下载与独立恢复。[上一轮 27 项复核](../platforms/PAGE_CHECKS.jsonl)未新增直连。9 例已加载网页入队和恢复通过，其中 1 份新取桌面 DOM、1 份历史实页 DOM 再投影、7 份历史 HTML 离线投影。[120 项逐平台状态](../platforms/COVERAGE_MATRIX.csv)记录 116 个网页提取入口与 4 个主动提供入口，116 个样本完成核心库闭环，90 个主样本 Swift 直连，26 个主样本为原页 HTML、历史原站 HTML 或 DOM 回放。[分类型复核](../platforms/FORMAT_CHECKS.jsonl)新增知道日报、Dribbble Stories、CodePen Radio 简介直连，实存 13 张图片。[社区与作品复查](../platforms/PUBLIC_CHECKS.jsonl)新增 Yelp 社区指南图片 7/7 和 eBay 社区首帖及 4 条回复。[链接复核](../platforms/LINK_CHECKS.jsonl)新增 Vimeo 作品资料直连和小黑盒公开游戏页直连，实存图片分别为 1/1、12/12。[原作品复核](../platforms/DETAIL_CHECKS.jsonl)新增 Wikipedia 词条正文和 Trakt 单篇更新文章直连，前者图片未完成，后者恢复 6/6 张图片，影视详情仍属历史回放。跨类型直连 98，18 个仅回放。百度问答、Shot、Pen、Yelp 商户和 eBay 商品的字段增强通过隔离回放和独立文件导入，五类直连未通过。小黑盒论坛仍为 DOM 回放。Publication 分开处理文章、播客和原作品。米游社移动片段转公开文章路径，Reddit 附加核对社区和公开作者资料，百度指定回答与观察者网增加同作品可见页补采入口，待实机验证。剩余 4 项仅本人提供，未作 iOS 端到端验收。微博头条文章直连实存 11/11 图片。QQ 音乐专辑、CodePen 作品说明、TripAdvisor 地址仅验证历史原站文件。PublicFeed 支持 Product Hunt、Medium 和喜马拉雅公开播客专辑直连。[移动页复核](../platforms/MOBILE_CHECKS.jsonl)新增网易号文章直连和 3 张图片恢复。快手分享附文可作预览标题。[作品复核](../platforms/CAPTION_CHECKS.jsonl)从历史移动原页取到 56 字说明，隔离浏览器另复核 52 字预处理结果。新增观察者网署名和日期、百度知道答主和回答日期、Reddit 旧首帖时间。均未升级直连。TrailFile 支持 GPX 1.1 和 KML 2.2，均已验 AllTrails 标记文件的原件恢复，普通详情页仍受限。[嵌入页复核](../platforms/EMBED_CHECKS.jsonl)新增两条 AllTrails 公开路线简介直连，复测时地址检查中止。腾讯视频移动作品资料和封面直连通过。LOFTER 公开专题实存配图 24/24，贴吧新增历史首楼文件独立还原，Behance 历史原页独立导入保留署名、日期、说明及图片引用，TikTok 直连实存封面。快手官网原创公告与短视频分列。Chiphell 首楼和雪球单帖的历史 HTML 均已独立导入、搜索和还原。快手两条短链取得 ID，未取得正文。多卡片和 Discord 单条消息仅模拟定位。见 BreadthTests、RotationTests、PublicFeedTests、SourceSnapshotTests 与[早期证据](../platforms/WORK_CHECKS.jsonl)。已验证腾讯视频、Google Maps 公开 DOM 回放，另有 8 份文本投影及 1 份 PDF 字节恢复。VisibleSections、PublicFiling、WebRoundTests 记录边界。实现见 PlatformRegistry、PlatformPage、RenderedPage、EmbedCard、WebAccess、SharedEvidenceTests 和 BreadthTests。dom/2.7 增加 WebKit 文档切换、取消与超时处理，等候正文稳定并隔离超限评论。酷安、小红书核对同级评论区、拒绝歧义楼层链接、跨任务防倒翻和重复楼层不占新增额度|Share/Preprocess.js、Domestic、PostCapture、CoolapkPage、RedNote、CommentPages、RenderedPage、Reader|[真实样本与离线回放](../CAPABILITIES.md)。小黑盒 5 份旧页面在两种浏览器中分别核对 99 段。新访问遇验证。小红书实取 4 主楼 8 回复，酷安仅计数。两站真实连续页尚无输入，构造测试通过。抖音与国际平台沿用既有记录|
|F03 内容数据|已验证旧数据读取、稳定身份、时间分离、去重策略、人工正文与快照绑定。增加个人简介与本机封面编辑|Model、Library、Reading、ReadingTools、Catalog、Archive|RebuildTests、ReadingTests 已验证字段冲突、全文搜索、ZIP 还原及跨快照回退。编辑界面待设备，结构化摘录定位仍缺失|
|F04 浏览|六种布局、筛选、多选与预览。分类、筛选、搜索各自保存布局、排序和窗口内滚动位置，封面流操作随实际布局切换|LibraryPages、Catalog、Appearance、Navigation|目录筛选已验证。独立上下文与滚动锚点已实现待验证，瀑布流跨列、横屏手势仍需设备回归|
|F05 整理|实现中。空间、分层文件夹与标签、合集、空文件夹、标签组、智能筛选、排序、隐藏、平台标签、归档与回收。新增子树改名、范围预览、中断继续和最近一批恢复|Organization、OrganizationManager、OrganizationRename、OrganizationRenameView、OrganizationBook、Catalog|OrganizationTests 已验证过期预览、已归档和私密范围、智能筛选联动、取消后重启、人工改动保护及分类整库恢复。UI 测试未执行，自动化规则和默认收录位置不随改名迁移|
|F06 搜索|已有可用的全文关键词与评论搜索。本机图片索引、语义补充、Spotlight、设置检索已实现待验证|SearchIndex、LibraryPages、Preferences、Navigation|RebuildTests 与断网搜索通过。Vision、NLEmbedding 可用语言、Spotlight 更新与撤销待设备。全量检索仍扫描内存，需大库性能验证|
|F07 阅读编辑|实现中。阅读/原网页、Markdown/文本、目录查找、段落位置、个人编辑、摘录、主题、常亮、沉浸、关联内容、归档下一篇|Reader、ReadingTools、Reading|ReadingTests 已验证编辑冲突、离线恢复及目录。锁屏或弹层中断时暂存同窗口编辑，进程退出后未存草稿不保留。视觉、位置与沉浸边界待设备|
|F08 播放翻译|实现中。图集、保存、分享、复制、翻译。统一队列支持本机视频和主动朗读、声线、语速、进度环、配色、控件与恢复。预览临时视频不入队|Playback、PlaybackSpectrum、PlaybackViews、Reader、ReadingTools|PlaybackTests 已验证本地资源约束、去重、恢复及文字边界。AVPlayer、音频路由、系统声线、翻译语言包待设备。已接入可选本机单音轨视频频谱，频带、采样时钟和静音已做核心测试，真实解码与显示待设备，后台持续播放未实现|
|F09 回顾统计|已实现待验证。随机、每日、往年今日、13 周与年度足迹、连续天数、排行、媒体统计|ReviewPages、ReviewStats|ReviewRuleTests 已验证闰年及跨夏令时计算。热力图动态字体、年度报告呈现待验|
|F10 自动化|已实现待验证。规则与模板、顺序、冲突、建议、未保存试运行、保存和历史运行、恢复|RulePages、Rules、Library|ReviewRuleTests 已验证试运行零写入、仅链接不请求、过期计划拒绝、恢复及保留后续编辑。界面交互待验|
|F11 Magic Button|已实现待验证。列表、阅读、多选、收录编辑、搜索、封面流、正文编辑分别配置。八向手势、自由移动、贴边、四个动作槽、菜单模块排序、预设、检索、分类拖入和收起策略|MagicCommands、MagicButton、Navigation、Reader、ReadingTools、Organization|MagicCommandsTests 已验证旧配置、方向选择、动作槽、编辑命令约束和窗口坐标。待验证系统手势、VoiceOver、拖放、分屏和键盘|
|F12 情景模式|已实现待验证。手动优先，系统专注模式的摘存过滤器可直接指定情景或加入排序条件。结合低电量、网络、耳机、外观和场景录制信号|Contexts、ContextSettings、FocusFilter、Navigation|FocusTests 和 RebuildTests 已验证优先级、超时、过期查询及退出。回前台短暂遮挡播放与分类弹层。系统注册、跨进程回调与遮挡待真机，无法阻止截图或保证覆盖系统弹层|
|F13 小组件|已实现待验证。七种 WidgetKit 入口、共享范围与外观、内容更新、配置刷新、清除、点击和隐私分离|Widget/ClipFlowWidget、WidgetSettings、Sources/Intake/WidgetProjection|WidgetProjectionTests 验证投影和清除。实际调度、锁屏、第三份签名、组件间独立配置待验或缺失|
|F14 系统入口|实现中。分享、前后台 App Intent、控制中心、收录框斜杠命令、URL 打开/搜索/存入、钥匙串令牌|SystemAccess、LaunchIntent、IntakePage、Widget、Catalog|RebuildTests 验证调用校验。操作按钮、轻点背面和辅助触控需用户在系统绑定快捷指令。备忘录仅系统分享|
|F15 导入导出|已验证 Markdown v2、v1 兼容、单条目录及 ZIP、批量 ZIP、笔记和评论分离、自写简介与封面相对链接。PDF 与分段长图已实现待验证|Archive、Library、LibraryBackup、ReadingExport、Reader|RebuildTests、PipelineTests、LibraryBackupTests、ReadingTests 和离线探针。长文图文分页仍需目视核对，独立分享卡模板缺失|
|F16 外部连接|实现中。保留 115、本机 Obsidian 目录、Notion 创建子页、flomo 草稿、备忘录与飞书系统分享|CloudViews、Outbox、FileConnections、NoteConnections、NoteTransfer|FileConnectionsTests、NoteTransferTests、115 模拟服务。真实授权与外部落地外部阻塞；飞书直接 API、微信读书入口和对象映射未核实或缺失|
|F17 数据保障|实现中。本机备份、自动轮换、分类与个人资料恢复。新增可选 iCloud Documents 双向交换、账户核对、独立网页图、前台变化检测、冲突选择和已上传缓存释放。115 队列独立|LibraryBackup、BackupPanel、ICloudExchange、ICloudSync、Config/ClipFlow-iCloud.entitlements|LibraryBackupTests、OrganizationTests、ICloudExchangeTests 已验证本机目录间传输、迟到的编辑、冲突、损坏恢复。真实容器、密钥链、下载占位、跨设备和系统缓存释放外部阻塞。分类定义可单独授权同步，已测试同名、编辑与删除冲突、缺失文件、迟到事件和恢复。收藏删除仍仅本机|
|F18 设置与适配|实现中。六组设置、主题、触感、诊断、外观恢复、动态字体、减少透明度与动效、分栏与键盘|Preferences、Appearance、Navigation、MagicButton|工程检查通过，UI 未运行。语言、切换图标、自定义侧栏、全局偏好恢复、跨设备布局与无障碍回归待补|

## 关键行为逐项核对

|原序号|结论及复测入口|
|---|---|
|1|已验证 touch 只动最近收藏时间、ignore 不变和幂等保存。App Group 收件时固化未来策略需设备验证。|
|2|已验证重采保留人工字段、绑定正文快照、并行改动冲突拒写。|
|3|已验证 200 字预览后仍能导出末尾。9 图限制只在卡片使用，待图集验收。|
|4|已有可用的失败预览、原文、重采、HTML 补充和来源保留；反馈入口在帮助页。|
|5|收件提交、重启已验证。后台快捷指令和界面状态待系统验收。|
|6|文件夹列数、图库列数、全局、阅读、组件外观及各分类的布局排序分开存储。待切换分屏与窗口还原。|
|7|代码按列表上下文和沉浸状态约束，待侧滑、回顾、单条打开回归。|
|8|已验证队列和进度的持久化。恢复、切换及打开视频均等候手动播放，待实机检查没有声音与画面自启。|
|9|已验证试运行零写入、历史范围与恢复、重复重试。网络状态未知时需先核对目标。|
|10|OCR 限本机文件，低电量中止识别。单独索引不导出。用户保存到正文的 OCR 文字会随归档导出，待设备验证。|
|11|已验证组件清除不改收藏。刷新配置和更新内容分开，实际时间由系统决定。|
|12|已验证 ZIP 相对资源、附件字节、整库关系及恢复。PDF 与长图全页完整性待验。|
|13|已在两个临时目录验证总开关、网页图和分类定义分别开关、精简版本升级、分类冲突与个人资料保护。iCloud 账号和 115 真传输均未执行。|
|14|已按功能接入控制和异常反馈，仍需全页面交互、权限取消、低磁盘和断电回归。|
