import SwiftUI
import ClipCore
import Intake

@MainActor struct RulePage: View {
    @EnvironmentObject private var store: Store
    @State private var book: RuleBook?
    @State private var draft: CaptureRule?
    @State private var removal: CaptureRule?
    @State private var last: RuleRun?
    @State private var error: String?
    @State private var notice: String?
    @State private var busy = false
    @State private var confirmUndo = false
    @State private var recovery: Task<Void, Never>?

    var body: some View {
        List {
            if let error {
                Section {
                    Label(error, systemImage: "exclamationmark.triangle")
                    Button("重新载入") { Task { await load() } }.disabled(busy)
                }
            }
            if let notice { Text(notice).foregroundStyle(.secondary) }
            if let last { runSection(last) }
            if let book {
                Group {
                    Section {
                        if book.rules.isEmpty {
                            ContentUnavailableView("还没有规则", systemImage: "bolt",
                                description: Text("从配方开始，或者新建自己的收录条件。"))
                        }
                        ForEach(book.rules.indices, id: \.self) { index in
                            ruleRow(book, index: index)
                        }
                        Button { draft = CaptureRule() } label: {
                            Label("新建规则", systemImage: "plus.circle")
                        }
                    } header: {
                        Text("新收藏自动整理")
                    } footer: {
                        Text("从上往下执行。每条规则都判断原始内容，标签叠加，文件夹、星标和归档分别采用首个匹配值。手选文件夹优先。重解析不覆盖个人整理。")
                    }

                    Section("从配方开始") {
                        ForEach(CaptureRule.recipes, id: \.name) { recipe in
                            Button(recipe.name) { draft = recipe }
                        }
                        if let sample = book.suggestion(in: store.items) {
                            Button { draft = sample } label: {
                                Label("习惯建议 · " + sample.name, systemImage: "lightbulb")
                            }
                            Text("基于同平台至少三条、且超过或等于三分之二的相同文件夹选择。保存后才会应用。")
                                .font(.caption).foregroundStyle(.secondary)
                        }
                    }
                    Section {
                        NavigationLink("预览并整理既有收藏") {
                            HistoryRules(book: book) { last = $0 }
                        }
                        .disabled(!book.rules.contains(where: \.enabled) || store.items.isEmpty)
                    } footer: {
                        Text("历史运行仅修改整理字段，不会删除正文或媒体。保留最近一次批次的恢复记录。")
                    }
                }.disabled(busy)
            } else if error == nil {
                ProgressView("读取本机规则")
            }
        }
        .navigationTitle("自动化")
        .task { await load() }
        .onDisappear { recovery?.cancel() }
        .overlay { if busy && recovery == nil { ProgressView().padding().flowGlass() } }
        .sheet(item: $draft) { rule in
            RuleEditor(rule: rule, samples: store.items, save: saveDraft).modifier(ContextShield())
        }
        .alert("删除这条规则？", isPresented: Binding(
            get: { removal != nil }, set: { if !$0 { removal = nil } }), presenting: removal
        ) { selected in
            Button("删除规则", role: .destructive) {
                guard var next = book else { return }
                next.rules.removeAll { $0.id == selected.id }
                write(next)
            }
            Button("取消", role: .cancel) {}
        } message: { _ in Text("已整理的收藏保持不变。") }
        .confirmationDialog("恢复此批整理前的文件夹、标签、星标和归档？后续修改过的项目会跳过。",
                            isPresented: $confirmUndo, titleVisibility: .visible) {
            Button("恢复上次整理") { recover(undo: true) }
            Button("取消", role: .cancel) {}
        }
    }

