//
//  PlanEditor.swift
//  MyLife
//
//  Expected income and a budget per category. Nothing here moves real money.
//

import SwiftUI

struct PlanEditor: View {
    @Environment(MoneyStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    let period: BudgetPeriod

    private struct Row: Identifiable {
        let id: String  // category id
        var text: String
    }

    @State private var estimated: Bool
    @State private var incomeText: String
    @State private var earlyDays: Int
    @State private var rows: [Row]
    @State private var adding = false
    @State private var saving = false

    init(plan: MoneyPlan, period: BudgetPeriod) {
        self.period = period
        _estimated = State(initialValue: plan.incomeMinor == nil)
        _incomeText = State(initialValue: plan.incomeMinor.map(CurrencyFormatting.text(minor:)) ?? "")
        _earlyDays = State(initialValue: plan.earlyDays)
        _rows = State(initialValue: plan.budgets.map { Row(id: $0.categoryId, text: CurrencyFormatting.text(minor: $0.amountMinor)) })
    }

    private var draft: MoneyPlan {
        MoneyPlan(incomeMinor: estimated ? nil : AmountInput.minorUnits(incomeText), earlyDays: earlyDays,
                  budgets: rows.compactMap { row in AmountInput.minorUnits(row.text).map { .init(categoryId: row.id, amountMinor: $0) } })
    }

    var body: some View {
        var math = store.planMath
        let estimate = math.estimate(for: period)
        math.incomeMinor = draft.incomeMinor
        math.earlyDays = earlyDays
        let toSpend = math.summary(period, now: Date()).toSpend
        let assigned = draft.budgets.reduce(0) { $0 + $1.amountMinor }
        let suggested = math.suggestedBudgets(for: period).filter { store.category(id: $0.key)?.kind == "expense" }
        return Form {
            Section {
                Toggle("Estimate it for me", isOn: $estimated)
                if estimated {
                    LabeledContent("Careful estimate", value: estimate.map(PlanText.money) ?? tr("No pay seen yet"))
                } else {
                    LabeledContent("I count on") { CurrencyTextField("$ 0", text: $incomeText).multilineTextAlignment(.trailing) }
                }
                Stepper("Paid up to \(earlyDays) day\(earlyDays == 1 ? "" : "s") early", value: $earlyDays, in: 0...10)
            } header: {
                Text("Income per period")
            } footer: {
                Text("Once your pay arrives, the real figure is used. Pay that lands a few days before a period starts, like before a holiday, counts for that period.")
            }

            Section {
                ForEach($rows) { $row in
                    LabeledContent {
                        CurrencyTextField("$ 0", text: $row.text).multilineTextAlignment(.trailing)
                    } label: {
                        Text(store.category(id: row.id)?.name ?? tr("Category"))
                    }
                }
                .onDelete { rows.remove(atOffsets: $0) }
                Button("Add a category") { adding = true }
                if !suggested.isEmpty {
                    Button(rows.isEmpty ? "Suggest from my last periods" : "Fill in the missing ones from my last periods") { suggest(suggested) }
                }
            } header: {
                Text("Budgets")
            } footer: {
                if let toSpend {
                    let rest = toSpend - assigned
                    Text(rest >= 0 ? "\(PlanText.money(rest)) of \(PlanText.money(toSpend)) without a budget."
                                   : "You assigned \(PlanText.money(-rest)) more than the \(PlanText.money(toSpend)) you have to spend.")
                        .foregroundStyle(rest >= 0 ? Color.secondary : AppColors.accent)
                }
            }

            if let error = store.errorMessage {
                Section { Text(error).foregroundStyle(AppColors.negative).font(AppTypography.caption) }
            }
        }
        .navigationTitle("Your Plan")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
            ToolbarItem(placement: .confirmationAction) {
                Button("Save") {
                    saving = true
                    Task {
                        if await store.savePlan(draft) { dismiss() }
                        saving = false
                    }
                }
                .disabled(saving || (!estimated && AmountInput.minorUnits(incomeText) == nil))
            }
        }
        .sheet(isPresented: $adding) {
            NavigationStack {
                CategoryPickerView(selectedId: nil, allowsNone: false) { picked in
                    if let picked, !rows.contains(where: { $0.id == picked.id }) { rows.append(Row(id: picked.id, text: "")) }
                }
            }
        }
    }

    /// Biggest first; what you already set stays as it is.
    private func suggest(_ amounts: [String: Int]) {
        withAnimation {
            for (id, minor) in amounts.sorted(by: { ($1.value, $0.key) < ($0.value, $1.key) }) {
                if let i = rows.firstIndex(where: { $0.id == id }) {
                    if rows[i].text.isEmpty { rows[i].text = CurrencyFormatting.text(minor: minor) }
                } else {
                    rows.append(Row(id: id, text: CurrencyFormatting.text(minor: minor)))
                }
            }
        }
    }
}
