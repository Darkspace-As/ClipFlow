import SwiftUI
import UIKit
import ClipCore
import Intake
import UniformTypeIdentifiers
import AVFoundation

struct CaptureList:View {
    @EnvironmentObject var store:Store
    @State private var text = ""
    @FocusState private var typing:Bool
    @State private var importing = false
    @State private var screenshots = false
    @State private var bookmarks = false
    @State private var restoring = false
    private var importTypes:[UTType] {
        if restoring { return [.zip,.folder] }
        return bookmarks ? [.html,.plainText] : [.data,.folder]
    }
    @State private var camera = false
    @State private var discard:Input?
    @State private var onlyLink = false
    @State private var excerpt = false
    @State private var provided: ProvidedSource?
    @State private var addingEvidence = false
    @State private var copyingEvidence = false
    @State private var address = ""
    @State private var headline = ""
    @State private var via = ""
    @State private var excerptScreenshots = false
    @AppStorage("futureDestination",store:Store.defaults) var folder = "默认收藏"
    var body: some View {
        List {
            if store.localOnly { Text("主应用使用独立资料区。请为各目标配置相同的 App Group 后使用分享。").foregroundStyle(.orange) }
            Section {
                if let provided {
                    Label("本人提供 · " + provided.rawValue,systemImage:"person.crop.circle")
                    TextField("标题（选填）",text:$headline)
                } else if excerpt {
                    TextField("原文网址",text:$address)
                        .keyboardType(.URL).textInputAutocapitalization(.never).autocorrectionDisabled()
                        .accessibilityIdentifier("capture.excerpt.source")
                    TextField("原文标题（选填）",text:$headline)
                    TextField("如来自转载，填写摘录出处网址",text:$via)
                        .keyboardType(.URL).textInputAutocapitalization(.never).autocorrectionDisabled()
                }
                TextField(excerpt || provided != nil ? "粘贴你有权保存的文字" : "粘贴网址、分享文本或灵感",text:$text,axis:.vertical).lineLimit(2...6)
                    .focused($typing).accessibilityIdentifier("capture.input")
                HStack {
                    PasteButton(payloadType:String.self) { text = $0.joined(separator:"\n") }
                    Menu("导入",systemImage:"paperclip") {
                        Button(excerpt ? "返回普通收录" : "原文网址与选文",systemImage:"text.quote") {
                            provided = nil
                            excerpt.toggle()
                        }
                        Menu("本人提供的内容") {
                            ForEach(ProvidedSource.allCases,id:\.rawValue) { source in
                                Button(source.rawValue) { excerpt = false; provided = source }
                            }
                        }
                        Button("照片、视频、Markdown 等文件") { choose() }
                        Button("截图与文字识别") { choose(ocr:true) }
                        Button("HTML 书签或链接列表") { choose(links:true) }
                        Button("恢复单篇、批量 ZIP 或单篇目录") { choose(restore:true) }
                        Button("相机快照") {
                            guard UIImagePickerController.isSourceTypeAvailable(.camera) else { store.alert = "这台设备没有可用相机。"; return }
                            Task {
                                if await AVCaptureDevice.requestAccess(for:.video) { camera = true }
                                else { store.alert = "请在系统设置中允许摘存使用相机。" }
                            }
                        }
                    }.disabled(store.busy)
                    Spacer()
                    Button("收录",systemImage:"arrow.up.circle.fill") {
                        do {
                            try submit()
                            if excerpt || provided != nil { clearExcerpt() }
                            text = ""; typing = false
                        }
                        catch { store.alert = error.localizedDescription }
                    }.buttonStyle(.borderedProminent)
                        .disabled(text.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty)
                        .accessibilityIdentifier("capture.add")
                }
                if excerpt || provided != nil {
                    Toggle("附带的图片是截图",isOn:$excerptScreenshots)
                    Button(provided == nil ? "附上 PDF 或图片并收录" : "选择文本、图片、视频或 PDF 并收录",systemImage:"paperclip") { addingEvidence = true }
                        .disabled(provided == nil && (text.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty || address.isEmpty))
                        .fileImporter(isPresented:$addingEvidence,allowedContentTypes:provided == nil ? [.pdf,.image] : [.pdf,.image,.movie,.plainText,UTType(filenameExtension:"md") ?? .plainText],allowsMultipleSelection:true) { result in
                            do { try submitFiles(result.get()) }
                            catch { if (error as NSError).code != NSUserCancelledError { store.alert = error.localizedDescription } }
                        }
                    if copyingEvidence { ProgressView("正在保存内容和原件…") }
                    Button("返回普通收录") { clearExcerpt() }
                } else if text.hasPrefix("/") {
                    Text("可用命令　/搜索 关键词　/星标　/回顾　/随机　/任务　/设置　/链接 网址").font(.caption).foregroundStyle(.secondary)
                }
                DisclosureGroup("存入 · " + folder) {
                    TextField("默认文件夹",text:$folder)
                    if !excerpt && provided == nil { Toggle("只存网址，不请求网页",isOn:$onlyLink) }
                }
            } footer: { Text(provided != nil ? "仅接收你有权保存的材料。不会访问频道、邀请或文字中的链接。TXT、MD 按纯文本读取，保留原件。" : excerpt ? "只收录选文和来源，不请求页面或文字中的网址。" : "链接先存入本机队列，预览确认后加入收藏。可一次粘贴多个网址。") }
            if store.busy {
                HStack {
                    ProgressView(restoring || store.restoringID != nil ? "正在校验并恢复…" : "正在复制或校验…")
                    Spacer()
                    Button("取消") { store.cancelImport() }
                }
            } else if let summary = store.restoredSummary {
                VStack(alignment:.leading,spacing:10) {
                    Label(summary,systemImage:"checkmark.circle")
                    HStack {
                        Button("查看收藏") { store.restoredSummary = nil; store.go(.favorites) }
                        Spacer()
                        Button("关闭") { store.restoredSummary = nil }
                    }.buttonStyle(.borderless)
                }
            }
            Section {
                if store.queue.isEmpty && !store.busy && !store.loadingLibrary && store.restoredSummary == nil {
                    ContentUnavailableView("没有待确认内容",systemImage:"tray",description:Text("也可以从 Safari 或照片分享给摘存。"))
                }
                ForEach(store.queue) { input in
                    entry(input)
                        .swipeActions {
                            if store.current != input.id && store.restoringID != input.id && store.savingID != input.id {
                                Button("丢弃",role:.destructive) { discard = input }
                            }
                        }
                }
            } header:{
                HStack {
                    Text("待确认 · \(store.queue.count)")
                    Spacer()
                    if store.paused { Button("继续队列") { store.paused = false; store.resume() } }
                    else if store.current != nil { Button("暂停提取") { store.pause() } }
                }
            }
        }
        .refreshable { await store.reloadInbox() }
        .disabled(copyingEvidence)
        .scrollDismissesKeyboard(.interactively)
        .onChange(of:store.pendingDrop,initial:true) { _,raw in
            if let raw {
                text = [text,raw].filter { !$0.isEmpty }.joined(separator:"\n")
                store.pendingDrop = nil
            }
        }
        .confirmationDialog("丢弃任务和暂存附件？",isPresented:Binding(get:{ discard != nil },set:{ if !$0 { discard = nil } }),titleVisibility:.visible) {
            if let input = discard {
                Button("丢弃本次收录",role:.destructive) {
                    store.perform { try await store.library.discard(input.id); try await store.refresh() }
                }
            }
        }
        .fileImporter(isPresented:$importing,allowedContentTypes:importTypes,allowsMultipleSelection:true) { result in
            do { store.receive(try result.get(),screenshots:screenshots,destination:folder,links:bookmarks) }
            catch { if (error as NSError).code != NSUserCancelledError { store.alert = error.localizedDescription } }
        }
        .fullScreenCover(isPresented:$camera) {
            Camera { photo in
                camera = false
                guard let photo else { return }
                do {
                    let file = FileManager.default.temporaryDirectory.appending(path:UUID().uuidString + ".jpg")
                    defer { try? FileManager.default.removeItem(at:file) }
                    guard let data = photo.jpegData(compressionQuality:1) else { throw Problem("无法编码照片，请重拍。") }
                    try data.write(to:file,options:.atomic)
                    let receipt = try store.library.inbox.start()
                    try receipt.copy(file)
                    receipt.input.destination = folder
                    try receipt.commit()
                    store.resume()
                } catch { store.alert = error.localizedDescription }
            }.ignoresSafeArea()
        }
    }
    private func clearExcerpt() {
        address = ""; headline = ""; via = ""; excerptScreenshots = false; excerpt = false; provided = nil
    }
    private func submitFiles(_ files:[URL]) throws {
        guard !files.isEmpty else { throw Problem("未选择附件。") }
        let root = store.library.inbox.root
        let source = address, title = headline, words = text, target = folder
        let reference = via, areScreenshots = excerptScreenshots, owner = provided
        copyingEvidence = true
        Task { @MainActor in
            defer { copyingEvidence = false }
            do {
                _ = try await Task.detached(priority:.userInitiated) {
                    let secured = files.filter { $0.startAccessingSecurityScopedResource() }
                    defer { secured.forEach { $0.stopAccessingSecurityScopedResource() } }
                    if let owner {
                        return try Inbox(root:root).enqueueProvided(owner,title:title,text:words,attachments:files,
                            screenshots:areScreenshots,destination:target)
                    }
                    return try Inbox(root:root).enqueueExcerpt(source:source,title:title,text:words,destination:target,attachments:files,via:reference,screenshots:areScreenshots)
                }.value
                clearExcerpt(); text = ""; typing = false
                store.resume()
            } catch { store.alert = error.localizedDescription }
        }
    }
    private func submit() throws {
        if let provided {
            try store.library.inbox.enqueueProvided(provided,title:headline,text:text,destination:folder)
            store.resume()
            return
        }
        if excerpt {
            try store.library.inbox.enqueueExcerpt(source:address,title:headline,text:text,destination:folder,via:via)
            store.resume()
            return
        }
        let parts = text.split(maxSplits:1,whereSeparator:\.isWhitespace)
        let argument = parts.count == 2 ? String(parts[1]).trimmingCharacters(in:.whitespacesAndNewlines) : ""
        switch parts.first {
        case "/搜索": store.query = argument; store.go(.search)
        case "/星标" where argument.isEmpty: store.go(.starred)
        case "/回顾" where argument.isEmpty: store.go(.review)
        case "/任务" where argument.isEmpty: store.go(.tasks)
        case "/设置" where argument.isEmpty: store.go(.settings)
        case "/随机" where argument.isEmpty:
            guard let item = store.items.filter({ !$0.isArchived }).randomElement() else { throw Problem("暂无可随机阅读的收藏。") }
            store.open(item)
        case "/链接":
            guard !Inbox.links(argument).isEmpty else { throw Problem("请在 /链接 后面输入网址。") }
            try store.add(argument,destination:folder,onlyLink:true)
        default: try store.add(text,destination:folder,onlyLink:onlyLink)
        }
    }
    func choose(ocr:Bool = false,links:Bool = false,restore:Bool = false) {
        restoring = restore
        screenshots = ocr
        bookmarks = links
        importing = true
    }
    @ViewBuilder func entry(_ input:Input) -> some View {
        if input.isSharedArchive {
            PendingArchive(input:input)
        } else if let clip = store.previews[input.id] {
            NavigationLink { Preview(input:input,initial:clip) } label: { ClipRow(clip:clip) }
                .accessibilityIdentifier("capture.preview")
        } else {
            VStack(alignment:.leading,spacing:5) {
                Text(input.link ?? (input.text.isEmpty ? "附件 \(input.files.count) 个" : input.text)).lineLimit(2)
                Text(input.received.formatted()).font(.caption).foregroundStyle(.secondary)
                if store.current == input.id { ProgressView("正在提取…") }
                else if let failure = store.failed[input.id] {
                    Text(failure).foregroundStyle(.orange)
                    Button("重试") { store.retry(input) }.buttonStyle(.bordered).disabled(store.current != nil)
                    if let raw = input.link, let url = URL(string:raw), url.web { Link("打开原文",destination:url) }
                } else { Text(input.link == nil ? "已暂存，待处理" : "已存链接，待解析").foregroundStyle(.secondary) }
            }
        }
    }
}