    private func ruleRow(_ book: RuleBook, index: Int) -> some View {
        let rule = book.rules[index]
        return HStack(spacing: 12) {
            Button { draft = rule } label: {
                VStack(alignment: .leading, spacing: 4) {
                    Text("\(index + 1)  " + rule.name).font(.headline)
                    Text(rule.hints.joined(separator: " · ")).font(.caption).foregroundStyle(.secondary)
                }.frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle())
            }.buttonStyle(.plain)
            Toggle("启用" + rule.name, isOn: Binding(get: { rule.enabled }, set: { value in
                var next = book
                next.rules[index].enabled = value
                write(next)
            })).labelsHidden().fixedSize()
            Menu {
                Button("编辑条件与动作") { draft = rule }
                Button("提高优先级") {
                    var next = book
                    next.rules.swapAt(index, index - 1)
                    write(next)
                }.disabled(index == 0)
                Button("降低优先级") {
                    var next = book
                    next.rules.swapAt(index, index + 1)
                    write(next)
                }.disabled(index + 1 == book.rules.count)
                Button("删除规则", role: .destructive) { removal = rule }
            } label: {
                Image(systemName: "ellipsis.circle").frame(minWidth: 32, minHeight: 44)
            }.accessibilityLabel("规则操作")
        }
    }

    private func runSection(_ run: RuleRun) -> some View {
        Section("最近一次历史整理") {
            LabeledContent(run.phase.rawValue, value: run.date.formatted(date: .abbreviated, time: .shortened))
            Text("范围 \(run.scope) 条 · 命中 \(run.matched) 条")
            if recovery != nil {
                ProgressView("正在处理")
                Button("暂停处理") { recovery?.cancel() }
            } else {
                if run.phase == .applying || run.phase == .undoing {
                    Button("继续上次未完成的操作") { recover(undo: false) }.disabled(busy)
                } else {
                    Text("处理 \(run.changed) 条 · 跳过 \(run.skipped) 条").foregroundStyle(.secondary)
                }
                if run.phase == .applying || run.phase == .applied {
                    Button("恢复本次整理") { confirmUndo = true }.disabled(busy)
                }
            }
        }
    }

    private func load() async {
        do {
            book = try await store.library.ruleBook()
            last = try await store.library.lastRuleRun()
            error = nil
        } catch {
            self.error = "未能读取规则或恢复记录，请检查本机文件。"
        }
    }

    private func persist(_ next: RuleBook) async throws {
        guard !busy else { throw Problem("正在保存，请稍后再试。") }
        busy = true
        defer { busy = false }
        book = try await store.library.saveRuleBook(next)
        error = nil
        notice = "规则已保存"
    }
    private func saveDraft(_ updated: CaptureRule) async throws {
        guard var next = book else { throw Problem("请重新加载规则。") }
        if let index = next.rules.firstIndex(where: { $0.id == updated.id }) {
            next.rules[index] = updated
        } else {
            next.rules.append(updated)
        }
        try await persist(next)
    }
    private func write(_ next: RuleBook) {
        Task {
            do { try await persist(next) } catch { self.error = error.localizedDescription }
        }
    }
    private func recover(undo: Bool) {
        guard let last, !busy else { return }
        busy = true
        recovery = Task {
            defer { busy = false; recovery = nil }
            do {
                self.last = try await store.library.resumeRuleRun(last.id, undo: undo)
                try await store.refresh()
                error = nil
                notice = "历史整理记录已更新"
            } catch {
                await load()
                try? await store.refresh()
                self.error = error is CancellationError ? "操作已暂停，可以继续。" : error.localizedDescription
            }
        }
    }
}

@MainActor private struct RuleEditor: View {
    @Environment(\.dismiss) private var dismiss
    @State private var rule: CaptureRule
    let samples: [Clip]
    let save: @MainActor (CaptureRule) async throws -> Void
    @State private var busy = false
    @State private var error: String?
    @State private var trial: RulePlan?
    @State private var sampleText = ""

