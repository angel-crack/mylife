//
//  PlanMath.swift
//  MyLife
//
//  How much is left to spend, worked out from the plan and the movements.
//  Pure logic: no store, no network, so it can be tested on its own.
//
//  Income is never fixed. Before the pay arrives a careful estimate is used
//  (the lowest recent period, leaving out odd ones); what really arrives
//  replaces it. Pay that lands a few days before a period starts (paid early
//  before a holiday) counts for that period.
//

import Foundation

/// A movement reduced to what the plan needs, in minor units.
struct PlanMovement {
    let date: Date
    let minor: Int
    let isOut: Bool
    var categoryId: String?
    /// Salary or other earnings, not a refund or a friend paying back.
    var isPay = false
    var fixedId: String?
    /// Paid with what this project saved (or money back to it).
    var projectId: String?
    /// Bought with a credit card: it leaves the account when the card is paid.
    var onCard = false
}

struct PlanMath {
    let calendar: BudgetCalendar
    let movements: [PlanMovement]
    /// Income set by hand; nil = estimated.
    var incomeMinor: Int?
    var earlyDays = 4
    var budgets: [String: Int] = [:]
    /// Active fixed expenses: id → amount per period.
    var fixed: [String: Int] = [:]
    var projects: [Project] = []
    /// Every movement of a project, also those older than `movements`.
    var projectMovements: [PlanMovement] = []

    // MARK: Income

    struct Income: Equatable {
        /// What was counted on before any pay arrived (nil without history).
        let expected: Int?
        let received: Int
        /// All the usual payments of a period are in: the real figure replaces the estimate.
        let isComplete: Bool
        /// The figure the plan uses.
        var used: Int? { isComplete ? received : (expected == nil && received == 0 ? nil : max(expected ?? 0, received)) }
    }

    /// The period a payment belongs to.
    func payPeriod(_ date: Date) -> BudgetPeriod {
        let p = calendar.period(containing: date)
        let left = calendar.calendar.dateComponents([.day], from: calendar.calendar.startOfDay(for: date), to: p.end).day ?? 99
        return left <= earlyDays ? calendar.period(after: p, by: 1) : p
    }

    func payments(in period: BudgetPeriod) -> [PlanMovement] {
        movements.filter { $0.isPay && !$0.isOut && payPeriod($0.date).key == period.key }.sorted { $0.date < $1.date }
    }

    /// Up to `count` periods before `period`. Ones that began before the first movement
    /// known would look poorer than they were, so they're only used when there's nothing else.
    private func history(before period: BudgetPeriod, count: Int) -> [BudgetPeriod] {
        guard let first = movements.map(\.date).min() else { return [] }
        let past = (1...count).map { calendar.period(after: period, by: -$0) }.filter { $0.end > first }
        let whole = past.filter { $0.start >= calendar.calendar.startOfDay(for: first) }
        return whole.isEmpty ? past : whole
    }

    /// The lowest of the last 6 periods, leaving out any under 60% of the usual one.
    func estimate(for period: BudgetPeriod) -> Int? {
        let totals = history(before: period, count: 6).map { payments(in: $0).reduce(0) { $0 + $1.minor } }.filter { $0 > 0 }.sorted()
        guard !totals.isEmpty else { return nil }
        let usual = totals[totals.count / 2]
        return totals.first { Double($0) >= Double(usual) * 0.6 }
    }

    func income(in period: BudgetPeriod, now: Date) -> Income {
        let paid = payments(in: period)
        let received = paid.reduce(0) { $0 + $1.minor }
        let counts = history(before: period, count: 6).map { payments(in: $0).count }.filter { $0 > 0 }.sorted()
        let usual = counts.isEmpty ? nil : counts[counts.count / 2]
        let complete = now >= period.end || (usual.map { paid.count >= $0 } ?? false)
        return Income(expected: incomeMinor ?? estimate(for: period), received: received, isComplete: complete)
    }

    // MARK: Spending

    struct BudgetStatus: Identifiable, Equatable {
        let id: String
        let budget: Int
        let spent: Int
        var left: Int { budget - spent }
        var isOver: Bool { spent > budget }
        var share: Double { budget > 0 ? min(max(Double(spent) / Double(budget), 0), 1) : 0 }
    }

