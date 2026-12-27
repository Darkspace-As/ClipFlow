import SwiftUI
import Combine
import ClipCore

@MainActor struct ReviewPage: View {
    @EnvironmentObject private var store: Store
    @AppStorage("review.includeArchived") private var includeArchived = true
    @State private var suggestion: UUID?
    @State private var now = Date()

    var body: some View {
        let stats = ReviewStats(store.items, now: now, includeArchived: includeArchived)
        List {
            Toggle("包含归档", isOn: $includeArchived)
            if let daily = stats.daily {
                Section("每日回顾") {
                    RevisitCard(clip: daily, expanded: true)
                }
                Section("随机翻阅") {
                    if let clip = stats.items.first(where: { $0.item == suggestion }) {
                        RevisitCard(clip: clip, expanded: false)
                    }
                    Button {
                        let other = stats.items.filter { $0.item != (suggestion ?? daily.item) }
                        suggestion = (other.randomElement() ?? daily).item
                    } label: {
                        Label(suggestion == nil ? "抽一篇" : "换一篇", systemImage: "shuffle")
                    }
                    .disabled(suggestion != nil && stats.items.count == 1)
                }
                Section("往年今日") {
                    if stats.reunions.isEmpty {
                        Text("往年的今天还没有收藏。").foregroundStyle(.secondary)
                    }
                    ForEach(stats.reunions) { clip in
                        RevisitCard(clip: clip, expanded: false)
                    }
                }
            } else {
                ContentUnavailableView("没有可回顾的收藏", systemImage: "calendar",
                    description: Text(includeArchived ? "先收藏一篇喜欢的内容。" : "可尝试包含归档。"))
            }
        }
        .navigationTitle("回顾")
        .onAppear { now = Date() }
        .onReceive(store.$clips.dropFirst()) { _ in now = Date() }
        .onChange(of: includeArchived) { _, _ in suggestion = nil }
        .onReceive(NotificationCenter.default.publisher(for: .NSCalendarDayChanged).receive(on: DispatchQueue.main)) { _ in now = Date() }
    }
}

@MainActor private struct RevisitCard: View {
    @EnvironmentObject private var store: Store
    let clip: Clip
    let expanded: Bool
    var body: some View {
        Button {
            store.open(clip)
        } label: {
            VStack(alignment: .leading, spacing: 8) {
                Text(clip.firstSaved.formatted(date: .abbreviated, time: .omitted) + " · " + clip.platform)
                    .font(.caption).foregroundStyle(.secondary)
                Text(clip.displayTitle).font(expanded ? Font.title2.weight(.semibold) : Font.headline)
                    .foregroundStyle(.primary).lineLimit(3)
                if expanded, !clip.displayBody.isEmpty {
                    Text(String(clip.displayBody.prefix(240)))
                        .lineLimit(5).foregroundStyle(.secondary).font(.callout)
                }
            }
            .padding(.vertical, 6).frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityHint("打开阅读")
    }
}

@MainActor struct StatisticsPage: View {
    @EnvironmentObject private var store: Store
    @AppStorage("review.includeArchived") private var includeArchived = true
    @State private var year: Int?
    @State private var fullYear = false
    @State private var date: Date?
    @State private var now = Date()