    init(rule: CaptureRule, samples: [Clip], save: @escaping @MainActor (CaptureRule) async throws -> Void) {
        _rule = State(initialValue: rule)
        self.samples = samples
        self.save = save
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("规则名称", text: $rule.name)
                    Toggle("启用", isOn: $rule.enabled)
                }
                Section("如果") {
                    Picker("符合", selection: $rule.matchAny) {
                        Text("全部条件").tag(false)
                        Text("任一条件").tag(true)
                    }.pickerStyle(.segmented)
                    ForEach($rule.conditions) { value in conditionRow(value) }
                    Button("添加条件") { rule.conditions.append(.init(.keyword)) }
                }
                Section {
                    TextField("添加标签，用空格分隔", text: $rule.addTags)
                    TextField("移动到文件夹", text: $rule.folder)
                    action("星标", $rule.star)
                    action("归档", $rule.archive)
                    Toggle("只收链接", isOn: $rule.linkOnly)
                } header: {
                    Text("就执行")
                } footer: {
                    Text("只收链接在请求网页前判断，仅处理纯链接，且条件只支持链接、原始域名和平台。不清除已有正文。")
                }
                Section {
                    TextField("试一试，输入文字或网址",text:$sampleText,axis:.vertical).lineLimit(1...4)
                        .onChange(of:sampleText) { _,_ in trial = nil }
                    Button(sampleText.isEmpty ? "用已有收藏试运行" : "仅模拟这段输入") {
                        do {
                            var draft = rule
                            draft.enabled = true
                            var inputs = samples
                            if !sampleText.isEmpty {
                                var sample = Clip()
                                sample.title = sampleText
                                sample.markdown = sampleText
                                if let address = Inbox.links(sampleText).first, let url = URL(string:address), url.web {
                                    sample.original = address
                                    sample.platform = url.host ?? "网页"
                                }
                                inputs = [sample]
                            }
                            trial = try RuleBook(rules: [draft]).preview(inputs)
                            error = nil
                        } catch {
                            trial = nil
                            self.error = error.localizedDescription
                        }
                    }
                    if let trial { RuleSummary(plan: trial) }
                } footer: {
                    Text("仅模拟，不写入收藏。测试网址使用域名作为平台，不请求网页。")
                }
                if let error { Text(error).foregroundStyle(.red) }
            }
            .navigationTitle("编辑规则").navigationBarTitleDisplayMode(.inline)
            .disabled(busy)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { dismiss() }.disabled(busy)
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("保存") { commit() }.disabled(busy)
                }
            }
            .interactiveDismissDisabled(busy)
            .onChange(of: rule) { _, _ in trial = nil; error = nil }
        }
    }

    private func conditionRow(_ condition: Binding<CaptureRule.Condition>) -> some View {
        let current = condition.wrappedValue
        return VStack(alignment: .leading, spacing: 8) {
            Picker("判断项", selection: condition.field) {
                ForEach(CaptureRule.Field.allCases, id: \.self) { field in
                    Text(field.rawValue).tag(field)
                }
            }
            if current.field.requiresValue {
                TextField(current.field == .host ? "example.org" : "匹配值", text: condition.value)
                    .textInputAutocapitalization(.never)
            }
            if rule.conditions.count > 1 {
                Button("移除条件", role: .destructive) {
                    rule.conditions.removeAll { $0.id == current.id }
                }.buttonStyle(.borderless)
            }
        }
    }

    private func action(_ name: String, _ state: Binding<Bool?>) -> some View {
        Picker(name, selection: state) {
            Text("保持").tag(nil as Bool?)
            Text("打开").tag(Optional(true))
            Text("关闭").tag(Optional(false))
        }
    }

    private func commit() {
        busy = true
        Task {
            defer { busy = false }
            do {
                try rule.validate()
                try await save(rule)
                dismiss()
            } catch { self.error = error.localizedDescription }
        }
    }
}

