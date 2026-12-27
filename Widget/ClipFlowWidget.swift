import SwiftUI
import WidgetKit
import UIKit
import Intake
import AppIntents

@main
struct ClipFlowWidgets: WidgetBundle {
    var body: some Widget {
        CollectionWidget(kind: .quote)
        CollectionWidget(kind: .frame)
        CollectionWidget(kind: .footprint)
        CollectionWidget(kind: .daily)
        CollectionWidget(kind: .latest)
        CollectionWidget(kind: .covers)
        CollectionWidget(kind: .random)
        if #available(iOS 18.0, *) { QuickCaptureControl() }
    }
}

private struct CollectionWidget: Widget {
    init() { self.init(kind: .quote) }
    init(kind: ClipWidgetKind) { self.kind = kind }
    let kind: ClipWidgetKind

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: kind.identifier, provider: Provider(kind: kind)) { entry in
            CollectionTile(entry: entry)
        }
        .configurationDisplayName(Text(kind.name))
        .description(Text(description))
        .supportedFamilies([.systemSmall, .systemMedium])
    }

    private var description: String {
        switch kind {
        case .quote: return "从你允许展示的个人摘录中选取一句话。"
        case .frame: return "轮换本机保存的照片缩略图。"
        case .footprint: return "组件范围内，过去 28 天的收藏足迹。"
        case .daily: return "每天重读一条收藏。"
        case .latest: return "按最近收藏时间排列。"
        case .covers: return "浏览本机存好的封面和图片。"
        case .random: return "在本次系统更新时随机选一篇。"
        }
    }
}

private struct ProjectionEntry: TimelineEntry {
    let kind: ClipWidgetKind
    let date: Date
    var cards: [WidgetProjection.Card] = []
    var links: [UUID: URL] = [:]
    var days: [Int] = []
    var paper: ClipWidgetOptions.Paper = .neutral
    var hint = "在摘存设置中选择内容"
    var primaryURL: URL? { cards.first.flatMap { links[$0.id] } }
}

private struct Provider: TimelineProvider {
    typealias Entry = ProjectionEntry
    let kind: ClipWidgetKind

    func placeholder(in context: Context) -> Entry {
        Entry(kind: kind, date: Date())
    }

    func getSnapshot(in context: Context, completion: @escaping @Sendable (Entry) -> Void) {
        // The gallery must never show a private card, even during an unlocked preview.
        completion(context.isPreview ? placeholder(in: context) : load().0)
    }

    func getTimeline(in context: Context, completion: @escaping @Sendable (Timeline<Entry>) -> Void) {
        let (entry, next) = load()
        completion(Timeline(entries: [entry], policy: .after(next)))
    }

    private func load() -> (Entry, Date) {
        let now = Date()
        var entry = Entry(kind: kind, date: now)
        let fallback = now.addingTimeInterval(3600)
        do {
            guard let projection = try WidgetProjectionStore(Inbox.shared()).read() else { return (entry, fallback) }
            entry.paper = projection.paper
            entry.cards = projection.display(kind, at: now)
            if kind == .footprint { entry.days = projection.footprint(ending: now) }
            for card in entry.cards { entry.links[card.id] = projection.link(for: card) }
            switch kind {
            case .quote: entry.hint = "请选择有摘录的收藏，并允许展示摘录"
            case .frame, .covers: entry.hint = "请允许展示图片，并更新本机缩略图"
            default: entry.hint = "此范围内暂无收藏"
            }
            return (entry, projection.nextRequest(kind, after: now))
        } catch {
            // Locked files, invalid snapshots and unavailable groups are never shown.
            entry.hint = "解锁后请在摘存中更新内容"
            return (entry, fallback)
        }
    }
}

private struct CollectionTile: View {
    @Environment(\.widgetFamily) private var family
    @Environment(\.colorScheme) private var scheme
    let entry: ProjectionEntry

    private var accent: Color {
        switch entry.paper {
        case .warm: return .orange
        case .green: return .green
        case .blue: return .blue
        case .neutral: return .teal
        }
    }

