import SwiftUI
import UIKit
import UniformTypeIdentifiers
import Photos
import ImageIO
import QuickLook
import WebKit
import ClipCore
import Intake

/// Keep service metadata out of persisted Clip state, including failed captures.
private struct TraktPanel: View {
    let lookup: TraktLookup
    @State private var loading = false
    @State private var result: TraktLookup.Summary?
    @State private var issue: String?

    var body: some View {
        Section("Trakt 影视简介") {
            if let result {
                Text(verbatim:result.title).font(.headline)
                if let year = result.year { Text(verbatim:String(year)) }
                Text(verbatim:result.overview)
            } else if loading {
                ProgressView("正在查询简介")
                Button("取消查询",role:.cancel) { loading = false }
            } else {
                if let issue { Text(verbatim:issue).foregroundStyle(.secondary) }
                Button(issue == nil ? "向 Trakt 查询本片简介" : "重试查询") {
                    issue = nil
                    loading = true
                }
            }
            Text("仅发送作品路径和应用标识。简介只在此处显示，不写入收藏或导出。")
                .font(.caption).foregroundStyle(.secondary)
        }
        .task(id:loading) {
            guard loading else { return }
            do {
                let value = try await PublicWeb().preview(lookup)
                guard !Task.isCancelled, loading else { return }
                result = value
            } catch {
                guard !Task.isCancelled, loading else { return }
                issue = (error as? Problem)?.errorDescription ?? "未取得简介，请检查网络后重试。"
            }
            loading = false
        }
    }
}

struct Preview:View {
    @EnvironmentObject var store:Store
    @Environment(\.dismiss) private var dismiss
    let input:Input
    @State private var clip:Clip
    @State private var saving = false
    @State private var addingPage = false
    @EnvironmentObject private var cloud:Cloud
    @State private var upload = false
    @State private var forceVersion = false
    @State private var confirmRetry = false
    @State private var confirmLeave = false
    @State private var retryLinkOnly = false
    @State private var previewImage:Asset?
    private var original: Clip { store.previews[input.id] ?? clip }
    private var requiredVersion: Bool { input.forceVersion == true || input.repair != nil }
    private var changed: Bool {
        original.title != clip.title || original.personal != clip.personal ||
            original.ocr != clip.ocr || original.correction != clip.correction
    }
    init(input:Input,initial:Clip) { self.input = input; _clip = State(initialValue:initial) }
    var body:some View {
        Form {
            Section("保存到本机") {
                if let prior = store.clips.first(where: { $0.identity == clip.identity }) {
                    Text("已收藏 · " + prior.displayTitle).font(.caption).foregroundStyle(.secondary)
                    if requiredVersion {
                        Text("本次补采会新建版本，已编辑正文和笔记保留。").font(.caption)
                    } else {
                        Toggle("另存为新版本", isOn: $forceVersion)
                        Text("关闭时执行收录策略 · " + (input.duplicatePolicy ?? DuplicatePolicy.version.rawValue))
                            .font(.caption).foregroundStyle(.secondary)
                    }
                }
                TextField("标题",text:$clip.title,axis:.vertical).font(.title3.bold())
                TextField("收藏夹",text:$clip.personal.collection)
                TextField("标签，以逗号分隔",text:$clip.personal.tags)
                Text([clip.platform,clip.author,clip.publishedText].compactMap { $0 }.joined(separator:" · "))
                    .foregroundStyle(.secondary)
                if let edited = clip.modifiedText { Text(edited).foregroundStyle(.secondary) }
                Label(clip.localContentLabel,systemImage:"internaldrive")
                if let method = clip.contentSourceLabel { LabeledContent("内容来源",value:method) }
                Text(clip.summary)
                if cloud.connected { Toggle("同时排队上传 115",isOn:$upload) }
                ForEach(clip.warnings,id:\.self) { Text($0).foregroundStyle(.orange) }
                if let url = clip.original.flatMap({ URL(string:$0) }), url.web { Link("打开原文",destination:url) }
                if let via = clip.excerptSource.flatMap({ URL(string:$0) }), via.web { Link("查看摘录出处",destination:via) }
            }
            if let original = clip.original, let url = URL(string:original), let lookup = TraktLookup(source:url) {
                TraktPanel(lookup:lookup).id(original)
            }
            Section {
                if input.localExcerpt != true {
                    Button(input.repair == nil ? "按当前设置重新采集" : "重新执行本次补采") { retry(false) }
                }
                if input.link != nil && input.repair == nil {
                    if input.localExcerpt != true { Button("仅保留来源与用户附件") { retry(true) } }
                    if clip.bodyResult != .saved {
                        Button("为此链接补充 HTML，另建预览") { addingPage = true }.disabled(changed)
                    }
                }
            } footer: { Text(changed ? "请先保存校订，再从阅读页补采。重新采集会丢弃本次修改。" : "重新采集会重新生成本次预览。") }
            .disabled(store.current != nil || saving)
            RepairControls(clip:clip).disabled(saving || changed)
            Section(clip.excerptOnly == true ? "选文（非全文）" : "本次正文") {
                DraftArticle(clip:clip,root:store.library.draft(clip.id)) { previewImage = $0 }
                TextField("用户补充（与原文分开）",text:Binding(get:{ clip.correction ?? "" },set:{ clip.correction = $0 }),axis:.vertical)
                if let s = clip.separateSelection { Text("选中 · "+s) }
                if let s = clip.sharedText { Text("分享附文\n" + s).foregroundStyle(.secondary) }
            }
            Media(clip:clip,root:store.library.draft(clip.id),preview:true)
            if !clip.pictures.isEmpty { Section("图片文字识别 · 可修正") { TextEditor(text:$clip.ocr).frame(minHeight:100) } }
            ThreadView(clip:clip,root:store.library.draft(clip.id))
        }
        .modifier(ReadingLinks())
        .navigationTitle("预览").flowPage()
        .fullScreenCover(item:$previewImage) { image in
            PhotoDeck(clip:clip,root:store.library.draft(clip.id),selected:image).modifier(ContextShield())
        }
        .disabled(saving || store.current == input.id)
        .navigationBarBackButtonHidden(true)
        .toolbar {
            ToolbarItem(placement: .topBarLeading) {
                Button("返回收录", systemImage: "chevron.backward") {
                    if changed { confirmLeave = true } else { dismiss() }
                }
                .disabled(saving || store.current == input.id)
                .confirmationDialog("放弃预览中的修改？原始输入仍保留在收件箱。", isPresented: $confirmLeave, titleVisibility: .visible) {
                    Button("放弃修改", role: .destructive) { dismiss() }
                }
            }
        }
        .overlay {
            if saving || store.current == input.id {
                ProgressView(saving ? "正在保存" : "正在重新采集").padding().flowGlass()
            }
        }
        .confirmationDialog("重新采集会丢弃本次尚未保存的修改。", isPresented: $confirmRetry, titleVisibility: .visible) {
            Button("放弃修改，重新采集", role: .destructive) { reload(retryLinkOnly) }
        }
        .fileImporter(isPresented:$addingPage,allowedContentTypes:[.html]) { result in
            guard case .success(let file) = result else {
                if case .failure(let error) = result { store.alert = error.localizedDescription }
                return
            }
            store.perform {
                let access = file.startAccessingSecurityScopedResource()
                defer { if access { file.stopAccessingSecurityScopedResource() } }
                try await store.library.supplement(clip,page:file)
                dismiss()
                store.showInbox()
            }
        }
        .safeAreaInset(edge:.bottom) {
            Button {
                saving = true
                store.perform {
                    defer { saving = false }
                    let committed = try await store.savePreview(clip, forceVersion: forceVersion)
                    if upload { cloud.enqueue(committed,store:store) }
                }
            } label: { Label("保存到本机",systemImage:"tray.and.arrow.down.fill").frame(maxWidth:.infinity) }
            .modifier(SaveButtonStyle()).controlSize(.large).padding().accessibilityIdentifier("capture.save")
            .disabled(saving || store.savingID != nil || store.current == input.id || clip.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
        }
    }
    private func retry(_ linkOnly:Bool) {
        if changed {
            retryLinkOnly = linkOnly
            confirmRetry = true
        } else { reload(linkOnly) }
    }
    private func reload(_ linkOnly: Bool) {
        var options = store.options
        options.sourceOnly = linkOnly
        store.perform {
            try await store.prepare(input,options:options)
            if let value = store.previews[input.id] { clip = value }
        }
    }
}

struct Reader: View {
    let initial: Clip
    @EnvironmentObject private var store: Store
    var body: some View {
        let active = store.clips.first { $0.id == initial.id } ?? initial
        ReadingPage(clip: active).id(active.id)
    }
}

private enum ReaderPanel: String, Identifiable {
    case playback, connections, outline, appearance, source, notes, edit, comments, attachments, translate, selection
    var id: String { rawValue }
    var editing: Bool { self == .notes || self == .edit }
}

private struct OfflineCheck:View {
    enum Request:Equatable { case verify, restore(URL) }
    let snapshot:UUID
    let restored:() -> Void
    @EnvironmentObject private var store:Store
    @State private var report:OfflineReport?
    @State private var message:String?
    @State private var request:Request?
    @State private var choosing = false
    @State private var needsRepair = false

