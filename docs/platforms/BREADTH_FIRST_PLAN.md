# 第一轮按平台广度推进

从 `refactor/clipflow-liquid-glass` 的 `74d4e0c8f9752f9e2b4c6b2cab4ee73901c86a3f` 建立 `feat/clipflow-platform-breadth-first`。冻结 01–120 的编号与顺序。先做 10 个中外混合批次，每批 12 个。前两批包括用户列出的 20 个优先来源。批次名单、覆盖计数和域名见[登记表](PLATFORM_REGISTRY.md)，逐项字段与阻塞见[矩阵](COVERAGE_MATRIX.csv)。

## 判定方法

- **登记**要求独立编号、ID、归属规则、内容类型、样本或缺样本理由。朋友圈只接收主动输入。通用网页不计入分母。
- **实现**分为公开页面入口与仅主动提供两组。公开入口须连接来源专用选择器、身份或元数据规则、失败降级和持久化。116 个入口中有未能从网站取得目标内容的项目。仅主动提供的 4 项不计入公开入口。
- **基础适配已验证**要求真实样本、题名或正文命中预期内容、人工核对得到的内容有意义，且核心库收件、预览、保存、重新读取、按平台搜索与分类、导出 Markdown ZIP、空库恢复和清单校验通过。消息、文章摘要、作品简介或封面卡、商品描述、地点地址、节目资料和公开路段资料分别按实际内容计。视频可仅有作品页与说明、封面引用。仅有网址、标题、通用站点描述或失败卡片不计。每个应用只计一次。
- “已保存”是解析器对所选正文节点的状态。“部分取得”通常来自公开卡片或简述。两种均不保证全文。图片列只统计正文图、封面及缩略图的附件条目，可能是同一图的不同角色或版本。引用和实存分列。只有实存的核对恢复后字节。作者、时间表示字段非空，原始来源未逐项考证。标题未命中时可能由正文命中。零评论表示未得到有标识的评论。
- **部分可用**有目标信息但未满足上面的门槛。**需授权**包括需要本人主动提供材料的私密场景。**受限阻塞**包括验证页、页面壳、网络与格式限制，详见[限制](LIMITATIONS.md)。未开始、已识别、基础适配待验证和深度适配完成作为后续阶段保留。这轮没有深度完成项。
- 通过数是**列明输入下的核心库闭环**。真实样本包含公开 HTML 和官方 JSON 回放。直接联网数只计使用 Swift PublicWeb 获取目标页且通过内容核对的记录。外部获取页面后在 Swift 中回放的单独计数。断网复核另用禁止联网的进程重新解析保存的页面，不混同 iOS 分享或应用冷启动。失败链接也验证了可保存、可恢复。

## 可复核步骤

使用仓库根目录，Linux Swift 6.1.x、Python 3，普通单元测试不会批量发起平台请求。

```sh
python3 Scripts/platforms.py --check
swift test -j 4
CLIPFLOW_LIVE=1 bash docs/verification/breadth.sh 8
CLIPFLOW_LIVE=1 CLIPFLOW_IMAGES=1 bash docs/verification/breadth.sh 29
CLIPFLOW_HTML_FILE=/path/to/public-page.html bash docs/verification/breadth.sh 62
CLIPFLOW_HTML_FILE=/path/to/official-response.json bash docs/verification/breadth.sh 81
CLIPFLOW_RENDERED=1 CLIPFLOW_HTML_FILE=/path/to/visible-snapshot.html bash docs/verification/breadth.sh 27
```

最后三行使用与 TSV 地址相符的合法输入。默认不请求图片。启用图片会联网。脚本使用 Linux SwiftPM 调试构建的测试对象。程序按样本号核对平台并输出无凭据的 JSON，失败卡片往返也可能正常退出，须检查内容字段。要独立禁网，可先构建再用 `unshare --net` 运行已编译的 Breadth，参数依次为编号、完整公开网址和关键词。实机另在 Xcode 运行 ClipFlow scheme，核对 App Group、Safari 当前页面、应用分享、剪贴板和附件来源，再关闭网络重启查找及导入。

