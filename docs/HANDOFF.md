# 开发交接 · 2026-12-25

当前接手请从[重构分支交接](rebuild/HANDOFF.md)开始。以下内容保留为原开发分支历史。

仓库 [Darkspace-As/ClipFlow](https://github.com/Darkspace-As/ClipFlow)。工作分支 [codex/clipflow-ios-foundation](https://github.com/Darkspace-As/ClipFlow/tree/codex/clipflow-ios-foundation)。起点 2c34f49aca0a3f6803dfa36378f74edc3b13a3d6。未合入 main，未申请外部审核。接手先 fetch 并检查状态、远端历史及[验收记录](ACCEPTANCE.md)，以实际最新分支为准。

## 先验收设备候选

[0.1.0（1）完整交付包](https://github.com/Darkspace-As/ClipFlow/actions/runs/51641732737/artifacts/17790399397) 由 3e01cab 在 [真机构建](https://github.com/Darkspace-As/ClipFlow/actions/runs/51641732737) 生成。未签名，需同时重签应用和扩展并配置 App Group。保留 30 天。校验值、实际测试范围及截止时间见[验收记录](ACCEPTANCE.md)。后续文档与核验脚本提交不改变该 IPA。可按[设备验收单](DEVICE_CANDIDATE.md)复测或重新生成。

下一步按手机反馈优先解决安装、共享容器、本机归档和恢复问题，之后继续平台适配。115 暂未配置 AppID，保留实现和接入条件，不要求测试者提供密钥或 Cookie。

## 第二阶段 · dom/2.3

- [小黑盒加载](https://github.com/Darkspace-As/ClipFlow/commit/dadc1e1)后续接入[评论图和精确回复目标](https://github.com/Darkspace-As/ClipFlow/commit/831fe3d)及[同帖文件和导航诊断](https://github.com/Darkspace-As/ClipFlow/commit/3f182fd)。Linux 真实联网回归 53 项通过。[3f182fd 原生验收](https://github.com/Darkspace-As/ClipFlow/actions/runs/51633370192/job/159597918666)已通过 App、分享扩展、iPhone 17 Pro 模拟器保存和重启重读。详情见[实页记录](CAPABILITIES.md)和[验证方式](ACCEPTANCE.md)。
- 对小黑盒沿用原有五个地址并新增三篇。点「打开原网页并提取已加载内容」和「提取全文」，等待正文与图片列表稳定。遇到空白可手动重载，出现登录或不可用提示时停止。保留失败样本 104629720、7b35719116f7 作为回归对照。三轮 WebKit 复测均取得其余 6 篇，后两轮每次实存 28 个图片文件，含 3 张评论图。5 篇仅有发布月日，1 篇只有编辑时间原文。下轮检查真实页面显示、采样失败原因、正文段落和图片。
- 酷安 4 个新可读样本实存 36 张正文图，均只见评论计数。小红书实测 12 条含 8 条回复及 1 张评论图，包含直接回复另一条回复。可使用「从同帖 HTML 补采评论」或在临时网页逐页添加。小红书结构化数据需「前 N 条」或「授权内继续」。收件提交后即可移除选取的文件，打开预览检查并保存新版本。
- 下一轮优先取得获准保存、带稳定编号的酷安原评论和两站有下一页的实际页面。先核对同一帖子两页的不同评论编号、重号去重和回复指向，再测断点续采。禁止使用不明内部游标拼接请求。页面仅显示计数时保留该事实。记录输入类型和时间，不提交用户原始 HTML 或访问参数。
- iOS 真机、115 授权条件见下文。两者均不影响本地解析、文件补采和 WebKit 回归。

## 上轮记录 · dom/2.2

应用代码 [be5148c](https://github.com/Darkspace-As/ClipFlow/commit/be5148c) 接续 [59fb729](https://github.com/Darkspace-As/ClipFlow/commit/59fb729)。支持小黑盒图文和长文、酷安长图文、可见回复逐页合并、同帖公开评论链接的有限翻页与续采，以及地址轮换后的图片补采。Linux 开启实际联网 40 项通过。小红书展示图 9/9 通过轮换重取。3 条酷安公开页面实存 42 个图片文件，均没有返回评论正文。小红书的公开分享页取得部分原评论和回复，没有可用的公开评论翻页链接。

- [Xcode 26.6 构建与模拟器测试](https://github.com/Darkspace-As/ClipFlow/actions/runs/51618858453/job/159549359004)通过主应用、分享扩展和文本收件保存重开。此前两轮模拟器查询或启动超时，详见验收记录。设备分享、Vision 识别及 115 正式授权需单独验收。
- [同一提交的 WebKit 复测](https://github.com/Darkspace-As/ClipFlow/actions/runs/51618858453/job/159565685079)取得小黑盒 3/5 篇、12 个图片文件与 12 条评论含 3 条回复。首次运行仅有 1/5 篇，需继续复核临时页面快照失败。两篇只显示发布月日，一篇仅有编辑时间提示，均无完整发布时间。
- 检查 [dom/2.2 样本和限制](CAPABILITIES.md) 与[原生及跨进程验收](ACCEPTANCE.md)，分别查看真实内容、来源显示总数、合成测试和未验证的接口。
- 重测 `CLIPFLOW_REPAIR=rotated` 需要真实可访问的小红书移动分享页，默认等待 75 秒。旧地址不可用是在客户端模拟，轮换后的地址由公开页面提供。失败时检查数量和新链接实际下载结果，不记录签名参数。
- 翻页只跟随明确的同帖公开 HTML 链接。网站仅提供内部游标、引导打开 App 或要求扫码时，请保留输入。下一批样本应覆盖有稳定评论编号的酷安公开动态、含展开回复的小红书页面、真实分页与登录或访问过期。仅合成输入通过的行为仍待实际页面验证。

## 前一轮基线

应用代码 [9fbe3df](https://github.com/Darkspace-As/ClipFlow/commit/9fbe3df) 增加了小红书公开笔记和回复、酷安图片保存、小黑盒已加载页面提取，以及持久化补采任务。Linux Swift 6.1.2 开启真实网络后 32 项通过。实测小红书 9 张展示图、头像、12 条评论含 8 条回复，酷安配图和头像已保存，两项补采均跨进程恢复。小黑盒的匿名静态链接仍需用户打开并确认页面。[样本表](CAPABILITIES.md)逐项列出缺失。

[9fbe3df 原生检查](https://github.com/Darkspace-As/ClipFlow/actions/runs/51608637489) 通过 Xcode 26.6 主应用、扩展、macOS 核心测试和 iPhone 17 Pro 模拟器的文本保存重开测试。Mac 上使用应用的 WebKit 路径实取一篇小黑盒文章 3,415 字符，另两篇未取得。该次未下载图片，后续已按同组样本扩大验证。

此前 [696c3ed 工作流](https://github.com/Darkspace-As/ClipFlow/actions/runs/51601857226) 已通过 Xcode 26.6 构建、扩展资源检查、macOS 核心测试及 iPhone 17 Pro 模拟器的文本保存重开 UI 测试。已核对完整构建日志，分享控制器之前的两条并发警告均已消失。详情见[验收记录](ACCEPTANCE.md)。

## 从哪里继续

- 先按 [README](../README.md) 打开工程。主应用和分享扩展使用同一份 Config/Project.xcconfig 与 Config/ClipFlow.entitlements。临时开发配置写在未跟踪的 Config/Local.xcconfig。根目录的 Package.swift 提供可独立测试的核心。
- 当前实现以本机收件、可编辑预览、持久档案和一键导出恢复为核心。输入、快照、归档和云盘任务都可在文件系统检查。[数据流](ARCHITECTURE.md)与[格式](ARCHIVE_FORMAT.md)列出目录、清理边界和容量限制。
- App 的快捷指令与分享扩展写同一收件箱。启动或回前台会继续初次采集。任务中断后重新打开应用，已生成预览的输入可手动重试。115 任务重启后需点继续，避免未经确认重新外传。
- 115 正式路径为 OAuth 设备扫码、目录、文件初始化、OSS 普通与分片、最后提交标记、全新资料区取回。测试使用替换传输。当前无法确认真实回调契约、同机扫码或远端归档结果。

### 重跑第二阶段

- Linux Swift 6.1 和 zlib 环境中执行 `CLIPFLOW_LIVE=1 swift test`，再执行 `bash docs/verification/share-transfer.sh`。后一个脚本只测试分享扩展的文件交接。
- 按 [README](../README.md) 使用 pages.sh 复测公开页面。用户保存的预处理结果可用 `CLIPFLOW_HTML_FILE=/path/to/page.html bash docs/verification/pages.sh 'https://www.coolapk.com/feed/75606989'` 本机验证，替换为文件对应的真实网址。勿将原始页面、签名资源地址、个人笔记或登录信息提交到仓库。
- App 内可以手动打开原网页并提取已加载内容，或单独重试失败图片及补采评论。也可从失败预览选择补充 HTML，回收件箱打开新增任务。恢复前后检查正文、来源、显示总数与实取评论、图片结果、原有笔记。此前的任务仍会保留。

## 需要具备的条件

1. Apple 开发团队、可配置的两个 Bundle ID 和共用 App Group、iPhone 与 iPad。未分配的标识不可直接作为正式签名。
2. 115 开发者入驻、创建且获审的应用、合适 AppID 与目录、文件、上传、续传、下载权限。用获授权设备确认测试账号及指定的空目录。不要在聊天、Git 或 CI 中粘贴账号密码、AppSecret、令牌、二维码或签名私钥。
3. 用户允许归档的原始多图、截图、本地视频及优先平台真实分享材料。提供原文时间、作者、可见评论等可比对信息，对受限内容使用已获准的页面或导出文件。没有必要交出浏览器 Cookie。

## 继续开发顺序

1. 优先用获准的 Safari 页面核验小红书、小黑盒和酷安图文，补多级评论、图片失败、抖音移动页变化与短链失效的真实样本。完成签名和 115 正式条件后并行验证同机扫码、115 端到端。校对 OSS 签名、回调、临时凭据到期、服务端分片列表和取消清理，实测跨账号切换时的任务隔离。记录成功与失败原始状态，日志只留脱敏信息。
2. 进行 Safari 和照片收件的真机压力测试，补多文件接收总事务、受保护数据锁定、图片失败细分原因及缓存回收，验证 iPad 导航与大字体。大库可迁移到 SQLite FTS，保留当前可移植归档。
3. 按[适配矩阵](CAPABILITIES.md)逐个补齐国内四个平台，再接海外获批 API。现有 DOM 规则不能保证拿到登录后正文或全部回复。实现各来源独立刷新、删除、导出与保留策略后才开放 API 数据归档。
4. 增强批量队列、历史版本对比、评论附件、可授权分页和补采。可选 Python 增强尚未接入，用于额外选定的材料，本机和 115 核心流程无需该服务。
