# 工程与数据流

`ClipFlow.xcodeproj` 直接引用根目录 Swift Package。两个原生目标共享配置和 App Group entitlement。主应用使用 SwiftUI、Vision、AVKit、AppIntents 和 Keychain。分享扩展只链接 Intake，减少驻留时间。没有应用后端或 WebView。

## 边界

|位置|职责|
|---|---|
|Sources/Intake|输入结构、链接提取、限额、分阶段复制与原子提交|
|Share|系统 NSItemProvider 读取及 Safari 预处理。先复制临时文件，再退出|
|Sources/ClipCore/Library.swift|单写入 actor、解析队列、预览、附件、快照、个人资料与恢复|
|Sources/ClipCore/Sources.swift、StructuredPost.swift|SwiftSoup 解析、来源 ID、结构化数据、Markdown 与评论范围|
|Sources/ClipCore/Archive.swift|版本化目录、SHA-256、ZIP、导入边界|
|Sources/ClipCore/OAuth115.swift、Drive115.swift、Outbox.swift|授权、传输和可重试的云端归档，协议可替换|
|App|主线程状态、iPhone 标签栏、iPad 侧栏、预览和阅读、云端目录与操作|

## 持久化

当前用文件系统和原子 JSON，不需要 SQLite 迁移。资料库启动时装入元数据及评论，文本匹配为内存线性扫描。资料库按条目标识归组，搜索后优先显示更完整的版本，阅读页可切换历史快照。大库性能和增量索引仍需验证。

- 共享容器的 `Inbox/.UUID` 为私有写入区。每个输入的文件改为序号和受限扩展名。提交后变为 `Inbox/UUID/input.json` 加原件。用户从应用或快捷指令粘贴多个链接时，每条链接单独提交。多条之间没有总事务，批次失败时可能已接收前面的任务。
- 主应用启动或回到前台时读取正式目录，有 `draft/preview.json` 即恢复预览，否则重新处理。网络请求使用独立临时会话，不继承登录态。只自动请求 HTTPS，未知媒体保留状态。采集异常允许保留原始链接。分享页的 DOM 来源与网络页面分开标注。OCR 在本机执行。
- 每次保存先在隐藏目录写完整归档并校验，再移动到 `Library/<snapshot UUID>`。新版本优先按平台和内容 ID 关联，其次按规范 URL，最后使用独立 UUID。同名标题不参与判定。保存时再次检查是否已有同一来源的版本，防止两个预览先后提交时拆分为不同条目。预览打开后新增的笔记与高亮也会保留。个人资料另存在 `Personal/<item UUID>.json`，独立编辑并在读取时覆盖快照中的旧值。导入已有快照会检查核心数据和附件，保留已有个人资料。
- 资料与附件一同归属快照。主动删除先移出可见区域再删除文件，最后一个版本删除后清理关联个人资料。导出区在系统临时目录。已排队上传的数据在主应用 Application Support 的 `Outbox` 独立存放，不会随本地快照删除。云端提交后继续保留冻结副本，取回并验证导入成功后才移除队列中的 ZIP，保留完成标记与本机原件。异常退出留下的隐藏目录需要后续安全回收策略。
- 正常签名使用 App Group。共享容器不可用时主应用显著提示并退到自己的 Application Support，分享和快捷指令明确失败。两个空间不会自动互迁。变更标识或签名前应先导出。
- 任务靠磁盘状态恢复。iOS 挂起时没有持续运行保证。上传重启后由用户在任务页继续，避免失效授权或账号变化后自动外传。

## 数据和隐私

Clip 中独立记录来源、平台、时间文本、可解释的解析时间、采集时间、附件及各阶段结果。Asset 使用 UUID 和序号区分同名及不同角色。Comment 支持 parent_id、种类、计数、作者、时间、来源及附件引用。Coverage 记录条数、可取得总数、排序、范围、停止原因和预算。无实际 API 游标时只处理输入，不能据此宣称全部评论。

SwiftSoup 仅以数据方式解析 HTML，首选平台节点或 article/main。Safari 移除输入框、脚本、表单及大部分属性，保留浏览器选区与受限标记。此过滤不构成通用 HTML 安全清理。阅读器使用 SwiftUI 文本和本机图片，手动链接仅打开 HTTP(S)。导入不会主动访问归档内 URL。来源链接可能包含访问参数，附文、原始 HTML 文件和笔记也可能含敏感信息，导出前应检查。

## 依赖与许可

|组件|固定版本|用途|许可证|
|---|---|---|---|
|[SwiftSoup](https://github.com/scinfu/SwiftSoup/tree/2.15.1)|2.15.1|HTML DOM|[MIT](https://github.com/scinfu/SwiftSoup/blob/2.15.1/LICENSE)|
|[ZIPFoundation](https://github.com/weichsel/ZIPFoundation/tree/0.9.21)|0.9.21|ZIP 文件流|[MIT](https://github.com/weichsel/ZIPFoundation/blob/0.9.21/LICENSE)|
|[swift-crypto](https://github.com/apple/swift-crypto/tree/3.12.3)|3.12.3|仅 Linux 兼容 CryptoKit|Apache-2.0，包含第三方通知|
|[swift-asn1](https://github.com/apple/swift-asn1/tree/1.7.6)|1.7.6|Linux 间接依赖|Apache-2.0|

Apple 平台用系统 CryptoKit 和 Security。未采用 Readability 或 Turndown，无 JavaScriptCore DOM 假设。分发前保留第三方许可文本并复核依赖的隐私声明。
