import SwiftUI
import UIKit
import SafariServices
import ClipCore
import Intake
#if canImport(Translation) && compiler(>=6.0)
import Translation
#endif

enum ReadingPaper: String, CaseIterable {
    case system = "跟随系统", paper = "暖纸", leaf = "柔绿", sky = "雾蓝", night = "夜读"
    var surface: Color {
        switch self {
        case .system: return Color(uiColor: .systemBackground)
        case .paper: return Color(red: 0.985, green: 0.957, blue: 0.886)
        case .leaf: return Color(red: 0.9, green: 0.957, blue: 0.91)
        case .sky: return Color(red: 0.91, green: 0.943, blue: 0.984)
        case .night: return Color(red: 0.102, green: 0.11, blue: 0.135)
        }
    }
    var ink: Color {
        switch self {
        case .system: return .primary
        case .night: return Color(white: 0.92)
        default: return Color(white: 0.14)
        }
    }
}

enum ReadingFormat: String, CaseIterable {
    case rich = "阅读版", markdown = "Markdown", plain = "纯文本"
}

struct ReaderTypography: DynamicProperty {
    @Environment(\.flowTheme) var family
    var surface:Color { paper == .system ? family.canvas : paper.surface }
    @AppStorage("reading.paper") var paper = ReadingPaper.system
    @AppStorage("reading.format") var format = ReadingFormat.rich
    @AppStorage("reading.points") var points = 19.0
    @AppStorage("reading.spacing") var spacing = 7.0
    @AppStorage("reading.serif") private var preferredSerif:Bool?
    var serif:Bool { preferredSerif ?? (family == .paper) }
    var serifSetting:Binding<Bool> { Binding(get:{ serif },set:{ preferredSerif = $0 }) }
    @AppStorage("reading.inset") var inset = 23.0
    @AppStorage("reading.remember") var remember = true
    @AppStorage("reading.awake") var awake = false
    @AppStorage("reading.nextAfterArchive") var nextAfterArchive = false
    @AppStorage("reading.safari") var safari = true
    @AppStorage("reading.copyLinks") var copyLinks = true
    @AppStorage("reading.copySource") var copySource = true
    @ScaledMetric(relativeTo: .body) private var scale: CGFloat = 1
    var font: Font {
        let design: Font.Design = format == .markdown ? .monospaced : (serif ? .serif : .default)
        return .system(size: CGFloat(points) * scale, design: design)
    }
}