    var body:some View {
        Section("离线文件校验") {
            if let request {
                HStack {
                    ProgressView(request == .verify ? "正在核对清单与文件…" : "正在校验并补回附件…")
                    Spacer()
                    Button("取消") {
                        self.request = nil
                        message = "已停止，可重新校验。已补回的文件会保留。"
                    }
                }
            } else {
                if let report {
                    Label("本机快照校验通过",systemImage:"checkmark.shield")
                        .accessibilityIdentifier("reader.offlineOK")
                    Text("\(report.hasBody ? "有正文" : "没有正文") · 原评论 \(report.comments) 条")
                    LabeledContent("本地附件 \(report.files) 个",
                                   value:ByteCountFormatter.string(fromByteCount:report.bytes,countStyle:.file))
                    if report.unavailable > 0 {
                        Text("另有 \(report.unavailable) 处未保存到本机，未计入校验。").foregroundStyle(.secondary)
                    }
                }
                if let message { Text(message).font(.callout) }
                Button("校验离线内容",systemImage:"checkmark.shield") {
                    message = nil
                    report = nil
                    request = .verify
                }.accessibilityIdentifier("reader.verifyOffline")
                if needsRepair {
                    Button("从单篇 ZIP 补回缺失附件",systemImage:"archivebox") { choosing = true }
                        .accessibilityIdentifier("reader.restoreMissing")
                    Text("只补回同一快照中缺失且校验一致的文件。已有附件、正文和笔记保持原样。")
                        .font(.footnote).foregroundStyle(.secondary)
                }
            }
        }
        .fileImporter(isPresented:$choosing,allowedContentTypes:[.zip]) { selection in
            do {
                let url = try selection.get()
                message = nil
                request = .restore(url)
            } catch {
                if (error as NSError).code != NSUserCancelledError { message = "无法打开文件，请重新选择。" }
            }
        }
        .task(id:request) {
            guard let action = request else { return }
            do {
                if case .restore(let url) = action {
                    let scope = url.startAccessingSecurityScopedResource()
                    defer { if scope { url.stopAccessingSecurityScopedResource() } }
                    let count = try await store.library.restoreMissingAssets(snapshot,from:url)
                    try Task.checkCancellation()
                    restored()
                    message = "已补回 \(count) 个附件"
                }
                let value = try await store.library.verifyOffline(snapshot)
                guard !Task.isCancelled else { return }
                report = value
                needsRepair = false
            } catch {
                guard !Task.isCancelled else { return }
                needsRepair = true
                message = (error as? Problem)?.message ?? "请确认设备已解锁、空间足够后重新校验，或核对备份。"
            }
            request = nil
        }
    }
}

private struct WebDestination: Identifiable {
    let id: URL
}

private struct ReadingLinks: ViewModifier {
    @AppStorage("reading.safari") private var internalBrowser = true
    @State private var destination: WebDestination?
    func body(content: Content) -> some View {
        content
            .environment(\.openURL, OpenURLAction { url in
                guard url.web else { return .discarded }
                if internalBrowser { destination = WebDestination(id: url); return .handled }
                return .systemAction
            })
            .sheet(item: $destination) { target in ReaderWebPage(url: target.id).modifier(ContextShield()) }
    }
}

private struct ReadingPage: View {
    let clip: Clip
    @EnvironmentObject private var store: Store
    @EnvironmentObject private var cloud: Cloud
    @Environment(\.scenePhase) private var scene
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var document = ReadingDocument("")
    @State private var renderedBody:String?
    @State private var supplemental:[Asset] = []
    @State private var mediaRevision = UUID()
    @State private var position: Int?
    @State private var endVisible = false
    private var progress: Double { endVisible && !document.blocks.isEmpty ? 1 : document.progress(at: position) }
    @State private var panel: ReaderPanel?
    @State private var editBase: Clip?
    @State private var excerpt: String?
    @State private var immersive = false
    @State private var showOriginal = false
    @State private var photoIndex = 0
    @Environment(\.flowTheme) private var family
    private var focusPhotos:[Asset] {
        guard family == .focus, style.format == .rich, !showOriginal else { return [] }
        let ids = Set(supplemental.map(\.id))
        return clip.cardImages.filter { ids.contains($0.id) }
    }
    @State private var confirmTrash = false
    @State private var exporting: Task<Void, Never>?
    @State private var idleOwner = UUID()
    @State private var gallery: Asset?
    @AppStorage("reading.magic") private var magic = true
    @AppStorage("magic.leading") private var magicLeading = false
    @AppStorage("magic.placement") private var magicPlacement = MagicPlacement.bar
    @AppStorage("magic.size") private var magicSize = 54.0
    private var style = ReaderTypography()
    @Environment(\.flowAccent) private var readerAccent
    private var root: URL { store.library.saved(clip.id) }
    private var positionKey: String { "reading.position." + clip.id.uuidString }

    init(clip:Clip) { self.clip = clip }

    // SwiftUI recreates the view when queue or playback state changes. Parse
    // once per body revision and never publish a cancelled revision.
    @MainActor private func layoutDocument() async {
        let text = clip.displayBody
        guard renderedBody != text else { return }
        let prior = renderedBody
        guard let next = try? await ReadingDocument.layout(text), !Task.isCancelled else { return }
        document = next
        supplemental = next.extraMedia(in:clip.assets)
        renderedBody = text
        if prior != nil {
            position = -1
            UserDefaults.standard.removeObject(forKey:positionKey)
        } else if style.remember, let index = UserDefaults.standard.object(forKey:positionKey) as? Int,
                  next.blocks.indices.contains(index) {
            position = index
        }
    }

