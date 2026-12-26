# ClipFlow 开发状态与成果记录

**暂时冻结 · 2026-12-26（UTC+8）**　|　[项目入口](../README.md) · [恢复路线](ROADMAP.md) · [上次验证记录](PROGRESS.md)

本页是冻结交接基线。冻结期间保留未完成实现、历史计划和用户数据。以本页和路线图解释旧文档中的阶段性结论。旧文档内的“继续”“触发候选构建”等操作说明不构成当前授权。

## 1. 恢复坐标

| 项目 | 冻结前核对结果 |
| --- | --- |
| 仓库与分支 | [Darkspace-As/ClipFlow](https://github.com/Darkspace-As/ClipFlow) · `feat/clipflow-platform-breadth-first`。版本 0.1.0（2），最低系统 17.0，处于产品化及 Apple 验收阶段 |
| 最新开发 HEAD | [82dec628865dae9ecef89d68a5d298d3c2a57b62](https://github.com/Darkspace-As/ClipFlow/commit/82dec628865dae9ecef89d68a5d298d3c2a57b62)，冻结整理开始时本地与远端一致 |
| 最后一次功能提交 | [9f85da2a314336912d8c26782a44d33e6da7e997](https://github.com/Darkspace-As/ClipFlow/commit/9f85da2a314336912d8c26782a44d33e6da7e997)，为外部文档交接增加等待上限和取消。紧随其后的 82dec62 更新说明 |
| 冻结提交定位 | 只更新 README、本页和路线图。用 `git log -1 --diff-filter=A --format=%H -- docs/DEVELOPMENT_STATUS.md` 取得首次加入本页的冻结提交 SHA。恢复时另核对实际 HEAD，无须回退 |
| 其他分支 | `main` 2c34f49 仅有初始说明，`codex/clipflow-ios-foundation` 953d224 保存旧工程，`refactor/clipflow-liquid-glass` 74d4e0c 保存重构阶段。均保留 |
| 本地保全 | 开始时一个工作树，无未提交、未跟踪或 stash 内容，无须另存补丁。未发现本地签名配置或当前 IPA。仓库外工作目录不属于交付物，不应整包上传 |
| 执行状态 | 持续开发已停。当前线程无活动目标，可见自动化列表为空。两个历史工作流只接受基础分支推送及手动触发，未禁用或修改。未授权自动恢复、合并、打包发布或商店提交 |

**中断位置**　主应用已接入外部文档接收，分享回调处理多种表示，收件箱可用单篇 ZIP 补回缺失文件。最新实现尚未通过 Apple SDK 类型检查、设备安装或系统分享。解冻后从 [P0-01](ROADMAP.md#第一阶段恢复与构建) 开始。

## 2. 目标及需求沿革

1. [原始产品范围](PRD.md)要求独立的原生 iPhone/iPad 剪藏中心。支持链接、已加载页面、选文、图片和文件，保留作品身份、出处、作者、时间与真实评论。预览后本机保存，断网可读、可搜、可导出，最终用 115 归档并取回。无需常驻后端。
2. 基础工程阶段先做系统分享、Safari、Vision、持久任务、归档和 115。优先国内来源及国际社交视频，曾集中处理动态网页、图片、楼中楼和分页。保留[来源证据与限制](CAPABILITIES.md)和[旧设备候选记录](DEVICE_CANDIDATE.md)。
3. [原生重构](rebuild/PRODUCT_SPEC.md)扩展到 F01～F18 与 14 项关键行为，统一导航、主题、阅读、自动化、组件和数据保护。保留[逐域原记录](rebuild/STATUS.md)、[验证](rebuild/VALIDATION.md)和[交接](rebuild/HANDOFF.md)。独立交接附件、224 条原编号规格、75 张参考图及完整逐图索引未在仓库找到，[CSV](rebuild/SCREEN_TRACEABILITY.csv)只有表头。不能据此宣称逐条或逐图验收。
4. [广度阶段](platforms/BREADTH_FIRST_PLAN.md)确定中外各 60 个目标，按来源轮换，保留[原始矩阵](platforms/COVERAGE_MATRIX.csv)、[注册表](platforms/PLATFORM_REGISTRY.md)和[限制](platforms/LIMITATIONS.md)。在审计检查点 `bccbdf0` 后转向可安装、可阅读和可恢复。新旧清单合并到 129 个入口。49 个待确认项已有离线 HTML 回放，后续只有符合产品标准的独立证据才计入 L2。
5. 后续目标保持用户实际可用的 70～80 个常用平台。当前停止追求新增数量。保留[冻结前 README](https://github.com/Darkspace-As/ClipFlow/blob/82dec628865dae9ecef89d68a5d298d3c2a57b62/README.md)中的历次样本、配置和复现命令，以及[上一版路线图](https://github.com/Darkspace-As/ClipFlow/blob/82dec628865dae9ecef89d68a5d298d3c2a57b62/docs/ROADMAP.md)。

## 3. 能力清单

✅ 已完成并验证，限明确列举的路径与环境。🟡 部分完成。🔵 已实现但未验证。⚪ 尚未开发。🔴 存在问题或阻塞。功能域中不同子项分别标注。下表文件名省略了 .swift，主要位置为 [App](../App/)、[ClipCore](../Sources/ClipCore/) 和 [Intake](../Sources/Intake/)。测试名称对应 [CoreTests](../Tests/CoreTests/) 下的 *Tests.swift。

| 域 | 已有功能及实现位置 | 边界、证据和缺口 |
| --- | --- | --- |
| F01 收录 | ✅ Inbox、CaptureQueue、Library 支持链接与分享文本、附件落盘、批量、仅链接、预览、失败保留、重试和中断恢复。🔵 ClipFlowApp、IntakePage、ShareViewController 接入粘贴、可选剪贴板、相机、文件、Safari 选区、暂停、默认去向和保存后打开 | Pipeline、Recovery 与回调模拟。系统文件权限、扩展终止、相机及照片、多图、快捷指令冷启动未实测 |
| F02 来源 | ✅ 特定可读样本见第 4 节。🟡 PlatformRegistry、Sources、PlatformPage、Domestic、StructuredPost、RenderedPage、CommentPages、Recovery 支持来源规则、公开元数据、部分原评论和失败补采 | Rotation、Provider、SourceSnapshot 等含回放与构造样本。登录页、动态加载、时效地址、回复和游标仍受限制 |
| F03 内容 | ✅ Model、Library、Catalog、Reading 区分 URL、身份、时间、版本、评论、个人编辑和附件结果。去重可保留、更新时间或另存版本 | Rebuild、Reading 验证冲突与快照保护。🔵 编辑交互待验。⚪ 精确定位到原文范围的结构化摘录 |
| F04 浏览 | 🔵 LibraryPages、Navigation、Catalog 已接入列表、卡片、瀑布流、宫格、时间线、封面流、筛选、多选、上下文布局和滚动位置 | ✅ 目录筛选有核心测试。横屏、分屏、跨列顺序、手势和大字体仍需目视与操作验证 |
| F05 整理 | ✅ OrganizationBook、OrganizationRename、Catalog 支持层级文件夹和标签、空间、合集、标签组、智能筛选、隐藏、星标、归档、回收、范围预览和子树改名恢复 | Organization 测试。🟡 规则和默认收录位置未自动跟随改名，真实批量操作与同名冲突仍需 UI 验收 |
| F06 搜索 | ✅ 本机关键词、正文、评论和笔记检索。🔵 SearchIndex、Preferences 接入 Vision 缓存、语义补充、Spotlight 和设置检索 | 断网检索有证据。🟡 内存扫描的大库成本、可用语言、低电量暂停及系统索引撤销待确认 |
| F07 阅读 | ✅ Reading、ReadingTools、Reader 实现正文编辑保护、个人笔记与摘录、阅读块和目录。🔵 网页、Markdown、纯文本、查找、主题、进度、关联内容、常亮、沉浸及下一篇 | Reading 测试。🟡 同窗口可保留部分编辑状态，进程退出会丢失未保存草稿 |
| F08 媒体 | ✅ Playback 队列及恢复逻辑。🔵 PlaybackViews、PlaybackSpectrum、Reader 支持图集、保存分享、本地视频、主动朗读、语速、配色、进度、可选单音轨频谱、复制与双语查看 | Playback 测试覆盖状态机。真实解码、静音、路由、语音及翻译资源待验。⚪ 后台持续播放 |
| F09 回顾 | ✅ ReviewStats 日期、连续天数和统计计算。🔵 ReviewPages 随机、每日、往年今日、13 周及年度热力图、作者排行、媒体和年度报告 | ReviewRule 测试含闰日与夏令时。年度展示、足迹及无障碍待验 |
| F10 规则 | ✅ Rules、RulePages 支持模板、条件、顺序、冲突、建议、试运行、历史应用和撤回 | ReviewRule 验证试运行零写入、过期计划拒绝和保留后续修改。🔵 操作确认与恢复界面 |
| F11 魔法按钮 | 🔵 MagicButton、MagicCommands 按场景配置手势、动作槽、模块、预设、搜索、位置、收起和拖入 | ✅ MagicCommands 覆盖旧配置、命令范围、方向与坐标。手势冲突、键盘及 VoiceOver 未验 |
| F12 情景 | 🔵 ContextSettings、FocusFilter、Contexts 接入手动、专注、录屏、耳机、网络、电量及外观信号 | ✅ Focus 核心优先级、恢复、超时。系统注册、跨进程回调待验。遮挡不能保证阻止截图 |
| F13 小组件 | ✅ WidgetProjection 独立保存最小展示数据，内容、配置和清除分开。🔵 WidgetSettings、ClipFlowWidget 七类入口 | WidgetProjection 测试。🟡 实例间独立配置、锁屏保护、刷新时机和签名组待确认 |
| F14 系统 | 🔵 SystemAccess、LaunchIntent、ClipFlowApp、Widget 已接入 App Intents、控制中心、斜杠命令、URL 调用和外部文档打开 | ✅ 调用参数有核心校验。操作按钮、轻点背面、辅助触控依赖系统绑定。备忘录经系统分享 |
| F15 归档 | ✅ Archive、LibraryBackup、Library 支持 v1 兼容、v2、相对附件、单条目录及 ZIP、旧编号与索引批量 ZIP、独立库恢复和缺失附件补回 | Pipeline、Recovery、LibraryBackup。🔵 ReadingExport 的 PDF、分段长图未目视核对。⚪ 独立分享图模板 |
| F16 连接 | 🟡 CloudViews、OAuth115、Drive115、Outbox、FileConnections、NoteTransfer、NoteConnections 有实际客户端、本机 Obsidian 目录、Notion 子页、flomo 草稿、飞书与备忘录分享 | 🔴 115 及外部账号落地未验。测试存储、请求替身只能验证协议逻辑。⚪ 飞书直连、统一对象映射。微信读书接口待核实 |
| F17 数据 | ✅ LibraryBackup、BackupPanel 支持本机备份、轮换、关系与原件恢复。🔵 SystemAccess 应用锁，ICloudExchange、ICloudSync 可选双向交换、分类单独授权、图片策略、冲突和缓存释放 | LibraryBackup、ICloudExchange 测试使用本机目录。🔴 真实容器、同账号双设备、占位下载、锁和密钥链待验。删除仍限本机 |
| F18 适配 | 🔵 Appearance、Preferences、Navigation 已有六组设置、主题、触感、帮助诊断、动态字体、减少透明度和动效、分栏及键盘入口 | 🟡 视觉与可访问性待验。⚪ 完整语言切换、替代图标、自定义侧栏和全局偏好恢复 |

## 4. 平台、验证与交付边界

- [产品计数与样本明细](PLATFORM_MATRIX.md#产品计数)采用互不重复的 34 + 36 + 10 个来源，**80 个 L2、42 个部分或待确认、7 个外部阻塞**。前两者只对已记录的样本或入口成立。L0 是识别，L1 是资料，L2 是有阅读价值的本体，L3 为更完整的合法媒体与评论，L4 为获授权的深度能力。没有宣称任何来源全量可用。
- 四个主动提供来源为视频号、朋友圈、QQ 空间、Discord。虎嗅、懂球帝、Bandcamp 受页面或访问条件限制。YouTube、公众号、Reddit 等有补充类型、回放或选文记录，不能据此推断典型作品直连。酷安评论数不等于原评论，小红书部分回复不代表连续分页。小黑盒历史页面命中不保证动态网页可达。详见[逐来源限制](platforms/LIMITATIONS.md)。
- 冻结前的 [产品验证记录](PROGRESS.md)载明 Windows 与 WSL、Swift 6.1.2 下 Release 243 项通过，最后修改文件协调后另跑两项受影响用例及断网 Store 模拟。七个 Linux 进程实际获取 W3C 文章，后四个禁网，完成搜索、导出、独立恢复和重开，核对 17,729 字符与两张图片共 50,544 字节，包括补回一份缺失文件。只代表该样本与核心路径。
- [分享回调模拟](verification/share-transfer.sh)和文件协调、Store、描述文件、115 存储替身未调用真实系统分享或在线授权。平台夹具只验证对应字段。Swift 前端解析、工程成员检查和脚本语法检查不构成 Apple 编译。两个 [XCUITest 用例](../UITests/ClipFlowUITests.swift)覆盖保存后重开与空文件夹重启，本版尚未运行。
- 历史可核实的 [3f182fd 模拟器记录](https://github.com/Darkspace-As/ClipFlow/actions/runs/51633370192)及 [3e01cab 设备构建](https://github.com/Darkspace-As/ClipFlow/actions/runs/51641732737)属于旧工程。0.1.0（1）未签名，仅含主应用与分享扩展。[当时校验和与附件记录](ACCEPTANCE.md)未在本次重新下载验证。没有可确认的已安装版本、0.1.0（2）IPA、当前 UI 截图或正式发行记录。
- 本次冻结只做 Git 与源码抽查、既有记录核对、文档链接和差异检查。未重新请求平台、编译、执行测试套件、访问 115 或触发构建。

## 5. 工程与数据决策

- **应用边界**　[工程](../ClipFlow.xcodeproj/)含 ClipFlow、ClipFlowShare、ClipFlowWidget 和 ClipFlowUITests。SwiftUI 管理界面，Store 位于主执行器，Library 与 Outbox 各自串行保护业务状态。分享扩展只接收并提交任务，避免依赖短暂的扩展生命周期。Safari 用 [Preprocess.js](../Share/Preprocess.js)，普通链接没有 Safari 会话。页面提取使用 SwiftSoup，主动打开的原站动态页面另走隔离 WebKit。导入文件不交给浏览器执行。
- **持久化**　当前是 App Group 中的目录和 JSON，无 SQLite、Core Data 或数据库迁移脚本。共享容器不可用时走主应用独立目录，两区不自动合并。Inbox 暂存附件与 input.json，完成后改名发布，预览和中断标记支持重启。Library 按快照 UUID 保存归档，Personal 按条目 ID 保存编辑，正文覆盖绑定对应版本。Organization.json、Rules.json、RuleRun.json、WidgetProjection.plist 和 Outbox 另存。偏好使用 UserDefaults，本地 OCR 索引可重建。未来替换数据层必须先验证备份、迁移副本与回退。
- **可携带性**　[归档规范](ARCHIVE_FORMAT.md)定义 article.md、comments.md、personal.md、metadata.json、comments.json、manifest.json 和 assets/。清单校验大小、SHA-256、路径、引用与解压限制。单篇和批量导出服务于阅读迁移，整库备份保留历史、隐藏记录、回收站和整理关系。备份不应被视为账号、凭据或运行中任务的副本。
- **外部连接**　[115](STORAGE_115.md)使用无客户端密钥的扫码 PKCE、Keychain、令牌轮换、目录选择、普通与分片传输。Outbox 持久化任务与续传点，按授权和目录去重，远端核对 ClipFlow.zip 后提交 complete.json，再取回到独立资料区校验。分别记录采集结果、云端提交和取回核验。iCloud 使用可选 CloudDocuments 容器，独立于 115。用户未启用时不发送资料库。
- **依赖**　[包清单](../Package.swift)使用 Swift 6 工具链及 Swift 5 语言模式。SwiftSoup 2.15.1、ZIPFoundation 0.9.21 均见 [MIT 声明](../THIRD_PARTY_NOTICES.md)。Apple 使用 CryptoKit，Linux 另用 swift-crypto 3.12.3，传递依赖 swift-asn1 1.7.6。来源与修订见[锁文件](../Package.resolved)。仓库无整体许可证，发行前仍需核对实际分发依赖与隐私文件。

## 6. 界面规范与未清风险

手机保留收藏、分类、搜索与悬浮新增，星标、回顾、随机、统计、摘录、图库、回收站和设置由侧栏或次级入口访问。iPad 侧栏、列表和详情随窗口变化。Procut、Post Saver、Kepori、PicSeed 仅作体验参考。Liquid Glass 用于导航、浮动控件和弹层，旧系统及减少透明度使用回退。正文与媒体保证对比度。中性浅色、深色、暖纸、柔绿、雾蓝、封面取色、自定义和跟随系统均有代码。六组设置为外观浏览、阅读播放、收录整理、快捷自动化、数据连接、帮助关于。真实布局仍需验收。

| 已处理的问题 | 尚存风险与后续任务 |
| --- | --- |
| 临时文件过期、网页载荷失败、取消误降级、附文产生额外网址、收件阻塞保存 | 扩展进程被终止、文件提供方锁定、磁盘不足与真实混合载荷未验。文件协调等待 45 秒后请求取消，已经开始的复制需先结束。见 P0-02 |
| Markdown 配图重命名丢失、示例代码误作附件、同名误绑定、缺件恢复 | 任意嵌套目录和引用式图片未支持。补回仅支持缺失文件，同名损坏原件不覆盖。单个损坏收藏可使完整性敏感写入暂停。见 P0-03 |
| 去重覆盖人工编辑、子树改名中断、索引同步加载和收件常驻原始页面 | 未提交编辑跨进程丢失、改名引用遗漏、全库扫描与预览常驻的内存开销。见 P1-02、P2-02 |
| 同一提交下误用旧签名配置、混用模拟器包、设备只覆盖部分目标 | 本地脚本已加拒绝条件。未验证三目标签名、实际安装和冷启动。Linux 构建有 ZIPFoundation 隐私资源提示，需检查 Apple 产物。见 P0-01、P0-04 |
| 115 队列归属、重试去重、断点、冲突与取回校验已有实现 | 未核对真实同机扫码、分片对账、撤销远端会话、限流和跨设备恢复。无系统后台增量调度和远端索引。见 P0-05、P1-04 |

继续查阅[已知问题](KNOWN_ISSUES.md)、[架构历史](ARCHITECTURE.md)及[历史交接](HANDOFF.md)。不要把旧验收结论移植到新目标。
