# 验收记录 · 2026-12-24 至 25 日

[重构验证与未执行项](rebuild/VALIDATION.md)单列，以下为改造前的验收记录。

## 未签名真机候选 0.1.0（1） · 2026-12-25

[候选提交 3e01cab3867475d46689eee0d58956826e2cdbd0](https://github.com/Darkspace-As/ClipFlow/commit/3e01cab3867475d46689eee0d58956826e2cdbd0) 由[构建 51641732737 第一次运行](https://github.com/Darkspace-As/ClipFlow/actions/runs/51641732737/job/159625824096)生成。Xcode 26.6（17F113），iOS SDK 26.5，Release，iphoneos，generic/platform=iOS。当前环境无可用签名材料。构建没有请求证书，也未发布商店版本。

|下载文件|字节数|SHA-256|失效时间（UTC+8）|
|---|---:|---|---|
|[ClipFlow-unsigned.ipa](https://github.com/Darkspace-As/ClipFlow/actions/runs/51641732737/artifacts/17790923308)|2,486,676|`41594d4dbef20b286568148b56efc35ad6204ff00c2099ac3db1db64c5539761`|2027-01-24 02:24:45|
|[完整 ZIP](https://github.com/Darkspace-As/ClipFlow/actions/runs/51641732737/artifacts/17790399397)|2,491,479|`5a5d990757156af380503ca4f20859cfb62c20dc557b114eb5c6e1c2f9ab41f2`|2027-01-24 02:24:44|

两份附件均已从 GitHub 取回，分别核对 GitHub 登记摘要与实际文件。独立下载的 IPA 与完整包中的 IPA 逐字节相同。SHA256SUMS 覆盖 IPA、BUILD-INFO、INSTALL.txt。两个 Info.plist 内的代码提交、配置、版本、构建号与记录一致。

- 主程序在 Payload/ClipFlow.app/ClipFlow，标识 org.example.clipflow。扩展在同一应用下的 PlugIns/ClipFlowShare.appex/ClipFlowShare，标识 org.example.clipflow.Share。两者都有执行权限，设备族为 1 和 2，最低系统 17.0。Xcode vtool 和下载后的独立 Mach-O 检查都显示 arm64 且 LC_BUILD_VERSION.platform 为 iOS 设备 2。没有 UI 测试包、模拟器二进制、Debug 动态库、描述文件或签名。
- Assets.car、iPhone 120×120 和 iPad 152×152 图标、App Intents 元数据、第三方许可及 ZIPFoundation 隐私清单已嵌入。已校验图标 PNG 数据，核对主应用和扩展的 Preprocess.js 与源码逐字节相同。扩展声明系统分享服务和预处理文件。日志有一次 App Intents 元数据跳过提示，快捷指令需要设备检查。
- 两个 Release 目标共用 Config/ClipFlow.entitlements，两份 GroupIdentifier 均为 group.org.example.clipflow。只核对了申请值，未取得系统授权。DriveAppID 为空，设置、预览和任务页显示 115 待配置。无实际网盘验收。
- [下载后检查](verification/CheckCandidate.py) 通过。临时副本的七项反向测试全部按预期拒绝，包括分别把主程序和扩展改为 arm64 模拟器平台、移除扩展程序、缺失 Safari 脚本、移除资源目录、不同共享组和 Debug 配置。
- 同提交的 Swift 6.1.2 Linux Release 联网测试 53 项全通过。另用 [Restart.swift](verification/Restart.swift) 和 [restart.sh](verification/restart.sh) 运行七个进程，前三个进程接收粘贴的 W3C 链接、真实网络预览与保存。后四个进程分别在只含回环设备且无外网路由的网络命名空间里重开搜索 URIs、导出 ZIP、恢复至空资料区并移除 ZIP、再次重开。恢复后 17,746 字符、笔记和 1/2 张实存图片均通过核对，已存图片逐字节一致。此处没有操作 iOS 系统剪贴板。
- [同一提交的模拟器任务](https://github.com/Darkspace-As/ClipFlow/actions/runs/51641732549/job/159625822694) 独立执行。主应用与分享扩展模拟器构建通过，Swift 常规测试 52 项通过、4 项联网或可选测试按配置跳过、0 失败。iPhone 17 Pro 模拟器安装启动成功，纯文本 UI 用例通过 1 项。UI 用例检查输入、预览、保存、结束应用、再次启动、从资料库重读。没有在模拟器中安装真机 IPA。
- 待真机检查安装、完整本机流程、Safari 与照片系统分享、App Group 实际收件、多图顺序、截图 OCR、图集及 iPad 交互。测试步骤与签名核对见[设备验收单](DEVICE_CANDIDATE.md)。

## 正文稳定性与原评论 · dom/2.3 · 12 月 25 日

最新应用代码 [3f182fd](https://github.com/Darkspace-As/ClipFlow/commit/3f182fd894fa5daa48f9540d612e822b2f0cc558)。以下分别记录本机回归、真实网页和原生环境。公开地址与逐帖限制见[样本表](CAPABILITIES.md)。

### Linux 和 Windows

- Windows 工作区的 WSL、Swift 6.1.2，CLIPFLOW_LIVE=1，53 项通过，0 跳过，0 失败。ZIPFoundation 仍有一项未声明资源提示。W3C 文章 17,746 字符、图片 1/2。另跑 [restart.sh](verification/restart.sh)，六个进程逐步收件、预览、保存、导出、恢复和重开，正文和笔记一致。Swift 6 严格并发类型检查与[分享交接](verification/share-transfer.sh)通过，覆盖 80 个附件、临时文件缺失、顺序及取消。Windows Chrome 本地[预处理样本](verification/preprocess.html)通过。
- [PostCaptureTests](../Tests/CoreTests/PostCaptureTests.swift) 的 5 项离线用例覆盖慢导航、最后一次采样才出现正文、图片较晚出现、进程中断、暂时空页、访问提示、折叠、跨帖拒绝和多段正文。[CommentPageTests](../Tests/CoreTests/CommentPageTests.swift) 的 16 项用例包含酷安纯图片评论、部分展开、回复目标、翻页重复、中断续采、跨页楼层、拒绝评论正文中的下一页链接、文件来源核验和补图归属。分页使用替换传输，未取得真实平台分页凭证。
- [pages.sh](verification/pages.sh) 用真实匿名请求验证 4 篇酷安图文、1 个酷安扫码页和 1 篇小红书笔记。6 份 ZIP 全部通过独立资料区恢复。扫码页只核对来源和编号。酷安 36/36 张正文图，合计 43 个图片文件，未取得原评论。小红书 9/9 张展示图，另有头像和评论图片各 1 张，站点图标未存。来源显示 148，实取 12，其中 8 条回复，最深两层回复。每个可读样本只请求 1 个网页，没有可验证的下一页。
- [RepairPage.swift](verification/RepairPage.swift) 分别用三个进程接收、补采和恢复。酷安 75606989 首次模拟图片断网，恢复后实际取得 2 张。小红书先按当前可见建立无评论旧版本，切换前 N 条后补采 12 条评论和 1 张评论图。另从临时文件导入同一真实笔记，提交后删除 HTML，再次启动时取得相同的 12 条评论与 1 张图，补采的网页请求数为 0。两条路径均验证旧版本不变、ZIP 恢复后的父关系和配图引用。
- CLIPFLOW_REPAIR=rotated 首次在客户端模拟旧图链接不可用，间隔 75 秒后复读原笔记。公开页面已不含之前的 9 个展示图链接，新的 9 个均实际下载并在 ZIP 恢复后通过验证。这个等待时间仅用于复测，不能推断链接有效期。

### macOS WebKit

[首轮 dadc1e1](https://github.com/Darkspace-As/ClipFlow/actions/runs/51630773891/job/159589239316) 的 [RenderedPageTests](../Tests/CoreTests/RenderedPageTests.swift) 与应用共用浏览器提取逻辑。8 个小黑盒地址取到 6 篇正文，25 个图片文件，16 条原评论含 4 条回复。104629720 重载一次后仍无正文，7b35719116f7 提示不可用。其余六篇均在第 8 到 10 次采样才稳定。酷安 75606989、60219117、65399983 及小红书九图笔记在本轮均为 navigation，未取得可滚动的评论快照。测试进程成功退出不能证明翻页可用。

[第二轮 831fe3d](https://github.com/Darkspace-As/ClipFlow/actions/runs/51632184196/job/159593957915) 仍取到同样的 6 篇，采样 8 至 11 次，实存 28 个图片文件，其中评论图片 3 张。恢复后正文长度、评论数及父关系检查通过。两篇未取得正文的分类没有改变。四个酷安与小红书地址仍在 WebKit 导航阶段失败。

[第三轮 3f182fd](https://github.com/Darkspace-As/ClipFlow/actions/runs/51633370192/job/159597919263) 读到同样的 6 篇，各篇在第 7 至 8 次采样取得稳定内容，合计 3,410 字符、28 个图片文件、16 条评论含 4 条回复。104629720 和 7b35719116f7 的主页面都收到 200，但前者没有正文，后者显示不可用。跨三轮逐帖比较了编号、字符数、评论数、回复数与显示总数，未比较不同时间的原文逐字差异。

- 测试同时对三个酷安地址和小红书笔记尝试每隔 4 秒读取一次页面，成功后才滚动，最多 3 次。酷安三个导航诊断码为 567，小红书为 102，均未获得有效评论屏幕。同机匿名 HTTP 对照也未取得可用页面。数字只记录该环境现象，不推定账号或站点状态。
- 公开页面任务 3 项中，小黑盒实页归档通过，结构诊断未启用，评论页因未拿到带标识的评论而标记为跳过。真实公开翻页、登录后评论与授权范围内的多页采集仍未通过验收。

### Xcode 与模拟器

[首轮 dadc1e1 的原生任务](https://github.com/Darkspace-As/ClipFlow/actions/runs/51630773891/job/159589239082) 使用 Xcode 26.6，构建 App、Share Extension 和 UI 测试，检查两份 Preprocess.js。macOS 常规测试 47 项，43 项通过、4 项联网或可选检查跳过、0 失败。iPhone 17 Pro 模拟器成功安装启动，文本收件、预览、保存、重启和重读 UI 测试通过。未见分享扩展并发警告，有 App Intents 元数据提取提示。此 UI 用例不包含手动分享和临时网页按钮交互。

[中间提交 831fe3d](https://github.com/Darkspace-As/ClipFlow/actions/runs/51632184196/job/159593957450) 的独立构建在 12 月 25 日 01 时 56 分（UTC+8）仍停在选择模拟器步骤，未计入通过项。该提交的网页任务已独立完成。

[最新应用代码 3f182fd](https://github.com/Darkspace-As/ClipFlow/actions/runs/51633370192/job/159597918666) 在 Xcode 26.6 构建主应用、分享扩展与 UI 测试成功，两个目标均含 Preprocess.js。常规 Swift 测试 56 项，52 通过、4 跳过、0 失败。跳过 W3C 联网、可选页面结构和另设任务的两项 WebKit 测试。iPhone 17 Pro 模拟器安装启动成功，testSaveAndReopen 通过 1 项，0 失败。日志未出现分享扩展并发警告。仍有 App Intents 元数据及已签名测试库的构建提示。没有在真机上验证原生分享、OCR、临时网页及 115 正式授权。

## 小黑盒图文、评论翻页和失效地址 · dom/2.2

[be5148c 原生构建与 UI 测试](https://github.com/Darkspace-As/ClipFlow/actions/runs/51618858453/job/159549359004)于 12 月 25 日通过。Xcode 26.6 编译主应用、分享扩展及 UI 测试，核对两个目标中的 Preprocess.js。macOS 常规 Swift 测试 42 项中 39 通过、3 项按配置跳过、0 失败。跳过的是 W3C 外网、可选页面结构检查和另设任务运行的小黑盒联网测试。iPhone 17 Pro 模拟器安装和启动成功，testSaveAndReopen 通过 1 项、0 失败，覆盖纯文本录入、预览、保存和重开。未发现分享扩展并发警告。仍有 App Intents 元数据提取跳过和签名测试库的构建提示。未验证真机系统分享和新网页按钮的端到端操作。

[be5148c](https://github.com/Darkspace-As/ClipFlow/commit/be5148c) 在 Windows 工作区的 WSL 中使用 Swift 6.1.2。设置 CLIPFLOW_LIVE=1 后共 40 项通过，0 失败，包含 W3C 真实网络文章。SwiftPM 仍有 ZIPFoundation 未声明资源的提示。另行通过 Swift 6 严格并发类型检查、[80 个临时附件交接](verification/share-transfer.sh)和 Windows Chrome 的[本地预处理样本](verification/preprocess.html)。另用 [restart.sh](verification/restart.sh) 在 6 个独立进程中完成真实 W3C 文章收件、预览、保存、导出、恢复和重开，恢复 17,746 字符、1/2 张图及笔记。本机没有 Xcode。

- [8 个新增核心测试](../Tests/CoreTests/CommentPageTests.swift)包括两种小黑盒版式、时间与编辑信息边界、酷安热评与多层回复、酷安长图文、翻页预算和中断、错帖与跨站链接拒绝、合并可见页面后重启、小红书连续两次续采、过期地址对应及更换顺序。使用合成页面与替换传输，不能视为取得实际授权。
- 真实 HTTP 取回小红书 9 张展示图和头像、12 条评论含 8 条回复，酷安一条动态和两篇长图文共取得 37 张正文图、2 张封面与 3 个头像。另测酷安扫码页与小黑盒静态空页。6 份 ZIP 均在新资料区恢复，核对已取得内容。扫码页和空页只验来源。[样本](CAPABILITIES.md)列出未取得项目。
- 先前固定的三个小黑盒地址中只有一篇能通过 WebKit 取得正文。扩展样本前先用旧代码对照。[页面结构检查](https://github.com/Darkspace-As/ClipFlow/actions/runs/51615983596/job/159539681653)确认 5 个不同编号中 1 篇长文已识别、2 篇图文显示正文但未识别、2 篇返回空状态。后续使用同一批地址对照。可选的 `[inspect-pages]` 任务用于检查页面结构，不记录正文或账号值。
- [最早的结构诊断构建](https://github.com/Darkspace-As/ClipFlow/actions/runs/51615983596/job/159539682059)在 d2902a7 构建和 macOS 测试通过，模拟器 UI 测试在第一次查询 capture.input 时超时失败。该次未完成录入和保存。[59fb729 的模拟器 UI 测试](https://github.com/Darkspace-As/ClipFlow/actions/runs/51617295564/job/159544107107)也在请求应用启动状态时超时。两次失败保留，未更改断言或关闭并发检查，后续 be5148c 完整通过。
- [第一次实页复测](https://github.com/Darkspace-As/ClipFlow/actions/runs/51617295564/job/159544106787)使用 59fb729，3/5 取得正文、作者和主页。2 篇有发布时间原文，另 1 篇需区分编辑时间。实存 5 张正文图、1 张封面、3 个站点图标和 3 个头像。验证导出后在空资料区核对清单、图片文件头与正文。此次运行没有对后两篇空页补写内容。
- [be5148c 首次在线复测](https://github.com/Darkspace-As/ClipFlow/actions/runs/51618858453/job/159549359390)取得 1/5，另两篇先前可读的帖子本次没有拿到快照。成功的图文在恢复后比对了作者、编辑时间原文、主页、3 个图片文件、评论正文和父关系，含 1 条回复。故不能把上一次的 3/5 作为稳定成功率。
- [be5148c 原样重跑](https://github.com/Darkspace-As/ClipFlow/actions/runs/51618858453/job/159565685079)取回 3/5 篇，内含 5 张正文图、1 张封面、3 个头像、3 个站点图标，共 12/12 个图片文件。实取 12 条评论含 3 条回复，恢复后检查作者、主页、时间原文、图片路径和文件头、评论文字和父 ID。固定地址 104629720 和 7b35719116f7 仍无可用正文。结果反映公开页面可用性波动，未验证真机页面加载。
- 补采验证用 [RepairPage.swift](verification/RepairPage.swift) 和 [pages.sh](verification/pages.sh)。图片、评论、轮换链接三种情形分别用三个独立进程接收、补采和恢复。轮换测试在客户端模拟旧地址不可用，所有新 URL 来自第二次真实请求。首次不间隔请求时没有通过全部图片轮换的断言，改为间隔 75 秒后核对旧地址、新地址、实际文件、原版本和 ZIP。两次间隔复测均取得全部 9 个新地址并下载成功，恢复后原快照未变。页面图标仍未保存。本测试不证明地址的有效期是 75 秒。

## 国内正文、回复与补采 · dom/2.1

[原生检查 51608637489](https://github.com/Darkspace-As/ClipFlow/actions/runs/51608637489) 对 9fbe3df 运行成功。Xcode 26.6 构建主应用、分享扩展与 UI 测试，确认主应用和内嵌扩展各自包含 Preprocess.js。macOS 共 33 项，32 通过，W3C 外网测试按配置跳过，0 失败。小黑盒 WebKit 在线检查确实运行并通过。iPhone 17 Pro 模拟器的安装、启动及 testSaveAndReopen 通过 1 项、0 失败，覆盖文本收件、预览、保存、重启和重新阅读。没有新增 Swift 并发警告，日志仍有系统测试库签名和元数据提示。

三个 WebKit 样本里一条完成正文提取、保存、ZIP 导出、空库恢复。实际正文为 3,415 个 Markdown 字符，识别 7 个图片引用。关闭了本轮小黑盒图片下载，作者与时间未取得，评论为 0。另两条未识别到可用文章。详见[分样本记录](CAPABILITIES.md)。

[9fbe3df](https://github.com/Darkspace-As/ClipFlow/commit/9fbe3df) 在 Linux Swift 6.1.2 启用 CLIPFLOW_LIVE 后 32 项全部通过。包括新增的 [5 个补采测试](../Tests/CoreTests/RecoveryTests.swift)，覆盖旧输入删除、任务中断、网络失败、重试范围、重复与异常回复、错误目的地、当前笔记匹配及移动端 DOM。严格并发接收测试仍通过。当前 macOS 专属 WebKit 测试不在 Linux 数量内。

- 真实公开 HTTP 和归档测试见[样本表](CAPABILITIES.md)。小红书笔记实存 9 张图片、头像及 12 条评论含 8 条回复。酷安动态实存配图和头像。小黑盒匿名 HTTP 只有脚本外壳。
- [RepairPage.swift](verification/RepairPage.swift) 配合 [pages.sh](verification/pages.sh) 用三个独立进程依次建立原版并提交补采、重启后执行补采并导出、空库导入并核对资料。酷安首次仅模拟图片断网，页面真实请求，图片失败 2 个。第二个进程真实重试后两张全部保存。小红书首次当前页面模式取得 0 条评论，切换前 N 后取得 12 条。两项均核对旧版未变、附件顺序与路径、评论父 ID 和个人笔记。
- [小黑盒 WebKit 探针](../Tests/CoreTests/RenderedPageTests.swift) 只用于 macOS，在明确启用时请求三个固定的公开移动分享页。无可确认正文时按跳过记录。默认 swift test 不联网，使用 `CLIPFLOW_WEBKIT_LIVE=1 swift test --filter testPublicHeyBox` 单独运行。工作流在推送提交说明包含 `[probe-heybox]` 时启用。测试仅输出计数和布尔值，不提交原始页面。该检查不验证真实 iOS 浏览器操作或带登录态的文章。

## 国内适配与分享接收第二阶段 · dom/2.0

[GitHub Actions 51601857226](https://github.com/Darkspace-As/ClipFlow/actions/runs/51601857226) 已在 696c3ed 通过。Xcode 26.6 完成主应用、分享扩展、UI 测试构建并确认 Preprocess.js 已嵌入。macOS 核心测试 27 项，26 通过、1 项外网测试按配置跳过、0 失败。iPhone 17 Pro 模拟器安装和启动成功，testSaveAndReopen 通过 1 项、0 失败，覆盖本机文本收件、预览、保存、重启和重读。未验证真机分享、签名或 115 授权。

对比 51594444156 和 51601857226 的完整日志，两次都有 ShareViewController.swift 编译记录。该文件的警告从 2 条降到 0 条，新日志中没有 Sendable 和 preconcurrency 警告。没有关闭并发检查。仍有部分目标跳过 App Intents 元数据提取及不剥离已签名 XCTest 库的提示。此前 e7cfc34 的工作流仍在排队时取消，最新运行包含其全部代码。

- 代码提交 [bbef4cd](https://github.com/Darkspace-As/ClipFlow/commit/bbef4cd)、[e7cfc34](https://github.com/Darkspace-As/ClipFlow/commit/e7cfc34) 和 [696c3ed](https://github.com/Darkspace-As/ClipFlow/commit/696c3ed)。WSL Swift 6.1.2 开启 CLIPFLOW_LIVE 后 27 项全部通过，含 8 个[国内来源测试](../Tests/CoreTests/DomesticTests.swift)、6 个管线测试、7 个既有来源测试和 6 个 115 模拟测试。W3C 文章另经六个独立进程接收、预览、保存、导出、恢复和重开，读回 17,746 字符及笔记。
- 通过 `swiftc -swift-version 6 -typecheck -warnings-as-errors Sources/Intake/*.swift`。附件测试在独立任务完成复制后立即删除系统临时文件，再交回接收单。验证未登记无法提交、跨单和重复登记被拒、正式目录文件内容正确。另执行 [share-transfer.sh](verification/share-transfer.sh)，用 Swift 6 完整并发检查与警告即错误设置编译扩展实际复制方法。模拟提供方在后台回调后删除文件，80 个附件逐一核对内容和顺序，缺失附件与取消均未错误提交。只替换了提供方和类型标识，仍需验证真实 UIKit 系统回调。
- [九个公开输入](CAPABILITIES.md)逐个通过 ZIP 和新库核对，四条取得说明或正文，五条仅来源。抖音四图笔记开启前 N 取得 1 条评论，切回仅页面节点模式实取 0 条，来源显示 1 条。酷安动态取得 368 字符、作者、原始相对时间、评论总数 142，未取得评论正文与图片文件。没有调用第三方代解析、授权 API、账号或音视频下载。
- Windows Chrome 的[预处理合成样本](verification/preprocess.html)为 PASS，包含 CSS 隐藏、选区、懒加载、帖子 ID 与私有属性过滤。另将已取得的酷安和抖音 HTML 移除站点脚本与外部资源加载，在本机离线执行预处理，再把输出交给 Swift。正文分别为 368 和 43 字符，识别的配图引用各 1 个，两份恢复成功。没有执行外部网页脚本，未用 iOS Safari。环境策略阻止了对外部页面的自动浏览器启动，实际在线结果均来自普通 HTTP 客户端。
- [页面验证脚本](verification/pages.sh)在 Linux SwiftPM 6.1 下执行。传入一个或多个获准的公开 HTTPS 地址。默认不下载图片，只看本页带标识的评论。设置 CLIPFLOW_IMAGES=1 和 CLIPFLOW_COMMENTS=first 可复跑图片及前 50 条模式。给 CLIPFLOW_HTML_FILE 指定本地预处理结果并传入一个公开原始 URL 时，不请求网页或图片。脚本只输出计数、域名和状态，测试数据在结束时移除。

## 第一阶段原生检查

[GitHub Actions 51594444156](https://github.com/Darkspace-As/ClipFlow/actions/runs/51594444156) 在提交 5be3ba3 运行成功。应用与测试源码和 aa504d6 一致。该次使用标准 Intel Mac 运行器、Xcode 26.6 和 iPhone 17 Pro 模拟器。先对目标设备执行 build-for-testing，再启动模拟器。分配的总时限为 45 分钟。

- ClipFlow.app、ClipFlowShare.appex 和 ClipFlowUITests 一同编译成功，确认主应用包里的扩展内含 Preprocess.js。
- macOS SwiftPM 共 18 项，17 通过，1 项真实网络用例按配置跳过，0 失败。Linux 单独启用真实网络用例后 18 项通过。
- 模拟器完成安装、首次启动、终止。随后 [testSaveAndReopen](../UITests/ClipFlowUITests.swift) 通过，1 项、0 失败。XCTest 在收件箱输入临时生成的数字文本，加入任务、打开预览、保存、终止应用并重启，进入资料库重新打开条目并核对标题。未向主应用添加测试数据入口。
- 这项 UI 测试不涉及真实网页、文件选择、系统分享面板、OCR、真机签名或 115。真实文章与 ZIP 往返在 Linux 核心层单独执行。
- 该次构建中分享扩展在 NSItemProvider 的回调中捕获了非 Sendable 的 Receipt。第二阶段 bbef4cd 将可变接收单移出回调。日志另有测试框架签名剥离和部分目标跳过 App Intents 元数据提取的警告。快捷指令仍需实机确认。

## 已执行

|环境|检查与结果|证据与边界|
|---|---|---|
|Windows / GitHub|正式仓库仅有 main 的 2c34f49 和 README，无 AGENTS.md。克隆后从该分支建立开发分支，未重置历史|git ls-remote、git status、GitHub 仓库信息交叉核对|
|WSL Ubuntu 24.04 / Swift 6.1.2|在 aa504d6 执行 CLIPFLOW_LIVE=1 swift test，18 项通过，零失败|5 个管线测试、6 个模拟 115 测试、7 个来源测试。默认运行跳过真实网络用例|
|真实外网 / Linux Swift|W3C 文章解析出 17,746 个字符，两个图片引用取得一个 GIF。另一个指向 SVG，当前不保存该类型|[原始页面](https://www.w3.org/Provider/Style/URI.html)。未要求文章含原评论，未标记全量图片|
|跨进程 / Linux Swift|六个不同 PID 分别接收、预览、保存、导出 ZIP、全新资料区恢复、重开。最后检索到 URIs、校验清单并读回在导出前加入的个人笔记|[探针源码](verification/Restart.swift)，运行 bash docs/verification/restart.sh，含真实外网请求|
|写入中断 / Linux|给独立保存子进程设置 8 KiB 文件上限，写 metadata.json 失败。探针进程因未捕获错误退出，收件记录保留，正式快照数为 0。解除限制后用新进程重试，导出、恢复和重开均成功|模拟写入上限和进程终止，不是 iPhone 真实磁盘耗尽。App 通过 Store.perform 捕获错误|
|图片 / 测试素材|同名 PNG 两次输入，提交前删除临时源，提交前其他读取者看不到任务，提交后按序恢复。目录与 ZIP 都可从空库导入|合成 PNG 和注入的识别函数。无用户图片，未验收 Vision 的实际识别质量|
|DOM / 归档|DOM 表格、代码、引用、列表、未知发布时间、父子关系、评论预算和游标重复、跨平台同名、资源失效、失败更新保留笔记及原件、清单篡改和路径越界均有通过的测试|[核心测试](../Tests/CoreTests)。社交公开样本仅证明[具体观察](CAPABILITIES.md)|
|Windows Chrome headless|[合成页面](verification/preprocess.html)得到 PASS。验证选区、元数据、图片、评论父项及表单、脚本、事件、隐藏项过滤|仅测试系统预处理脚本逻辑。未在 Safari 或分享面板真机执行|
|115 模拟传输|验证二维码请求参数与 verifier 绑定、25 个并发调用只刷新一次、终态错误停刷、小文件 PUT、9 MiB 分片断网、保留已确认 ETag、远端冲突与完成标记顺序、取回并在独立库重开。新授权不能续传旧任务，取回验证后仅回收冻结的上传副本|[DriveTests](../Tests/CoreTests/DriveTests.swift) 注入内存凭据、脚本 HTTP 或文件存储模拟服务。无真实 115 请求或真实 OSS 回调|
|GitHub Actions macOS|[4d35d4a 构建步骤](https://github.com/Darkspace-As/ClipFlow/actions/runs/51583658613)使用 Xcode 26.6 为 iOS Simulator 构建 App 与嵌入的扩展，通过脚本资源检查。iPhone 17 Pro 模拟器完成安装、启动、终止|该次运行后续 Swift 测试失败。没有通过 UI 自动化或签名验收|
|GitHub Actions macOS|[d905f2d 完整运行](https://github.com/Darkspace-As/ClipFlow/actions/runs/51585130074)通过。Xcode 26.6 为模拟器构建主应用并检查扩展内的预处理资源。macOS 的 14 项中 13 通过、1 项外网测试按配置跳过、0 失败。iPhone 17 Pro 模拟器安装、启动、终止成功|分片中断与恢复用例 testResumeAndSmallObject 已单独核对为通过。此提交还没有 UI 测试目标|

### 后续原生构建

- [d765b35](https://github.com/Darkspace-As/ClipFlow/actions/runs/51586703143) 和 [aa504d6](https://github.com/Darkspace-As/ClipFlow/actions/runs/51587552699) 的 Intel Mac 任务均通过 Check native targets。该步骤构建 ClipFlow.app，并要求 ClipFlowShare.appex 中存在 Preprocess.js。两个任务都在随后的 swift test 阶段耗尽 25 分钟总时限，未执行 UI 操作。不能据此认为后续单元测试已在 macOS 通过。
- [d675056](https://github.com/Darkspace-As/ClipFlow/actions/runs/51589139633) 将 UI 测试的编译前置至启动模拟器之前，只编译所选模拟器架构。首轮因托管 ARM64 运行器容量不足未取得机器，重试排队 27 分钟后，在等价 Intel 工作流通过编译与核心测试时取消。后续以 5be3ba3 的完整验证为准。

## 补充验证

- d765b35 与 aa504d6 两次复跑跨进程探针均通过。在 Windows 使用独立的 ZIP 读取器验证 6 个文件的 CRC、清单覆盖、长度、SHA-256 和本地图片引用。检查了两个预览交叠时的版本合并、笔记保护及删除最后一个版本后的个人资料清理。
- aa504d6 通过 [SamplePages.swift](verification/SamplePages.swift) 从 Linux 使用应用的真实 Swift HTTP 客户端、解析器和保存路径请求[适配表](CAPABILITIES.md)中的八个样本。每次在临时资料区调用 BundleIO.check 检查原链接，结束时移除探针数据。图片下载关闭，评论选择页面节点。全部保留来源，三个取得部分描述，未取得任何可验证原评论。
- 已添加 ClipFlowUITests 原生 UI 测试。测试输入即时生成，仅在 XCTest 中通过界面录入。检查预览、本机保存、终止、重开和阅读标题。分享、OCR、云盘仍需单独验收。

## 已发现的问题

- [首次有效编译](https://github.com/Darkspace-As/ClipFlow/actions/runs/51583390508)暴露多个变量共用一个 SwiftUI State 包装器，修正后通过编译。
- 4d35d4a 的 macOS 分片测试中，同一 URL 小文件改写为 9 MiB 后未进入分片路径。d905f2d 改为按路径重新读取文件属性，并加上字节数断言，保留原中断与重试检查。
- Windows 没有本机 Xcode。SwiftPM 在 Linux 提示 ZIPFoundation 的 Apple 隐私资源未处理，Linux 构建与测试可完成。Apple 资源与发布合规需在发行前另查。
- 普通网页按语义节点转换，复杂布局、懒加载、字符编码和登录墙可能造成缺失。目录导入对多余文件严格拒绝。图集顺序取决于提供方交付的附件顺序。

## 仍需验收

1. 用真实开发团队签名，检查应用、扩展都能看到同一个 App Group。在保存前、接收后强退扩展，模拟低空间、大图和附件临时失效。确认提示与磁盘状态一致。
2. iPhone 和 iPad 上从 Safari 分享已加载的正文、选区及评论。用照片、截图和多图检验 EXIF 方向、实际 Vision 中英文识别、用户校订、全屏图集、本地视频、文件选择器和导出。关闭网络后重启，检查资料库、笔记及历史版本。
3. 按 [115 验收](STORAGE_115.md)记录同机扫码、授权撤销、Keychain 锁定与轮换、真实目录与回调、分片会话过期、断点续传和全新资料区取回。不可用模拟结果勾销。
4. 按平台补有效且获准的真实样本，核对短链、成功页与失败页、授权范围、真实评论/回复及总数。未验证官方社交 API、真实评论翻页、数据保留与删除规则。
5. 深浅色、VoiceOver、动态字体、减少透明度、分屏、快捷指令、后台挂起、大库与超限 ZIP 仍需设备测试。