    var body: some View {
        content
            .navigationBarBackButtonHidden(true)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar(immersive ? .hidden : .visible, for: .navigationBar)
            .toolbar { navigation }
            .magicOverlay(magic && !immersive && magicPlacement != .bar, size: magicSize) {
                MagicButton(context: .reading, clip: clip)
            }
            .safeAreaInset(edge: .bottom) { tools }
            .sheet(item: $panel) { selected in
                NavigationStack {
                    panelContent(selected)
                        .modifier(ReadingLinks())
                        .toolbar {
                            if !selected.editing {
                                ToolbarItem(placement: .confirmationAction) {
                                    Button("完成") { panel = nil }
                                }
                            }
                        }
                }.modifier(ContextShield())
                .presentationDetents(selected == .appearance ? [.medium,.large] : [.large])
                .presentationDragIndicator(.visible)
            }
            .fullScreenCover(item: $gallery) { asset in
                PhotoDeck(clip: clip, root: root, selected: asset).modifier(ContextShield())
            }
            .confirmationDialog("将此收藏及全部版本移到回收站？", isPresented: $confirmTrash, titleVisibility: .visible) {
                Button("移到回收站", role: .destructive) { store.moveToTrash(clip) }
            } message: { Text("可在回收站恢复。不会删除 115 归档。") }
            .onAppear { updateIdle() }
            .task(id:clip.displayBody) { await layoutDocument() }
            .onChange(of: store.editTarget, initial: true) { _, target in
                guard target == clip.id else { return }
                store.editTarget = nil
                if panel == nil { edit(notes: true) }
            }
            .onChange(of: position) { _, current in
                if !showOriginal, renderedBody == clip.displayBody, style.remember, let current, current >= -1 {
                    UserDefaults.standard.set(min(current, document.blocks.count - 1), forKey: positionKey)
                }
            }
            .onChange(of: style.awake) { _, _ in updateIdle() }
            .onChange(of: scene) { _, _ in updateIdle() }
            .onDisappear {
                if !showOriginal && style.remember && renderedBody == clip.displayBody {
                    UserDefaults.standard.set(progress,forKey:"reader.fraction." + clip.id.uuidString)
                }
                exporting?.cancel()
                ReadingIdle.update(idleOwner, active: false)
            }
    }