private struct RuleSummary: View {
    let plan: RulePlan
    var body: some View {
        LabeledContent("选定范围", value: "\(plan.scope) 条")
        LabeledContent("条件命中", value: "\(plan.matched) 条")
        if plan.linkMatches != 0 {
            LabeledContent("匹配只收链接条件", value: "\(plan.linkMatches) 条")
        }
        if plan.conflicts != 0 {
            LabeledContent("按优先级处理冲突", value: "\(plan.conflicts) 条")
        }
        LabeledContent("将修改", value: "\(plan.changes.count) 条")
        if !plan.changes.isEmpty {
            DisclosureGroup("逐条核对") {
                ForEach(plan.changes) { change in
                    VStack(alignment: .leading, spacing: 6) {
                        Text(change.title).font(.headline)
                        Text(change.names.joined(separator: " · ")).font(.caption).foregroundStyle(.secondary)
                        Text(change.details.joined(separator: "\n")).font(.subheadline)
                        if !change.conflicts.isEmpty {
                            Text(change.conflicts.joined(separator: "\n")).font(.footnote).foregroundStyle(.orange)
                        }
                    }
                }
            }
        }
    }
}

@MainActor private struct HistoryRules: View {
    @EnvironmentObject private var store: Store
    let book: RuleBook
    let completed: @MainActor (RuleRun) -> Void

    enum Scope: String, CaseIterable {
        case active = "未归档", starred = "星标", noTag = "未打标签", archived = "已归档", all = "全部"
        func includes(_ c: Clip) -> Bool {
            switch self {
            case .active: return !c.isArchived
            case .starred: return c.isStarred
            case .noTag: return c.tagNames.isEmpty
            case .archived: return c.isArchived
            case .all: return true
            }
        }
    }

    @State private var scope: Scope = .active
    @State private var folder = ""
    @State private var plan: RulePlan?
    @State private var confirm = false
    @State private var message: String?
    @State private var task: Task<Void, Never>?

    var body: some View {
        Form {
            Section {
                Picker("范围", selection: $scope) {
                    ForEach(Scope.allCases, id: \.self) { Text($0.rawValue).tag($0) }
                }
                Picker("文件夹", selection: $folder) {
                    Text("全部文件夹").tag("")
                    ForEach(Set(store.items.map(\.personal.collection)).sorted().filter { !$0.isEmpty }, id: \.self) {
                        Text($0).tag($0)
                    }
                }
                Button("预览已启用的规则") {
                    do {
                        let samples = store.items.filter { scope.includes($0) && (folder.isEmpty || $0.personal.collection == folder) }
                        plan = try book.preview(samples)
                        message = nil
                    } catch { message = error.localizedDescription }
                }
            } footer: {
                Text("范围不含回收站。既有内容只执行整理动作，忽略只收链接。")
            }
            .disabled(task != nil)
            if let plan {
                Section {
                    RuleSummary(plan: plan)
                    if task == nil {
                        Button("应用到 \(plan.changes.count) 条收藏") { confirm = true }
                            .disabled(plan.changes.isEmpty)
                    } else {
                        ProgressView("正在整理")
                        Button("暂停整理") { task?.cancel() }
                    }
                }
            }
            if let message { Text(message) }
        }
        .navigationTitle("整理既有收藏")
        .onChange(of: scope) { _, _ in clear() }
        .onChange(of: folder) { _, _ in clear() }
        .onDisappear { task?.cancel() }
        .confirmationDialog("确认整理 \(plan?.changes.count ?? 0) 条？将替换上次的恢复记录。",
                            isPresented: $confirm, titleVisibility: .visible) {
            Button("应用整理") { apply() }
            Button("取消", role: .cancel) {}
        }
    }

    private func clear() { plan = nil; message = nil }

    private func apply() {
        guard let plan, task == nil else { return }
        task = Task {
            defer { task = nil }
            do {
                let run = try await store.library.applyRulePlan(plan)
                completed(run)
                self.plan = nil
                try await store.refresh()
                message = "处理 \(run.changed) 条，跳过 \(run.skipped) 条。可返回上一页恢复。"
            } catch {
                if let run = try? await store.library.lastRuleRun() { completed(run) }
                try? await store.refresh()
                self.plan = nil
                message = error is CancellationError ? "操作已暂停，返回上一页可继续。" : error.localizedDescription
            }
        }
    }
}
