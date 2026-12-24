# 真机测试候选包

以下工作流和两目标候选记录适用于原开发分支。重构分支禁止触发远端 CI，未构建新版 IPA。当前本地脚本还要求 ClipFlowWidget.appex 和小组件的 App Group 与数据保护配置，见[本地验收步骤](rebuild/VALIDATION.md)。

候选构建使用 [ClipFlow 专用工作流](../.github/workflows/candidate.yml)。它只打包开发分支上的未签名真机版本，不访问证书、Apple 账号或 115 登录信息。原生检查工作流另行编译和测试模拟器。发布渠道仅限本次开发测试。

## 下载与校验

交付包包含 ClipFlow-unsigned.ipa、SHA256SUMS、BUILD-INFO 和 INSTALL.txt，另提供独立 IPA。GitHub 下载需要登录，附件保留 30 天，具体到期时间以对应运行的 artifact 记录为准。保留未改动的原件，重签后校验值会变化。[上传动作说明](https://github.com/actions/upload-artifact/tree/v7.0.2)

下载后只解压外层 ZIP。用以下命令校验 IPA、构建信息及说明。

```sh
cd /path/to/unpacked-kit
shasum -a 256 -c SHA256SUMS
```

在包含该候选对应代码和验证脚本的仓库中，可以额外读取真实 ZIP 内的二进制、图标与扩展配置。以下参数对应[首个候选](https://github.com/Darkspace-As/ClipFlow/actions/runs/51641732737)，其他版本以实际运行记录为准。检查不会执行 IPA。

```sh
python3 -B docs/verification/CheckCandidate.py /path/to/unpacked-kit \
  --revision 3e01cab3867475d46689eee0d58956826e2cdbd0 --run 51641732737 --build 1 --attempt 1 --negative-tests
```

校验器核对两个可执行文件的 [Mach-O LC_BUILD_VERSION](https://github.com/apple-oss-distributions/xnu/blob/main/EXTERNAL_HEADERS/mach-o/loader.h)，要求平台为 iOS 设备 2，拒收 iOS 模拟器 7。检查设备族、版本、最低系统、可执行权限、主应用和扩展的提交号、共享组标识、两份预处理脚本、图标、授权说明与分享入口。仅接受该工作流生成的未签名、单架构 Release 产品。反向测试仅修改临时副本。

## 从干净检出构建

在 macOS 使用含 iOS SDK 的 Xcode、Python 3 和 SwiftPM。仓库根目录执行以下命令。

```sh
bash Scripts/build-candidate.sh
```

脚本使用 iphoneos SDK、Release 配置和 generic/platform=iOS 目的地。只取独立临时构建目录下的 Release-iphoneos/ClipFlow.app，核对后生成 DerivedData/Candidate。已有目录时请另存上一份。构建默认采用仓库的开发标识，拒绝包含 Config/Local.xcconfig 的工作区。CI 使用本工作流的运行编号作为 build number，本机默认为 1。两个目标的 Info.plist 记录同一提交号。BUILD-INFO 还会记录实际 Xcode 和 SDK 版本。

需要新候选时，在开发分支的提交消息中加入 `[clipflow-ipa]` 并推送。工作流只接受该仓库的指定开发分支，避免为普通提交自动分发 IPA。GitHub 的手动运行入口取决于默认分支上是否已经存在该工作流。无需为此更改 main。

## 安装前

未签名 IPA 无法直接安装。请使用有权签名的 Apple 开发团队，核对 [Apple 设备分发说明](https://developer.apple.com/documentation/xcode/distributing-apps-to-your-development-devices) 与 [App Groups 配置](https://developer.apple.com/documentation/xcode/configuring-app-groups)。

- 使用源码安装时，在另一份检出中按 [README](../README.md) 设置开发团队、已注册的主应用 Bundle ID 和 App Group。扩展标识为主应用标识追加 .Share。选择两个目标分别核对 Signing & Capabilities。将共享 scheme 的 Run 配置改为 Release，选择测试设备运行。此方式会重新编译，不能视为安装了下载的原始 IPA。
- 重签现有包时，主应用和分享扩展需要各自匹配的描述文件及同一组授权。使用已注册标识更新两个 Info.plist 的 CFBundleIdentifier、GroupIdentifier 和各自签名权限。先签内部组件和扩展，再签外层应用。请勿删除分享扩展。不要提交私钥、描述文件或带设备清单的签名包。
- 在 Mac 解压已重签的 IPA 后逐项检查签名。只在本机查看输出。对照各自描述文件确认签名团队、应用标识、设备、有效期和 com.apple.security.application-groups。共享组值应与两个 GroupIdentifier 一致。

```sh
for item in Payload/ClipFlow.app Payload/ClipFlow.app/PlugIns/ClipFlowShare.appex
do
  codesign --verify --strict --verbose=2 "$item"
  codesign -d --entitlements - "$item"
  plutil -extract CFBundleIdentifier raw "$item/Info.plist"
  plutil -extract GroupIdentifier raw "$item/Info.plist"
  security cms -D -i "$item/embedded.mobileprovision" | plutil -extract Entitlements xml1 -o - -
done
```

## 设备验收单

1. 联网粘贴 [W3C 文章](https://www.w3.org/Provider/Style/URI.html)。预览标题、正文及每张图的实际保存状态，保存至本机。
2. 结束应用，断开蜂窝和无线网络。重开后搜索 URIs，读取原文并打开已存图片。对照无法取得的图片是否明确标注。
3. 断网导出 ZIP，传入另一份空资料库并恢复。逐项核对标题、正文、已存图片及笔记。不要先删除唯一原件。
4. 从 Safari 分享当前网页及选区，从照片多选图片分享。待扩展确认接收后退出来源应用，检查主应用收件箱及顺序。出现共享空间不可用时，先查两个目标的签名与共享组。
5. 在 iPhone 和 iPad 分别测试截图 OCR 校订、原图保留、图集滑动、旋转与分栏。115 待配置时，本机操作应保持可用。

Linux 可用 `CLIPFLOW_OFFLINE=1 CLIPFLOW_LIVE=1 bash docs/verification/restart.sh` 复测同一代码的 Release 核心。需要支持 `unshare --net` 的隔离环境，七个进程中后四个分别在空网络命名空间运行。只验证 Swift 核心，不启动 iOS 应用或系统分享扩展。
