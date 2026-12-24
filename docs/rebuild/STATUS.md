# 重构覆盖记录

2026-12-25，基线 `953d224`，功能提交截至 `979d44b`。可用材料为[任务正文](PRODUCT_SPEC.md)里的 18 个功能域与 14 条关键行为。独立执行文件、224 条原编号规格、逐图 CSV 和 75 张图缺失，原编号与“图示、入口、整合、既定”分类均外部阻塞。原条目已核对 **0/224**，原图已核对 **0/75**。[索引](SCREEN_TRACEABILITY.csv)仅有列名。这里的域与行为编号沿用本次消息，不换算成 224 条的完成比例。

状态按最小能证明的范围填写。“已有可用”表示沿用有历史证据的路径，“需要重构”表示旧实现存在明确缺口，“缺失”表示未实现，“实现中”表示已有部分行为，“已实现待验证”表示代码已接入但未在所需平台运行，“已验证”只覆盖引用的具体检查，“外部阻塞”注明所缺条件。Swift 测试证据对应 Tests/CoreTests 下同名文件。路径默认在 App 或 Sources/ClipCore 下。详见[验证](VALIDATION.md)。

|编号|状态与已经接入的行为|实现位置|证据和未完成项|
|---|---|---|---|
|F01 收录队列|已有可用的共享收件、附件冻结和预览。新增手动、粘贴、相机、批量书签、默认位置、仅链接、暂停重试、自动打开，已实现待验证|IntakePage、ClipFlowApp、Sources/Intake/Inbox、Share/ShareViewController|PipelineTests、RebuildTests、80 文件回调已验证。缺实机后台唤醒、相机、照片权限、进程终止时序|
|F02 平台解析|实现中。保留通用网页、国内四平台和四个海外来源，新增同图较大尺寸候选和显式重新解析|Sources、RedNote、CommentPages、Recovery、Reader|[逐平台矩阵](../CAPABILITIES.md)。本轮 W3C 已实测解析。小红书新尺寸策略仅 RecoveryTests 样本，酷安真实原评论、小红书与酷安真翻页、小黑盒稳定率需继续验证|
|F03 内容数据|已验证旧数据读取、稳定身份、时间分离、去重策略、人工正文与快照绑定|Model、Library、Reading、Archive|RebuildTests、ReadingTests。简介与封面手工编辑、结构化摘录定位仍缺失|
|F04 浏览|六种布局、联合筛选、多选、卡片预览、按打开条目定位已实现待验证|LibraryPages、Catalog、Appearance|目录逻辑已验证。逐布局滚动锚点、独立上下文布局与横屏手势仍需重构|
|F05 整理|实现中。空间、分层文件夹与标签、合集、分类排序、自动平台标签与补齐、隐藏、星标、归档、回收及删除确认|Organization、LibraryPages、Preferences、Catalog、Library|RebuildTests 验证作用域和回收站保护。空文件夹实体、独立标签组管理、持久智能筛选缺失|
|F06 搜索|已有可用的全文关键词与评论搜索。本机图片索引、语义补充、Spotlight、设置检索已实现待验证|SearchIndex、LibraryPages、Preferences、Navigation|RebuildTests 与断网搜索通过。Vision、NLEmbedding 可用语言、Spotlight 更新与撤销待设备。全量检索仍扫描内存，需大库性能验证|
|F07 阅读编辑|实现中。阅读/原网页、Markdown/文本、目录查找、段落位置、个人编辑、摘录、主题、常亮、沉浸、关联内容、归档下一篇|Reader、ReadingTools、Reading|ReadingTests 已验证编辑冲突、离线恢复及目录。阅读器视觉、位置恢复、编辑中切后台与沉浸边界待设备|
|F08 播放翻译|实现中。图集、保存与分享、真实本地视频手动播放及位置、系统选区朗读、复制、系统翻译|Reader、ReadingTools|ReadingTests 验证复制。翻译受系统与语言包限制。独立语音选择、统一播放器队列、频谱与配色缺失|
|F09 回顾统计|已实现待验证。随机、每日、往年今日、13 周与年度足迹、连续天数、排行、媒体统计|ReviewPages、ReviewStats|ReviewRuleTests 已验证闰年及跨夏令时计算。热力图动态字体、年度报告呈现待验|
|F10 自动化|已实现待验证。规则与模板、顺序、冲突、建议、未保存试运行、保存和历史运行、恢复|RulePages、Rules、Library|ReviewRuleTests 已验证试运行零写入、仅链接不请求、过期计划拒绝、恢复及保留后续编辑。界面交互待验|
|F11 Magic Button|实现中。分列表、阅读、多选、收录编辑、搜索、封面流绑定手势；长按动作、拖入、左右贴边、触感、尺寸、半透明、超时、菜单检索|MagicButton、Navigation、Reader、Organization|源码解析。任意位置拖移、独立动作槽编排和独立正文编辑情境缺失。需验证滚动、按键、VoiceOver 冲突|
|F12 情景模式|实现中。手动及多条件顺序匹配、低电量、蜂窝、低数据、耳机、外观、投屏或录屏信号，解除复原|Contexts、ContextSettings、Navigation|RebuildTests 验证条件优先级。未接 Focus。遮挡限主窗口，不保证盖住所有系统弹层或阻止截图|
|F13 小组件|已实现待验证。七种 WidgetKit 入口、共享范围与外观、内容更新、配置刷新、清除、点击和隐私分离|Widget/ClipFlowWidget、WidgetSettings、Sources/Intake/WidgetProjection|WidgetProjectionTests 验证投影和清除。实际调度、锁屏、第三份签名、组件间独立配置待验或缺失|
|F14 系统入口|实现中。分享、前后台 App Intent、控制中心、收录框斜杠命令、URL 打开/搜索/存入、钥匙串令牌|SystemAccess、LaunchIntent、IntakePage、Widget、Catalog|RebuildTests 验证调用校验。操作按钮、轻点背面和辅助触控需用户在系统绑定快捷指令。备忘录仅系统分享|
|F15 导入导出|已验证 Markdown v2、v1 兼容、单条目录及 ZIP、批量 ZIP、笔记和评论分离。PDF 与分段长图已实现待验证|Archive、Library、LibraryBackup、ReadingExport、Reader|RebuildTests、PipelineTests、LibraryBackupTests、ReadingTests 和离线探针。长文图文分页仍需目视核对，独立分享卡模板缺失|
|F16 外部连接|实现中。保留 115、本机 Obsidian 目录、Notion 创建子页、flomo 草稿、备忘录与飞书系统分享|CloudViews、Outbox、FileConnections、NoteConnections、NoteTransfer|FileConnectionsTests、NoteTransferTests、115 模拟服务。真实授权与外部落地外部阻塞；飞书直接 API、微信读书入口和对象映射未核实或缺失|
|F17 数据保障|已验证本机备份、自动轮换、恢复与冲突保护。应用锁、共享目录选择已实现待验证|LibraryBackup、BackupPanel、FileConnections、SystemAccess|LibraryBackupTests。iCloud Drive 仅手动文件副本，双向同步、网页图片单独同步与云图清理缺失；115 独立归档|
|F18 设置与适配|实现中。六组设置、主题、触感、诊断、外观恢复、动态字体、减少透明度与动效、分栏与键盘|Preferences、Appearance、Navigation、MagicButton|工程检查通过，UI 未运行。语言、切换图标、自定义侧栏、全局偏好恢复、跨设备布局与无障碍回归待补|