struct ReadingPreferences: View {
    let sample:Clip?
    init(sample:Clip? = nil) { self.sample = sample }
    @AppStorage("reading.magic") private var showMagic = true
    private var style = ReaderTypography()
    var body: some View {
        Form {
            Section("实时预览") {
                VStack(alignment: .leading, spacing: 12) {
                    Text(sample?.displayTitle ?? "阅读的片刻").font(.title2.bold()).lineLimit(2)
                    Text(sample?.cardText(160) ?? "在收藏的片段里，找回那一刻的思考。").lineLimit(5)
                        .font(style.font).lineSpacing(style.spacing)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .foregroundStyle(style.paper.ink)
                .padding(.horizontal, style.inset).padding(.vertical, 20)
                .background(style.surface)
                .clipShape(RoundedRectangle(cornerRadius: 16))
                .listRowInsets(EdgeInsets())
            }
            Section("正文") {
                Picker("显示格式", selection: style.$format) {
                    ForEach(ReadingFormat.allCases, id: \.self) { Text($0.rawValue).tag($0) }
                }
                ScrollView(.horizontal,showsIndicators:false) {
                    HStack(spacing:10) {
                        ForEach(ReadingPaper.allCases,id:\.self) { paper in
                            Button { style.paper = paper } label: {
                                VStack(spacing:6) {
                                    Text("Aa").font(.title2.bold()).foregroundStyle(paper.ink)
                                        .frame(width:62,height:61).background(paper.surface,in:RoundedRectangle(cornerRadius:12))
                                        .overlay(RoundedRectangle(cornerRadius:12).stroke(style.paper == paper ? Color.accentColor : Color.secondary.opacity(0.25),lineWidth:2))
                                    Text(paper == .system ? "跟随界面" : paper.rawValue).font(.caption)
                                }
                            }.buttonStyle(.plain).accessibilityAddTraits(style.paper == paper ? .isSelected : [])
                        }
                    }.padding(3)
                }
                HStack {
                    Text("A").font(.caption)
                    Slider(value:style.$points,in:14...32,step:1).accessibilityLabel("字号")
                    Text("\(Int(style.points))").font(.headline.monospacedDigit())
                }
                Toggle("衬线字体", isOn: style.serifSetting).disabled(style.format == .markdown)
                Stepper("行距 · \(Int(style.spacing))", value: style.$spacing, in: 0...20)
                Stepper("左右留白 · \(Int(style.inset))", value: style.$inset, in: 12...50)
            }
            Section("阅读与播放") {
                Toggle("显示阅读快捷按钮",isOn:$showMagic)
                Toggle("记住阅读段落", isOn: style.$remember)
                Toggle("阅读时保持亮屏", isOn: style.$awake)
                Toggle("从列表阅读时，归档后自动读下一篇", isOn: style.$nextAfterArchive)
                Toggle("应用内打开网页", isOn: style.$safari)
                NavigationLink("播放器与队列") { PlaybackCenter() }
                NavigationLink("声线、速度与播放设置") { PlaybackSettings() }
            }
            Section("复制") {
                Toggle("附带来源", isOn: style.$copySource)
                Toggle("纯文本保留链接地址", isOn: style.$copyLinks)
            }
        }
        .navigationTitle("阅读与播放")
        .navigationBarTitleDisplayMode(.inline)
    }
}

struct ReadingBlockView: View {
    let block: ReadingDocument.Block
    let style: ReaderTypography
    var body: some View {
        Group {
            if block.code || block.raw.hasPrefix("|") {
                ScrollView(.horizontal) {
                    Text(verbatim: block.raw)
                        .font(.system(.callout, design: .monospaced)).textSelection(.enabled)
                        .padding(12)
                }
                .background(style.paper.ink.opacity(0.055), in: RoundedRectangle(cornerRadius: 12))
            } else if style.format == .markdown {
                Text(verbatim: block.raw).font(style.font).textSelection(.enabled)
            } else if block.heading > 0 {
                Text(verbatim: block.text)
                    .font(block.heading < 3 ? .title2.bold() : .headline)
                    .accessibilityAddTraits(.isHeader)
                    .padding(.top, 10).textSelection(.enabled)
            } else if style.format == .plain {
                Text(verbatim: block.plain(links: true)).font(style.font).textSelection(.enabled)
            } else {
                let styled = try? AttributedString(markdown: block.raw,
                    options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace))
                Text(styled ?? AttributedString(block.raw)).font(style.font).textSelection(.enabled)
            }
        }
        .lineSpacing(style.spacing)
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

struct ReadingIndex: View {
    let document: ReadingDocument
    let jump: (Int) -> Void
    @State private var query = ""
    var body: some View {
        let matches = document.matching(query)
        List {
            Button("回到开头", systemImage: "arrow.up.to.line") { jump(-1) }
            if matches.isEmpty {
                ContentUnavailableView(query.isEmpty ? "正文没有小标题" : "没有匹配段落",
                                       systemImage: "text.magnifyingglass",
                                       description: Text("可以搜索正文中的词句。"))
            } else {
                Section(query.isEmpty ? "目录" : "匹配 \(matches.count) 段") {
                    ForEach(matches) { block in
                        Button {
                            jump(block.id)
                        } label: {
                            VStack(alignment: .leading, spacing: 5) {
                                Text("第 \(block.id + 1) 段").font(.caption).foregroundStyle(.secondary)
                                Text(verbatim: block.text).lineLimit(4)
                                    .font(block.heading > 0 ? .headline : .body).foregroundStyle(.primary)
                            }
                            .padding(.leading, CGFloat(max(0, block.heading - 1)) * 8)
                        }
                    }
                }
            }
        }
        .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .always), prompt: "文内查找")
        .navigationTitle("目录与查找")
    }
}

@MainActor struct ReadingEditor: View {
    // A scene lock removes the sheet hierarchy. Preserve a pending edit only
    // in this process, scoped to the window and original immutable snapshot.
    // Retain its baseline so a later save still checks for intervening edits.
    private struct Draft {
        let original: Clip
        let values: ReadingEdits
    }
    @MainActor private static var interrupted: [String: Draft] = [:]
    @SceneStorage("reading.editorWindow") private var window = ""
    @State private var clip: Clip
    @State private var recovered = false
    @State private var closed = false
    private var memoryKey: String { window + "/" + clip.id.uuidString }
    let noteFirst: Bool
    @EnvironmentObject private var store: Store
    @Environment(\.dismiss) private var dismiss
    @State private var edits: ReadingEdits
    @State private var saving = false
    @State private var confirmDiscard = false
    @State private var failure: String?
    private var changed: Bool { edits != ReadingEdits(clip) }
    init(clip: Clip, noteFirst: Bool, excerpt: String? = nil) {
        _clip = State(initialValue: clip)
        self.noteFirst = noteFirst
        var draft = ReadingEdits(clip)
        if let excerpt {
            if !draft.highlights.isEmpty { draft.highlights += "\n\n" }
            draft.highlights += excerpt
        }
        _edits = State(initialValue: draft)
    }