    var body: some View {
        let stats = ReviewStats(store.items, now: now, includeArchived: includeArchived)
        let target = year.flatMap { stats.years.contains($0) ? $0 : nil } ?? stats.currentYear
        List {
            if stats.items.isEmpty {
                ContentUnavailableView("暂无足迹", systemImage: "chart.bar",
                    description: Text("收藏后会按首次保存的本地日期统计。"))
            } else {
                Section {
                    AnnualStrip(stats:stats,year:target)
                }.listRowInsets(EdgeInsets())
                Section {
                    HStack {
                        metric("今天", stats.on(stats.today).count)
                        metric("本周", stats.weekCount)
                        metric("今年", stats.yearCount)
                    }
                    LabeledContent("截至今日连续收藏", value: "\(stats.streak) 天")
                    LabeledContent("累计收藏日", value: "\(stats.activeDays) 天")
                }
                Section("收藏足迹") {
                    Picker("年份", selection: Binding(get: { target }, set: { year = $0 })) {
                        ForEach(stats.years, id: \.self) { Text(String($0)).tag($0) }
                    }
                    Picker("热力图", selection: $fullYear) {
                        Text("近 13 周").tag(false)
                        Text(String(target) + " 年").tag(true)
                    }
                    .pickerStyle(.segmented)
                    FootprintChart(weeks: stats.heatmap(year: fullYear ? target : nil), date: $date)
                        .id(fullYear ? target : 0)
                    if let date {
                        LabeledContent(date.formatted(date: .long, time: .omitted),
                                       value: "\(stats.on(date).count) 条")
                        ForEach(stats.on(date)) { clip in RevisitCard(clip: clip, expanded: false) }
                    }
                }
                YearStatistics(report: stats.report(year: target))
            }
            Section { Toggle("包含归档", isOn:$includeArchived) }
        }
        .navigationTitle("统计")
        .onReceive(store.$clips.dropFirst()) { _ in now = Date() }
        .onChange(of: fullYear) { _, _ in date = nil }
        .onChange(of: target) { _, _ in date = nil }
        .onAppear { now = Date() }
        .onReceive(NotificationCenter.default.publisher(for: .NSCalendarDayChanged).receive(on: DispatchQueue.main)) { _ in now = Date() }
    }

    private func metric(_ label: String, _ count: Int) -> some View {
        VStack(spacing: 4) {
            Text(count.formatted()).font(.system(.largeTitle,design:.rounded,weight:.bold)).monospacedDigit()
            Text(label).font(.caption).foregroundStyle(.secondary)
        }.frame(maxWidth: .infinity)
    }
}

private struct FootprintChart: View {
    let weeks: [[ReviewStats.Day?]]
    @Binding var date: Date?
    @ScaledMetric(relativeTo: .caption) private var size: CGFloat = 22
    @Environment(\.flowAccent) private var accent
    private let labels = ["一", "二", "三", "四", "五", "六", "日"]

    var body: some View {
        HStack(alignment: .top, spacing: 6) {
            VStack(spacing: 4) {
                ForEach(labels, id: \.self) { day in
                    Text(day).font(.caption2).foregroundStyle(.secondary).frame(height: size)
                }
            }.accessibilityHidden(true)
            ScrollView(.horizontal) {
                HStack(spacing: 4) {
                    ForEach(weeks.indices, id: \.self) { week in
                        VStack(spacing: 4) {
                            ForEach(0..<7, id: \.self) { day in
                                if let record = weeks[week][day] {
                                    dayCell(record)
                                } else {
                                    Color.clear.frame(width: size, height: size)
                                }
                            }
                        }
                    }
                }
            }
            .defaultScrollAnchor(.trailing)
        }
        .padding(.vertical, 4)
    }

