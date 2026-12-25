import SwiftUI
import ClipCore
import Intake

private enum Feature:String,CaseIterable,Identifiable {
    case appearance = "主题、卡片与布局", indexing = "搜索、OCR 与 Spotlight"
    case reading = "阅读与播放"
    case capture = "收录、评论与重复保护", rules = "自动化规则"
    case magic = "Magic Button", contexts = "情景模式", widgets = "小组件", urls = "快捷指令与 URL"
    case notes = "笔记与文本连接", drive = "115 网盘", files = "Obsidian 与文件副本", backups = "整库备份与恢复", lock = "应用锁"
    case sync = "iCloud 云盘同步"
    case diagnostics = "帮助与诊断"
    var id:Self { self }
    var keywords:String {
        switch self {
        case .appearance: return "浅色 深色 封面 画廊 文件夹 瀑布流 颜色"
        case .indexing: return "语义 识别 索引 系统 归档"
        case .reading: return "目录 朗读 声线 播放器 语速 队列 进度 字号 视频 排版 翻译 图集 复制 常亮"
        case .capture: return "链接 剪贴板 图片 配图 文件夹 保存 去重 标签"
        case .rules: return "试运行 配方 优先级 历史 恢复"
        case .magic: return "魔法 悬浮 手势 触感"
        case .contexts: return "专注 过滤器 Focus 低电量 自动 低数据 耳机 投屏 录屏 遮挡"
        case .widgets: return "相框 足迹 回顾 桌面 刷新"
        case .urls: return "令牌 操作按钮 轻点背面 辅助触控 控制中心 命令"
        case .sync: return "苹果云盘 同步 冲突 网页图片 空间"
        case .notes: return "Notion flomo 飞书 备忘录"
        case .drive: return "上传 下载 网盘 连接 授权 取回"
        case .files: return "iCloud Drive 文件夹 Markdown 导出"
        case .backups: return "自动备份 ZIP 还原 导入"
        case .lock: return "隐私 面容 密码"
        case .diagnostics: return "版本 构建 数据目录 日志 反馈"
        }
    }
    func matches(_ query:String) -> Bool { query.isEmpty || (rawValue + " " + keywords).localizedCaseInsensitiveContains(query) }
}
private struct FeatureLink:View {
    @EnvironmentObject var store:Store
    @EnvironmentObject var cloud:Cloud
    let feature:Feature
    var body:some View {
        NavigationLink {
            switch feature {
            case .appearance: AppearancePreferences()
            case .indexing: SearchPreferences(index:store.index)
            case .reading: ReadingPreferences()
            case .capture: IntakePreferences()
            case .rules: RulePage()
            case .magic: MagicPreferences()
            case .contexts: ContextPreferences()
            case .widgets: WidgetSettings()
            case .urls: SchemePreferences()
            case .notes: NoteSettings()
            case .sync: ICloudSyncPanel()
            case .drive: CloudSettings()
            case .files: FileConnections()
            case .backups: BackupPanel()
            case .lock: LockSettings()
            case .diagnostics: Diagnostics()
            }
        } label:{
            HStack {
                Text(feature.rawValue)
                Spacer()
                if feature == .drive { Text(!cloud.configured ? "待配置" : cloud.connected ? "已授权" : "未连接").foregroundStyle(.secondary) }
            }
        }
    }
}
struct FeatureLinks:View {
    let query:String
    var body:some View {
        let matches = Feature.allCases.filter { $0.matches(query) }
        if !matches.isEmpty {
            VStack(alignment:.leading,spacing:12) {
                Label("设置与功能",systemImage:"gearshape").font(.headline)
                ForEach(matches) { feature in FeatureLink(feature:feature) }
            }.padding().background(Color(uiColor:.secondarySystemGroupedBackground),in:RoundedRectangle(cornerRadius:16))
        }
    }
}
struct Preferences:View {
    @State var search = ""
    var body:some View {
        Form {
            section("外观浏览",[.appearance,.indexing])
            section("阅读播放",[.reading])
            section("收录整理",[.capture])
            section("快捷自动化",[.magic,.rules,.contexts,.widgets,.urls])
            section("数据连接",[.sync,.drive,.files,.notes,.backups,.lock])
            section("帮助关于",[.diagnostics])
        }.searchable(text:$search,prompt:"搜索设置和功能")
            .overlay { if !Feature.allCases.contains(where:{ $0.matches(search) }) { ContentUnavailableView.search(text:search) } }
    }
    @ViewBuilder private func section(_ name:String,_ features:[Feature]) -> some View {
        let rows = features.filter { $0.matches(search) || name.contains(search) }
        if !rows.isEmpty { Section(name) { ForEach(rows) { f in FeatureLink(feature:f) } } }
    }
}
private struct IntakePreferences:View {
    @EnvironmentObject var store:Store
    @AppStorage("futureDuplicates",store:Store.defaults) var duplicates = DuplicatePolicy.version
    @AppStorage("futureDestination",store:Store.defaults) var folder = "默认收藏"
    @AppStorage("automaticPaste") var paste = false
    @AppStorage("openAfterSave") var open = false
    @AppStorage("autoPlatform") var platformTags = false
    @State private var confirm = false
    var body:some View {
        Form {
            Section {
                TextField("默认文件夹",text:$folder)
                Picker("再次收录",selection:$duplicates) {
                    ForEach(DuplicatePolicy.allCases,id:\.self) { Text($0.rawValue).tag($0) }
                }
                Toggle("保存后打开",isOn:$open)
                Toggle("前台主动检查剪贴板链接",isOn:$paste)
            } footer: { Text("重复策略只作用于之后接收的任务。已编辑预览或携带本机附件时可另存版本。剪贴板仍需系统授权，链接会先填入收录框。") }
            Section("平台标签") {
                Toggle("为新收藏添加平台标签",isOn:$platformTags)
                let missing = store.items.filter { $0.tagNames.isEmpty }
                Button("为 \(missing.count) 条无标签收藏补齐平台") { confirm = true }.disabled(missing.isEmpty)
                    .confirmationDialog("仅补齐仍然无标签的收藏，包括归档",isPresented:$confirm,titleVisibility:.visible) {
                        Button("补齐标签") {
                            store.perform {
                                var count = 0
                                for row in missing {
                                    let value = try await store.library.updatePersonal(row.item) { p in
                                        if p.tags.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty { p.tags = row.platform }
                                    }
                                    if value.tags == row.platform { count += 1 }
                                }
                                try await store.refresh()
                                store.notice = "已补齐 \(count) 条"
                            }
                        }
                    }
            }
            Section("采集设置") {
                Toggle("保存页面图片",isOn:$store.options.pictures)
                Toggle("小红书优先较大尺寸",isOn:Binding(get:{ store.options.preferLargeRedImages == true },set:{ store.options.preferLargeRedImages = $0 }))
                    .disabled(!store.options.pictures)
                Text("仅在同一图片有明确尺寸和可用候选地址时选择较大版本。图片清晰度由来源决定。").font(.footnote)
                Picker("评论",selection:$store.options.mode) {
                    ForEach(CommentMode.allCases,id:\.self) { Text($0.rawValue).tag($0) }
                }
                Stepper("最多 \(store.options.limit) 条",value:$store.options.limit,in:1...500)
                if store.options.mode != .none {
                    Stepper("每次最多 \(store.options.commentPageBudget) 页",value:$store.options.commentPageBudget,in:1...8)
                    Text("小红书和酷安可手动逐页添加已展开的回复。前 N 条和授权内继续还会跟随原帖明确给出的公开评论分页链接，含首页。").font(.footnote)
                }
            }

        }.navigationTitle("收录与整理")
    }
}
private struct ShareDiagnostics:View {
    @EnvironmentObject private var store:Store