    private var content: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 19) {
                header.id(-1)
                if showOriginal {
                    if let raw = clip.original, let link = URL(string:raw), link.web {
                        Link("在浏览器中查看原文",destination:link)
                    }
                    Text(verbatim:clip.markdown.isEmpty ? (clip.sharedText ?? "此收藏没有原始文本") : clip.markdown)
                        .font(style.font).lineSpacing(style.spacing).textSelection(.enabled)
                    footer
                } else if renderedBody != clip.displayBody {
                    ProgressView("正在排版…")
                } else {
                    ForEach(document.blocks) { block in
                        paragraph(block).id(block.id)
                    }
                    if style.format == .rich || document.blocks.isEmpty {
                        ForEach(supplemental.filter { asset in !focusPhotos.contains(where:{ $0.id == asset.id }) }) { asset in
                            if let path = asset.path {
                                if asset.role == .video {
                                    PlaybackMovieButton(clip:clip,id:asset.id,url:root.appending(path:path))
                                } else {
                                    picture(asset,path:path)
                                }
                            }
                        }
                    }
                    footer.id(document.blocks.count)
                        .onAppear { endVisible = true }
                        .onDisappear { endVisible = false }
                }
            }
            .scrollTargetLayout()
            .frame(maxWidth: 738, alignment: .leading)
            .padding(.horizontal, style.inset)
            .padding(.vertical, 20)
            .frame(maxWidth: .infinity)
        }
        .scrollPosition(id: $position, anchor: .top)
        .background(style.surface.ignoresSafeArea())
        .foregroundStyle(style.paper.ink)
        .modifier(ReadingLinks())
        .simultaneousGesture(DragGesture(minimumDistance: 42).onEnded { value in
            guard immersive, value.translation.width > 84,
                  value.translation.width > abs(value.translation.height) * 2 else { return }
            immersive = false
        }, including: immersive ? .all : .subviews)
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 15) {
            if !focusPhotos.isEmpty {
                TabView(selection:$photoIndex) {
                    ForEach(focusPhotos.indices,id:\.self) { index in
                        let asset = focusPhotos[index]
                        if let path = asset.path {
                            Button { gallery = asset } label: {
                                Photo(url:root.appending(path:path),maxPixel:1500)
                            }.buttonStyle(.plain).tag(index)
                        }
                    }
                }.tabViewStyle(.page(indexDisplayMode:focusPhotos.count > 1 ? .automatic : .never))
                    .aspectRatio(0.95,contentMode:.fit)
                    .overlay(alignment:.topTrailing) {
                        Text("\(min(photoIndex + 1,focusPhotos.count)) / \(focusPhotos.count)").font(.caption.bold())
                            .foregroundStyle(.white).padding(8).background(.black.opacity(0.45),in:Capsule()).padding(10)
                    }.padding(.horizontal,-style.inset)
            }
            Text(verbatim: clip.displayTitle)
                .font(.system(family == .paper ? .largeTitle : .title2, design: style.serif ? .serif : .default, weight: .bold))
                .textSelection(.enabled).accessibilityAddTraits(.isHeader)
                .accessibilityIdentifier("reader.title")
            if family != .focus {
                let byline = [clip.displayAuthor,clip.handle,clip.publishedText ?? (clip.published ?? clip.lastSaved).formatted(date:.abbreviated,time:.omitted)]
                    .compactMap { $0 }.filter { !$0.isEmpty }.joined(separator:"  ")
                Text(verbatim:byline).font(.subheadline).foregroundStyle(.secondary)
            }
            ScrollView(.horizontal,showsIndicators:false) {
                HStack(spacing:7) {
                    Button { edit(notes:false) } label: { Label("标签",systemImage:"plus") }
                    Text(clip.category)
                    ForEach(clip.tagNames,id:\.self) { tag in Text("#" + tag) }
                    if let url = clip.original.flatMap({ URL(string:$0) }), url.web {
                        Link(destination:url) { Label("网页",systemImage:"safari") }
                    }
                }.font(.caption.weight(.medium)).padding(.horizontal,11).padding(.vertical,7)
                    .background(.secondary.opacity(0.08),in:Capsule())
            }
            if !clip.markdown.isEmpty || clip.original != nil {
                Picker("正文",selection:$showOriginal) {
                    Text("纯净").tag(false)
                    Text("原文").tag(true)
                }.pickerStyle(.segmented).frame(maxWidth:214)
            }
            if clip.excerptOnly == true { Label(clip.provenance + " · 非全文",systemImage:"text.quote").font(.caption) }
            if let via = clip.excerptSource.flatMap({ URL(string:$0) }), via.web { Link("查看摘录出处",destination:via) }
            if let selection = clip.separateSelection, !selection.isEmpty { insetText("选中文字", selection) }
            if let shared = clip.sharedText, !shared.isEmpty { insetText("分享附文", shared) }
            if !clip.failedPictures.isEmpty || !clip.warnings.isEmpty ||
                (clip.original != nil && clip.bodyResult != .saved) {
                Button { panel = .source } label: {
                    Label("正文\(clip.bodyResult.rawValue) · \(clip.summary)\n查看详情或补采", systemImage: "exclamationmark.circle")
                        .font(.footnote).multilineTextAlignment(.leading)
                }
            }
            if !showOriginal, renderedBody == clip.displayBody, document.blocks.isEmpty, supplemental.isEmpty,
               let first = clip.pictures.first(where:{ $0.path != nil }), let path = first.path {
                picture(first,path:path)
            }
        }
    }

    @ViewBuilder private func paragraph(_ block: ReadingDocument.Block) -> some View {
        if style.format == .rich, let path = block.imagePath,
           let asset = clip.pictures.first(where: { $0.path == path }) {
            picture(asset, path: path, alt: block.imageDescription)
        } else {
            ReadingBlockView(block: block, style: style)
                .contextMenu {
                    Button("摘录这一段", systemImage: "highlighter") { edit(notes: true, selected: block.text) }
                    Button("复制段落", systemImage: "doc.on.doc") { copy(block.plain(links: style.copyLinks)) }
                }
        }
    }

    private func picture(_ asset: Asset, path: String, alt:String? = nil) -> some View {
        InlinePhoto(file:root.appending(path:path), revision:mediaRevision, pixels:1500, caption:asset.caption ?? alt) {
            gallery = asset
        }
    }

    private func insetText(_ title: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title).font(.caption.weight(.semibold)).foregroundStyle(.secondary)
            Text(verbatim: value).textSelection(.enabled).font(.body).lineSpacing(5)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(14)
        .background(style.paper.ink.opacity(0.055), in: RoundedRectangle(cornerRadius: 14))
    }

    private var footer: some View {
        VStack(alignment: .leading, spacing: 16) {
            if let value = clip.correction, !value.isEmpty { insetText("用户补充", value) }
            if !clip.ocr.isEmpty { insetText("本机图片文字识别", clip.ocr) }
            if !clip.personal.highlights.isEmpty { insetText("我的摘录", clip.personal.highlights) }
            if !clip.personal.notes.isEmpty { insetText("灵感笔记", clip.personal.notes) }
            Divider()
            if !clip.assets.isEmpty {
                Button("附件与图集 · \(clip.assets.count)", systemImage: "photo.stack") { panel = .attachments }
            }
            Button("原评论 · \(clip.comments.count) 条", systemImage: "bubble.left.and.bubble.right") { panel = .comments }
            if !clip.coverage.stop.isEmpty { Text(clip.coverage.stop).font(.caption).foregroundStyle(.secondary) }
            Button("来源、版本与补采", systemImage: "info.circle") { panel = .source }
                .accessibilityIdentifier("reader.source")
            if store.hasReadingList && !clip.isArchived && !style.nextAfterArchive {
                Button("归档并读下一篇", systemImage: "archivebox") { store.archiveAndNext(clip) }
            }
            RelatedReading(clip: clip)
        }
        .padding(.vertical, 16)
    }

    @ToolbarContentBuilder private var navigation: some ToolbarContent {
        ToolbarItemGroup(placement: .topBarLeading) {
            Button("关闭", systemImage: "chevron.backward") { store.closeReader() }
                .keyboardShortcut(.cancelAction)
        }
        ToolbarItem(placement:.principal) {
            HStack(spacing:8) {
                PlatformMark(name:clip.platform,side:family == .focus ? 30 : 24)
                VStack(alignment:.leading,spacing:1) {
                    Text(family == .focus ? clip.displayAuthor ?? clip.platform : clip.platform).font(.headline).lineLimit(1)
                    if family == .focus { Text(clip.platform + " · " + clip.lastSaved.formatted(date:.abbreviated,time:.omitted)).font(.caption2).foregroundStyle(.secondary).lineLimit(1) }
                }
            }
        }
        ToolbarItem(placement:.topBarTrailing) {
            Menu("更多", systemImage: "ellipsis") {
                Button(clip.isStarred ? "取消星标" : "星标", systemImage: clip.isStarred ? "star.fill" : "star") {
                    update { $0.starred = !($0.starred ?? false) }
                }
                Button("沉浸阅读", systemImage: "arrow.up.left.and.arrow.down.right") { immersive = true }
                Button("编辑收藏", systemImage: "pencil") { edit(notes: false) }
                ReaderPlaybackActions(clip: clip) { panel = .playback }
                Button("跨段选择与摘录", systemImage: "text.quote") { panel = .selection }
                    .disabled(document.blocks.isEmpty)
                #if canImport(Translation) && compiler(>=6.0)
                if #available(iOS 18.0, *) {
                    Button("双语对照", systemImage: "character.book.closed") { panel = .translate }
                        .disabled(document.blocks.isEmpty)
                }
                #endif
                Divider()
                let advance = style.nextAfterArchive && store.hasReadingList && !clip.isArchived
                Button(clip.isArchived ? "取消归档" : advance ? "归档并读下一篇" : "归档", systemImage: "archivebox") {
                    if advance { store.archiveAndNext(clip) }
                    else { update { $0.archived = !($0.archived ?? false) } }
                }
                Button("移到回收站", systemImage: "trash", role: .destructive) { confirmTrash = true }
            }
        }
    }

    private var shareMenu:some View {
            Menu("分享与导出", systemImage: "square.and.arrow.up") {
                Button("发送到笔记应用") { panel = .connections }
                Button("导出 Markdown 目录") { export(.folder) }
                Button("导出 ZIP 归档") { export(.zip) }
                Button("图文 PDF") { export(.pdf) }
                Button("图文长图（超长分图）") { export(.image) }
                if cloud.configured { Button("上传 115 归档") { cloud.enqueue(clip, store: store) } }
                Divider()
                Button("复制 Markdown") { copy(clip.displayBody) }.disabled(clip.displayBody.isEmpty)
                Button("复制纯文本") { copy(document.plain(links: style.copyLinks)) }.disabled(document.blocks.isEmpty)
                if let url = clip.original {
                    Button("复制原文链接") {
                        UIPasteboard.general.string = url
                        store.notice = "已复制链接"
                    }
                }
            }
            .disabled(exporting != nil)
    }

    private var tools: some View {
        VStack(spacing: 8) {
            if let exporting {
                HStack {
                    ProgressView("正在导出")
                    Button("取消") { exporting.cancel() }
                }.padding(12).flowGlass()
            }
            if !immersive { PlaybackBar() }
            if immersive {
                Button("退出沉浸", systemImage: "arrow.down.right.and.arrow.up.left") { immersive = false }
                    .labelStyle(.iconOnly).frame(width: 44, height: 44).flowGlass()
                    .accessibilityHint("也可向右轻扫退出沉浸阅读")
            } else {
                HStack(spacing: 12) {
                    if magic && magicPlacement == .bar && magicLeading { MagicButton(context: .reading, clip: clip) }
                    HStack(spacing: 0) {
                        Button { panel = .outline } label: {
                            ZStack {
                                Circle().stroke(.secondary.opacity(0.16), lineWidth: 2)
                                Circle().trim(from: 0, to: CGFloat(progress))
                                    .stroke(readerAccent, lineWidth: 2).rotationEffect(.degrees(-90))
                                Image(systemName: "list.bullet").font(.subheadline)
                            }.frame(width: 34, height: 34)
                        }
                        .accessibilityLabel("目录与查找")
                        .accessibilityValue(progress.formatted(.percent.precision(.fractionLength(0))))
                        .keyboardShortcut("f")
                        .frame(width: 48, height: 44)
                        Button("阅读设置", systemImage: "textformat") { panel = .appearance }
                            .frame(width: 48, height: 44)
                        Button("笔记与摘录", systemImage: "square.and.pencil") { edit(notes: true) }
                            .frame(width: 48, height: 44)
                        shareMenu.frame(width: 48, height: 44)
                    }
                    .labelStyle(.iconOnly).font(.body.weight(.medium))
                    .padding(6).flowGlass()
                    if magic && magicPlacement == .bar && !magicLeading { MagicButton(context: .reading, clip: clip) }
                }
            }
        }.padding(.bottom, 5)
    }

    @ViewBuilder private func panelContent(_ selected: ReaderPanel) -> some View {
        switch selected {
        case .outline:
            ReadingIndex(document: document) { index in
                panel = nil
                showOriginal = false
                withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.24)) { position = index }
            }
        case .playback: PlaybackCenter()
        case .appearance: ReadingPreferences(sample:clip)
        case .source: sourceDetails
        case .notes, .edit:
            ReadingEditor(clip: editBase ?? clip, noteFirst: selected == .notes, excerpt: excerpt)
        case .attachments:
            Form { Media(clip: clip, root: root) }.navigationTitle("附件与图集")
        case .comments:
            Form {
                ThreadView(clip: clip, root: root)
                RepairControls(clip: clip)
            }.navigationTitle("原评论")
        case .connections: NotePreview(clip:clip)
        case .selection:
            ReadingSelection(clip: clip, text: document.plain(links: false))
        case .translate:
            #if canImport(Translation) && compiler(>=6.0)
            if #available(iOS 18.0, *) { ReaderBilingual(document: document) }
            #else
            ContentUnavailableView("需要支持系统翻译的版本", systemImage: "character.book.closed")
            #endif
        }
    }

    private var sourceDetails: some View {
        Form {
            Section("原帖") {
                Text(verbatim: clip.title).font(.headline).textSelection(.enabled)
                if let url = clip.original.flatMap({ URL(string: $0) }), url.web {
                    Link("打开原文", destination: url)
                    Text(verbatim: url.absoluteString).font(.caption).textSelection(.enabled)
                    Button("重新采集为新快照") {
                        panel = nil
                        store.recapture(clip)
                    }
                }
                if let id = clip.sourceID { LabeledContent("内容编号", value: id).textSelection(.enabled) }
                if let name = clip.author { LabeledContent("原作者", value: name) }
                if let handle = clip.handle { LabeledContent("作者账号", value: handle) }
                if let profile = clip.profile.flatMap({ URL(string: $0) }), profile.web { Link("作者主页", destination: profile) }
                if let date = clip.publishedText { LabeledContent("发布原文", value: date) }
                if let date = clip.published { LabeledContent("发布时间", value: date.formatted()) }
                if let edited = clip.modifiedText { LabeledContent("编辑信息", value: edited) }
                if let date = clip.uploadedText { LabeledContent("来源上传时间", value: date) }
                if let facts = clip.sourceDetails {
                    LabeledContent("页面资料") { Text(verbatim: facts).textSelection(.enabled) }
                }
            }
            if let original = clip.original, let url = URL(string:original), let lookup = TraktLookup(source:url) {
                TraktPanel(lookup:lookup).id(original)
            }
            Section("本机收藏") {
                if let text = clip.personal.cardDescription {
                    Text("自写简介").font(.caption).foregroundStyle(.secondary)
                    Text(verbatim:text).textSelection(.enabled)
                }
                LabeledContent("首次收藏", value: clip.firstSaved.formatted())
                LabeledContent("最近收藏", value: clip.lastSaved.formatted())
                if let date = clip.createdAt { LabeledContent("创建", value: date.formatted()) }
                if let date = clip.personal.editedAt { LabeledContent("个人修改", value: date.formatted()) }
                LabeledContent("采集", value: clip.captured.formatted())
                if let date = clip.parsedAt { LabeledContent("解析", value: date.formatted()) }
                LabeledContent("本机内容", value: clip.localContentLabel)
                if let method = clip.contentSourceLabel { LabeledContent("内容来源",value:method) }
                LabeledContent("正文", value: clip.bodyResult.rawValue)
                Text(clip.summary)
                Text(clip.provenance + " · " + clip.adapter).font(.caption).foregroundStyle(.secondary)
                ForEach(clip.warnings.indices, id: \.self) { Text(clip.warnings[$0]).foregroundStyle(.orange) }
            }
            OfflineCheck(snapshot:clip.id) { mediaRevision = UUID() }.id(clip.id)
            let versions = store.clips.filter { $0.item == clip.item }
            if versions.count > 1 {
                Section("切换版本") {
                    ForEach(versions) { version in
                        Button {
                            panel = nil
                            store.open(version)
                        } label: {
                            let edited = version.personal.bodySnapshot == version.id
                            HStack {
                                Text(version.captured.formatted(date: .numeric, time: .standard) + " · " +
                                     version.bodyResult.rawValue + (edited ? " · 人工编辑" : ""))
                                Spacer()
                                if version.id == clip.id { Image(systemName: "checkmark") }
                            }
                        }
                    }
                }
            }
            RepairControls(clip: clip)
        }
        .navigationTitle("来源与版本")
        .navigationBarTitleDisplayMode(.inline)
    }

    private func edit(notes: Bool, selected: String? = nil) {
        editBase = clip
        excerpt = selected
        panel = notes ? .notes : .edit
    }

    private func update(_ change: @escaping (inout Personal) -> Void) {
        store.perform {
            try await store.library.updatePersonal(clip.item, change: change)
            try await store.refresh()
        }
    }

    private func updateIdle() { ReadingIdle.update(idleOwner, active: style.awake && scene == .active) }

    private func copy(_ text: String) {
        let suffix = style.copySource ? clip.original.map { "\n\n来源：" + $0 } ?? "" : ""
        UIPasteboard.general.string = text + suffix
        store.notice = "已复制"
    }

    private func export(_ format: ReadingExport.Format) {
        guard exporting == nil else { return }
        exporting = Task {
            defer { exporting = nil }
            do {
                let url: URL
                switch format {
                case .folder, .zip:
                    url = try await store.library.export(clip, zipped: format == .zip)
                case .pdf, .image:
                    url = try await ReadingExport.make(clip, root: root, format: format)
                }
                if Task.isCancelled {
                    try? FileManager.default.removeItem(at: url)
                    return
                }
                store.exportURL = url
            } catch is CancellationError {
            } catch { store.alert = error.localizedDescription }
        }
    }
}

