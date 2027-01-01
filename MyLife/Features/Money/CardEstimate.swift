//
//  CardEstimate.swift
//  MyLife
//
//  What a credit card's next payment will be, before the statement arrives:
//  what was bought since the last cutoff, this month's installments, interest
//  on what's still owed in installments, the monthly fees, and what will
//  probably be bought until the next cutoff.
//  Pure logic: no store, no network, so it can be tested on its own.
//

import Foundation

struct CardEstimate: Hashable {
    /// Bought since the last cutoff, refunds taken off. Counted as paid in one installment.
    let purchases: Int
    /// This month's part of the purchases paid in installments.
    let installments: Int
    let interest: Int
    let fees: Int
    /// Bought from now to the next cutoff, at the slower and the faster of the two paces known.
    let restLow: Int
    let restHigh: Int

    /// What's already certain, if nothing else is bought.
    var committed: Int { purchases + installments + interest + fees }
    var low: Int { committed + restLow }
    var high: Int { committed + restHigh }

    /// What the estimate needs, in minor units.
    struct Input {
        /// The last cutoff (start of this cycle) and the next one.
        let cycleStart: Date
        let cycleEnd: Date
        let now: Date
        let spentThisCycle: Int
        /// The whole cycle before this one; 0 = not known.
        let spentLastCycle: Int
        /// Effective annual rate, in percent.
        var interestRate: Double = 0
        var fees = 0
        /// From the last statement: left in installments after paying it, and how much is charged each month.
        var deferred = 0
        var installments = 0
        /// Cutoffs since that statement: 0 while it's the latest one.
        var cyclesSinceStatement = 0
    }

    /// 29.12% a year is 2.15% a month: it compounds, so it isn't a twelfth.
    static func monthlyRate(annual: Double) -> Double { pow(1 + annual / 100, 1.0 / 12) - 1 }

    init(_ input: Input) {
        // An old statement still helps: each cutoff since then charged its installments.
        let owed = max(input.deferred - input.installments * input.cyclesSinceStatement, 0)
        purchases = max(input.spentThisCycle, 0)
        installments = min(input.installments, owed)
        interest = Int((Double(owed) * Self.monthlyRate(annual: input.interestRate)).rounded())
        fees = input.fees

        let day = 86_400.0
        let length = max(input.cycleEnd.timeIntervalSince(input.cycleStart) / day, 1)
        let passed = min(max(input.now.timeIntervalSince(input.cycleStart) / day, 0), length)
        let left = length - passed
        var paces: [Double] = []
        if input.spentLastCycle > 0 { paces.append(Double(input.spentLastCycle) / length) }
        // In the first days one purchase would decide the pace, unless there's nothing else to go by.
        if passed >= 5 || (paces.isEmpty && passed >= 1) { paces.append(Double(purchases) / passed) }
        restLow = Int(((paces.min() ?? 0) * left).rounded())
        restHigh = Int(((paces.max() ?? 0) * left).rounded())
    }
}