    // Installed resources and matching Info.plists cannot prove that
    // SpringBoard ran the extension or granted it container access.
    private static let installation:String = {
        let app = Bundle.main
        let url = app.bundleURL.appending(path:"PlugIns/ClipFlowShare.appex")
        guard let share = Bundle(url:url), let identifier = app.bundleIdentifier,
              share.bundleIdentifier == identifier + ".Share",
              share.url(forResource:"Preprocess",withExtension:"js") != nil else {
            return "分享扩展或 Safari 脚本缺失，请重新安装完整包。"
        }
        for key in ["CFBundleVersion","CFBundleShortVersionString","GroupIdentifier","ClipFlowRevision"] {
            let value = app.object(forInfoDictionaryKey:key) as? String
            guard value == (share.object(forInfoDictionaryKey:key) as? String),
                  key == "ClipFlowRevision" || value?.isEmpty == false else {
                return "主应用与扩展的版本或共享组不一致，请核对签名和构建。"
            }
        }
        return "扩展与脚本已嵌入，版本和组配置一致"
    }()

    var body:some View {
        Section("系统分享") {
            Text(Self.installation)
            if store.localOnly {
                Text("主应用无法访问共享组，请检查三份描述文件和 App Group。").foregroundStyle(.orange)
            } else if let delivery = store.lastShareDelivery {
                LabeledContent("本次启动读到的最近分享",value:delivery.received.formatted())
                LabeledContent("收件来自扩展构建",value:delivery.build)
            } else {
                Text("本次启动还未读到扩展标记的收件。可从 Safari 分享一篇文章，再回到摘存核对。")
                    .font(.footnote).foregroundStyle(.secondary)
            }
        }
    }
}