## 关键行为逐项核对

|原序号|结论及复测入口|
|---|---|
|1|已验证 touch 只动最近收藏时间、ignore 不变和幂等保存。App Group 收件时固化未来策略需设备验证。|
|2|已验证重采保留人工字段、绑定正文快照、并行改动冲突拒写。|
|3|已验证 200 字预览后仍能导出末尾。9 图限制只在卡片使用，待图集验收。|
|4|已有可用的失败预览、原文、重采、HTML 补充和来源保留；反馈入口在帮助页。|
|5|收件提交、重启已验证。后台快捷指令和界面状态待系统验收。|
|6|各作用域偏好分开，文件夹、图库、全局、阅读和组件需交叉切换验收。|
|7|代码按列表上下文和沉浸状态约束，待侧滑、回顾、单条打开回归。|
|8|视频恢复定位后等待手动播放，待 AVPlayer 实测。|
|9|已验证试运行零写入、历史范围与恢复、重复重试。网络状态未知时需先核对目标。|
|10|OCR 限本机文件，低电量中止识别。单独索引不导出。用户保存到正文的 OCR 文字会随归档导出，待设备验证。|
|11|已验证组件清除不改收藏。刷新配置和更新内容分开，实际时间由系统决定。|
|12|已验证 ZIP 相对资源、附件字节、整库关系及恢复。PDF 与长图全页完整性待验。|
|13|缺失 iCloud 自动同步与图片策略。iCloud Drive 文件副本和 115 队列没有联动。|
|14|已按功能接入控制和异常反馈，仍需全页面交互、权限取消、低磁盘和断电回归。|