    var body: some View {
        Group {
            if let card = entry.cards.first {
                detail(card)
            } else {
                VStack(alignment: .leading, spacing: 10) {
                    Label(entry.kind.name, systemImage: "bookmark").font(.headline)
                    Text(entry.hint).font(.caption).foregroundStyle(.secondary)
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        .privacySensitive()
        .widgetURL(entry.primaryURL)
        .containerBackground(for: .widget) {
            Color(uiColor: .systemBackground)
            if entry.paper != .neutral { accent.opacity(scheme == .dark ? 0.15 : 0.09) }
        }
    }

    @ViewBuilder private func detail(_ card: WidgetProjection.Card) -> some View {
        switch entry.kind {
        case .quote:
            VStack(alignment: .leading, spacing: 6) {
                Image(systemName: "quote.opening").foregroundStyle(accent).widgetAccentable()
                Text(card.quote ?? "").font(.system(.body, design: .serif)).lineLimit(4)
                Text(card.title).font(.caption2).foregroundStyle(.secondary).lineLimit(1)
            }
        case .frame:
            picture(card)
        case .footprint:
            footprint
        case .covers:
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 5) {
                    ForEach(entry.cards) { row in
                        linked(row) { picture(row) }
                    }
                }
                Text(card.title).font(.caption).lineLimit(1)
            }
        case .latest:
            VStack(alignment: .leading, spacing: 7) {
                Label(entry.kind.name, systemImage: "clock").font(.caption.bold())
                    .foregroundStyle(accent).widgetAccentable()
                ForEach(entry.cards) { row in
                    linked(row) {
                        Text(row.title).font(.subheadline).lineLimit(1)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
            }
        case .daily, .random:
            VStack(alignment: .leading, spacing: 8) {
                Label(entry.kind.name, systemImage: entry.kind == .daily ? "sun.max" : "shuffle")
                    .font(.caption.bold()).foregroundStyle(accent).widgetAccentable()
                Text(card.title).font(.headline).lineLimit(3)
                Text(card.first, style: .date).font(.caption2).foregroundStyle(.secondary)
            }
        }
    }

    private var footprint: some View {
        let total = entry.days.reduce(0, +)
        return VStack(alignment: .leading, spacing: 8) {
            Text("\(total) 条 · 近 28 天").font(.caption.bold()).lineLimit(1)
            ForEach(0..<4, id: \.self) { row in
                HStack(spacing: 5) {
                    ForEach(0..<7, id: \.self) { column in
                        let index = row * 7 + column
                        let value = entry.days.indices.contains(index) ? entry.days[index] : 0
                        RoundedRectangle(cornerRadius: 3)
                            .fill(value == 0 ? Color.secondary.opacity(0.1) :
                                  accent.opacity(min(1.0, 0.2 + Double(value) * 0.25)))
                    }
                }
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("组件内近 28 天共收藏 \(total) 条")
    }

    @ViewBuilder private func linked<C: View>(_ card: WidgetProjection.Card, @ViewBuilder body: () -> C) -> some View {
        if family == .systemMedium, let url = entry.links[card.id] {
            Link(destination: url) { body() }
        } else {
            body()
        }
    }

    @ViewBuilder private func picture(_ card: WidgetProjection.Card) -> some View {
        if let bytes = card.thumbnail, let image = UIImage(data: bytes) {
            GeometryReader { bounds in
                Image(uiImage: image).resizable().scaledToFill()
                    .frame(width: bounds.size.width, height: bounds.size.height)
                    .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                    .accessibilityLabel(card.title)
            }
        } else {
            Text("请在摘存中更新图片").font(.caption)
        }
    }
}

@available(iOS 18.0, *)
private struct QuickCaptureControl:ControlWidget {
    var body:some ControlWidgetConfiguration {
        StaticControlConfiguration(kind:"ClipFlow.capture") {
            ControlWidgetButton(action:OpenClipFlowArea(.capture)) {
                Label("收录",systemImage:"bookmark.circle")
            }
        }
        .displayName("摘存收录")
        .description("打开摘存的收录页面。")
    }
}
