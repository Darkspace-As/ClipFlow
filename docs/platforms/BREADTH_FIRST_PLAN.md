# 第一轮按平台广度推进

从 `refactor/clipflow-liquid-glass` 的 `74d4e0c8f9752f9e2b4c6b2cab4ee73901c86a3f` 建立 `feat/clipflow-platform-breadth-first`。冻结 01–120 的编号与顺序。先做 10 个中外混合批次，每批 12 个。前两批包括用户列出的 20 个优先来源。批次名单、覆盖计数和域名见[登记表](PLATFORM_REGISTRY.md)，逐项字段与阻塞见[矩阵](COVERAGE_MATRIX.csv)。

## 判定方法

- **登记**要求独立编号、ID、归属规则、内容类型、样本或缺样本理由。朋友圈只接收主动输入。通用网页不计入分母。
- **实现**分为公开页面入口与仅主动提供两组。公开入口须连接来源专用选择器、身份或元数据规则、失败降级和持久化。116 个入口中有未能从网站取得目标内容的项目。仅主动提供的 4 项不计入公开入口。
- **基础适配已验证**要求真实样本、题名或正文命中预期内容、人工核对得到的内容有意义，且核心库收件、预览、保存、重新读取、按平台搜索与分类、导出 Markdown ZIP、空库恢复和清单校验通过。消息、文章摘要、作品简介或封面卡、商品描述、地点地址、节目资料和公开路段资料分别按实际内容计。视频可仅有作品页与说明、封面引用。仅有网址、标题、通用站点描述或失败卡片不计。每个应用只计一次。
- “已保存”是解析器对所选正文节点的状态。“部分取得”通常来自公开卡片或简述。两种均不保证全文。图片列只统计正文图、封面及缩略图的附件条目，可能是同一图的不同角色或版本。引用和实存分列。只有实存的核对恢复后字节。作者、时间表示字段非空，原始来源未逐项考证。标题未命中时可能由正文命中。零评论表示未得到有标识的评论。
- **部分可用**有目标信息但未满足上面的门槛。**需授权**包括需要本人主动提供材料的私密场景。**受限阻塞**包括验证页、页面壳、网络与格式限制，详见[限制](LIMITATIONS.md)。未开始、已识别、基础适配待验证和深度适配完成作为后续阶段保留。这轮没有深度完成项。
- 通过数是**列明输入下的核心库闭环**。真实样本包括公开 HTML、历史原站 HTML、浏览器 DOM 和官方 JSON 回放。直接联网只计应用使用 Swift PublicWeb 获取目标页或精确匹配的官方数据且通过内容核对的记录。外部获取页面后在 Swift 中回放的单独计数。断网复核另用禁止联网的进程重新解析保存的页面，不混同 iOS 分享或应用冷启动。失败链接也验证了可保存、可恢复。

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

## 复核可见分区、原件和原始页面

从 `6c374f7` 继续的 [30 项轮换记录](ROUND_CHECKS.jsonl)按编号对齐前一轮复查。这里的 11 份报告包含两份原站页面回放、八份外部工具可见文本投影和一份实际文档。只有前两份同时具备新增网页主样本的独立证据。生成器将公开文本和 PDF 输入单列于 [ROUND_INPUTS.tsv](ROUND_INPUTS.tsv)。

```sh
CLIPFLOW_RENDERED=1 CLIPFLOW_HTML_FILE=/path/to/visible.html bash docs/verification/breadth.sh 17
CLIPFLOW_READABLE_FILE=/path/to/116.txt bash docs/verification/breadth.sh 116
CLIPFLOW_LIVE=1 CLIPFLOW_FILING=1 bash docs/verification/breadth.sh 41
python3 Scripts/platforms.py --check-round /path/to/round-reports
```