    var body: some View {
        Form {
            if recovered {
                Text("已恢复本窗口上次中断的修改。保存前请核对，取消可放弃草稿。").font(.footnote)
            }
            if noteFirst { notes }
            Section("资料") {
                TextField("标题", text: $edits.title, axis: .vertical)
                TextField("作者", text: $edits.author)
                TextField("文件夹", text: $edits.folder)
                TextField("标签，以逗号分隔", text: $edits.tags)
            }
            cardPreferences
            if !noteFirst { notes }
            Section {
                if let owner = clip.personal.bodySnapshot, owner != clip.id, clip.personal.bodyOverride != nil {
                    Text("已有人工编辑的正文。请在来源与版本中切换到标有「人工编辑」的版本。")
                } else {
                    TextEditor(text: $edits.body)
                        .frame(minHeight: 260)
                        .accessibilityLabel("正文 Markdown")
                    if edits.body != clip.markdown {
                        Button("在草稿中还原来源正文") { edits.body = clip.markdown }
                    }
                }
            } header: {
                Text("正文 · Markdown")
            } footer: {
                Text("原始快照会保留。正文编辑仅关联这个版本，标题、作者、笔记和整理信息由同一收藏的所有版本共享。")
            }
            if let failure { Text(failure).foregroundStyle(.orange) }
        }
        .navigationTitle(noteFirst ? "笔记与摘录" : "编辑收藏")
        .navigationBarTitleDisplayMode(.inline)
        .modifier(MagicEditorButton(draft: MagicDraftActions(
            body: edits.body, notes: edits.notes, changed: changed,
            save: { if !saving && changed { save() } },
            close: { if changed { confirmDiscard = true } else { dismiss() } }
        )))
        .interactiveDismissDisabled(changed || saving)
        .onAppear { recover() }
        .onDisappear {
            if changed && !closed && !window.isEmpty {
                Self.interrupted[memoryKey] = Draft(original: clip, values: edits)
            }
        }
        .disabled(saving)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) {
                Button("取消") { if changed { confirmDiscard = true } else { dismiss() } }
                    .disabled(saving)
                    .confirmationDialog("放弃未保存的修改？", isPresented: $confirmDiscard) {
                        Button("放弃修改", role: .destructive) { closed = true; dismiss() }
                    }
            }
            ToolbarItem(placement: .confirmationAction) {
                if saving { ProgressView() }
                else {
                    Button("保存") { save() }.disabled(!changed).keyboardShortcut("s")
                }
            }
        }
        .alert("未能保存修改", isPresented: Binding(get: { failure != nil }, set: { if !$0 { failure = nil } })) {
            Button("返回编辑", role: .cancel) {}
        } message: { Text(failure ?? "") }
    }

    private var cardPreferences: some View {
        Section {
            TextField("自写简介，留空时使用正文开头",text:$edits.cardDescription,axis:.vertical)
                .lineLimit(2...8)
            let choices = clip.localImages
            if !choices.isEmpty {
                ScrollView(.horizontal) {
                    LazyHStack(spacing:10) {
                        ForEach(choices) { picture in
                            if let path = picture.path {
                                let chosen = edits.coverAssetID == picture.id
                                Button {
                                    edits.coverAssetID = chosen ? nil : picture.id
                                } label: {
                                    LocalThumb(file:store.library.saved(clip.id).appending(path:path))
                                        .frame(width:84,height:100)
                                        .overlay(alignment:.bottomTrailing) {
                                            if chosen {
                                                Image(systemName:"checkmark.circle.fill").foregroundStyle(.white,.blue)
                                                    .padding(5)
                                            }
                                        }
                                }
                                .buttonStyle(.plain)
                                .accessibilityLabel("用附件 \(picture.order + 1) 作为封面")
                                .accessibilityAddTraits(chosen ? .isSelected : [])
                            }
                        }
                    }
                }
            }
            if let cover = edits.coverAssetID {
                if !choices.contains(where:{ $0.id == cover }) {
                    Text("原封面不在此版本中，当前按原顺序预览。").font(.footnote)
                }
                Button("恢复默认封面") { edits.coverAssetID = nil }
            } else if choices.isEmpty {
                Text("本版本没有已保存的图片。").foregroundStyle(.secondary)
            }
        } header: {
            Text("卡片简介与封面")
        } footer: {
            Text("简介随收藏保存。封面只使用同一附件，图集顺序不变。个人设置随 ZIP 导出到 personal.md。")
        }
    }

    @ViewBuilder private var notes: some View {
        Section("灵感笔记") {
            TextField("记下你的想法", text: $edits.notes, axis: .vertical).lineLimit(3...12)
        }
        Section("高亮摘录") {
            TextField("在正文长按段落也可摘录", text: $edits.highlights, axis: .vertical).lineLimit(3...12)
        }
    }

    private func recover() {
        if window.isEmpty { window = UUID().uuidString }
        guard !recovered, let pending = Self.interrupted.removeValue(forKey: memoryKey),
              pending.original.item == clip.item else { return }
        let oldHighlights = clip.personal.highlights
        let additional = edits.highlights == oldHighlights ? "" :
            String(edits.highlights.dropFirst(oldHighlights.count)).trimmingCharacters(in: .whitespacesAndNewlines)
        clip = pending.original
        edits = pending.values
        if !additional.isEmpty, !edits.highlights.hasSuffix(additional) {
            if !edits.highlights.isEmpty { edits.highlights += "\n\n" }
            edits.highlights += additional
        }
        recovered = true
    }

    private func save() {
        saving = true
        let draft = edits, original = clip, key = memoryKey
        Task {
            defer { saving = false }
            do {
                try await store.library.updatePersonal(original.item) { value in
                    guard value.trashedAt == nil else { throw Problem("此收藏已被移到回收站，请恢复后再编辑。") }
                    try draft.apply(to: &value, original: original)
                }
                closed = true
                if Self.interrupted[key]?.values == draft { Self.interrupted[key] = nil }
                do { try await store.refresh() }
                catch { store.alert = "修改已写入本机，刷新失败，请重新打开收藏。" }
                dismiss()
            } catch { failure = error.localizedDescription }
        }
    }
}

