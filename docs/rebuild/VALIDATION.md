# 验证记录 · 2026-12-25

本次实现从 `953d224d5ca02f08e979c3f89e0a5d6bf57882f3` 开始。以下结果对应功能树 `979d44bbb8fab0faa0a78ffa097b5a04875a3cfe`。工作站为 Windows、PowerShell 与 WSL x86_64，Linux Swift 6.1.2。部署目标沿用项目的 iOS / iPadOS 17.0。未获得本次重构的 Xcode 构建、IPA、模拟器、真机或界面截图。

## 本地执行结果

|检查|结果及边界|
|---|---|
|SwiftPM Debug + CLIPFLOW_LIVE=1|79 项通过，0 失败。仅 Swift Package 和 XCTest，可替换客户端的 115 测试不包含正式账号。|
|SwiftPM Release + CLIPFLOW_LIVE=1|79 项通过，0 失败。ZIPFoundation 0.9.21 在 Linux 报 PrivacyInfo.xcprivacy 为未处理资源。|
|七进程回归|从 W3C 取得 Cool URIs don't change，正文计数 17,746，图片 1/2，评论未请求。进程 580、581、591 接收、预览、保存。596、601、606、611 分别在独立无外网命名空间检索、导出 ZIP、恢复到新库、重新打开。恢复快照 0B4C1184-5D8C-4233-82FA-ABF402461E71。Markdown、笔记、资源次序和实际本机附件逐字节一致。未保存的另一张图片仍标缺失。|
|分享接收回调|Swift 6 严格并发与警告视作错误，80 文件按序、输入缺失和取消通过。使用模拟 NSItemProvider，不证明系统扩展已启动。|
|Swift 前端语法|App、Share、Widget、UITests 对 arm64-apple-ios17.0 进行 -parse。没有加载 Apple SDK，无法证明 API 类型、可用性或运行行为。|
|工程与配置|check_project.py 核对 scheme、22 个主应用源文件、分享源文件、2 个组件源文件（含共享 OpenIntent）、UI 测试、扩展嵌入、App Group、资源和签名模板。plutil 检查工程、三个 Info.plist、两份 entitlements 通过。候选脚本 bash -n 通过，未产出 IPA。|
|问题与复测|第一次 Release 编译期间规则文件被并行更新，停止后重跑成功。v2 分离笔记后文件连接测试有两处旧路径断言失败，改为同时核对独立笔记、正文链接和外部编辑保护，完整双配置复测通过。|

范围见 [STATUS](STATUS.md)。公开网页网络测试使用 [W3C 原文](https://www.w3.org/Provider/Style/URI.html)。未对接口返回、成功分享弹窗或生成本地副本作云端验收推断。未使用其他聊天中存放的材料。

### Linux 复现

```sh
python3 -B Scripts/check_project.py
swiftc -parse -target arm64-apple-ios17.0 App/*.swift
swiftc -parse -target arm64-apple-ios17.0 Widget/*.swift App/LaunchIntent.swift
swiftc -parse -target arm64-apple-ios17.0 Share/*.swift UITests/*.swift
plutil -lint -- ClipFlow.xcodeproj/project.pbxproj App/Info.plist Share/Info.plist Widget/Info.plist Config/ClipFlow.entitlements Widget/ClipFlowWidget.entitlements
bash -n Scripts/build-candidate.sh
bash docs/verification/share-transfer.sh
export CLIPFLOW_SCRATCH="$(mktemp -d)"
CLIPFLOW_LIVE=1 swift test --scratch-path "$CLIPFLOW_SCRATCH" -j 5
CLIPFLOW_LIVE=1 CLIPFLOW_OFFLINE=1 bash docs/verification/restart.sh
```

最后一条需要允许子进程执行 unshare --net 的 Linux 环境、SwiftPM 6.1 布局、zlib 与首次获取依赖的网络。不调整主机网络。

## Apple 平台未执行的验收

在 macOS 本地打开项目或执行下列命令。使用 xcodebuild 自带的设备列表选实际存在的 iPhone 和 iPad，各跑一轮。默认配置可先禁用签名做模拟器检查。Liquid Glass 分支需要支持该 API 的 SDK 与 Swift 6.2 或更新编译器。旧系统保留材质或不透明回退。

```sh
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

## 本轮核对的接口依据

- [Apple 自定义液态玻璃](https://developer.apple.com/documentation/swiftui/applying-liquid-glass-to-custom-views)、[分栏](https://developer.apple.com/documentation/swiftui/navigationsplitview)、[控制中心与共享 Intent](https://developer.apple.com/documentation/widgetkit/creating-controls-to-perform-actions-across-the-system)、[WidgetKit 更新约束](https://developer.apple.com/documentation/widgetkit/keeping-a-widget-up-to-date)。
- [Vision 识别](https://developer.apple.com/documentation/vision/vnrecognizetextrequest)、[本机句向量](https://developer.apple.com/documentation/naturallanguage/nlembedding/sentenceembedding(for:))、[Core Spotlight](https://developer.apple.com/documentation/corespotlight/cssearchableindex)、[本机认证](https://developer.apple.com/documentation/localauthentication/lacontext)、[目录授权](https://developer.apple.com/documentation/uikit/providing-access-to-directories)。
- [Notion Markdown](https://developers.notion.com/guides/data-apis/working-with-markdown-content)、[创建页面](https://developers.notion.com/reference/post-page)、[flomo URL Scheme](https://help.flomoapp.com/advance/api.html)。针对 Notion 的请求指定 2026-12-01、markdown_version v2。flomo 只打开填写内容的应用，飞书和 Apple 备忘录走系统分享，由系统和对方应用决定是否可用。