private struct PendingArchive:View {
    let input:Input
    @EnvironmentObject private var store:Store
    @State private var confirm = false

    var body:some View {
        VStack(alignment:.leading,spacing:8) {
            Label(input.fileNames?["0.zip"] ?? "待恢复的 ZIP",systemImage:"doc.zipper").font(.headline).lineLimit(2)
            Text(input.received.formatted()).font(.caption).foregroundStyle(.secondary)
            if store.restoringID == input.id {
                Button("取消恢复") { store.cancelImport() }.buttonStyle(.borderless)
            } else {
                Button("校验并恢复到本机") { confirm = true }
                    .buttonStyle(.bordered).disabled(store.busy)
                    .accessibilityIdentifier("capture.restoreZIP")
                    .confirmationDialog("恢复这份摘存归档？",isPresented:$confirm,titleVisibility:.visible) {
                        Button("恢复收藏") { store.restorePending(input.id) }
                        Button("只补回缺失附件（单篇 ZIP）") { store.restorePending(input.id,repairOnly:true) }
                        Button("取消",role:.cancel) {}
                    } message: {
                        Text("恢复支持单篇和批量 ZIP。补回仅适用于本机已有的相同版本，不覆盖现有文件和笔记。成功后移除暂存包。")
                    }
            }
        }.padding(.vertical,4)
    }
}