    struct Summary: Equatable {
        let income: Income
        /// Fixed expenses at their full amount, or more when they already cost more.
        let fixed: Int
        /// Set aside for projects in this period.
        var projects = 0
        /// Everything else spent so far, refunds taken off.
        let spent: Int
        let budgets: [BudgetStatus]
        let days: Int
        /// Days left, today included (0 once the period is over).
        let daysLeft: Int

        /// To spend in the whole period (nil without any idea of the income).
        var toSpend: Int? { income.used.map { $0 - fixed - projects } }
        var left: Int? { toSpend.map { $0 - spent } }
        var perDay: Int? { left.flatMap { daysLeft > 0 ? max($0, 0) / daysLeft : nil } }
        var budgeted: Int { budgets.reduce(0) { $0 + $1.budget } }
        /// Spent in categories without a budget.
        var spentElsewhere: Int { spent - budgets.reduce(0) { $0 + $1.spent } }
        var unassigned: Int? { toSpend.map { $0 - budgeted } }

        var timeShare: Double { days > 0 ? Double(days - daysLeft) / Double(days) : 0 }
        var moneyShare: Double {
            guard let toSpend, toSpend > 0 else { return spent > 0 ? 1 : 0 }
            return min(max(Double(spent) / Double(toSpend), 0), 1)
        }
        /// Where the period ends at this pace. Not in the first days, when one purchase would decide it.
        var projectedLeft: Int? {
            let passed = days - daysLeft + 1
            guard let toSpend, daysLeft > 0, passed >= 5 else { return nil }
            return toSpend - Int(Double(spent) / Double(passed) * Double(days))
        }
    }

    /// Spending of a period by category, without fixed expenses or what projects paid; money back in the same category is taken off.
    func spending(in period: BudgetPeriod) -> [String?: Int] {
        var out: [String?: Int] = [:]
        for m in movements where !m.isPay && m.date >= period.start && m.date < period.end && !isFixed(m) && m.projectId == nil {
            if m.isOut { out[m.categoryId, default: 0] += m.minor } else if m.categoryId != nil { out[m.categoryId, default: 0] -= m.minor }
        }
        return out
    }

    private func isFixed(_ m: PlanMovement) -> Bool { m.fixedId.map { fixed[$0] != nil } ?? false }

    func summary(_ period: BudgetPeriod, now: Date) -> Summary {
        let spending = spending(in: period)
        let committed = fixed.reduce(0) { total, item in
            let paid = movements.filter { $0.isOut && $0.fixedId == item.key && $0.date >= period.start && $0.date < period.end }.reduce(0) { $0 + $1.minor }
            return total + max(item.value, paid)
        }
        let cal = calendar.calendar
        let days = cal.dateComponents([.day], from: period.start, to: period.end).day ?? 0
        let left = cal.dateComponents([.day], from: max(cal.startOfDay(for: now), period.start), to: period.end).day ?? 0
        return Summary(income: income(in: period, now: now), fixed: committed,
                       projects: projects.reduce(0) { $0 + status(of: $1, through: period).taken }, spent: spending.values.reduce(0, +),
                       budgets: budgets.map { BudgetStatus(id: $0.key, budget: $0.value, spent: spending[$0.key] ?? 0) }
                           .sorted { ($0.isOver ? 0 : 1, -$0.share, $0.id) < ($1.isOver ? 0 : 1, -$1.share, $1.id) },
                       days: days, daysLeft: max(left, 0))
    }

    /// What each category usually costs: the average of the last 3 whole periods, rounded up to $ 10.000.
    func suggestedBudgets(for period: BudgetPeriod) -> [String: Int] {
        let past = history(before: period, count: 3)
        guard !past.isEmpty else { return [:] }
        var totals: [String: Int] = [:]
        for p in past { for (id, minor) in spending(in: p) { if let id { totals[id, default: 0] += minor } } }
        let step = 1_000_000
        return totals.mapValues { ($0 / past.count + step - 1) / step * step }.filter { $0.value > 0 }
    }
}
