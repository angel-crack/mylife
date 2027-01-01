//
//  CashMath.swift
//  MyLife
//
//  The plan counts a card purchase when it's made. Your account feels it weeks
//  later, when the card is paid. This is the second view: what's left
//  of the period's income, with the card payment taken off instead
//  of this period's card purchases. Pure logic, like PlanMath.
//

import Foundation

struct CardPayment: Equatable {
    let name: String
    let minor: Int
    let by: Date?
    /// Worked out before the statement arrived.
    var isEstimate = false
}

extension PlanMath {
    struct Cash: Equatable {
        let income: Int
        /// Fixed expenses, without the ones already paid with a card (they come in its next payment).
        let fixed: Int
        let projects: Int
        /// Spent from accounts or in cash, refunds taken off.
        let spent: Int
        let cards: [CardPayment]
        /// Cards with a payment in this period nobody has said how much it is.
        var missing: [String] = []

        var cardTotal: Int { cards.reduce(0) { $0 + $1.minor } }
        var left: Int { income - fixed - projects - spent - cardTotal }
    }

    /// nil without any idea of the income.
    func cash(_ period: BudgetPeriod, now: Date, cards: [CardPayment], missing: [String] = []) -> Cash? {
        guard let income = income(in: period, now: now).used else { return nil }
        let inside = movements.filter { $0.date >= period.start && $0.date < period.end }
        let fixedLeft = fixed.reduce(0) { total, item in
            let paid = inside.filter { $0.isOut && $0.fixedId == item.key }
            let byCard = paid.filter(\.onCard).reduce(0) { $0 + $1.minor }
            let byAccount = paid.filter { !$0.onCard }.reduce(0) { $0 + $1.minor }
            return total + byAccount + max(item.value - byAccount - byCard, 0)
        }
        let withoutCard = PlanMath(calendar: calendar, movements: inside.filter { !$0.onCard }, fixed: fixed)
        return Cash(income: income, fixed: fixedLeft,
                    projects: projects.reduce(0) { $0 + status(of: $1, through: period).taken },
                    spent: withoutCard.spending(in: period).values.reduce(0, +), cards: cards, missing: missing)
    }
}