private struct Camera:UIViewControllerRepresentable {
    let completion:(UIImage?)->Void
    func makeCoordinator() -> Delegate { Delegate(completion) }
    func makeUIViewController(context:Context) -> UIImagePickerController {
        let picker = UIImagePickerController()
        picker.sourceType = .camera
        picker.delegate = context.coordinator
        return picker
    }
    func updateUIViewController(_ uiViewController:UIImagePickerController,context:Context) {}
    final class Delegate:NSObject,UIImagePickerControllerDelegate,UINavigationControllerDelegate {
        let completion:(UIImage?)->Void
        init(_ completion:@escaping (UIImage?)->Void) { self.completion = completion }
        func imagePickerControllerDidCancel(_ picker:UIImagePickerController) { completion(nil) }
        func imagePickerController(_ picker:UIImagePickerController,didFinishPickingMediaWithInfo info:[UIImagePickerController.InfoKey:Any]) {
            completion(info[.originalImage] as? UIImage)
        }
    }
}

struct ClipRow:View {
    let clip:Clip
    var body:some View {
        VStack(alignment:.leading,spacing:7) {
            Text(clip.platform + "  ·  " + (clip.displayAuthor ?? clip.category)).font(.caption.weight(.semibold)).foregroundStyle(Color.accentColor)
            Text(clip.displayTitle).font(.headline).lineLimit(2)
            Text(clip.localContentLabel + " · " + clip.summary).font(.caption).foregroundStyle(.secondary)
            if let warning = clip.warnings.first { Text(warning).font(.caption).foregroundStyle(.orange) }
        }.padding(.vertical,6)
    }
}
struct Jobs:View {
    @EnvironmentObject var store:Store
    var body:some View {
        List {
            CloudTasks()
            Section("接收") {
                ForEach(store.queue) { input in
                    if input.isSharedArchive {
                        PendingArchive(input:input)
                    } else if let clip = store.previews[input.id] {
                        NavigationLink { Preview(input:input,initial:clip) } label: {
                            VStack(alignment:.leading,spacing:5) {
                                Text(clip.displayTitle).lineLimit(2)
                                Text(store.savingID == input.id ? "正在保存…" : clip.localContentLabel + " · 查看预览")
                                    .font(.subheadline).foregroundStyle(.secondary)
                                if let warning = clip.warnings.first { Text(warning).font(.caption).foregroundStyle(.orange) }
                            }
                        }
                    } else {
                        VStack(alignment:.leading,spacing:6) {
                            Text(input.link ?? input.text).lineLimit(2)
                            if store.current == input.id { ProgressView("正在提取…") }
                            else if let failure = store.failed[input.id] {
                                Text(failure).font(.caption).foregroundStyle(.orange)
                                Button("重试") { store.retry(input) }.buttonStyle(.bordered).disabled(store.current != nil)
                            } else { Text(store.paused ? "已暂停" : "等待处理").foregroundStyle(.secondary) }
                        }
                    }
                }
                if store.queue.isEmpty { Text("暂无收录任务").foregroundStyle(.secondary) }
                else if store.current != nil && !store.paused { Button("暂停队列") { store.pause() } }
                else if store.paused { Button("继续处理") { store.paused = false; store.resume() }.disabled(store.current != nil) }
            }
            Section("本机快照 · \(store.clips.count)") {
                ForEach(store.clips.filter { !$0.isTrashed && $0.personal.hidden != true }) { clip in
                    Button { store.open(clip) } label: { ClipRow(clip:clip) }
                }
            }
        }
    }
}