维护 [samples](samples/) 的三列为编号、公开网址和内容关键词，竖线分隔多个可匹配的词。没有可用公开样本填两个短横线。每批在 [checks](checks/) 存放精简 JSONL 结果，含来源、日期、关键词、字段存在情况、长度、ZIP、review 和人工说明。只在确认该作品后写入 review。不要提交原始网页、账户会话、媒体或私密记录。执行 `python3 Scripts/platforms.py` 更新两张表。网址、关键词、编号、证据或通过条件不一致时校验会失败。

回放时，`CLIPFLOW_RENDERED=1` 只给已经由浏览器加载并经 Share/Preprocess.js 处理的真实输入加标记，不会替你渲染页面。需要原始 HTML 或与 TSV 作品对应的官方 JSON，受限来源不要提交登录态或原始材料。将每个标记 replay 的断网进程输出保存为同一目录下的 `4.json`、`27.json` 等文件，编号不补零。可执行 `python3 Scripts/platforms.py --check-replay /path/to/reports` 比较字段、关键词、长度、附件引用数和恢复结果。此检查不负责断网，执行时仍须隔离网络。开启图片下载后，行内 URL 可能改写为较短的相对路径，replayLength 单独记录禁网不取图的长度。

## 主动输入的独立复核

[SHARE_CHECKS.jsonl](SHARE_CHECKS.jsonl) 单独存放 eed9590 时剩余 30 项的复查证据。脚本生成 [SHARE_INPUTS.tsv](SHARE_INPUTS.tsv)，含 17 个真实输入回放所需的编号、链接、核对词、来源形式和摘录出处。取得材料后，选文以 UTF-8 原样保存，附件使用同一份原件。为保护隐私及权利，不提交原文、截图、PDF、Cookie 或登录字段。公开网页可能随时变化，重新选取的段落长度若不同，应单独复核和留证。

```sh
CLIPFLOW_EXCERPT_FILE=/path/to/selection.txt bash docs/verification/breadth.sh 67
CLIPFLOW_EXCERPT_FILE=/path/to/selection.txt CLIPFLOW_ATTACHMENT=/path/to/screenshot.jpg bash docs/verification/breadth.sh 5
CLIPFLOW_LOCAL_LINK=1 bash docs/verification/breadth.sh 111
python3 Scripts/platforms.py --check-shared /path/to/selection-reports
```

每次运行的 JSON 按编号保存成 `67.json` 等文件。脚本编译阶段可能需要依赖缓存。实际回放可先构建，再把已编译的 Breadth 放在 `unshare --net` 中执行。地址和词从 TSV 取，若有出处则设置 `CLIPFLOW_VIA`，截图另设 `CLIPFLOW_SCREENSHOT=1`。本地模式的 WebClient 拒绝网络请求。必须核对原始选区、来源、实际摘录出处、全文检索、Markdown 标注、附件字节和独立资料区恢复。此处对选文标题的命中只说明自动生成的预览标题包含关键词，未从网站提取作者或原始标题。

## 轮换顺序

1. 先看“最新限制与依据”和“主动收录验证”列。矩阵“缺口复查”列只针对基线 af807d2 的 39 项，注明直接验证、浏览器回放、合成验证和访问限制。B 站等新增 9 项达到本轮样本门槛。本轮新增 17 项主动输入通过，保留原有网页提取限制。下一批在缺少实样的 NGA、LOFTER、Chiphell、QQ 音乐、Quora、IMDb、TripAdvisor、Etsy 与 Fandom 之间轮换，并在取得合法材料时复核前五个重点来源的实际加载页。遇验证即停止该来源，不重试同一受限地址。
2. 按矩阵转到其余阻塞、部分可用和需本人提供的来源。复查短链真实落地、标题误配、卡片替代全文及失效图片。保留旧成果与失败输入。未取得真实资料的私密平台不计为通过。
3. 全体基础层缺口处理后再轮换增强正文、图片、评论、分页与增量更新。维持已有 iPhone、iPad、归档与云端适配，开发分支不主动运行远端 CI、发布、打包或合并。
