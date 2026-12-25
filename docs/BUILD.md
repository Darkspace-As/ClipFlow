# 本机构建与验收

使用 feat/clipflow-platform-breadth-first 的干净检出。最低 iOS / iPadOS 17，需完整 Xcode、Swift 6 工具链及 iOS SDK。首次构建需要解析 Swift Package 依赖。所有命令在仓库根目录执行，仅写本地文件。

## 无签名检查

在 Mac 安装 iPhone 和 iPad 模拟器后运行以下命令。建议使用专用空白模拟器，UI 用例会保存测试收藏和文件夹。可通过 CLIPFLOW_IPHONE_UDID 和 CLIPFLOW_IPAD_UDID 指定模拟器。

```sh
git status -sb
git rev-parse HEAD
bash Scripts/check-apple.sh --ui
```

检查 Debug 模拟器、Release 真机平台、三个目标资源和每个 Mach-O 的平台。UI 用例包括手动收录、退出重开和空文件夹，截图在控制台指明的本地 xcresult 内。缺任一运行时或没有用例通过都应停止。不要把这些用例当成系统 Safari 分享测试。

单独生成未签名候选需使用没有 Config/Local.xcconfig 的检出，执行 `bash Scripts/build-candidate.sh`。输出 DerivedData/Candidate/ClipFlow-unsigned.ipa、BUILD-INFO、INSTALL.txt 和 SHA256SUMS。未签名包无法直接安装。旧版两目标产物仅见[历史记录](DEVICE_CANDIDATE.md)。

## 开发签名候选

按 [README 签名配置](../README.md#签名与共享) 准备未跟踪的 Config/Local.xcconfig。在 Xcode 先完成开发证书及主应用、.Share、.Widget 三份授权配置。三者需覆盖同一组测试设备和 App Group。Widget 需启用数据保护。115 和 iCloud 可留空。

```sh
python3 -B Scripts/build_device.py
```

使用本机支持 debugging 导出的 Xcode，执行 Release archive 与本地 exportArchive。脚本不启用自动注册设备、自动更新描述文件或上传。检查导出的 IPA 内资源、版本、Git SHA、三个设备平台二进制、签名、描述文件有效期、组权限和共同设备。可在本机设置 CLIPFLOW_IPHONE_DEVICE 或 CLIPFLOW_IPAD_DEVICE 为目标设备 UDID，逐个核对覆盖范围。报告只写数量。成功输出在 DerivedData/Device-提交短码/，其中包含三份设备授权信息的 IPA 只供本人测试，禁止公开上传。保留 SHA256SUMS 和 BUILD-INFO。

在 Xcode 的 Devices and Simulators 选择注册设备安装，分开验收手机和平板。用 Safari 分享文章和选区，照片分享多图，检查来源、顺序、OCR 和失败重试。保存后结束 App、断网、重开、搜索、查看图片、导出 ZIP 到文件 App，并在独立测试库恢复。记录真实截图、系统版本、签名组和构建标识。签名检查无法证明扩展能运行。

参考 Apple 的[命令行构建说明](https://developer.apple.com/library/archive/technotes/tn2339/_index.html)和[授权核对说明](https://developer.apple.com/library/archive/qa/qa1798/_index.html)。本轮 Windows 未运行 Apple 构建。