/// UIApplication's idle timer is process-wide, including secondary iPad windows.
@MainActor private enum ReadingIdle {
    private static var owners = Set<UUID>()
    private static var prior = false
    static func update(_ id: UUID, active: Bool) {
        if active {
            if owners.isEmpty { prior = UIApplication.shared.isIdleTimerDisabled }
            owners.insert(id)
            UIApplication.shared.isIdleTimerDisabled = true
        } else if owners.remove(id) != nil, owners.isEmpty {
            UIApplication.shared.isIdleTimerDisabled = prior
        }
    }
}

private struct RelatedReading: View {
    let clip: Clip
    @EnvironmentObject private var store: Store
    private var related: [Clip] {
        let tags = Set(clip.tagNames)
        let matches = store.clips.filter {
            guard !$0.isTrashed, $0.personal.hidden != true, $0.item != clip.item else { return false }
            let sameAuthor = !(clip.displayAuthor ?? "").isEmpty &&
                $0.displayAuthor == clip.displayAuthor && $0.platform == clip.platform
            return sameAuthor || !tags.isDisjoint(with: $0.tagNames)
        }
        return Array(Dictionary(grouping: matches, by: \.item).values.compactMap(Clip.preferred)
            .sorted { $0.lastSaved > $1.lastSaved }.prefix(4))
    }
    var body: some View {
        let rows = related
        if !rows.isEmpty {
            Divider()
            Text("同作者或同标签").font(.headline)
            ForEach(rows) { item in
                Button { store.open(item) } label: {
                    Text(verbatim: item.displayTitle).frame(maxWidth: .infinity, alignment: .leading)
                }
            }
        }
    }
}

private extension ReadingDocument.Block {
    var imageDescription:String? {
        guard imagePath != nil, let end = raw.firstIndex(of:"]") else { return nil }
        let label = raw[..<end].dropFirst(2)
        return label.isEmpty ? nil : String(label)
    }
}

private struct InlinePhoto:View {
    let file:URL
    let revision:UUID
    let pixels:Int
    let caption:String?
    let openGallery:() -> Void

    var body:some View {
        Button(action:openGallery) {
            VStack(spacing:8) {
                Photo(url:file,maxPixel:pixels).id(revision).frame(maxHeight:560)
                    .clipShape(RoundedRectangle(cornerRadius:14))
                if let caption, !caption.isEmpty {
                    Text(verbatim:caption).font(.caption).foregroundStyle(.secondary)
                }
            }.frame(maxWidth:.infinity)
        }
        .buttonStyle(.plain)
        .accessibilityHint("全屏查看图集")
    }
}

