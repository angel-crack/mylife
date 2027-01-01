//
//  PlanChecks.swift
//  MyLife
//
//  Two questions about the plan: is there something to warn about, and what
//  happens if I spend this? Pure logic, like PlanMath.
//

import Foundation

struct PlanAlert: Equatable {
    let key: String
    let title: String
    let body: String
}

/// Decides which warning to give, each one once: it can come back only after the
/// situation got better (a refund, a bigger budget) and then worse again.
struct PlanAlertCheck {
    struct Purchase {
        let minor: Int
        let place: String
        let categoryId: String?
    }

    let summary: PlanMath.Summary
    let period: String
    let categoryName: (String) -> String
    let money: (Int) -> String
    /// Kinds you turned off.
    var muted: Set<String> = []

    enum Kind: String, CaseIterable, Identifiable {
        case over, near = "80", total, pace

        var id: String { rawValue }

        var title: String {
            switch self {
            case .over: tr("I go over a budget")
            case .near: tr("A budget reaches 80%")
            case .total: tr("I spend all my money")
            case .pace: tr("The money won't last")
            }
        }

        var detail: String {
            switch self {
            case .over: tr("With the budget that still has room")
            case .near: tr("And how much is left in it")
            case .total: tr("Nothing left for this period")
            case .pace: tr("At your pace, before the period ends")
            }
        }
    }

    private func isMuted(_ key: String) -> Bool { muted.contains { key.hasSuffix("/\($0)") } }

    private struct Candidate {
        let alert: PlanAlert
        /// The situation is still there: don't repeat it.
        let holds: Bool
        let fires: Bool
        var covers: [String] = []
    }

    /// At most one warning at a time, the most important; any other waits for the next movement.
    func next(after purchase: Purchase?, seen: Set<String>) -> (alert: PlanAlert?, seen: Set<String>) {
        let all = candidates(purchase)
        var seen = seen.intersection(all.filter(\.holds).map(\.alert.key))
        guard let first = all.first(where: { $0.fires && !isMuted($0.alert.key) && !seen.contains($0.alert.key) }) else { return (nil, seen) }
        seen.insert(first.alert.key)
        seen.formUnion(first.covers)
        return (first.alert, seen)
    }

    /// Everything true right now, for when it's already on screen.
    func current(seen: Set<String>) -> Set<String> {
        var seen = seen
        while true {
            let step = next(after: nil, seen: seen)
            seen = step.seen
            if step.alert == nil { return seen }
        }
    }

    private func candidates(_ purchase: Purchase?) -> [Candidate] {
        guard summary.daysLeft > 0 else { return [] }
                // The budget this purchase went to comes first.
        let budgets = summary.budgets.filter { $0.id == purchase?.categoryId } + summary.budgets.filter { $0.id != purchase?.categoryId }
        var over: [Candidate] = [], near: [Candidate] = []
        for b in budgets {
            let name = categoryName(b.id), keyOver = "\(period)/\(b.id)/over", keyNear = "\(period)/\(b.id)/80"
            let bought = purchase.flatMap { $0.categoryId == b.id ? $0 : nil }
            let spare = summary.budgets.filter { $0.id != b.id && $0.left >= -b.left }.max { $0.left < $1.left }
            let cover = spare.map { tr(" \(categoryName($0.id)) still has \(money($0.left)).") } ?? ""
            over.append(Candidate(alert: PlanAlert(key: keyOver, title: tr("You went over in \(name)"),
                                                   body: (bought.map { tr("\(money($0.minor)) at \($0.place) leaves you \(money(-b.left)) over.") } ?? tr("You are \(money(-b.left)) over.")) + cover),
                                  holds: b.isOver, fires: b.isOver, covers: [keyNear]))
            let isNear = b.spent * 10 >= b.budget * 8
            near.append(Candidate(alert: PlanAlert(key: keyNear, title: b.left == 0 ? tr("\(name) is used up") : tr("\(name) reached \(b.spent * 100 / max(b.budget, 1))%"),
                                                   body: summary.daysLeft == 1 ? tr("\(money(b.left)) left for today.") : tr("\(money(b.left)) left for \(summary.daysLeft) days.")),
                                  holds: isNear, fires: isNear && !b.isOver))
        }
        var total: [Candidate] = [], pace: [Candidate] = []
        if let left = summary.left, let toSpend = summary.toSpend {
            total.append(Candidate(alert: PlanAlert(key: "\(period)/total", title: tr("You spent all your money for this period"),
                                                    body: summary.daysLeft == 1 ? tr("You are \(money(-left)) over with one day to go.") : tr("You are \(money(-left)) over with \(summary.daysLeft) days to go.")),
                                   holds: left < 0, fires: left < 0))
            if let end = summary.projectedLeft {
                // Only when it's clearly off, and quiet until the pace is fine again.
                pace.append(Candidate(alert: PlanAlert(key: "\(period)/pace", title: tr("At this pace you won’t make it"),
                                                       body: tr("You would close \(money(-end)) over. Keep it under \(money(summary.perDay ?? 0)) a day.")),
                                      holds: end < 0, fires: left >= 0 && end * 20 < -toSpend))
            }
        }
        return over + total + near + pace
    }
}

/// What a purchase would do to the rest of the period.
struct SpendCheck: Equatable {
    enum Verdict: Equatable { case yes, tight, no }

    let verdict: Verdict
    let leftBefore: Int
    let leftAfter: Int
    let perDayBefore: Int
    let perDayAfter: Int
    /// Left in the category's budget before and after (nil without a budget).
    let budgetBefore: Int?
    let budgetAfter: Int?

    /// nil when there's no income to compare with, or the period is over.
    init?(_ summary: PlanMath.Summary, minor: Int, categoryId: String?) {
        guard let left = summary.left, let before = summary.perDay, summary.daysLeft > 0 else { return nil }
        leftBefore = left
        leftAfter = left - minor
        perDayBefore = before
        perDayAfter = max(leftAfter, 0) / summary.daysLeft
        budgetBefore = summary.budgets.first { $0.id == categoryId }?.left
        budgetAfter = budgetBefore.map { $0 - minor }
        // Tight: it breaks its budget, or takes more than 30% off every remaining day.
        if leftAfter < 0 { verdict = .no }
        else if (budgetAfter ?? 0) < 0 || perDayAfter * 10 < before * 7 { verdict = .tight }
        else { verdict = .yes }
    }
}