private struct Diagnostics:View {
    @EnvironmentObject var store:Store
    @EnvironmentObject var cloud:Cloud
    private func version(_ key:String) -> String {
        guard let value = Bundle.main.object(forInfoDictionaryKey:key) as? String, !value.isEmpty else { return "未知" }
        return value
    }
    var body:some View {
        List {
            Section("摘存 · ClipFlow") {
                LabeledContent("版本",value:version("CFBundleShortVersionString") + " (" + version("CFBundleVersion") + ")")
                LabeledContent("构建配置",value:version("ClipFlowConfiguration"))
                LabeledContent("提交",value:version("ClipFlowRevision")).textSelection(.enabled)
                LabeledContent("资料区",value:store.localOnly ? "仅主应用" : "App Group")
                Text(store.library.inbox.root.path).font(.caption).textSelection(.enabled)
                LabeledContent("快照",value:"\(store.clips.count)")
                LabeledContent("待确认",value:"\(store.queue.count)")
            }
            ShareDiagnostics()
            Section("使用与接入") {
                Text("轻点悬浮加号收录，检查预览后保存。长按卡片可整理或重新解析。阅读时从菜单导出带实际附件的 Markdown。")
                Text("分享扩展先保存任务，回到主应用再解析。没有配置共享空间时请用主应用导入。")
                Text("115 需要获批的 AppID 和授权。上传完成后还需取回并校验。iCloud Drive 手动副本由文件提供商后续处理。")
                Link("项目与问题反馈",destination:URL(string:"https://github.com/Darkspace-As/ClipFlow/issues")!)
            }
            if TraktLookup.configured {
                Section("Trakt") {
                    Text("公开影视简介按需查询，仅在当前面板显示。关闭面板即清除，不进入归档或同步。")
                    Text(verbatim: "ClipFlow uses Trakt but is not endorsed or certified by Trakt.")
                }
            }
            Section("待处理诊断") {
                if store.failed.isEmpty && cloud.status.isEmpty { Text("没有任务错误记录") }
                ForEach(store.failed.keys.sorted(by:{ $0.uuidString < $1.uuidString }),id:\.self) { id in
                    Text(String(id.uuidString.prefix(8)) + " · " + (store.failed[id] ?? ""))
                }
                if !cloud.status.isEmpty { Text("115 · " + cloud.status) }
                Button("查看任务与重试") { store.go(.tasks) }
            }
        }.navigationTitle("帮助与关于")
    }
}