private struct DraftArticle: View {
    let clip:Clip
    let root:URL
    let openPhoto:(Asset) -> Void
    private var text:String { clip.markdown }
    private var style = ReaderTypography()
    @State private var document = ReadingDocument("")
    @State private var rendered:String?

    init(clip:Clip,root:URL,openPhoto:@escaping (Asset) -> Void) {
        self.clip = clip
        self.root = root
        self.openPhoto = openPhoto
    }

    var body: some View {
        if rendered != text {
            ProgressView("正在排版…").task(id:text) {
                guard let next = try? await ReadingDocument.layout(text), !Task.isCancelled else { return }
                document = next
                rendered = text
            }
        } else if document.blocks.isEmpty {
            Text("暂未取得正文，请检查来源或附件。").font(.callout).foregroundStyle(.secondary)
        } else {
            ForEach(document.blocks) { block in
                if style.format == .rich, let path = block.imagePath,
                   let photo = clip.assets.first(where:{ $0.path == path && $0.role.picture && $0.result == .saved }) {
                    InlinePhoto(file:root.appending(path:path),revision:photo.id,pixels:900,caption:photo.caption ?? block.imageDescription) {
                        openPhoto(photo)
                    }
                } else {
                    ReadingBlockView(block: block, style: style)
                        .foregroundStyle(style.paper.ink)
                        .listRowBackground(style.surface)
                }
            }
        }
    }
}

private extension ClipCore.Role {
    var displayName: String {
        switch self {
        case .image: return "图片"
        case .cover: return "封面"
        case .thumbnail: return "缩略图"
        case .avatar: return "头像"
        case .icon: return "站点图标"
        case .video: return "视频"
        case .screenshot: return "截图"
        case .subtitle: return "字幕"
        case .document: return "文件"
        case .comment: return "评论附件"
        }
    }
}

struct Media:View {
    let clip:Clip
    let root:URL
    var preview = false
    @State private var selected: Asset?
    @State private var pdf: URL?
    var body:some View {
        if !clip.assets.isEmpty {
            Section("附件 · \(clip.assets.count)") {
                ForEach(clip.assets) { asset in
                    if let path = asset.path {
                        let file = root.appending(path:path)
                        if asset.role.picture {
                            Button {
                                selected = asset
                            } label: {
                                HStack {
                                    Photo(url:file,maxPixel:400).frame(width:80,height:74)
                                    VStack(alignment:.leading,spacing:3) {
                                        Text(asset.role.displayName + " · " + (asset.size.map {
                                            ByteCountFormatter.string(fromByteCount:Int64($0),countStyle:.file)
                                        } ?? "已保存"))
                                        if let caption = asset.caption, !caption.isEmpty {
                                            Text(caption).lineLimit(2).font(.caption)
                                        }
                                    }
                                }
                            }
                        } else if asset.role == .video {
                            if preview { DraftMovieButton(file: file, root: root) }
                            else { PlaybackMovieButton(clip: clip, id: asset.id, url: file) }
                        } else if asset.role == .document, file.pathExtension.lowercased() == "pdf" {
                            HStack {
                                Button("查看 PDF",systemImage:"doc.richtext") { pdf = file }
                                Spacer()
                                ShareLink(item:file) { Label("分享 PDF",systemImage:"square.and.arrow.up").labelStyle(.iconOnly) }
                            }.buttonStyle(.borderless)
                        } else { ShareLink(item:file) { Label(path,systemImage:"doc") } }
                    } else {
                        VStack(alignment:.leading,spacing:3) {
                            Text("\(asset.role.displayName) · \(asset.result.rawValue)")
                            if let failure = asset.failure { Text(failure).font(.caption) }
                            if asset.role.picture, let source = asset.source.flatMap({ URL(string:$0) }), source.web {
                                Link("查看远程图片",destination:source).font(.caption)
                            }
                        }.foregroundStyle(.secondary)
                    }
                }
            }.quickLookPreview($pdf)
            .fullScreenCover(item: $selected) { image in
                PhotoDeck(clip: clip, root: root, selected: image).modifier(ContextShield())
            }
        }
    }
}

private struct PhotoDeck: View {
    let root: URL
    let pictures: [Asset]
    @State private var index: Int
    @State private var saving = false
    @State private var feedback: String?
    @State private var hideControls = false
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityVoiceOverEnabled) private var voiceOver

    init(clip: Clip, root: URL, selected: Asset) {
        self.root = root
        let saved = clip.pictures.filter { $0.path != nil }.sorted { $0.order < $1.order }
        pictures = saved
        _index = State(initialValue: saved.firstIndex { $0.id == selected.id } ?? 0)
    }

    var body: some View {
        NavigationStack {
            TabView(selection: $index) {
                ForEach(pictures.indices, id: \.self) { i in
                    if let path = pictures[i].path {
                        ZoomPhoto(url: root.appending(path: path), active: i == index)
                            .tag(i)
                            .accessibilityLabel(pictures[i].caption ?? "第 \(i + 1) 张")
                    }
                }
            }
            .tabViewStyle(.page(indexDisplayMode: .never))
            .background(Color.black.ignoresSafeArea())
            .onTapGesture { if !voiceOver { hideControls.toggle() } }
            .safeAreaInset(edge: .bottom) {
                if !hideControls, pictures.indices.contains(index) {
                    let asset = pictures[index]
                    VStack(spacing: 12) {
                        if let caption = asset.caption, !caption.isEmpty {
                            Text(verbatim: caption).font(.callout).lineLimit(4).padding(.horizontal)
                        }
                        if let path = asset.path {
                            let url = root.appending(path: path)
                            HStack(spacing: 32) {
                                Button("上一张", systemImage: "chevron.left") { index -= 1 }.disabled(index == 0)
                                if saving { ProgressView() }
                                else if url.pathExtension != "svg" {
                                    Button("保存到照片", systemImage: "square.and.arrow.down") { save(url) }
                                }
                                ShareLink(item: url)
                                Button("下一张", systemImage: "chevron.right") { index += 1 }
                                    .disabled(index >= pictures.count - 1)
                            }.labelStyle(.iconOnly).padding().flowGlass()
                        }
                    }
                }
            }
            .navigationTitle("\(index + 1) / \(pictures.count)")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar(hideControls ? .hidden : .visible, for: .navigationBar)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("关闭") { dismiss() } }
            }
            .alert("保存到照片", isPresented: Binding(get: { feedback != nil }, set: { if !$0 { feedback = nil } })) {
                Button("好", role: .cancel) {}
            } message: { Text(feedback ?? "") }
        }
        .preferredColorScheme(.dark)
        .onChange(of: voiceOver) { _, active in if active { hideControls = false } }
        .interactiveDismissDisabled(saving)
    }

    private func save(_ url: URL) {
        saving = true
        Task {
            defer { saving = false }
            let status = await PHPhotoLibrary.requestAuthorization(for: .addOnly)
            guard status == .authorized || status == .limited else {
                feedback = "无法添加照片。请在系统设置中允许摘存添加照片，或使用分享保存到文件。"
                return
            }
            do {
                try await PHPhotoLibrary.shared().performChanges {
                    PHAssetCreationRequest.forAsset().addResource(with: .photo, fileURL: url, options: nil)
                }
                feedback = "已保存到照片。"
            } catch {
                feedback = "无法保存此格式，或可用空间不足。可使用分享保存到文件。"
            }
        }
    }
}

