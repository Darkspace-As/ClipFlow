# 摘存 · ClipFlow

**界面重构候选版**　·　2026-12-28　·　0.2.0　·　iOS / iPadOS 17+

[开发状态与成果记录](docs/DEVELOPMENT_STATUS.md) · [未来开发路线图](docs/ROADMAP.md) · [本机构建与签名](docs/BUILD.md) · [平台能力矩阵](docs/PLATFORM_MATRIX.md) · [归档格式](docs/ARCHIVE_FORMAT.md)

ClipFlow 是面向 iPhone 和 iPad 的原生内容剪藏工具。它把网页、文章、社交帖子、图集、视频资料和文件整理成可以离线阅读、搜索、编辑和带走的个人资料库。目标是让至少 70～80 个常用来源能保存有阅读价值的内容，并支持 Markdown 归档和可选的 115 网盘存取。

本分支 `feat/clipflow-ui-themes` 继续开发界面与真机候选包，沿用之前的数据格式。历史冻结记录及平台验证范围保留。构建结果以 [设备构建记录](https://github.com/Darkspace-As/ClipFlow/actions/workflows/candidate.yml?query=branch%3Afeat%2Fclipflow-ui-themes) 为准。未签名 IPA 需要重签主应用和两项扩展。

## 设置中的外观选项

- **界面主题**提供浮光、留白、素纸、脉动。新安装默认浮光并跟随系统明暗。旧版的暖纸迁到素纸，其他色彩偏好保留为强调色。
- **应用图标**按极简、多彩、淡彩、几何分组，每组四枚。极简中的青签是默认图标。选中状态从系统读取，独立于主题。
- **布局与卡片**提供六种浏览方式。可选择跟随主题，或固定全局布局。单独设置的分类布局优先，图库与辅助字号有自己的适配。
- iPhone 从左上侧栏进入设置。iPad 宽屏直接从侧栏进入。设置内搜索可定位快捷按钮、自动化、备份及诊断等二级选项。

## 从收录到恢复

| 操作 | 已有实现与边界 |
| --- | --- |
| 收录 | 粘贴、批量网址、书签、Safari 页面与选区、系统分享、相机、截图和文件。输入先落盘，打开应用后查看预览并确认保存。扩展的真实交接仍待设备验证。 |
| 阅读 | 正文、来源、实际取得的图片、可用评论与个人笔记分开保存。支持原文入口、图集、本地视频和朗读。离线可用范围取决于当次保存结果。 |
| 整理 | 收藏、分类、搜索三项主导航，另有文件夹、标签、星标、归档、回收站、回顾和规则。关键词搜索可在本机运行，Vision 与 Spotlight 仍需系统验证。 |
| 导出 | 单篇 Markdown 目录或 ZIP，批量或文件夹筛选结果可导出带索引的 ZIP。打开 `article.md` 阅读单篇，批量从 `index.md` 开始。完整资料迁移请使用整库备份。 |
| 恢复 | 从收录页选择导出的归档。经分享、拖放或外部打开进入收件箱的 ZIP 需确认后恢复。同版本单篇 ZIP 可只补回缺失附件，保留已有文件和笔记。 |
| 外部存储 | 115 采用可选的单向版本归档，iCloud Documents 独立配置。两者均未完成真实账号闭环，本机剪藏可独立使用。 |

普通文件导入时，一起选中 Markdown、配图和附件，可将唯一匹配的行内引用改写为相对路径。只打开一个文件时，应用不会自行读取旁边的目录。本人提供的私密材料按主动输入处理。

## 平台范围

[产品矩阵](docs/PLATFORM_MATRIX.md#产品计数)按来源去重，共 **129 个入口**。其中 **80 个有 L2 样本证据**，42 个部分可用或待确认，7 个受限。L2 指指定样本确实保存了可读正文、作品说明或相应核心内容。该计数不代表实时可用率、整站支持或 iOS 实测结果。

- 有记录的样本包括微博、酷安、V2EX、掘金、36氪、TikTok、X、Instagram、GitHub、Wikipedia 等。具体内容类型和日期见矩阵。
- 微信视频号、朋友圈、QQ 空间和 Discord 只接收本人有权提供的材料。登录、付费、验证码和授权边界照常生效。
- 普通网页保留通用提取能力。正文直连、历史 HTML、可见页面、文本回放、手动输入和附件下载分别记录。媒体链接或封面不代表已保存视频。

## 技术与目录

应用使用 SwiftUI，分享扩展使用 UIKit 与 Safari 预处理，小组件使用 WidgetKit。Swift Package Manager 组织共享代码。收件、快照、附件和待上传任务保存在本地目录及 JSON 文件中。通过 App Group 共享数据，凭据使用 Keychain。常规剪藏不需要自托管服务。

| 路径 | 职责 |
| --- | --- |
| [App](App/) · [Share](Share/) · [Widget](Widget/) | 应用、扩展、小组件及各自资源，图标位于 [Assets.xcassets](App/Assets.xcassets/) |
| [Sources/Intake](Sources/Intake/) | 持久收件、附件复制、小组件数据投影 |
| [Sources/ClipCore](Sources/ClipCore/) | 来源解析、资料库、阅读、整理、归档、备份与外部连接 |
| [ClipFlow.xcodeproj](ClipFlow.xcodeproj/) · [Config](Config/) | 共享 scheme、目标、签名和权限模板 |
| [Package.swift](Package.swift) · [Package.resolved](Package.resolved) | 依赖声明和锁定版本 |
| [Tests](Tests/) · [UITests](UITests/) · [docs/verification](docs/verification/) | 核心用例、设备界面用例、历史复现工具 |
| [Scripts](Scripts/) · [.github/workflows](.github/workflows/) | 本地检查、打包及历史 CI 配置 |
| [docs](docs/) | 需求、证据、限制和恢复指引 |

## 构建与运行

以下命令用于此候选分支。已有工作区先检查改动，勿用下方新检出步骤覆盖。

```sh
git clone --branch feat/clipflow-ui-themes https://github.com/Darkspace-As/ClipFlow.git
cd ClipFlow
git status -sb
git rev-parse HEAD
python3 -B Scripts/check_project.py
python3 -B Scripts/check_appearance.py
```

在 Mac 安装包含 iOS SDK、Swift 6 工具链和所需模拟器的完整 Xcode。首次解析包依赖需要网络。打开 `ClipFlow.xcodeproj`，选择共享 `ClipFlow` scheme 和模拟器，执行 Run。可先粘贴一段文字，预览、保存，关闭后重开并离线搜索。

- 在没有 `Config/Local.xcconfig` 的干净检出执行 `bash Scripts/check-apple.sh --ipa --ui`，检查设备 Release、未签名包及两类模拟器 UI。未签名包需重新签名。
- macOS 或 Linux 可用 `swift test -c release` 验证核心包。联网样本另行显式开启。核心测试无法代替 Apple 构建。

### 签名与共享

在本机忽略的 `Config/Local.xcconfig` 配置已注册的 `BASE_BUNDLE_ID`、`DEVELOPMENT_TEAM` 与 `CLIP_GROUP`。主应用、`.Share`、`.Widget` 应共享同一组，描述文件均需覆盖测试设备。小组件还需数据保护。按[构建说明](docs/BUILD.md)配置证书后运行 `python3 -B Scripts/build_device.py` 生成并核验本地开发包。切换标识或资料区前先备份。

115 的 `DRIVE_APP_ID` 可留空。详见 [115 接入说明](docs/STORAGE_115.md)。选择启用 iCloud 时，同时设置 `CLIPFLOW_ICLOUD_CONTAINER` 和 `CLIPFLOW_APP_ENTITLEMENTS = Config/ClipFlow-iCloud.entitlements`，再在应用内确认范围。不要提交私人配置、授权材料或用户归档。

## 真机检查

在设备上验证主题切换、图标切换和恢复默认，再检查收录、分享、重启及离线阅读。可使用 `python3 -B Scripts/check_appearance.py 路径.ipa` 对照 iPhone 与 iPad 的图标清单。构建通过不会自动确认系统图标切换、真实账号授权或跨应用共享状态。

## 许可

截至冻结日，项目没有声明整体开源许可证。公开可见不代表已授权再分发。如需使用或分发项目代码，请先向权利人确认。SwiftSoup 和 ZIPFoundation 的许可及版权信息见[第三方声明](THIRD_PARTY_NOTICES.md)。导入和分享内容时请遵守来源平台的权限及版权要求。