- 原站 DOM 在不登录的桌面浏览器中打开清单单篇，禁用音视频和跨页跳转，核对地址未变化。使用 `Share/Preprocess.js` 的完成回调取得 HTML。17、111 的不取图报告保存为 `17-render.json`、`111-render.json`。17 另在同一快照启用图片并恢复封面，实存计入主矩阵。
- 文本投影取公开页面读取工具的整份连续可见行，排除工具元信息、行号、链接编号、标题及列表排版符和按钮外围标记。每行去首尾空白，保持空行顺序，以 LF 连接并编码为 UTF-8。不得从搜索摘要拼接，不能按预期词选段。程序只做纯文本转义，不填充 DOM 选择器。回放以 `116.txt` 和 `116-text.json` 等命名。每个输入保留 SHA-256、行数和来源。新页面变化需独立审阅。文本并非浏览器 DOM，不能推断网页直连或应用内加载成功。
- 公开文档来自精确链接。报告为 `41-live.json`，第三列是独立原件的 SHA-256，核对清单、相对路径、实际恢复字节和散列。Linux 不运行 PDFKit。Apple 侧依照 [PDFDocument 的复制权限](https://developer.apple.com/documentation/pdfkit/pdfdocument/allowscopying)决定能否提取页面文字，使用 [Quick Look](https://developer.apple.com/documentation/swiftui/view/quicklookpreview%28_%3A%29)查看本地附件。均需在 Apple 端补验。
- 所有原始输入均保留在本次测试区，不入库。仅凭仓库内报告不能重建原文。离线复核可以对已编译的探针使用 `unshare --net`，再运行报告一致性检查。不同探针共用构建目录时串行执行。

## 历史原站 HTML 与公开订阅

从 `54b8140` 接续的 [28 项轮换](ROTATION_CHECKS.jsonl)按编号记录未通过组。历史 HTML 来自公开测试仓库，矩阵中的链接定位到提交和文件。核对原页声明、帖子 ID 或源仓库清单后按原样回放。没有执行页面脚本、复用任何登录资料或重新下载历史附件。保留的仓库许可证只说明项目自身，不能视为第三方网页的再分发许可。库内不附原文。

- 仅使用有权使用的本地文件。将对应原始字节放在外部目录，遇到 `.gz` 先解压，文件名为无前导零的编号加 `.html`。字节数和 SHA-256 针对解压结果。公开订阅响应另存为 `77.xml` 和 `105.xml`。它们会变化，不能依赖未来请求按字节复现。
- 已编译探针的三个参数为编号、sample、expected，按 ROTATION_CHECKS 中的值传入。链接加页面的回放使用 `CLIPFLOW_HTML_FILE` 配合 `CLIPFLOW_REQUIRE_BODY=1`，输出为 `编号-raw.json`。XML 用同一方式，输出为 `编号-xml.json`。Swift 直连使用 `CLIPFLOW_LIVE=1`，输出为 `编号-live.json`。贴吧这一轮的样本未升级，复核时其链接和核对词须使用本轮记录。
- 文件单独导入使用 [DOCUMENT_INPUTS.tsv](DOCUMENT_INPUTS.tsv) 中的地址和关键词作为事后断言，收件时只复制文件，不提供链接或文字，也不访问网络。报告名为 `编号-doc.json`。微博时间锚点和公众号文件声明的网址与分享参数有差异，要求同主机、同路径、相同稳定作品 ID，保留文件里的原始声明。独立恢复后比对原 HTML 文件、正文搜索和清单。未核实来源时不补造站点。NGA 样本只有相对链接，未作文件单独导入验收。
- 以下命令用于单项复核和全批一致性检查，最后一条需要原始输入与这一轮的全部本机报告。工作流不会主动获取这些数据。

```sh
CLIPFLOW_LIVE=1 CLIPFLOW_REQUIRE_BODY=1 bash docs/verification/breadth.sh 105
CLIPFLOW_HTML_FILE=/path/to/77.xml CLIPFLOW_REQUIRE_BODY=1 bash docs/verification/breadth.sh 77
CLIPFLOW_DOCUMENT_FILE=/path/to/11.html bash docs/verification/breadth.sh 11
python3 Scripts/platforms.py --check-rotation /path/to/rotation
```

## 48 项直连复核与断网比对

[逐来源报告](DIRECT_CHECKS.jsonl)覆盖 `933cd38` 时未通过的 14 项和仅回放的 34 项。每条记录包含上轮状态、本轮路径及限制。发生主样本变更时，previous 保留上轮证据。controls 保存未命中内容的对照，含不同单篇、页面壳和本机地址检查中止。仅复核旧限制的项目没有新增联网证据。不要把这 48 项都当成本轮发出的请求。

```sh
# 单个公开专题会联网，带图验证会下载较大的图片
CLIPFLOW_LIVE=1 CLIPFLOW_IMAGES=1 bash docs/verification/breadth.sh 30
# 使用上一条命令构建的 Linux 探针和另行保留的输入
python3 docs/verification/direct.py /path/to/round6 .build/Breadth
python3 Scripts/platforms.py --check-direct /path/to/round6
```

- `direct.py` 先核对字节数和 SHA-256，再通过 Linux 的 `unshare --net` 启动清空环境变量的独立进程。需要创建网络命名空间的权限，不可用时退出。Windows 可用 `python docs/verification/direct.py C:\path\to\round6 /absolute/linux/path/Breadth --wsl DISTRO`。脚本不会代为下载材料。
- 本次输入是 7、26、30、64、70、86、92、94、119 的编号加 `.html`，另有 `77.xml` 和 `88.txt`。共 12 次比对，包括 9 份直连样本的断网对照、贴吧历史原页及独立文件导入、Behance 可见文本。回放文件的校验值只证明本地输入一致，动态网页或订阅再次下载的原始字节可能变化。
- `--check-direct` 另校验本地 JSON 报告。按编号使用 `-pic.json`（开启配图的直连）、`-raw.json`（原页回放）、`-xml.json`（RSS 回放）。另有 `7-html.json`、`7-doc.json` 和 `88-text.json`。失败对照使用 controls 中的 key 加 `-live.json`。同编号的前轮 TSV 保留旧地址，本轮按 DIRECT_CHECKS 的 sample 与 expected 取值。仅执行 `python3 Scripts/platforms.py --check` 不需要原始材料，也不代表重新解析过网页。

## 39 项复核与拒收对照

[39 项证据](CYCLE_CHECKS.jsonl)覆盖 `b94f1b9` 的 12 项缺口与 27 项回放来源。每个编号只对应一个主样本。previous 保留被替换的旧记录。probes 保存 26 次未命中的试验，其中包括地址检查中止，不能当作 26 次网站响应。其余来源的处置与不重试理由按行查看。

```sh
# 当前公开文章会联网
CLIPFLOW_LIVE=1 CLIPFLOW_IMAGES=1 CLIPFLOW_REQUIRE_BODY=1 bash docs/verification/breadth.sh 5
# 以下比对仅使用另行保存的样本或报告
python3 docs/verification/direct.py /path/to/round7 .build/Breadth --cycle
python3 Scripts/platforms.py --check-cycle /path/to/round7
```

- Windows 调用沿用上一节的 `--wsl DISTRO`，使用本轮目录并加 `--cycle`。仅校验仓库文件时运行 `python3 Scripts/platforms.py --check`。
- 九个断网比对使用 `5.html`、`59.html`、`108.html`、`112.html`，后 3 项同时核对无预填 URL 的文件导入。另用 `5-negative.html` 验证关注限制和 `41-negative.html` 验证非目标行情页。原始 HTML 不入库。报告按编号加 `-raw.json`、`-doc.json` 或 `-negative.json`。直连另有 `5-pic.json`，未命中试验按 probes 中的 key 加 `-live.json`。
- 比对原始字节和 SHA-256，区分当前站点返回、历史站点文件、浏览器 DOM、外部工具可见文本和主动选文。旧清单继续对应原来的材料。外部原页若变化，需重新审阅并单独记录，不以复用旧摘要代替验证。

## 38 项复核与补充文章

[38 项证据](ACCESS_CHECKS.jsonl)从 `48999c6` 的 9 个缺口与 29 个回放来源生成。主样本只替换 TikTok 和 Behance。快手公告的联网与回放记录在 article 字段，转载摘录的回放在 excerpt 字段。10 份未命中报告包括地址检查中止，均未计入通过。未发起新请求的旧限制在矩阵标为“未重试旧限制”。

```sh
# 明确启用单篇作品页与封面联网
CLIPFLOW_LIVE=1 CLIPFLOW_IMAGES=1 CLIPFLOW_REQUIRE_BODY=1 bash docs/verification/breadth.sh 62
# 另行保留原文件，按字节复制为 88.html
CLIPFLOW_DOCUMENT_FILE=/path/to/round8/88.html bash docs/verification/breadth.sh 88
python3 docs/verification/direct.py /path/to/round8 .build/Breadth --access
python3 Scripts/platforms.py --check-access /path/to/round8 --check-replay /path/to/round8/regression
```

- 普通仓库检查仍使用 `python3 Scripts/platforms.py --check`。上面的断网命令需要本机另存的响应或文件，网址、散列和报告不能代替原件。输入文件不进仓库。
- `--access` 断网比对使用 `62.html`、`88.html`、`3-article.html`、`3-excerpt.html`、`39-negative.html`。第 88 项分别走带原址回放和无预填网址文件导入。[独立文件清单](DOCUMENT_INPUTS.tsv)保留首个可独立导入的样本，允许与主样本不同。
- `--check-access` 比对上述文件的 SHA-256、字节数与对应报告。常规回放使用同名加 `-raw.json`，另有 `88-doc.json`、`39-negative.json`、`62-pic.json`、`3-article-pic.json`。其余受限响应按 probes 里的 key 加 `-live.json`。回归目录按当前矩阵中的 replay 样本编号保存报告，包含失败对照。

## 37 项轮换与不同输入的复核

[37 项证据](PATH_CHECKS.jsonl)保留 `77da2c0` 的 8 个缺口与 29 个回放来源。喜马拉雅原单集 DOM 保留在 previous，新主样本为专辑频道。另取同一公开订阅的 XML 快照作离线比对。直连与断网报告分开，未假定服务端两次返回的原始字节相同。

```sh
# 此命令会访问喜马拉雅专辑 RSS 和频道封面
CLIPFLOW_LIVE=1 CLIPFLOW_IMAGES=1 CLIPFLOW_REQUIRE_BODY=1 bash docs/verification/breadth.sh 57
# Linux 断网复核，需另存的本地输入和上述探针
python3 docs/verification/direct.py /path/to/round9 .build/Breadth --paths
python3 Scripts/platforms.py --check-paths /path/to/round9 --check-replay /path/to/round9/regression
```

- `--paths` 核对七次隔离网络的输入。包括 `57.xml`，`3.html`、`39.html` 失败对照，`3-rendered.html`、`27-rendered.html` 的公开浏览器 DOM，`41.txt` 文本投影和 `120.gpx` 文件。GPX 只将站点首页作为探针的平台校验参数，收件时没有提供链接。恢复后明确断言无作品网址。
- 雪球输入保留原站可见文本的 271 行，去除工具行号、标题格式和链接序号，保留链接文字。未补写作者、正文或评论。与已加载网页 DOM 分开记录。原始文本、网页、订阅和 GPX 均不在仓库分发。
- `--check-paths` 另需 14 份编号加 `-live.json` 的失败报告，`57-pic.json` 与 `57-raw.json`，supplement 各项编号加 `-raw.json`、`-dom.json`、`-text.json` 或 `-doc.json`，以及 CodePen 响应摘要 `108.json.log`（主机、状态、类型、字节数）。仅检查仓库内证据与生成物用 `python3 Scripts/platforms.py --check`。

## 轮换顺序

1. Chiphell 仍需新公开原帖或可核对出处的原页。轮换快手短视频、雪球单帖、AllTrails 路线三个部分可用来源。四个私人来源维持本人主动提供。
2. 按可用条件轮换 28 个回放来源。当前仅有历史页证明的景点地址、QQ 音乐专辑简介、作品说明需公开直连。没有新样本时跳过相同限制，保持公开地址检查。
3. 全体基础层缺口处理后再轮换增强正文、图片、评论、分页与增量更新。维持已有 iPhone、iPad、归档与云端适配，开发分支不主动运行远端 CI、发布、打包或合并。

## 36 项轮换与原站单帖验证

[历史单帖记录](WORK_CHECKS.jsonl)覆盖 `bdb2cef` 时的 8 项缺口与 28 项回放。仅 39 和 41 更换主样本，旧样本保存在 previous。公开出处、原站网址和文件校验见 archive 与[限制说明](LIMITATIONS.md)。已加载网页、正文文本投影和本人输入不与这些历史 HTML 合并统计。

在 Linux 下按前文编译本次的 `Breadth` 探针。按 archive 指定的提交和文件路径取得已公开的历史样本，保留原始字节。文件在仓库外的私有工作目录中分别命名为 `39.html` 和 `41.html`。不要将原始样本或有个人信息的文件提交到版本库。

```sh
python3 Scripts/platforms.py --check
CLIPFLOW_DOCUMENT_FILE="$dir/39.html" bash docs/verification/breadth.sh 39
CLIPFLOW_DOCUMENT_FILE="$dir/41.html" bash docs/verification/breadth.sh 41
# 完整离线比较还需要本轮捕获的两个错误页。关闭所有联网和图片下载选项。
python3 docs/verification/direct.py "$dir" "$probe" --works
python3 Scripts/platforms.py --check-works "$dir"
```

- `--works` 在隔离网络中比对两个原页、两个独立文件及 `39-negative.html`、`50-negative.html`。错误页只验证没有误收正文。未保留输入时不能用其他网页代替同一哈希。
- `--check-works` 还会比对原始探针报告。主样本使用编号加 `-raw.json` 和 `-doc.json`，错误页使用编号加 `-negative.json`，21 份联网模式报告按 probes 中的 key 加 `-live.json`。成功找到跳转目标但正文不可用仍为失败。

## 移动页、分享附文和路线文件

[移动页记录](MOBILE_CHECKS.jsonl)从 `7ce5d76` 接续。30 个回放来源中网易新闻换为移动页直连，保留 previous 和同次 HTML 摘要校验。其余 29 项延续已有证据。6 个缺口未因新附文或 KML 而升级。文件来源见[限制与降级](LIMITATIONS.md)。

```sh
# 只请求这一篇公开文章并验证正文、作者与图片路径
CLIPFLOW_LIVE=1 CLIPFLOW_IMAGES=1 CLIPFLOW_REQUIRE_BODY=1 bash docs/verification/breadth.sh 45
# 已按上文编译探针，本轮断网输入均位于仓库外的私有目录
python3 docs/verification/direct.py "$dir" "$probe" --mobile
python3 Scripts/platforms.py --check-mobile "$dir"
```

- `--mobile` 在隔离网络中按 SHA256 复核四份输入。分别为同次移动页 `45.html`、分享附文 `3-share.txt`、文件 `120.kml` 和用作错页对照的 `120-negative.html`。分享附文取来源 Markdown 中含 eGfVhy 的可见原行，将链接还原为显示文字，UTF-8 保存，不加换行。KML 测试中的站点首页参数仅用于选择探针，未写为原址。
- `--check-mobile` 还需要对应的 `45-pic.json`、`45-raw.json`、`3-share.json`、`120-kml.json`、`120-negative.json` 和 11 份按 probes 中的 key 加 `-live.json` 保存的报告。不同日期重抓的 HTML 可能不同，不可代替原始字节。没有私有输入目录时用 `python3 Scripts/platforms.py --check` 做登记与证据一致性检查。

## 公开路线嵌入页和视频资料卡

[本轮记录](EMBED_CHECKS.jsonl)从 `bb6cbda` 接续。腾讯视频由 DOM 回放转为新移动分享页直连，AllTrails 首次验证两条公开嵌入路线。原样本保存在 previous，原讲座仍由 ROUND_CHECKS.jsonl 独立复核。详情见[输入与限制](LIMITATIONS.md)。

```sh
# 每个报告指定一个尚不存在的文件。网络条件和目标内容都可能变化。
dir=$(mktemp -d)
CLIPFLOW_REPORT_FILE="$dir/17-pic.json" CLIPFLOW_LIVE=1 CLIPFLOW_IMAGES=1 CLIPFLOW_REQUIRE_BODY=1 bash docs/verification/breadth.sh 17
CLIPFLOW_REPORT_FILE="$dir/120-pic.json" CLIPFLOW_LIVE=1 CLIPFLOW_IMAGES=1 CLIPFLOW_REQUIRE_BODY=1 bash docs/verification/breadth.sh 120
```

- `CLIPFLOW_REPORT_FILE` 只保存探针输出的 JSON。已有文件会返回 9，不用 shell 重定向覆盖先前记录。直连样本无法访问时记录阻塞，保留先前证据。原始响应应留在仓库外，嵌入页可能含站点配置和位置。
- 具有同次输入时运行 `python3 docs/verification/direct.py "$archive" "$probe" --embed`。隔离网络复核 `17.html`、`17-negative.html`、`120.html` 和 `120x.html`。第二条路线仅作交叉核对。路线关键词匹配概览，另在探针中逐字比较标题。腾讯视频的关键词包括标题与上传日，上传日不填入发布时间。
- `python3 Scripts/platforms.py --check-embed "$archive"` 另比对 17、120、120x 各自的 -pic.json 和 -raw.json、17-negative.json、17b-live.json 以及 probes 中 8 份报告。仅有仓库时运行 `python3 Scripts/platforms.py --check`，只验证证据内部一致性。
## 作品说明与署名复核 · 2026-12-25

从 `9e16124` 的 5 个缺口、28 个回放来源轮换。[33 项逐项记录](CAPTION_CHECKS.jsonl)保存失败与原输入，`previous` 可重建上轮证据。快手移动作品增加历史原站 HTML 一项，来源见[限制与降级](LIMITATIONS.md)。只有新增的网络响应经作品内容与归档核对，才能升级直连。原件、脚本、私人输入和站点凭据均不提交。

1. 只有仓库时执行 `python3 Scripts/platforms.py --check`，检查登记表、证据、矩阵和样本一致性。对新快手直连使用 `CLIPFLOW_REPORT_FILE="$dir/3-new.json" CLIPFLOW_LIVE=1 CLIPFLOW_REQUIRE_BODY=1 bash docs/verification/breadth.sh 3`。不可用时保留失败，不能改用旧 HTML 记通过。
2. 准备同次输入时，3、49、50、67 的原页按编号保存为 `.html`，对照记录中 archive 或 refresh 的 SHA256。离线浏览器派生的 3-rendered.html 需要同一次预处理输出。用 `python3 docs/verification/direct.py "$archive" "$probe" --caption` 在 Linux 隔离网络重跑 9 次比较。4 个原页各执行一次给定来源的回放、一次只给文件的自动识别。百度知道文件会声明 .html 后缀。派生 DOM 只按旧页额外复核一次，不能算最新实页。
3. 另有原始收据时执行 `python3 Scripts/platforms.py --check-caption "$archive"`，比较 3a、3b、3c、27a、50a、50b 的 -live.json，4 组 -raw.json 与 -doc.json，以及 3-rendered.json。50a、50b 为同一地址修复前后，后者取得身份但未取得回答。
4. 仅本人提供的材料用本地设备验证，测试名称、账号、邀请、正文和附件不进入公开记录。

## 按内容类型轮换 · 2026-12-25

基线 `7be41af`，原 29 个回放主样本均保留。[本轮记录](FORMAT_CHECKS.jsonl)新增 3 个不同来源的其他内容类型。平台直连范围按主样本直连、仅补充类型直连、仅回放、需本人提供四组互斥统计。继续验证主类型时仍用原样本清单，不能把 3 个补充样本累计为新平台。

- `python3 Scripts/platforms.py --check` 校验登记表、原样本、[补充样本](FORMAT_INPUTS.tsv)和矩阵。联网复测使用 Linux SwiftPM 和新的报告路径，编号可选 50、89、108。请求均使用应用的 PublicWeb。网络条件变化时另存结果。
- `CLIPFLOW_FORMAT=1 CLIPFLOW_LIVE=1 CLIPFLOW_IMAGES=1 CLIPFLOW_REPORT_FILE="$dir/50-new.json" bash docs/verification/breadth.sh 50` 会核对标题、正文、日期、附件角色以及归档恢复。报告的 title 和 body 布尔值表示关键词命中，补充样本的标题另由 Breadth.swift 逐项检查。
- 有同次公开输入时执行 `python3 docs/verification/direct.py "$archive" "$probe" --formats`。在隔离网络下分别回放 50、89、108 的原页 HTML，另各进行一次只给文件的导入。27-supplement.html 为旧实页 DOM，67-supplement.json 为旧官方卡片，一共 8 次比较。原页文件含站点参数，留在仓库外。
- `python3 Scripts/platforms.py --check-formats "$archive"` 额外校验探针原始收据、回放输入长度和 SHA256。首测与修复后直连各自保存，不用回放填充联网结果。下一批优先有新条件的 26 个仅回放来源，再轮换补充类型下的主作品。

## 社区讨论、指南与原作品 · 2026-12-25

基线 `9aa6315`。按[社区与作品复查](PUBLIC_CHECKS.jsonl)区分公开作品、发现入口、修复前结果、修复后直连、未发出请求的地址和历史回放。矩阵中“平台直连范围”按固定主样本和各次补充内容去重。Yelp 与 eBay 社区内容单列，商户和商品的主类型请求列均标为未请求。

- 可在 Linux 核心库环境执行 `CLIPFLOW_FORMAT=1 CLIPFLOW_LIVE=1 CLIPFLOW_IMAGES=1 CLIPFLOW_REPORT_FILE="$dir/113-new.json" bash docs/verification/breadth.sh 113`。复测 eBay 时将文件名和编号都换成 115。报告目录须存在，文件名须为新名称。五个补充类型均复用同一 CLI。
- 保有本轮外部验证目录时运行 `python3 Scripts/platforms.py --check-public "$archive"`，核对地址检查、失败收据、直连收据、原始响应字节及摘要。用 `python3 docs/verification/direct.py "$archive" "$probe" --public` 在隔离网络下复查 10 项。113、115 使用同次直连的 HTML，50、89、108 使用历史原始 HTML。每份分别按网址回放和独立导入，不增加直连计数。原页保留在本机，仓库只保存公开地址、结果及摘要。
- 下一轮筛选 24 个仅回放来源。优先尝试新公开内容、明确可用的官方入口或网络条件已有变化的原作品。5 个补充类型的主作品仍单独核验。

## 视频、游戏与原作品 · 2026-12-25

从 `1038183` 轮换 24 个仅回放来源及 5 种原作品，见[链接核对](LINK_CHECKS.jsonl)。记录的 `before` 为原先主样本证据，`primary` 只升级同一个主样本，`direct` 只增加补充内容。矩阵“本轮主类型请求”按本次请求填写，“分类型历史说明”保留以前的观察。初次请求的 `attempted` 表示是否尝试下载图片。网站访问与是否取得正文分别看 transport 和 body。

- 仅在允许联网时，用新文件名运行 `CLIPFLOW_LIVE=1 CLIPFLOW_REQUIRE_BODY=1 CLIPFLOW_IMAGES=1 CLIPFLOW_REPORT_FILE="$dir/vimeo.json" bash docs/verification/breadth.sh 81`。小黑盒公开游戏资料用 `CLIPFLOW_FORMAT=1 CLIPFLOW_LIVE=1 CLIPFLOW_IMAGES=1 CLIPFLOW_REPORT_FILE="$dir/game.json" bash docs/verification/breadth.sh 10`。输出目录须存在。新结果单独保存，失败时保留旧证据。
- 仓库内运行 `python3 Scripts/platforms.py --check` 校验生成文件。持有外部输入与原始收据时运行 `python3 Scripts/platforms.py --check-links "$archive"`。用 `python3 docs/verification/direct.py "$archive" "$probe" --links` 比较 81.json 和编号 10、50、89、108、113、115 的 HTML。13 项隔离检查包括一次官方 JSON 回放与六次 HTML 回放及六次独立导入。原始文件留在本机。
- 下一批按“平台直连范围”筛选 22 个仅回放来源和 6 个仅补充类型直连来源。有新公开样本或访问条件变化再核对。

## 原作品、词条与单篇更新 · 2026-12-25

从 `32852b4` 接续。先看[原作品记录](DETAIL_CHECKS.jsonl)和[限制](LIMITATIONS.md)。每个编号的首次请求分为目标样本、另一个内容类型、发现入口和修复前对照。只把有正文与恢复证据的主样本或补充类型计入直连。已升级的 Vimeo 没有重复请求。矩阵显示各来源最近一次轮换，原始记录按批保留。

- Linux 下复核正文可运行 `CLIPFLOW_LIVE=1 CLIPFLOW_REQUIRE_BODY=1 CLIPFLOW_REPORT_FILE="$dir/wiki.json" bash docs/verification/breadth.sh 117`。此命令不下载图片。Trakt 单篇更新用 `CLIPFLOW_FORMAT=1 CLIPFLOW_LIVE=1 CLIPFLOW_IMAGES=1 CLIPFLOW_REPORT_FILE="$dir/update.json" bash docs/verification/breadth.sh 100`。新报告使用不存在的文件名，目录须已创建。
- `python3 Scripts/platforms.py --check` 核对矩阵，保有原始文件时用 `python3 Scripts/platforms.py --check-details "$archive"` 检查来源摘要和收据。`python3 docs/verification/direct.py "$archive" "$probe" --details` 隔离比较 10 份初次响应、1 份旧 DOM、7 份完整 HTML 及对应独立文件导入。原页数据不提交。
- 后续筛选 20 个仅回放来源和 7 种仅补充类型直连的主作品。优先有新公开样本、真实加载页面或访问条件变化的来源。

## 2026-12-25 · 20 个仅回放来源和 7 类目标作品

从 `c739158` 继续。按[本轮收据](PAGE_CHECKS.jsonl)复核矩阵中“平台直连范围”仍为“仅回放”和“仅补充类型直连”的 27 项。先单独核实请求结果，再验证分享与原件导入。目标作品可从[矩阵](COVERAGE_MATRIX.csv)的“本轮主类型地址”定位，入口补充来源见 via 字段。复核时仅使用具有访问权限的材料。

- 19 个来源共发出 21 次 Swift 请求。8 份无正文的 HTML 另做断网拒收对照。腾讯新闻、观察者网各有两个独立的公开链接。其余 8 个来源没有发出请求，原因见[限制](LIMITATIONS.md)。
- [visible.py](../verification/visible.py) 用离线 Chromium 和本地路由运行分享预处理器。CSP 禁止原页脚本、子框架、外部资源与提交。原始页面没有加载外部样式，结果只用于检查静态投影。米游社另用隔离桌面浏览器加载公开文章，再对预处理产物做断网回放。
- 对 7 类作品各核对一份原始输入，其中 6 份 HTML 另走文件导入。用预处理后的输出再走 `RenderedPage.checked → Library.enqueuePage`，核对 URL、稳定 ID、已加载网页来源、正文、Markdown 与独立资料区恢复。Trakt 更新文章另计。旧 eBay HTML 声明 HTTP 地址，仅作离线身份比较，投影使用相同路径的 HTTPS 地址。
- 下次优先有新条件的公开文章、帖子和详情页，保留本轮的失败证据。只在 Swift 直接取得同类正文且完成重开与恢复后提升直连级别。本人材料、页面投影和手动文字继续单列。

## 2026-12-25 · 新公开样本与附件下载

基线 `db91423`。先用[本轮记录](MEDIA_CHECKS.jsonl)核对 27 个来源的条件。23 个页面地址中有 22 个未出现在以前的平台样本或请求记录，CodePen 的渐变背景详情页是旧地址复测。结果保留本轮初次请求时的编号情况，观察者网的路径识别由后续提交补齐。通过外站报道发现的链接仅用于定位。

- 同一米游社帖子取得两份桌面浏览器 DOM。滚动前后分别核对正文图地址、可见文字、作者、发表日和最后编辑日期。小黑盒、百度知道、Dribbble、Trakt、CodePen、Yelp、eBay 复用七份已知来源的历史材料。涉及旧版页面的核对不能证明当前线上模板相同。
- `python3 Scripts/platforms.py --check` 无需私人文件。持有原始验证目录时追加 `--check-media <目录>`，核对记录、字节、哈希、已恢复文件角色及数量。用 `python3 docs/verification/direct.py <目录> <Linux探针> --media` 重跑网络隔离的 30 例检查。离线重跑不下载附件，也不声称重新验证了外站。
- 新的图片验证须选有权使用的网页材料。明确指定 `CLIPFLOW_HTML_FILE`、`CLIPFLOW_IMAGES=1`、`CLIPFLOW_MEDIA_AUDIT=1` 和 `CLIPFLOW_REQUIRE_BODY=1`，用新报告文件运行 Breadth 探针。实页 DOM 另设 `CLIPFLOW_RENDERED=1`。仅正文图、封面和缩略图进入本轮附件统计，按恢复后文件字节核对。导航图标或头像缺失时，应用显示的全部图片状态仍可能是部分取得。
- 接续时按“平台直连范围”筛选 20 个仅回放来源与 7 个仅补充类型直连来源。以新作品、公开页面结构或访问条件变化为前提轮换。出现验证、权限错误、主机安全检查失败即停。4 个主动提供入口仍然不发起网络请求。

## 2026-12-25 · 新作品查重与官方接口

本轮基线 `5093db1`。先从实际作品链接和官方文档确认用途，再在仓库根目录执行 `python3 -B Scripts/public_samples.py <HTTPS作品地址> ...`。地址需用引号包围，只提交不含账户或分享凭据的公开链接。该步骤只比较平台目录内 JSONL、TSV 与本批次的作品身份。可识别部分跨域别名、不同查看方式和跟踪参数，不解析短链落点，不授予访问权限。另核对站点规则及既有阻塞，网络请求仍须经过 PublicWeb。重复地址会报出历史记录文件名。

[本轮结果](PROVIDER_CHECKS.jsonl)记录了新链接、可选发现出处、公开接入参考、失败条目恢复情况和八份 HTML 拒收对照。没有提交网页正文、临时重定向或凭据。矩阵“本轮主类型地址”更新到这批请求，附件和分享证据继续指向历史记录。

- 运行 `python3 -B -m unittest Scripts.test_public_samples` 和 `python3 -B Scripts/platforms.py --check` 核对别名、同日不同文章、主类型与补充类型的边界。
- 本地保有验证目录时运行 `python3 -B Scripts/platforms.py --check-providers <目录>`。用 `python3 -B docs/verification/direct.py <目录> <Linux探针> --providers` 断网核对八份无正文响应。只有收到的响应可重放。
- 下一轮优先轮换有新内容路径或许可变化的来源。Trakt 见[配置](LIMITATIONS.md)，即使已取得临时简介也不得按永久归档闭环记账。

## 2026-12-25 · 地区版本和活动专题

基线 `f461cf8`。从上轮 20 个仅回放平台和 7 个仅补充直连平台出发。[本轮记录](EDITION_CHECKS.jsonl)用 `report` 保留首次请求，`control` 是原始响应在断网环境下重新解析的结果。只有明确指定 `verified` 的记录计入直连。NGA 的 `checked` 标识修复后再次联网请求同一个可访问的公开页面，首次和再次响应的 SHA-256 一致。计一个作品。失败卡及只得到默认描述的结果不能计入。

- 用 `python3 -B Scripts/public_samples.py <公开地址> ...` 在发起请求前查重。覆盖猫途鹰及 eBay 多地区域名、Trakt 应用域名、CodePen 新编辑器和腾讯新闻早期日期路径。不能靠切换地区域名或更换同作品标题重复计数。
- `python3 -B Scripts/platforms.py --check` 重新计算矩阵。有本地原始目录可追加 `--check-editions <目录>` 核对报告、哈希和附件角色。用 `python3 -B docs/verification/direct.py <目录> <Linux探针> --editions` 复查 15 例离线结果。早期 112 号历史文件仍保留在原批次，当前主样本 URL 和结果由本轮独立记录提供。
- 待推进 18 个仅回放平台和 8 个仅补充内容直连平台。NGA 需要具体论坛首帖。活动内容和游戏资料不得代替论坛正文，景点数据不得推断酒店和餐厅页支持。仍需本人材料的四项不自动请求。