private struct ZoomPhoto: View {
    let url: URL
    let active: Bool
    @State private var scale: CGFloat = 1
    @GestureState private var factor: CGFloat = 1
    var body: some View {
        let zoom = min(5, max(1, scale * factor))
        GeometryReader { frame in
            ScrollView([.horizontal, .vertical], showsIndicators: false) {
                Photo(url: url, maxPixel: 3400)
                    .frame(width: frame.size.width * zoom, height: frame.size.height * zoom)
            }
            .scrollDisabled(zoom <= 1)
            .simultaneousGesture(MagnifyGesture()
                .updating($factor) { value, state, _ in state = value.magnification }
                .onEnded { scale = min(5, max(1, scale * $0.magnification)) })
        }
        .accessibilityAction(named: "缩放") { scale = scale == 1 ? 2 : 1 }
        .onChange(of: active) { _, selected in if !selected { scale = 1 } }
    }
}

private struct Photo:View {
    let url:URL
    let maxPixel:Int
    @State private var image:UIImage?
    @State private var loading = true
    var body:some View {
        Group {
            if let image { Image(uiImage:image).resizable().scaledToFit().accessibilityLabel("归档图片") }
            else if loading { ProgressView().accessibilityLabel("正在载入图片") }
            else if url.pathExtension == "svg" { Label("SVG 已归档，系统无法预览",systemImage:"doc").font(.caption) }
            else { Image(systemName:"photo").accessibilityLabel("图片预览不可用") }
        }.task(id:url) {
            loading = true
            image = nil
            let limit = maxPixel
            if url.pathExtension == "svg" {
                let decoded = try? await VectorPreview.image(url,limit:limit)
                if !Task.isCancelled { image = decoded; loading = false }
                return
            }
            let decoded = await Task.detached {
                guard let src = CGImageSourceCreateWithURL(url as CFURL,nil),
                      let img = CGImageSourceCreateThumbnailAtIndex(src,0,[
                        kCGImageSourceCreateThumbnailFromImageAlways:true,
                        kCGImageSourceCreateThumbnailWithTransform:true,
                        kCGImageSourceThumbnailMaxPixelSize:limit
                      ] as CFDictionary) else { return nil as UIImage? }
                return UIImage(cgImage:img)
            }.value
            if !Task.isCancelled { image = decoded; loading = false }
        }
    }
}

struct ThreadView:View {
    let clip:Clip
    let root:URL
    var body:some View {
        Section("原评论 · \(clip.comments.count) 条") {
            if !clip.coverage.stop.isEmpty { Text(clip.coverage.stop).font(.caption).foregroundStyle(.secondary) }
            if clip.coverage.mode != .none { Text(clip.coverage.scope).font(.caption) }
            if clip.coverage.requests > 1 {
                Text("本次尝试读取 \(clip.coverage.requests) 页").font(.caption)
            }
            if let count = clip.coverage.total { Text("来源显示共 \(count) 条").font(.caption) }
            ForEach(clip.commentRows) { row in
                let c = row.comment
                VStack(alignment:.leading,spacing:5) {
                    Text([c.author,c.time].compactMap { $0 }.joined(separator:" · ")).font(.caption)
                    if let parent = c.parent {
                        Text("回复 " + (row.parentAuthor ?? "#" + parent)).font(.caption).foregroundStyle(.secondary)
                    }
                    Text(c.content).textSelection(.enabled)
                    ForEach(c.assets,id:\.self) { id in
                        if let media = clip.assets.first(where:{ $0.id == id && $0.role == .comment }) {
                            if let path = media.path {
                                Photo(url:root.appending(path:path),maxPixel:640)
                                    .frame(maxWidth:240,maxHeight:180)
                                    .accessibilityLabel("评论配图")
                            } else {
                                Text("评论配图 · " + media.result.rawValue).font(.caption)
                            }
                        }
                    }
                    HStack {
                        if let likes = c.likes { Text("赞 \(likes)") }
                        if row.capturedReplies > 0 || (c.replies ?? 0) > 0 {
                            Text("本串已取 \(row.capturedReplies) 条回复")
                            if let count = c.replies { Text("来源显示 \(count) 条") }
                        }
                    }.font(.caption).foregroundStyle(.secondary)
                }.padding(.leading,CGFloat(min(row.depth,4)) * 14)
            }
        }
    }
}
struct Activity:UIViewControllerRepresentable {
    let url:URL
    func makeUIViewController(context:Context) -> UIActivityViewController {
        UIActivityViewController(activityItems:[url],applicationActivities:nil)
    }
    func updateUIViewController(_ controller:UIActivityViewController,context:Context) {}
}

private struct SaveButtonStyle:ViewModifier {
    @Environment(\.accessibilityReduceTransparency) private var reduce
    @ViewBuilder func body(content:Content) -> some View {
        #if compiler(>=6.2)
        if #available(iOS 26.0, *), !reduce {
            content.buttonStyle(.glassProminent)
        } else {
            content.buttonStyle(.borderedProminent)
        }
        #else
        content.buttonStyle(.borderedProminent)
        #endif
    }
}

private struct RepairControls: View {
    @EnvironmentObject var store: Store
    @Environment(\.dismiss) private var dismiss
    @State private var showBrowser = false
    @State private var startExtraction = false
    @State private var showReplyFiles = false
    @State private var busy = false
    @State private var issue: String?
    let clip: Clip
    var body: some View {
        if !clip.failedPictures.isEmpty || clip.original != nil {
            Section {
                if busy { ProgressView("正在保存补采任务") }
                if !clip.failedPictures.isEmpty {
                    Button("重试并更新失效图片（\(clip.failedPictures.count)）") { queue(.images) }
                }
                if clip.original != nil {
                    Button("从原文补采评论与回复") { queue(.comments) }
                    if clip.canContinueComments { Button("继续上次评论分页") { queue(.moreComments) } }
                }
                if clip.sourceID != nil, ["小红书","酷安"].contains(clip.platform), store.options.mode != .none {
                    Button("从同帖 HTML 补采评论") { showReplyFiles = true }
                }
                if RenderedPage.canOpen(clip) {
                    if clip.platform == "小黑盒", clip.bodyResult != .saved {
                        Button("加载小黑盒原帖并提取正文",systemImage:"doc.text.magnifyingglass") {
                            startExtraction = true
                            showBrowser = true
                        }
                    }
                    Button("打开原网页并手动提取") { startExtraction = false; showBrowser = true }
                }
            } header: { Text("补采") } footer: {
                Text("另建收件箱预览，原资料保留。只在你选择后加载原网页。导入评论页须能核对同帖编号或规范链接。前 N 条和授权内继续也读取所选文件附带的笔记评论。")
            }
            .disabled(busy || store.current != nil)
            .alert("无法补采", isPresented: Binding(get: { issue != nil }, set: { if !$0 { issue = nil } })) {
                Button("好", role: .cancel) {}
            } message: { Text(issue ?? "") }
            .fileImporter(isPresented:$showReplyFiles,allowedContentTypes:[.html],allowsMultipleSelection:true) { result in
                guard case .success(let files) = result else {
                    if case .failure(let error) = result { issue = error.localizedDescription }
                    return
                }
                submit {
                    let secured = files.filter { $0.startAccessingSecurityScopedResource() }
                    defer { for file in secured { file.stopAccessingSecurityScopedResource() } }
                    try await store.library.enqueueReplyFiles(files,for:clip,options:store.options)
                }
            }
            .sheet(isPresented:$showBrowser) {
                LivePageSheet(clip:clip, startExtraction:startExtraction) { showBrowser = false; finish() }.modifier(ContextShield())
            }
        }
    }
    private func finish() {
        dismiss()
        store.showInbox()
    }
    private func queue(_ kind: RepairKind) {
        if kind == .moreComments && ![CommentMode.first,.authorized].contains(store.options.mode) {
            issue = "请先在设置中选择前 N 条或授权内继续。"
            return
        }
        if kind == .comments && store.options.mode == .none {
            issue = "请先在设置中选择要采集的评论范围。"
            return
        }
        submit { try await store.library.enqueueRepair(clip,kind:kind) }
    }
    private func submit(_ action: @escaping @MainActor () async throws -> Void) {
        busy = true
        Task {
            defer { busy = false }
            do {
                try await action()
                finish()
            } catch { issue = error.localizedDescription }
        }
    }
}