struct ReaderWebPage: UIViewControllerRepresentable {
    let url: URL
    func makeUIViewController(context: Context) -> SFSafariViewController {
        SFSafariViewController(url: url)
    }
    func updateUIViewController(_ uiViewController: SFSafariViewController, context: Context) {}
}

#if canImport(Translation) && compiler(>=6.0)
@available(iOS 18.0, *)
struct ReaderBilingual: View {
    let document: ReadingDocument
    @AppStorage("reading.translateTo") private var language = "zh-Hans"
    @State private var setup: TranslationSession.Configuration?
    @State private var translations: [Int: String] = [:]
    @State private var running = false
    @State private var failure: String?
    var body: some View {
        let paragraphs = document.blocks.filter { !$0.code && $0.imagePath == nil }
        List {
            Section {
                Picker("翻译为", selection: $language) {
                    Text("简体中文").tag("zh-Hans")
                    Text("繁体中文").tag("zh-Hant")
                    Text("英语").tag("en")
                    Text("日语").tag("ja")
                    Text("韩语").tag("ko")
                    Text("法语").tag("fr")
                    Text("德语").tag("de")
                }
                .disabled(running)
                .onChange(of: language) { _,_ in translations = [:] }
                if running {
                    ProgressView("正在翻译 \(translations.count)/\(paragraphs.count)")
                } else {
                    Button("翻译正文") {
                        translations = [:]
                        failure = nil
                        running = true
                        setup = TranslationSession.Configuration(source: nil, target: Locale.Language(identifier: language))
                    }.disabled(paragraphs.isEmpty)
                }
                if let failure { Text(failure).foregroundStyle(.orange) }
            } footer: {
                Text("由系统识别原语言，首次使用时可能需要下载语言资源。关闭页面会结束任务，译文不会写入原文。")
            }
            ForEach(paragraphs) { item in
                VStack(alignment: .leading, spacing: 12) {
                    Text(verbatim: item.plain(links: false)).foregroundStyle(.secondary)
                    if let translated = translations[item.id] { Text(verbatim: translated) }
                }.textSelection(.enabled)
            }
        }
        .translationTask(setup) { session in
            defer { running = false; setup = nil }
            do {
                for start in stride(from: 0, to: paragraphs.count, by: 12) {
                    try Task.checkCancellation()
                    let slice = paragraphs[start..<min(start + 12, paragraphs.count)]
                    let requests = slice.map { TranslationSession.Request(sourceText: $0.plain(links: false), clientIdentifier: String($0.id)) }
                    let results = try await session.translations(from: requests)
                    try Task.checkCancellation()
                    for (item, response) in zip(slice, results) { translations[item.id] = response.targetText }
                }
            } catch is CancellationError {
            } catch {
                failure = "部分段落未能翻译。请检查语言支持和设备上的语言资源，再重试。"
            }
        }
        .navigationTitle("双语对照")
    }
}
#endif

