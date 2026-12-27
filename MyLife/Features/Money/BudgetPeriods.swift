//
//  BudgetPeriods.swift
//  MyLife
//
//  Budget periods: by default calendar months; with a start day (e.g. the
//  25th, payday) each runs from that day to the day before it next month.
//  Any single cut can be moved: moving the start of December's period
//  shortens November's and lengthens December's.
//

import Foundation

struct BudgetPeriod: Hashable, Identifiable {
    /// "yyyy-MM" of the month the period nominally starts in.
    let key: String
    let start: Date
    /// Exclusive: the next period's start.
    let end: Date

    var id: String { key }

    /// Named after the month most of its days fall in (Nov 25 – Dec 24 is "December").
    func title(calendar: Calendar = .current) -> String {
        let middle = start.addingTimeInterval(end.timeIntervalSince(start) / 2)
        return middle.formatted(.dateTime.month(.wide).year())
    }

    func rangeText(calendar: Calendar = .current) -> String {
        let last = calendar.date(byAdding: .day, value: -1, to: end)!
        return "\(start.formatted(.dateTime.day().month(.abbreviated))) – \(last.formatted(.dateTime.day().month(.abbreviated)))"
    }

    var days: Int { Calendar.current.dateComponents([.day], from: start, to: end).day ?? 0 }
}

struct BudgetCalendar {
    var settings: MoneySettings
    var calendar: Calendar = .current

    /// Shortest a period may become when a cut is moved.
    static let minimumDays = 7

    static func key(year: Int, month: Int) -> String { String(format: "%04d-%02d", year, month) }

    static func key(after key: String) -> String {
        let p = key.split(separator: "-").compactMap { Int($0) }
        return p[1] == 12 ? Self.key(year: p[0] + 1, month: 1) : Self.key(year: p[0], month: p[1] + 1)
    }

    static func dayString(_ date: Date, calendar: Calendar = .current) -> String {
        let c = calendar.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", c.year!, c.month!, c.day!)
    }

    /// Start of the period that nominally starts in `year`/`month` (month may run past 1…12).
    func start(year: Int, month: Int) -> Date {
        var y = year, m = month
        while m > 12 { m -= 12; y += 1 }
        while m < 1 { m += 12; y -= 1 }
        let key = Self.key(year: y, month: m)
        if let raw = settings.overrides[key], let parts = Optional(raw.split(separator: "-").compactMap { Int($0) }), parts.count == 3,
           let date = calendar.date(from: DateComponents(year: parts[0], month: parts[1], day: parts[2])) {
            return calendar.startOfDay(for: date)
        }
        let first = calendar.date(from: DateComponents(year: y, month: m, day: 1))!
        let days = calendar.range(of: .day, in: .month, for: first)!.count
        return calendar.date(from: DateComponents(year: y, month: m, day: min(settings.startDay, days)))!
    }

    private func period(year: Int, month: Int) -> BudgetPeriod {
        var y = year, m = month
        while m > 12 { m -= 12; y += 1 }
        while m < 1 { m += 12; y -= 1 }
        return BudgetPeriod(key: Self.key(year: y, month: m), start: start(year: y, month: m), end: start(year: y, month: m + 1))
    }

    func period(containing date: Date) -> BudgetPeriod {
        let c = calendar.dateComponents([.year, .month], from: date)
        // The period nominally starting this month, or the one before / after if cuts moved.
        for offset in [0, -1, 1] {
            let p = period(year: c.year!, month: c.month! + offset)
            if date >= p.start && date < p.end { return p }
        }
        return period(year: c.year!, month: c.month!)
    }

    func period(after p: BudgetPeriod, by offset: Int) -> BudgetPeriod {
        let parts = p.key.split(separator: "-").compactMap { Int($0) }
        return period(year: parts[0], month: parts[1] + offset)
    }

    /// The 12 periods nominally starting in `year`.
    func periods(in year: Int) -> [BudgetPeriod] {
        (1...12).map { period(year: year, month: $0) }
    }

    /// Allowed range for the start of the period `key`: at least `minimumDays` after
    /// the previous start and before the next one.
    func allowedStarts(for key: String) -> ClosedRange<Date> {
        let parts = key.split(separator: "-").compactMap { Int($0) }
        let previous = start(year: parts[0], month: parts[1] - 1)
        let next = start(year: parts[0], month: parts[1] + 1)
        let low = calendar.date(byAdding: .day, value: Self.minimumDays, to: previous)!
        let high = calendar.date(byAdding: .day, value: -Self.minimumDays, to: next)!
        return low...max(low, high)
    }

    /// Moves one cut; clears the override when it lands back on the default day.
    mutating func move(_ key: String, to date: Date) {
        let day = calendar.startOfDay(for: date)
        let range = allowedStarts(for: key)
        let clamped = min(max(day, range.lowerBound), range.upperBound)
        var copy = settings
        copy.overrides.removeValue(forKey: key)
        let defaultStart = BudgetCalendar(settings: copy, calendar: calendar).start(year: Int(key.prefix(4))!, month: Int(key.suffix(2))!)
        if calendar.isDate(clamped, inSameDayAs: defaultStart) {
            settings.overrides.removeValue(forKey: key)
        } else {
            settings.overrides[key] = Self.dayString(clamped, calendar: calendar)
        }
    }
}
