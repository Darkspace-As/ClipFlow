# 工程与数据流

`ClipFlow.xcodeproj` 直接引用根目录 Swift Package。两个原生目标共享配置和 App Group entitlement。主应用使用 SwiftUI、Vision、AVKit、AppIntents 和 Keychain。分享扩展只链接 Intake，减少驻留时间。不依赖后端。只有用户主动打开支持的来源时，才用临时 WKWebView 读取加载后的网页。

## 边界

|位置|职责|
|---|---|
|Sources/Intake|输入结构、链接提取、限额、分阶段复制与原子提交|
|Share|系统 NSItemProvider 读取及 Safari 预处理。先复制临时文件，再退出|
|Sources/ClipCore/Library.swift|单写入 actor、解析队列、预览、附件、快照、个人资料与恢复|
|Sources/ClipCore/Sources.swift、StructuredPost.swift|SwiftSoup 解析、来源 ID、结构化数据、Markdown 与评论范围|
|Sources/ClipCore/Domestic.swift、DouyinShare.swift、PageComments.swift|国内页面路由、当前帖子范围、移动分享页数据和评论树|
|Sources/ClipCore/RedNote.swift、RenderedPage.swift|小红书公开移动页数据、隔离的 WebKit 阅读及用户确认提取|
|Sources/ClipCore/Recovery.swift|冻结原快照、失败图片重试、评论补采和快照合并|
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

## 分享接收与页面解析

1. 分享扩展逐个向接收单申请不可变的 `Receipt.CopyPlan`。NSItemProvider 回调只使用目标目录、序号、剩余额度与扩展名提示，返回前完成文件复制和大小复核。可变接收单留在主线程。登记时复核接收单归属和顺序，提交时核对文件清单。重复登记、跨任务登记及未登记的临时文件都会阻止错误提交。
2. Safari 的预处理只在浏览器中运行。读取选区，排除 CSS 隐藏内容和表单，保留限定的标识、评论属性与图片来源。离屏但未隐藏的轮播页可进入输入。链接分享另走匿名 HTTPS。国内短链在重定向时检查目标平台与内容 ID，只在内存记录途经的稳定 ID。遇到 App 提示页时保留原始网址及已知 ID。
3. 有可靠帖子容器时限定正文、作者、图片和评论作用域。评论按子节点优先拆离，防止楼中楼内容进入父评论。DOM 模式只取带标识的节点。前 N 和授权内继续可额外处理公开页面已有数据。未申请或模拟更多接口权限。没有可靠下一页时停止。
4. 抖音的移动页只按允许的作品路由和 ID 读取严格 JSON。绝对时间戳转换成 ISO 8601。国内页面带完整年月日、时分且没有时区的本地时间按 UTC+8 解释。原文只有相对时间、月日或年月日时保留文本。编辑时间单列。分享附文只在单链接且缺正文时提供标题或明确署名，来源标成分享附文。
5. 用户补充 HTML 会新建收件记录，在收件箱暂存最多 5 MiB 的 UTF-8 页面和原链接。如果页面给出可识别的国内平台规范链接或 og:url，会核对来源和已知内容 ID。无编号页面靠用户确认关联。补充入口提取后保留归档结果，独立文件导入则另存原文件。两种输入都不执行页面脚本，按设置请求公开图片。

## 补采与页面边界

- 公开页面请求始终独立于临时浏览器。小红书只读取已匹配笔记的正文、图片、作者、时间和按模式允许的评论字段。非正常状态、不同笔记或没有稳定标识的评论跳过。实际图集只保存静态图。酷安配图和头像、小红书展示图的已知来源与对应 CDN 匹配时升级 HTTPS。图片请求带页面的 HTTPS 站点来源，不发送完整路径、查询参数或 Cookie。跨主机跳转移除该来源头。
- 用户在预览或阅读页打开原网页后，应用仅允许选定平台的 HTTPS 主页面导航。WebKit 使用[临时网站数据存储](https://developer.apple.com/documentation/webkit/wkwebsitedatastore/nonpersistent())，要求用户操作才能播放媒体，并通过[资源规则](https://webkit.org/blog/3476/content-blockers-first-look/)阻止媒体。点击提取时在[隔离的客户端脚本环境](https://developer.apple.com/documentation/webkit/wkcontentworld/defaultclient)执行同一份 Preprocess.js。后台不会自动读取这个页面。用户点提取后再次核对网址、平台和内容 ID，识别到正文才发布新收件记录。网页运行自身的脚本并可能发起正常网络请求，导入文件和保存的 HTML 不进入 WebKit。
- 失败图片或评论补采会在隐藏收件目录下写入一份经过校验的 `baseline/` 归档，任务类型记在 `input.json` 的可选 repair 字段。提交后不再依赖原预览和原快照。图片只重试有来源且状态为失败的项，其余已保存资产从基线复制。过期 URL 不猜测替代地址。评论补采按当前设置重新请求公开原页，核对同一条目后按 ID 合并，不替换旧正文和已有评论文字。更新明确的计数，补齐缺失父节点，原评论按采集顺序保存，阅读时按父子关系分组。
- 补采产生独立预览。目录替换期间留存上一份预览，意外退出后可从 `.previous` 恢复。确认新版本时才加入资料库，丢弃任务会同时移除其基线。收件箱、预览和最终归档可能同时保有副本，大图或本地视频需预留空间。

## 数据和隐私

Clip 中独立记录来源、平台、时间文本、可解释的解析时间、采集时间、附件及各阶段结果。Asset 使用 UUID 和序号区分同名及不同角色。Comment 支持 parent_id、种类、计数、作者、时间、来源及附件引用。Coverage 记录条数、可取得总数、排序、范围、停止原因和预算。无实际 API 游标时只处理输入，不能据此宣称全部评论。

SwiftSoup 仅以数据方式解析 HTML，首选平台节点或 article/main。预处理脚本移除输入框、脚本、表单及大部分属性，保留浏览器选区与受限标记。此过滤不构成通用 HTML 安全清理。阅读器使用 SwiftUI 文本和本机图片，手动链接仅打开 HTTP(S)。导入不会主动访问归档内 URL。来源链接可能包含访问参数，附文、原始 HTML 文件和笔记也可能含敏感信息，导出前应检查。

## 依赖与许可

|组件|固定版本|用途|许可证|
|---|---|---|---|
|[SwiftSoup](https://github.com/scinfu/SwiftSoup/tree/2.15.1)|2.15.1|HTML DOM|[MIT](https://github.com/scinfu/SwiftSoup/blob/2.15.1/LICENSE)|
|[ZIPFoundation](https://github.com/weichsel/ZIPFoundation/tree/0.9.21)|0.9.21|ZIP 文件流|[MIT](https://github.com/weichsel/ZIPFoundation/blob/0.9.21/LICENSE)|
|[swift-crypto](https://github.com/apple/swift-crypto/tree/3.12.3)|3.12.3|仅 Linux 兼容 CryptoKit|Apache-2.0，包含第三方通知|
|[swift-asn1](https://github.com/apple/swift-asn1/tree/1.7.6)|1.7.6|Linux 间接依赖|Apache-2.0|

Apple 平台用系统 CryptoKit 和 Security。未采用 Readability 或 Turndown，无 JavaScriptCore DOM 假设。分发前保留第三方许可文本并复核依赖的隐私声明。