/// A single selectable text container supports arbitrary cross-paragraph
/// excerpts and the user's system Speak Selection controls.
struct ReadingSelection: View {
    let clip: Clip
    let text: String
    @EnvironmentObject private var store: Store
    @Environment(\.scenePhase) private var scene
    @State private var chosen = ""
    @State private var all = 0
    @State private var busy = false
    @State private var notice: String?
    @State private var canSpeak = false
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(canSpeak
                 ? "选中文字后，可在系统菜单点「朗读」。语音和语速由系统管理。"
                 : "长按选中想摘录的句子。要使用系统朗读，请先在系统设置的辅助功能中打开「朗读所选项」。")
                .font(.footnote).foregroundStyle(.secondary)
            SelectableArticle(text: text, selected: $chosen, selectAll: all)
            if let notice { Text(notice).font(.footnote) }
            HStack {
                Button("全选") { all += 1 }
                Spacer()
                Button("加入摘录", systemImage: "highlighter") { append() }
                    .buttonStyle(.borderedProminent)
                    .disabled(busy || chosen.isEmpty)
                if busy { ProgressView() }
            }
            .padding(.vertical, 8)
        }
        .padding(.horizontal)
        .navigationTitle("选择正文")
        .navigationBarTitleDisplayMode(.inline)
        .interactiveDismissDisabled(busy)
        .onChange(of: scene, initial: true) { _, phase in
            if phase == .active { canSpeak = UIAccessibility.isSpeakSelectionEnabled }
        }
        .onChange(of: chosen) { _, _ in notice = nil }
    }

    private func append() {
        let passage = chosen
        busy = true
        Task {
            defer { busy = false }
            do {
                try await store.library.updatePersonal(clip.item) { info in
                    guard info.trashedAt == nil else { throw Problem("请先从回收站恢复此收藏。") }
                    if info.highlights == passage || info.highlights.hasSuffix("\n\n" + passage) { return }
                    if !info.highlights.isEmpty { info.highlights += "\n\n" }
                    info.highlights += passage
                    info.editedAt = Date()
                }
                do {
                    try await store.refresh()
                    notice = "已保存到本条收藏的摘录中。"
                } catch { notice = "摘录已保存，刷新失败。请重新打开收藏。" }
            } catch { notice = error.localizedDescription }
        }
    }
}

private struct SelectableArticle: UIViewRepresentable {
    let text: String
    @Binding var selected: String
    let selectAll: Int

    func makeCoordinator() -> Coordinator { Coordinator(selected: $selected) }
    func makeUIView(context: Context) -> UITextView {
        let view = UITextView()
        view.isEditable = false
        view.isSelectable = true
        view.adjustsFontForContentSizeCategory = true
        view.font = UIFont.preferredFont(forTextStyle: .body)
        view.backgroundColor = .clear
        view.delegate = context.coordinator
        return view
    }
    func updateUIView(_ view: UITextView, context: Context) {
        if view.text != text { view.text = text }
        if context.coordinator.lastAll != selectAll {
            context.coordinator.lastAll = selectAll
            Task { @MainActor in
                view.becomeFirstResponder()
                view.selectAll(nil)
            }
        }
    }
    final class Coordinator: NSObject, UITextViewDelegate {
        @Binding var selected: String
        var lastAll = 0
        init(selected: Binding<String>) { _selected = selected }
        func textViewDidChangeSelection(_ textView: UITextView) {
            let selection = textView.selectedTextRange.flatMap { textView.text(in: $0) } ?? ""
            let value = selection.trimmingCharacters(in: .whitespacesAndNewlines)
            if selected != value { selected = value }
        }
    }
}
