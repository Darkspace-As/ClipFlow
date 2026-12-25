import SwiftUI
import Combine
import Vision
import CoreSpotlight
import UniformTypeIdentifiers
import NaturalLanguage
import ClipCore
import Intake

enum LocalRecognition {
    static func text(_ file:URL) throws -> String {
        guard !ProcessInfo.processInfo.isLowPowerModeEnabled else { throw Problem("低电量模式暂停了识别，原图已保留。可稍后重试或重建图片索引。") }
        guard file.isFileURL, FileManager.default.fileExists(atPath:file.path) else { throw Problem("缺少本机图片。") }
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .accurate
        request.recognitionLanguages = ["zh-Hans","zh-Hant","en-US"]
        request.usesLanguageCorrection = true
        try VNImageRequestHandler(url:file,options:[:]).perform([request])
        return (request.results ?? []).compactMap { $0.topCandidates(1).first?.string }.joined(separator:"\n")
    }
}

@MainActor final class SearchIndex:ObservableObject {
    @Published private(set) var text:[UUID:String] = [:]
    @Published private(set) var status = "未开始"
    @Published private(set) var systemStatus = "未启用"
    @Published private(set) var scanning = false
    private var worker:Task<Void,Never>?
    private var spotlight:Task<Void,Never>?
    private let cache = URL.cachesDirectory.appending(path:"ClipFlow-LocalOCR.json")
    private var generation = UUID()
    private let defaults = UserDefaults.standard
    private let domain = "ClipFlow.library"
    private var needsCache = true

