# 验证记录 · 2026-12-25

本次实现从 `953d224d5ca02f08e979c3f89e0a5d6bf57882f3` 开始。上一轮验证树为 `979d44b`。本轮从 `6812836` 续作，最终代码树为 `c859c123cd87284de4f1d62ee9d05a7bfc1ad9b8`。工作站为 Windows、PowerShell 与 WSL x86_64，Linux Swift 6.1.2。部署目标沿用项目的 iOS / iPadOS 17.0。未获得本次重构的 Xcode 构建、IPA、模拟器、真机或界面截图。

## 本地执行结果

|检查|结果及边界|
|---|---|
|SwiftPM Debug + CLIPFLOW_LIVE=1|97 项通过，0 失败。仅 Swift Package 和 XCTest，可替换客户端的 115 测试不包含正式账号。|
|SwiftPM Release + CLIPFLOW_LIVE=1|97 项通过，0 失败。ZIPFoundation 0.9.21 在 Linux 报 PrivacyInfo.xcprivacy 为未处理资源。|
|七进程回归|从 W3C 取得 Cool URIs don't change，正文计数 17,746，图片 1/2，评论未请求。进程 503、504、514 接收、预览、保存。519、524、529、534 分别在独立无外网命名空间检索、导出 ZIP、恢复到新库、重新打开。恢复快照 6AC9D29B-B817-4A89-8C6A-0B90A22EA7D5。Markdown、笔记、资源次序和实际本机附件逐字节一致。未保存的另一张图片仍标缺失。|
|分享接收回调|Swift 6 严格并发与警告视作错误，80 文件按序、输入缺失和取消通过。使用模拟 NSItemProvider，不证明系统扩展已启动。|
|Swift 前端语法|App、Share、Widget、UITests 对 arm64-apple-ios17.0 进行 -parse。没有加载 Apple SDK，无法证明 API 类型、可用性或运行行为。|
|工程与配置|check_project.py 核对 scheme、27 个主应用源文件、分享源文件、2 个组件源文件（含共享 OpenIntent）、UI 测试、扩展嵌入、App Group、资源和签名模板。plutil 检查工程、三个 Info.plist、三份 entitlements（含可选 iCloud 模板）通过。候选脚本 bash -n 通过，未产出 IPA。|
|同步|两个临时资料区与一个普通交换目录。检查关闭时零访问、用户图保留、精简升级完整、独立编辑、延迟事件、过期选择、损坏包、重试、删除隔离和同时间排序。真实 iCloud、Keychain 与文件提供器未执行。|
|播放、专注与分类|播放 ID、UTF-16 朗读边界、恢复偏好、筛选优先级、过期回调、分类修订、备份及恢复已有分类通过。均为核心逻辑。|
|网页|node --check 及独立 Chrome 159 执行 [预处理样本](../verification/preprocess.html) 通过。国内四站真实联网、浏览器与补采记录见[能力表](../CAPABILITIES.md)。真实小红书和酷安翻页均未通过验证。|
|过程记录|模块仍在并行修改时的一次核心构建中止，固定快照后重新验证，随后在合并工作区复测。Apple 构建脚本在本机按环境检查退出，未开始 Apple 编译。|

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

6. iCloud Documents 需在主应用绑定同一有效容器，在两个独立测试库启用。交替开关网页图，测试飞行模式下双方改笔记、迟到事件、明确选版、账号切换、进程终止和缓存释放。检查本机原件与另端笔记。登录或容器不可用时确认暂停。
7. 系统设置添加摘存专注过滤器，检查手动优先与解除、投屏遮挡。播放器检查隐私暂停、耳机断开、声线缺失、重启不自播。UI 测试包含文本保存重启和空文件夹重启，均未执行。

## 本轮核对的接口依据

- [iCloud 服务配置](https://developer.apple.com/documentation/xcode/configuring-icloud-services)、[账号标识](https://developer.apple.com/documentation/foundation/filemanager/ubiquityidentitytoken)、[容器](https://developer.apple.com/documentation/foundation/filemanager/url(forubiquitycontaineridentifier:))、[文件协调](https://developer.apple.com/documentation/foundation/nsfilecoordinator/coordinate(writingitemat:options:error:byaccessor:))、[元数据变化](https://developer.apple.com/documentation/foundation/nsnotification/name-swift.struct/nsmetadataquerydidupdate)、[驱逐本机缓存](https://developer.apple.com/documentation/foundation/filemanager/evictubiquitousitem(at:))。
- [专注模式过滤器](https://developer.apple.com/documentation/appintents/setfocusfilterintent)、[当前设置](https://developer.apple.com/documentation/appintents/setfocusfilterintent/current)、[场景录制](https://developer.apple.com/documentation/swiftui/environmentvalues/isscenecaptured)、[滚动定位](https://developer.apple.com/documentation/swiftui/view/scrollposition(id:anchor:))、[系统朗读](https://developer.apple.com/documentation/avfaudio/avspeechsynthesizer)、[语音特征](https://developer.apple.com/documentation/avfaudio/avspeechsynthesisvoice/voicetraits)、[禁止影片外部引用](https://developer.apple.com/documentation/avfoundation/avassetreferencerestrictions/forbidall)。

- [Apple 自定义液态玻璃](https://developer.apple.com/documentation/swiftui/applying-liquid-glass-to-custom-views)、[分栏](https://developer.apple.com/documentation/swiftui/navigationsplitview)、[控制中心与共享 Intent](https://developer.apple.com/documentation/widgetkit/creating-controls-to-perform-actions-across-the-system)、[WidgetKit 更新约束](https://developer.apple.com/documentation/widgetkit/keeping-a-widget-up-to-date)。
- [Vision 识别](https://developer.apple.com/documentation/vision/vnrecognizetextrequest)、[本机句向量](https://developer.apple.com/documentation/naturallanguage/nlembedding/sentenceembedding(for:))、[Core Spotlight](https://developer.apple.com/documentation/corespotlight/cssearchableindex)、[本机认证](https://developer.apple.com/documentation/localauthentication/lacontext)、[目录授权](https://developer.apple.com/documentation/uikit/providing-access-to-directories)。
- [Notion Markdown](https://developers.notion.com/guides/data-apis/working-with-markdown-content)、[创建页面](https://developers.notion.com/reference/post-page)、[flomo URL Scheme](https://help.flomoapp.com/advance/api.html)。针对 Notion 的请求指定 2026-12-01、markdown_version v2。flomo 只打开填写内容的应用，飞书和 Apple 备忘录走系统分享，由系统和对方应用决定是否可用。
