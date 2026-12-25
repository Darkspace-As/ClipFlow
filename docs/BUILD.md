# 本机构建与验收

使用 feat/clipflow-platform-breadth-first 的干净检出。最低 iOS / iPadOS 17，需完整 Xcode、Swift 6 工具链及 iOS SDK。首次构建需要解析 Swift Package 依赖。所有命令在仓库根目录执行，仅写本地文件。

## 无签名检查

在 Mac 安装 iPhone 和 iPad 模拟器后运行以下命令。建议使用专用空白模拟器，UI 用例会保存测试收藏和文件夹。可通过 CLIPFLOW_IPHONE_UDID 和 CLIPFLOW_IPAD_UDID 指定模拟器。

```sh
git status -sb
git rev-parse HEAD
bash Scripts/check-apple.sh --ipa --ui
```

本地默认版本 0.1.0（2）。`--ipa` 需要没有 Config/Local.xcconfig 的干净检出。先构建 iphoneos Release，核对三个目标的资源与 Mach-O 平台，再将未签名包、BUILD-INFO、SHA256SUMS 与 INSTALL.txt 写入 `DerivedData/Unsigned-<提交前12位>/`。脚本核对源码、版本、权限说明和校验值，记录包内隐私清单路径。目录已存在时请先保留到别处。无签名包需要重签。

随后执行 Debug 模拟器构建。`--ui` 在 iPhone、iPad 上测试手动收录、重开阅读、离线文件校验和空文件夹，将结果保存在 `DerivedData/Validation.<随机后缀>/`。脚本用 [xcresulttool](https://developer.apple.com/documentation/xcode-release-notes/xcode-16_3-release-notes) 读取两种机型的 xcresult，导出各自的 .attachments 图片和 .ui.json 摘要。缺运行时、漏跑、跳过、用例失败或无截图时会失败，先前通过包检查的 IPA 仍会保留。仅检查构建与 UI 时去掉 `--ipa`。Safari 与照片分享需要另测。

单独生成未签名候选需使用没有 Config/Local.xcconfig 的检出，执行 `bash Scripts/build-candidate.sh`。输出 DerivedData/Candidate/ClipFlow-unsigned.ipa、BUILD-INFO、INSTALL.txt 和 SHA256SUMS。未签名包无法直接安装。旧版两目标产物仅见[历史记录](DEVICE_CANDIDATE.md)。

## 开发签名候选

按 [README 签名配置](../README.md#签名与共享) 准备未跟踪的 Config/Local.xcconfig。在 Xcode 先完成开发证书及主应用、.Share、.Widget 三份授权配置。三者需覆盖同一组测试设备和 App Group。Widget 需启用数据保护。115 和 iCloud 可留空。

```sh
python3 -B Scripts/build_device.py
```

使用本机支持 debugging 导出的 Xcode，执行 Release archive 与本地 exportArchive。脚本不启用自动注册设备、自动更新描述文件或上传。检查导出的 IPA 内资源、版本、Git SHA、三个设备平台二进制、签名、描述文件有效期、组权限和共同设备。可在本机设置 CLIPFLOW_IPHONE_DEVICE 或 CLIPFLOW_IPAD_DEVICE 为目标设备 UDID，逐个核对覆盖范围。报告只写数量。成功输出在 DerivedData/Device-提交短码/，其中包含三份设备授权信息的 IPA 只供本人测试，禁止公开上传。保留 SHA256SUMS 和 BUILD-INFO。

签名开发包的 BUILD-INFO 记录三个可执行文件的 UUID。仅将与最终二进制匹配的 arm64 调试符号保存在同目录的 `Symbols/` 下。若缺少匹配项，脚本会警告并标为 null。将该目录与对应 IPA 私下保存，便于[定位崩溃](https://developer.apple.com/documentation/xcode/building-your-app-to-include-debugging-information)。

在 Xcode 的 Devices and Simulators 选择注册设备安装，分开验收手机和平板。用 Safari 分享文章和选区，照片分享多图，检查来源、顺序、OCR 和失败重试。保存后结束 App、断网、重开、搜索、查看图片、导出 ZIP 到文件 App，并在独立测试库恢复。记录真实截图、系统版本、签名组和构建标识。签名检查无法证明扩展能运行。

在「帮助与诊断」区分包内配置和主应用实际读到的分享。记录扩展构建与收件时间，确认本次分享出现在收件箱。iPad 分屏保持阅读打开，从另一应用分享同一批次，检查阅读位置不被重置且每条只入队一次。再测锁定、解锁与下拉刷新。用「文件」分享单篇和批量 ZIP，确认暂存状态，移走测试副本后在主应用确认恢复。重复导入须保留笔记，损坏的包须留待处理。分享暂存单个文件上限 512 MiB，扩展接收超时 45 秒，大包优先走主应用导入。

参考 Apple 的[命令行构建说明](https://developer.apple.com/library/archive/technotes/tn2339/_index.html)和[描述文件与签名权限核对说明](https://developer.apple.com/documentation/technotes/tn3125-inside-code-signing-provisioning-profiles)。本轮 Windows 未运行 Apple 构建。