private struct PostView: UIViewRepresentable {
    let browser: PostBrowser
    func makeUIView(context: Context) -> WKWebView { browser.view }
    func updateUIView(_ uiView: WKWebView, context: Context) {}
    static func dismantleUIView(_ uiView: WKWebView, coordinator: ()) { uiView.stopLoading() }
}

@MainActor private struct LivePageSheet: View {
    let clip: Clip
    let startExtraction: Bool
    let complete: () -> Void
    @EnvironmentObject private var store: Store
    @Environment(\.dismiss) private var dismiss
    @State private var browser: PostBrowser?
    @State private var batch: VisibleReplies?
    @State private var canOpenNext = false
    @State private var captureTask: Task<Void,Never>?
    @State private var loadingStatus: String?
    @State private var issue: String?
    @State private var busy = false
    @State private var didStart = false
    @State private var discarding = false
    @Environment(\.scenePhase) private var scene

    var body: some View {
        NavigationStack {
            VStack(spacing:8) {
                status
                if let browser {
                    PostView(browser:browser).onAppear {
                        // Start sampling after WebKit has a real layout viewport.
                        guard startExtraction, !didStart else { return }
                        didStart = true
                        capture()
                    }
                    if clip.sourceID != nil { pageActions(browser) }
                } else if issue == nil {
                    ProgressView("正在打开原帖")
                } else {
                    Button("重新打开") { captureTask = Task { await open() } }.disabled(busy)
                    Spacer()
                }
            }
            .navigationTitle(clip.platform).navigationBarTitleDisplayMode(.inline)
            .onDisappear { captureTask?.cancel(); browser?.stop() }
            .onChange(of:scene) { _, phase in
                if phase == .background { captureTask?.cancel() }
            }
            .toolbar {
                ToolbarItem(placement:.cancellationAction) {
                    Button("关闭") {
                        if batch != nil { discarding = true } else { dismiss() }
                    }.disabled(busy && loadingStatus == nil)
                }
                ToolbarItem(placement:.confirmationAction) {
                    Button("提取正文") { capture() }.disabled(busy || browser == nil || batch != nil)
                }
            }
            .confirmationDialog("丢弃未提交的评论？",isPresented:$discarding,titleVisibility:.visible) {
                Button("丢弃并关闭",role:.destructive) { dismiss() }
                Button("继续查看",role:.cancel) {}
            }
            .interactiveDismissDisabled(busy || batch != nil)
            .task { await open() }
        }
    }

    @ViewBuilder private var status: some View {
        if let loadingStatus {
            HStack {
                ProgressView(loadingStatus).font(.footnote)
                Button("停止提取") { captureTask?.cancel() }
            }
        } else if let issue {
            Text(issue).foregroundStyle(.orange).padding(.horizontal)
        } else if browser != nil, !busy {
            Text("临时浏览，不读取 Safari 登录态。请展开正文和需要的评论，再点提取。")
                .font(.footnote).foregroundStyle(.secondary).padding(.horizontal)
        }
        if let browser, clip.platform == "小黑盒", !busy {
            Button("重新加载原帖",systemImage:"arrow.clockwise") {
                issue = nil
                browser.reloadOriginal()
            }.font(.footnote)
        }
    }

    private func pageActions(_ browser:PostBrowser) -> some View {
        VStack(spacing:6) {
            if ["小红书","酷安"].contains(clip.platform) && store.options.mode != .none {
                if let batch {
                    let reason = batch.budgetMessage(store.options)
                    Text("已选 \(batch.pages) 页 · 新增 \(batch.additions) 条 · 与原有重复 \(batch.count - batch.additions) 条")
                        .font(.footnote).monospacedDigit()
                    if let reason {
                        Text(reason).font(.caption).foregroundStyle(.secondary)
                    } else if !canOpenNext {
                        Text("未检测到可继续的翻页链接。可在原帖继续滚动或展开回复，再添加本页。")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                } else {
                    Text("展开楼中楼后添加本页。逐页核对，提交后生成新预览。")
                        .font(.caption).foregroundStyle(.secondary)
                }
                if let batch, canOpenNext {
                    Button("打开原帖提供的下一页") {
                        do {
                            try browser.openNextReplies(batch,options:store.options)
                            canOpenNext = false
                            issue = nil
                        } catch { issue = error.localizedDescription }
                    }
                }
                HStack {
                    Button("添加本页评论") { addPage() }
                        .disabled(batch?.budgetMessage(store.options) != nil)
                    if let batch {
                        Button("合并到新预览") { submit(batch) }
                    }
                }
            }
            Button("保存选中文字",systemImage:"text.quote") { capture(selection:true) }.disabled(batch != nil)
            if !clip.failedPictures.isEmpty {
                Button("用本页更新失效图片") { capture(images:true) }.disabled(batch != nil)
            }
        }.buttonStyle(.bordered).disabled(busy).padding(.horizontal)
    }

    private func open() async {
        guard browser == nil, !busy else { return }
        issue = nil
        busy = true
        defer { busy = false }
        do {
            guard let file = Bundle.main.url(forResource:"Preprocess",withExtension:"js") else {
                throw Problem("缺少网页预处理资源，请从 Safari 分享。")
            }
            let active = try await PostBrowser(clip:clip,scriptURL:file)
            guard !Task.isCancelled else { active.stop(); return }
            browser = active
        } catch { issue = (error as? Problem)?.message ?? "无法打开临时网页，请从 Safari 分享。" }
    }

    private func addPage() {
        guard let browser else { return }
        busy = true
        loadingStatus = "正在核对可见评论…"
        captureTask = Task {
            defer { busy = false; loadingStatus = nil }
            do {
                var pending = batch ?? VisibleReplies(clip)
                let page = try await browser.snapshot()
                try Task.checkCancellation()
                try pending.append(page,for:clip,options:store.options)
                canOpenNext = pending.continuation(on:page.url,options:store.options) != nil
                batch = pending
                issue = nil
            } catch is CancellationError { issue = "已停止读取，保留之前选取的评论。" }
              catch { issue = error.localizedDescription }
        }
    }
    private func submit(_ replies:VisibleReplies) {
        busy = true
        Task {
            defer { busy = false }
            do {
                try await store.library.enqueueRepair(clip,kind:.comments,replies:replies)
                complete()
            } catch { issue = error.localizedDescription }
        }
    }
    private func capture(images:Bool = false,selection:Bool = false) {
        guard let browser, !busy else { return }
        busy = true
        issue = nil
        loadingStatus = selection ? "正在读取选区…" : images ? "正在读取图片引用…" : "正在等候原帖正文…"
        captureTask = Task {
            defer { busy = false; loadingStatus = nil }
            do {
                let page:RenderedPage
                if images || selection {
                    page = try await browser.snapshot(selectionOnly:selection)
                } else {
                    page = try await browser.articleSnapshot { loadingStatus = $0 }
                }
                try Task.checkCancellation()
                if selection {
                    try await store.library.enqueueSelection(page,for:clip)
                } else if images {
                    try await store.library.enqueueRepair(clip,kind:.images,page:page)
                } else {
                    try await store.library.enqueuePage(page,for:clip)
                }
                complete()
            } catch is CancellationError {
                issue = "已停止提取。可以展开页面后再试。"
            } catch { issue = error.localizedDescription }
        }
    }
}
