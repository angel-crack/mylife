//
//  ChatAction.swift
//  MyLife
//
//  A change Claude proposes. It's only words until you tap Apply: then the app
//  saves it like the screens do, with the plan as it is at that moment.
//

import Foundation

struct ChatAction: Codable, Hashable {
    enum Status: String, Codable { case proposed, applying, applied, dismissed }

    struct Movement: Codable, Hashable {
        let day: String
        let name: String
        let amountMinor: Int?
        let currency: String
    }

    let type: String
    var status: Status
    var name: String?
    var newName: String?
    var amountMinor: Int?
    var categoryId: String?
    var categoryName: String?
    var projectId: String?
    var targetMinor: Int?
    var startMinor: Int?
    var setAsideMinor: Int?
    var onlyThisPeriod: Bool?
    var dueDate: String?
    var fixedExpenseId: String?
    var dueDay: Int?
    var active: Bool?
    var transactionIds: [String]?
    var movements: [Movement]?
    var direction: String?
    var at: String?

    var isOpen: Bool { status == .proposed || status == .applying }
}

extension ChatAction {
    /// The project as it would be saved; nil when there is nothing to save. Pure.
    func project(from existing: Project?, math: PlanMath, period: BudgetPeriod) -> Project? {
        let next = BudgetCalendar.key(after: period.key)
        guard var out = existing ?? targetMinor.map({ Project(name: name ?? "", targetMinor: $0, startMinor: startMinor ?? 0, setAside: [period.key: 0]) }) else { return nil }
        if let newName { out.name = newName }
        if let targetMinor { out.targetMinor = targetMinor }
        if let dueDate { out.dueDate = dueDate }
        var amount = setAsideMinor
        if existing == nil, amount == nil, let due = out.due {
            // This period counts too. The few pesos of rounding stay in the last one.
            let perPeriod = math.needed(saved: out.startMinor, target: out.targetMinor, by: due, from: math.calendar.period(after: period, by: -1))
            amount = perPeriod ?? max(out.targetMinor - out.startMinor, 0)
        }
        if let amount {
            if existing == nil {
                out.setAside = [period.key: amount]
            } else if onlyThisPeriod == true {
                out.setOnce(amount, current: period.key, next: next)
            } else {
                out.setUsual(amount, current: period.key, next: next)
            }
        }
        return out
    }
}

extension MoneyStore {
    /// Saves it. False when it couldn't be, with the reason in `errorMessage`.
    func apply(_ action: ChatAction) async -> Bool {
        switch action.type {
        case "set_budget":
            guard var new = plan, let id = action.categoryId, let amount = action.amountMinor else { return false }
            if amount == 0 {
                new.budgets.removeAll { $0.categoryId == id }
            } else if let i = new.budgets.firstIndex(where: { $0.categoryId == id }) {
                new.budgets[i].amountMinor = amount
            } else {
                new.budgets.append(.init(categoryId: id, amountMinor: amount))
            }
            return await savePlan(new)
        case "set_income":
            guard var new = plan, let amount = action.amountMinor else { return false }
            new.incomeMinor = amount
            return await savePlan(new)
        case "create_project", "change_project":
            let existing = project(id: action.projectId)
            guard projects != nil, action.type == "create_project" || existing?.isOpen == true,
                  let new = action.project(from: existing, math: planMath, period: currentPeriod) else { return false }
            return await saveProject(new)
        case "save_fixed_expense":
            let existing = fixedExpense(id: action.fixedExpenseId)
            guard action.fixedExpenseId == nil || existing != nil, let amount = action.amountMinor ?? existing?.amountMinor else { return false }
            return await saveFixedExpense(id: existing?.id, FixedExpenseDraft(
                name: action.newName ?? existing?.name ?? action.name ?? "", amountMinor: amount, categoryId: action.categoryId ?? existing?.categoryId,
                dueDay: action.dueDay ?? existing?.dueDay, active: action.active ?? existing?.active ?? true))
        case "set_category":
            guard let ids = action.transactionIds, let id = action.categoryId else { return false }
            return await bulkUpdate(ids: ids, category: .set(id), excluded: nil) != nil
        case "add_movement":
            guard let amount = action.amountMinor, let at = action.at.flatMap({ try? Date($0, strategy: .iso8601) }) else { return false }
            return await createManual(ManualDraft(amountMinor: amount, direction: action.direction ?? "out", description: action.name ?? "", occurredAt: at, categoryId: action.categoryId))
        default:
            return false
        }
    }
}
