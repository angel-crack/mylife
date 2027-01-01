//
//  MoneyFilter.swift
//  MyLife
//
//  What the Movements and By Category tabs show: a period plus optional
//  filters, applied on the phone to the loaded transactions.
//

import Foundation

enum MoneyPeriod: Hashable {
    /// A budget period from Money Settings (the default view).
    case budget(BudgetPeriod)
    case thisMonth, lastMonth, last30Days, last3Months, thisYear, all
    case custom(from: Date, to: Date)

    /// Free ranges offered next to the budget periods.
    static let presets: [MoneyPeriod] = [.last30Days, .last3Months, .thisYear, .all]

    var budgetPeriod: BudgetPeriod? {
        if case .budget(let p) = self { return p }
        return nil
    }

    var label: String {
        switch self {
        case .budget(let p): p.title()
        case .thisMonth: tr("This month")
        case .lastMonth: tr("Last month")
        case .last30Days: tr("Last 30 days")
        case .last3Months: tr("Last 3 months")
        case .thisYear: tr("This year")
        case .all: tr("All time")
        case .custom(let from, let to):
            "\(from.formatted(.dateTime.day().month(.abbreviated))) – \(to.formatted(.dateTime.day().month(.abbreviated).year(.twoDigits)))"
        }
    }

    /// Start (inclusive) and end (exclusive); nil start means no lower bound.
    func bounds(now: Date = Date(), calendar: Calendar = .current) -> (from: Date?, to: Date) {
        let today = calendar.startOfDay(for: now)
        let tomorrow = calendar.date(byAdding: .day, value: 1, to: today)!
        let monthStart = calendar.dateInterval(of: .month, for: now)!.start
        switch self {
        case .budget(let p): return (p.start, p.end)
        case .thisMonth: return (monthStart, tomorrow)
        case .lastMonth: return (calendar.date(byAdding: .month, value: -1, to: monthStart)!, monthStart)
        case .last30Days: return (calendar.date(byAdding: .day, value: -29, to: today)!, tomorrow)
        case .last3Months: return (calendar.date(byAdding: .month, value: -2, to: monthStart)!, tomorrow)
        case .thisYear: return (calendar.dateInterval(of: .year, for: now)!.start, tomorrow)
        case .all: return (nil, tomorrow)
        case .custom(let from, let to):
            return (calendar.startOfDay(for: from), calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: to))!)
        }
    }
}

struct MoneyFilter: Equatable {
    enum Direction: String, CaseIterable { case all, out, `in` }

    static let uncategorized = "__none__"
    static let noWallet = "__nowallet__"

    var period: MoneyPeriod = .thisMonth
    var text = ""
    var direction: Direction = .all
    /// Empty = every category. `uncategorized` stands for "no category".
    var categoryIds: Set<String> = []
    /// Empty = every bank. "Cash" is the bank of entries made by hand.
    var institutions: Set<String> = []
    /// Empty = every wallet. `noWallet` stands for "not in any wallet". Matched by MoneyStore.
    var walletIds: Set<String> = []
    var minAmount: Int?  // minor units
    var maxAmount: Int?
    var onlyNeedsReview = false
    var onlyDuplicates = false
    var hideExcluded = false
    var newestFirst = true

    /// How many filters besides period, text and order are on (for the badge).
    var activeCount: Int {
        [direction != .all, !categoryIds.isEmpty, !institutions.isEmpty, !walletIds.isEmpty, minAmount != nil || maxAmount != nil,
         onlyNeedsReview, onlyDuplicates, hideExcluded].filter { $0 }.count
    }

    func matches(_ t: RemoteTransaction, calendar: Calendar = .current) -> Bool {
        let (from, to) = period.bounds(calendar: calendar)
        if let from, t.date < from { return false }
        if t.date >= to { return false }
        switch direction {
        case .all: break
        case .out: if !t.isOutgoing { return false }
        case .in: if t.isOutgoing { return false }
        }
        if !categoryIds.isEmpty, !categoryIds.contains(t.categoryId ?? Self.uncategorized) { return false }
        if !institutions.isEmpty, !institutions.contains(t.institution ?? "Other") { return false }
        if let minAmount, (t.amountMinor ?? 0) < minAmount { return false }
        if let maxAmount, (t.amountMinor ?? Int.max) > maxAmount { return false }
        if onlyNeedsReview, !(t.isMissingAmount || !t.parsed) { return false }
        if onlyDuplicates, !t.isSuspectedDuplicate { return false }
        if hideExcluded, t.excluded { return false }
        let query = text.trimmingCharacters(in: .whitespaces)
        if !query.isEmpty {
            let haystack = [t.title, t.merchant, t.merchantAlias, t.body, t.note, t.institution].compactMap { $0 }.joined(separator: " ")
            if haystack.range(of: query, options: [.caseInsensitive, .diacriticInsensitive]) == nil { return false }
        }
        return true
    }
}
