//
//  ChatActionCard.swift
//  MyLife
//
//  What would change, with how it is now, and the buttons to apply it or not.
//

import SwiftUI

struct ChatActionCard: View {
    @Environment(MoneyStore.self) private var money
    let action: ChatAction
    let isBusy: Bool
    let error: String?
    let apply: () -> Void
    let dismiss: () -> Void

    private struct Line: Hashable {
        let label: String
        let before: String?
        let after: String
    }

    var body: some View {
        VStack(alignment: .leading, spacing: AppSpacing.md) {
            Label(title, systemImage: symbol).fontWeight(.semibold)
            if action.isOpen { details }
            if let error { Text(error).font(.footnote).foregroundStyle(AppColors.negative) }
            footer
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(AppSpacing.lg)
        .background(AppColors.surfaceGrouped, in: RoundedRectangle(cornerRadius: 20))
        .opacity(action.status == .dismissed ? 0.6 : 1)
    }

    @ViewBuilder private var details: some View {
        ForEach(lines, id: \.self) { line in
            HStack(alignment: .firstTextBaseline, spacing: AppSpacing.sm) {
                Text(line.label).foregroundStyle(.secondary)
                Spacer(minLength: AppSpacing.sm)
                if let before = line.before, before != line.after {
                    Text(before).strikethrough().foregroundStyle(.secondary)
                    Image(systemName: "arrow.right").font(.caption).foregroundStyle(.secondary).accessibilityLabel("changes to")
                }
                Text(line.after).fontWeight(.medium).multilineTextAlignment(.trailing)
            }
            .font(AppTypography.subheadline).monospacedDigit()
        }
        if let movements = action.movements {
            if movements.count > 4 {
                DisclosureGroup("See all \(movements.count)") { list(movements) }.font(AppTypography.subheadline)
            } else {
                list(movements)
            }
        }
        if let outcome { Text(outcome).font(.footnote).foregroundStyle(.secondary) }
    }

    private func list(_ movements: [ChatAction.Movement]) -> some View {
        VStack(spacing: AppSpacing.xs) {
            ForEach(Array(movements.enumerated()), id: \.offset) { _, m in
                HStack {
                    Text("\(day(m.day)) · \(m.name)").lineLimit(1)
                    Spacer(minLength: AppSpacing.sm)
                    Text(m.amountMinor.map { MoneyStore.format(Decimal($0) / 100, currency: m.currency) } ?? "—").monospacedDigit()
                }
                .font(.footnote).foregroundStyle(.secondary)
            }
        }
    }

    @ViewBuilder private var footer: some View {
        switch action.status {
        case .applied: Label("Applied", systemImage: "checkmark.circle.fill").font(AppTypography.subheadline).foregroundStyle(AppColors.positive)
        case .dismissed: Text("Not applied").font(AppTypography.subheadline).foregroundStyle(.secondary)
        case .proposed, .applying:
            if action.status == .applying, !isBusy {
                // The app closed in the middle: it may be saved already.
                Text("It isn't clear whether this was saved. Check before applying it again.").font(.footnote).foregroundStyle(AppColors.warning)
            }
            HStack {
                Button("Apply", action: apply).buttonStyle(.borderedProminent)
                Button("Not now", action: dismiss).buttonStyle(.bordered)
                if isBusy { ProgressView().padding(.leading, AppSpacing.sm) }
            }
            .disabled(isBusy)
        }
    }

    // MARK: Words

    private var symbol: String {
        switch action.type {
        case "set_budget": "gauge.with.dots.needle.50percent"
        case "set_income": "arrow.down.circle.fill"
        case "create_project", "change_project": "target"
        case "save_fixed_expense": "calendar"
        case "set_category": "tag.fill"
        case "add_movement": "plus.circle.fill"
        default: "questionmark.circle"
        }
    }

    private var title: String {
        let name = action.name ?? ""
        return switch action.type {
        case "set_budget": action.amountMinor == 0 ? tr("Remove the budget for \(action.categoryName ?? "")") : tr("Budget for \(action.categoryName ?? "")")
        case "set_income": tr("Expected income")
        case "create_project": tr("New project: \(name)")
        case "change_project": tr("Project: \(name)")
        case "save_fixed_expense": action.fixedExpenseId == nil ? tr("New fixed expense: \(name)") : tr("Fixed expense: \(name)")
        case "set_category": tr("Move to \(action.categoryName ?? "")")
        case "add_movement": action.direction == "in" ? tr("Add money received: \(name)") : tr("Add expense: \(name)")
        default: tr("Update Dawn to use this")
        }
    }

    private var lines: [Line] {
        var out: [Line] = []
        func add(_ label: String, _ before: String?, _ after: String?) { if let after { out.append(Line(label: label, before: before, after: after)) } }
        switch action.type {
        case "set_budget":
            let now = money.plan?.budgets.first { $0.categoryId == action.categoryId }?.amountMinor
            add(tr("Each period"), now.map(PlanText.money), action.amountMinor == 0 ? tr("No budget") : action.amountMinor.map(PlanText.money))
        case "set_income":
            add(tr("Each period"), money.plan.map { $0.incomeMinor.map(PlanText.money) ?? tr("Estimated") }, action.amountMinor.map(PlanText.money))
        case "create_project", "change_project":
            guard let after = projectAfter else { break }
            let before = money.project(id: action.projectId)
            let period = money.currentPeriod.key, next = BudgetCalendar.key(after: period)
            add(tr("Name"), before?.name, action.newName)
            if action.targetMinor != nil { add(tr("You need"), before.map { PlanText.money($0.targetMinor) }, PlanText.money(after.targetMinor)) }
            if let start = action.startMinor, start > 0 { add(tr("Already saved"), nil, PlanText.money(start)) }
            if action.onlyThisPeriod == true {
                add(tr("Set aside, only this period"), before.map { PlanText.money($0.amount(in: period)) }, PlanText.money(after.amount(in: period)))
            } else if before == nil || action.setAsideMinor != nil {
                add(tr("Set aside each period"), before.map { PlanText.money($0.amount(in: next)) }, PlanText.money(after.amount(in: next)))
            }
            if action.dueDate != nil { add(tr("By"), before?.dueDate.map(day), after.dueDate.map(day)) }
        case "save_fixed_expense":
            let before = money.fixedExpense(id: action.fixedExpenseId)
            add(tr("Name"), before?.name, action.newName)
            add(tr("Each period"), before.map { PlanText.money($0.amountMinor) }, action.amountMinor.map(PlanText.money))
            add(tr("Day it's due"), before?.dueDay.map(String.init), action.dueDay.map(String.init))
            add(tr("Category"), money.category(id: before?.categoryId)?.name, action.categoryName)
            if let active = action.active { add(tr("Counted"), before.map { $0.active ? tr("Yes") : tr("No") }, active ? tr("Yes") : tr("No")) }
        case "set_category":
            if let n = action.transactionIds?.count { add(tr("Movements"), nil, String(n)) }
        case "add_movement":
            add(tr("Amount"), nil, action.amountMinor.map(PlanText.money))
            add(tr("Day"), nil, action.at.map { day(String($0.prefix(10))) })
            add(tr("Category"), nil, action.categoryName)
        default: break
        }
        return out
    }

    private var projectAfter: Project? {
        action.project(from: money.project(id: action.projectId), math: money.planMath, period: money.currentPeriod)
    }

    /// When a project would be complete.
    private var outcome: String? {
        guard action.type.hasSuffix("_project"), let after = projectAfter else { return nil }
        let math = money.planMath, period = money.currentPeriod
        // A new one has no id yet, so nothing else counts for it.
        let saved = math.status(of: after, through: period).saved
        guard let outlook = math.outlook(saved: saved, target: after.targetMinor, perPeriod: after.amount(in: BudgetCalendar.key(after: period.key)), from: period) else {
            return tr("Nothing is set aside after this period, so it wouldn't be completed.")
        }
        return outlook.periods == 0 ? tr("Complete with this period's money.") : tr("Complete around \(outlook.date.formatted(.dateTime.month(.wide).year())).")
    }

    private func day(_ text: String) -> String {
        (try? Date(text, strategy: Date.ISO8601FormatStyle(timeZone: .current).year().month().day()))?.formatted(date: .abbreviated, time: .omitted) ?? text
    }
}