    // Opening the app must not synchronously decode an entire OCR library.
    // Only publish after the real catalogue is available. A clear or a
    // rebuild invalidates an in-flight disk read.
    func loadCacheIfNeeded(for store:Store) {
        guard needsCache, defaults.bool(forKey:"localOCR") else { return }
        needsCache = false
        let file = cache, token = generation
        status = "正在读取本机图片索引"
        Task { [weak self,weak store] in
            let loaded = await Task.detached(priority:.utility) { () -> [UUID:String]? in
                guard FileManager.default.fileExists(atPath:file.path) else { return [:] }
                guard let data = try? Data(contentsOf:file,options:.mappedIfSafe) else { return nil }
                return try? JSONDecoder().decode([UUID:String].self,from:data)
            }.value
            guard let self, let store, generation == token, defaults.bool(forKey:"localOCR") else { return }
            guard let loaded else {
                status = "图片索引读取失败，可在设置中重建。"
                return
            }
            let allowed = Set(store.items.map(\.item))
            text = loaded.filter { allowed.contains($0.key) }
            status = "已载入 \(text.count) 条图片文字"
            store.objectWillChange.send()
        }
    }
    func matches(_ query:String) -> Set<UUID> {
        guard defaults.bool(forKey:"localOCR"), !query.isEmpty else { return [] }
        return Set(text.compactMap { $0.value.localizedCaseInsensitiveContains(query) ? $0.key : nil })
    }
    func clear() {
        needsCache = false
        worker?.cancel()
        generation = UUID()
        scanning = false
        text = [:]
        status = "已清除本机图片索引"
        if FileManager.default.fileExists(atPath:cache.path) {
            do { try FileManager.default.removeItem(at:cache) } catch { status = error.localizedDescription }
        }
    }
    func stop() { worker?.cancel() }
    func rebuild(_ store:Store) {
        guard !scanning, defaults.bool(forKey:"localOCR") else { return }
        needsCache = false
        let token = UUID()
        generation = token
        let images = store.items.flatMap { row in
            row.localImages.compactMap { a in a.path.map { (row.item,store.library.saved(row.id).appending(path:$0)) } }
        }
        scanning = true
        status = "正在准备 \(images.count) 张本机图片"
        worker = Task {
            var index:[UUID:String] = [:]
            var misses = 0
            defer { if generation == token { scanning = false } }
            do {
                for (offset,item) in images.enumerated() {
                    try Task.checkCancellation()
                    let (id,file) = item
                    do {
                        let result = try await Task.detached(priority:.utility) {
                            try LocalRecognition.text(file)
                        }.value
                        try Task.checkCancellation()
                        index[id,default:""] += "\n" + result
                    } catch let error as Problem where ProcessInfo.processInfo.isLowPowerModeEnabled { throw error }
                    catch is CancellationError { throw CancellationError() }
                    catch { misses += 1 }
                    if generation == token { status = "本机图片 \(offset+1)/\(images.count)" }
                }
                try Task.checkCancellation()
                guard generation == token else { return }
                let allowed = Set(store.items.map(\.item))
                index = index.filter { allowed.contains($0.key) }
                try JSONEncoder().encode(index).write(to:cache,options:[.atomic,.completeFileProtection])
                text = index
                status = "已识别 \(images.count-misses) 张 · 失败 \(misses) 张"
                store.objectWillChange.send()
            } catch {
                if generation == token { status = Task.isCancelled ? "已取消，保留上次索引" : error.localizedDescription }
            }
        }
    }
    func sync(_ clips:[Clip]) {
        let allowed = Set(Clip.catalog(clips,archived:true).map(\.item))
        if !allowed.isSuperset(of:text.keys) {
            text = text.filter { allowed.contains($0.key) }
            try? JSONEncoder().encode(text).write(to:cache,options:[.atomic,.completeFileProtection])
        }
        let enabled = defaults.bool(forKey:"systemIndex") && !defaults.bool(forKey:"lockEnabled")
        let archived = defaults.bool(forKey:"systemArchive")
        guard enabled || defaults.bool(forKey:"hasSpotlightData") || spotlight != nil else { return }
        let previous = spotlight
        previous?.cancel()
        spotlight = Task {
            await previous?.value
            guard !Task.isCancelled else { return }
            let service = CSSearchableIndex.default()
            do {
                systemStatus = "正在更新系统索引"
                try await service.deleteSearchableItems(withDomainIdentifiers:[domain])
                guard !Task.isCancelled else { return }
                defaults.set(false,forKey:"hasSpotlightData")
                guard enabled else { systemStatus = "已移除系统索引"; spotlight = nil; return }
                let rows = Clip.catalog(clips,archived:archived)
                let records = rows.map { row in
                    let fields = CSSearchableItemAttributeSet(contentType:.text)
                    fields.title = row.displayTitle
                    fields.keywords = row.tagNames
                    fields.contentDescription = row.cardText(180)
                    fields.textContent = row.displayBody
                    return CSSearchableItem(uniqueIdentifier:row.item.uuidString,domainIdentifier:domain,attributeSet:fields)
                }
                defaults.set(true,forKey:"hasSpotlightData")
                if !records.isEmpty { try await service.indexSearchableItems(records) }
                if !Task.isCancelled { systemStatus = "已提交 \(records.count) 条给系统"; spotlight = nil }
            } catch {
                if !Task.isCancelled { systemStatus = "索引未完成，请重试 · " + error.localizedDescription; spotlight = nil }
            }
        }
    }
    nonisolated static func similar(_ query:String,clips:[Clip]) async throws -> Set<UUID> {
        let task = Task.detached(priority:.utility) { () throws -> Set<UUID> in
            let language = NLLanguageRecognizer.dominantLanguage(for:query) ?? .simplifiedChinese
            guard let embedding = NLEmbedding.sentenceEmbedding(for:language) else {
                throw Problem("本机缺少此语言的语义模型，仍可使用关键词。")
            }
            var ids = Set<UUID>()
            for row in clips {
                try Task.checkCancellation()
                let input = row.displayTitle + " " + row.cardText(240)
                if embedding.distance(between:query,and:input) < 0.48 { ids.insert(row.item) }
            }
            return ids
        }
        return try await withTaskCancellationHandler { try await task.value } onCancel: { task.cancel() }
    }
}
struct SearchPreferences:View {
    @EnvironmentObject var store:Store
    @ObservedObject var index:SearchIndex
    @AppStorage("archiveSearch") var archived = false
    @AppStorage("semanticSearch") var semantic = false
    @AppStorage("localOCR") var ocr = false
    @AppStorage("systemIndex") var system = false
    @AppStorage("systemArchive") var systemArchived = false
    @AppStorage("lockEnabled") var locked = false
    var body:some View {
        Form {
            Section("应用内") {
                Toggle("搜索已归档收藏",isOn:$archived)
                Toggle("使用本机句向量补充匹配",isOn:$semantic)
                Toggle("建立本机图片文字索引",isOn:$ocr).onChange(of:ocr) { _,enabled in
                    if enabled { index.rebuild(store) } else { index.clear() }
                }
                if ocr {
                    Text(index.status).foregroundStyle(.secondary)
                    if index.scanning { Button("取消重建") { index.stop() } }
                    else { Button("重建图片索引") { index.rebuild(store) } }
                }
                Text("只识别本机已有的图片，低电量时暂停。新导入的图片可在预览中校订，批量索引需手动重建。")
                    .font(.footnote)
            }
            Section("Spotlight") {
                Toggle("允许系统搜索标题、正文与标签",isOn:$system).disabled(locked)
                    .onChange(of:system) { _,_ in index.sync(store.clips) }
                Toggle("系统搜索包含归档",isOn:$systemArchived).disabled(!system || locked)
                    .onChange(of:systemArchived) { _,_ in index.sync(store.clips) }
                Text(locked ? "应用锁开启期间暂停系统索引。" : index.systemStatus)
                Button("重新同步索引") { index.sync(store.clips) }
            }
        }.navigationTitle("搜索与索引")
    }
}