    private func dayCell(_ entry: ReviewStats.Day) -> some View {
        let tone = min(1.0, 0.23 + Double(entry.count) * 0.16)
        let tile = RoundedRectangle(cornerRadius: 5, style: .continuous)
        return Button {
            date = entry.date
        } label: {
            tile.fill(entry.count == 0 ? Color.secondary.opacity(0.1) : accent.opacity(tone))
                .frame(width: size, height: size)
                .overlay {
                    if entry.count > 0 {
                        Text(entry.count < 100 ? "\(entry.count)" : "99+")
                            .font(.caption2.bold()).minimumScaleFactor(0.65).foregroundStyle(.primary)
                            .lineLimit(1)
                    }
                    if date == entry.date { tile.strokeBorder(.primary, lineWidth: 2) }
                }
        }.buttonStyle(.plain)
        .accessibilityLabel(entry.date.formatted(date: .complete, time: .omitted) + "，\(entry.count) 条")
        .accessibilityAddTraits(date == entry.date ? .isSelected : [])
    }
}

private struct YearStatistics: View {
    let report: ReviewStats.Report
    var body: some View {
        Section {
            LabeledContent("收藏数量", value: "\(report.total) 条")
            LabeledContent("实际收藏日", value: "\(report.days) 天")
            LabeledContent("正文字符", value: report.characters.formatted())
            LabeledContent("本机正文图与截图", value: "\(report.images) 张")
            LabeledContent("本机视频", value: "\(report.videos) 个")
            ShareLink(item: text) { Label("分享年度报告", systemImage: "square.and.arrow.up") }
        } header: {
            Text(String(report.year) + " 年度报告")
        } footer: {
            Text("按当前正文统计非空白字符，可能包含 Markdown 标记。分享文字只含统计数字、平台与作者排名。")
        }
        Section("平台分布") {
            ForEach(report.platforms) { item in
                VStack(alignment: .leading, spacing: 5) {
                    HStack(spacing:9) {
                        PlatformMark(name:item.name,side:23)
                        Text(item.name)
                        Spacer()
                        Text("\(item.number)").foregroundStyle(.secondary)
                        Text((Double(item.number)/Double(max(1,report.total))).formatted(.percent.precision(.fractionLength(0)))).fontWeight(.semibold)
                    }
                    ProgressView(value: Double(item.number), total: Double(max(1, report.total)))
                }
            }
        }
        Section("作者前十名") {
            if report.authors.isEmpty { Text("尚无明确作者").foregroundStyle(.secondary) }
            ForEach(report.authors) { item in LabeledContent(item.name, value: "\(item.number)") }
        }
    }
    private var text: String {
        func ranking(_ list: [ReviewStats.Count]) -> String {
            list.map { "\($0.name) \($0.number)" }.joined(separator: " · ")
        }
        var rows = ["摘存 · \(report.year) 年度报告",
                    "收藏 \(report.total) 条，跨越 \(report.days) 个收藏日",
                    "正文 \(report.characters) 个非空白字符",
                    "保存 \(report.images) 张图片和 \(report.videos) 个视频",
                    "平台分布  " + ranking(report.platforms)]
        if !report.authors.isEmpty { rows.append("作者前十名  " + ranking(report.authors)) }
        return rows.joined(separator: "\n")
    }
}

private struct AnnualStrip:View {
    let stats:ReviewStats
    let year:Int
    var body:some View {
        let weeks = stats.heatmap(year:year)
        let report = stats.report(year:year)
        VStack(alignment:.leading,spacing:14) {
            HStack(alignment:.firstTextBaseline) {
                Text(String(year) + " 年收藏报告").font(.title3.bold())
                Spacer()
                Text("\(report.total) 篇").font(.subheadline.weight(.semibold)).foregroundStyle(.secondary)
            }
            Canvas { context,size in
                let dx = size.width / CGFloat(max(1,weeks.count))
                let dy = size.height / 7
                for (x,week) in weeks.enumerated() {
                    for (y,record) in week.enumerated() {
                        guard let record else { continue }
                        let rect = CGRect(x:CGFloat(x)*dx,y:CGFloat(y)*dy,width:dx*0.76,height:dy*0.76)
                        let alpha = record.count == 0 ? 0.12 : min(1,0.4 + 0.15*Double(record.count))
                        context.fill(Path(roundedRect:rect,cornerRadius:1.2),with:.color(Color.mint.opacity(alpha)))
                    }
                }
            }.frame(height:42).padding(14).background(Color(white:0.065),in:RoundedRectangle(cornerRadius:13))
                .accessibilityLabel("共收藏 \(report.days) 天")
            Text("\(report.images) 张图片  ·  \(report.videos) 个视频  ·  \(report.days) 个收藏日").font(.subheadline).foregroundStyle(.secondary)
        }.padding(17)
    }
}
