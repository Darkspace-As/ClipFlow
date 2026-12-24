import Foundation

/// A day means a civil day in the user's time zone, independent of DST and ISO week year.
public struct ReviewStats {
    public struct Day: Identifiable {
        public let date: Date
        public let count: Int
        public var id: Date { date }
    }

    public struct Count: Identifiable {
        public let name: String
        public let number: Int
        public var id: String { name }
    }

    public struct Report {
        public let year: Int
        public let total, days, characters, images, videos: Int
        public let platforms, authors: [Count]
    }

    public let calendar: Calendar
    public let items: [Clip]
    public let today: Date
    private let days: [Date: [Clip]]

    public init(_ clips: [Clip], now: Date = Date(), includeArchived: Bool = true,
                timeZone: TimeZone = .current) {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = timeZone
        cal.firstWeekday = 2
        let eligible = clips.filter {
            !$0.isTrashed && $0.personal.hidden != true && (includeArchived || !$0.isArchived) && $0.firstSaved <= now
        }
        let unique = Dictionary(grouping: eligible, by: \.item).values.compactMap { Clip.preferred($0) }
        let ordered = unique.sorted {
            if $0.firstSaved != $1.firstSaved { return $0.firstSaved > $1.firstSaved }
            return $0.item.uuidString < $1.item.uuidString
        }
        calendar = cal
        today = cal.startOfDay(for: now)
        items = ordered
        days = Dictionary(grouping: ordered) { cal.startOfDay(for: $0.firstSaved) }
    }

    public var activeDays: Int { days.count }
    public var currentYear: Int { calendar.component(.year, from: today) }
    public var yearCount: Int {
        days.reduce(0) { $0 + (calendar.component(.year, from: $1.key) == currentYear ? $1.value.count : 0) }
    }
    public var years: [Int] {
        Set([currentYear] + days.keys.map { calendar.component(.year, from: $0) }).sorted(by: >)
    }
    public func on(_ date: Date) -> [Clip] {
        days[calendar.startOfDay(for: date)] ?? []
    }

    private func day(_ offset: Int, from date: Date) -> Date {
        calendar.date(byAdding: .day, value: offset, to: date).map { calendar.startOfDay(for: $0) } ?? date
    }

    private func weekdayOffset(_ date: Date) -> Int {
        (calendar.component(.weekday, from: date) + 5) % 7
    }

    public var weekCount: Int {
        (0...weekdayOffset(today)).reduce(0) { $0 + on(day(-$1, from: today)).count }
    }

    public var streak: Int {
        var length = 0
        while length < days.count && !on(day(-length, from: today)).isEmpty { length += 1 }
        return length
    }

    /// Monday-first grid. Padding cells deliberately have no date and cannot be tapped.
    public func heatmap(year: Int? = nil) -> [[Day?]] {
        let start, end: Date
        if let year {
            guard years.contains(year),
                  let jan = calendar.date(from: DateComponents(year: year, month: 1, day: 1)),
                  let dec = calendar.date(from: DateComponents(year: year, month: 12, day: 31))
            else { return [] }
            start = jan
            end = dec
        } else {
            start = day(-84 - weekdayOffset(today), from: today)
            end = today
        }
        let first = day(-weekdayOffset(start), from: start)
        let count = calendar.dateComponents([.day], from: first, to: end).day ?? 0
        return (0...(max(count, 0) / 7)).map { week in
            (0..<7).map { weekday in
                let date = day(7 * week + weekday, from: first)
                guard date >= start && date <= end && date <= today else { return nil }
                return Day(date: date, count: on(date).count)
            }
        }
    }

    /// Stable for the local day with no write, scheduler or user-tracking identifier.
    public var daily: Clip? {
        guard !items.isEmpty else { return nil }
        let epoch = calendar.date(from: DateComponents(year: 2000, month: 1, day: 1)) ?? today
        let epochDays = calendar.dateComponents([.day], from: epoch, to: today).day ?? 0
        let index = ((epochDays % items.count) + items.count) % items.count
        return items[index]
    }

    public var reunions: [Clip] {
        let anniversary = calendar.dateComponents([.month, .day], from: today)
        return items.filter {
            let day = $0.firstSaved
            return calendar.component(.year, from: day) < currentYear &&
                calendar.dateComponents([.month, .day], from: day) == anniversary
        }
    }

    public func report(year: Int) -> Report {
        let selections = items.filter { calendar.component(.year, from: $0.firstSaved) == year }
        var platforms: [String:Int] = [:], authors: [String:Int] = [:]
        var characters = 0, images = 0, videos = 0
        for clip in selections {
            platforms[clip.platform, default: 0] += 1
            if let name = clip.displayAuthor?.trimmingCharacters(in: .whitespacesAndNewlines), !name.isEmpty {
                authors[name, default: 0] += 1
            }
            characters += clip.displayBody.reduce(into: 0) { if !$1.isWhitespace { $0 += 1 } }
            for asset in clip.assets where asset.result == .saved && asset.path != nil {
                switch asset.role {
                case .image, .screenshot: images += 1
                case .video: videos += 1
                default: break
                }
            }
        }
        func rank(_ values: [String:Int]) -> [Count] {
            values.map { Count(name: $0.key, number: $0.value) }.sorted {
                $0.number == $1.number ? $0.name < $1.name : $0.number > $1.number
            }
        }
        return Report(year: year, total: selections.count,
                      days: days.keys.filter { calendar.component(.year, from: $0) == year }.count,
                      characters: characters, images: images, videos: videos, platforms: rank(platforms),
                      authors: Array(rank(authors).prefix(10)))
    }
}
