//
//  ChatFigures.swift
//  MyLife
//
//  What the chat knows without looking anything up: the same figures as the
//  Money screens, in whole pesos. No account numbers and no bank messages.
//

import Foundation

extension MoneyStore {
    /// A JSON object for the question; the server passes it on and doesn't keep it.
    func chatFigures(now: Date = Date()) -> [String: Any] {
        let period = currentPeriod
        let math = planMath
        var out: [String: Any] = ["currency": "COP", "categories": categories.map { ["name": $0.name, "kind": $0.kind] }]
        out["period"] = range(period).merging(["days_left_today_included": math.summary(period, now: now).daysLeft]) { a, _ in a }
        if plan != nil { out["plan"] = planFigures(math.summary(period, now: now)) }
        if let cash = cash(in: period, now: now) { out["cash"] = cashFigures(cash) }
        out["fixed_expenses"] = fixedStatus(in: period).map { item -> [String: Any] in
            var row: [String: Any] = ["name": item.expense.name, "amount": whole(item.expense.amountMinor),
                                      "paid_this_period": NSDecimalNumber(decimal: item.spent).intValue]
            row["due_day"] = item.expense.dueDay
            return row
        }
        let paused = fixedExpenses.filter { !$0.active }.map(\.name)
        if !paused.isEmpty { out["fixed_expenses_not_counted"] = paused }
        out["spending_this_period"] = byCategory(math, period)
        // Periods from before the first movement known would look cheaper than they were.
        let first = math.movements.map(\.date).min() ?? now
        out["earlier_periods"] = (1...3).map { budgetCalendar.period(after: period, by: -$0) }.filter { $0.start >= first }.map { p -> [String: Any] in
            range(p).merging(["income": whole(math.payments(in: p).reduce(0) { $0 + $1.minor }), "spending_without_fixed": byCategory(math, p)]) { a, _ in a }
        }
        out["credit_cards"] = wallets.filter(\.isCredit).map { cardFigures($0, now: now) }
        out["accounts"] = wallets.filter { !$0.isCredit }.map { w -> [String: Any] in
            var row: [String: Any] = ["name": w.name, "kind": w.kind]
            row["balance"] = ledger(for: w).map { whole($0.currentMinor) }
            return row
        }
        out["debts"] = people.compactMap { person -> [String: Any]? in
            let open = debts(of: person).filter { !$0.settled }
            func total(_ d: Debt.Direction) -> Int { whole(open.filter { $0.direction == d }.reduce(0) { $0 + $1.remainingMinor }) }
            return open.isEmpty ? nil : ["person": person.name, "owes_me": total(.owedToMe), "i_owe": total(.iOwe)]
        }
        out["saving_for"] = (projects ?? []).filter(\.isOpen).map { project -> [String: Any] in
            var row: [String: Any] = ["name": project.name, "target": whole(project.targetMinor),
                                      "set_aside_so_far": whole(math.status(of: project, through: period).saved)]
            row["wanted_by"] = project.dueDate
            row["set_aside_this_period"] = whole(project.amount(in: period.key))
            row["set_aside_each_period_after"] = whole(project.amount(in: BudgetCalendar.key(after: period.key)))
            return row
        }
        let missing = leftOut(of: period)
        if missing > 0 { out["movements_not_counted"] = missing }
        return out
    }

    private func whole(_ minor: Int) -> Int { minor / 100 }

    /// Both days included, like people say it.
    private func range(_ p: BudgetPeriod) -> [String: Any] {
        ["name": p.title(), "from": statementText(p.start), "to": statementText(p.end.addingTimeInterval(-3_600))]
    }

    private func byCategory(_ math: PlanMath, _ period: BudgetPeriod) -> [[String: Any]] {
        math.spending(in: period).filter { $0.value != 0 }.sorted { $0.value > $1.value }
            .map { ["category": category(id: $0.key)?.name ?? "(none)", "amount": whole($0.value)] }
    }

    private func planFigures(_ s: PlanMath.Summary) -> [String: Any] {
        var out: [String: Any] = ["income_received": whole(s.income.received), "fixed_expenses": whole(s.fixed), "set_aside_for_projects": whole(s.projects),
                                  "spent_besides_fixed": whole(s.spent)]
        out["income_expected"] = s.income.expected.map(whole)
        out["to_spend"] = s.toSpend.map(whole)
        out["left"] = s.left.map(whole)
        out["left_per_day"] = s.perDay.map(whole)
        out["left_at_the_end_at_this_pace"] = s.projectedLeft.map(whole)
        out["uses_estimated_income"] = plan?.incomeMinor == nil
        out["budgets"] = s.budgets.map { ["category": category(id: $0.id)?.name ?? "?", "budget": whole($0.budget), "spent": whole($0.spent)] }
        return out
    }

    private func cashFigures(_ c: PlanMath.Cash) -> [String: Any] {
        ["left_after_paying_cards": whole(c.left), "income_counted": whole(c.income), "fixed_expenses_not_by_card": whole(c.fixed),
         "set_aside_for_projects": whole(c.projects), "spent_without_card": whole(c.spent),
         "card_payments": c.cards.map { card -> [String: Any] in
             var row: [String: Any] = ["card": card.name, "amount": whole(card.minor), "is_estimate": card.isEstimate]
             row["due"] = card.by.map(statementText)
             return row
         },
         "cards_with_unknown_payment": c.missing]
    }

    private func cardFigures(_ card: Wallet, now: Date) -> [String: Any] {
        var out: [String: Any] = ["name": card.name]
        out["credit_limit"] = card.creditLimitMinor.map(whole)
        out["credit_available"] = ledger(for: card).map { whole($0.currentMinor) }
        out["yearly_interest_percent"] = card.interestRate
        out["cutoff_day"] = card.cutoffDay
        if let due = cardDue(for: card, now: now) {
            var row: [String: Any] = ["amount": whole(due.amountMinor), "already_paid": whole(due.paidMinor), "still_to_pay": whole(due.leftMinor)]
            row["due"] = due.by.map(statementText)
            out["statement_to_pay_now"] = row
        }
        if let e = cardEstimate(for: card, now: now) {
            var row: [String: Any] = ["certain_so_far": whole(e.committed), "estimate_low": whole(e.low), "estimate_high": whole(e.high), "interest_in_it": whole(e.interest)]
            row["due"] = nextCardDue(for: card, now: now).map(statementText)
            out["next_statement"] = row
        }
        return out
    }
}
