//
//  FixedExpensesView.swift
//  MyLife
//
//  Fixed expenses for one budget period: what's paid (and with which
//  transaction) and what's still pending. A rule linked to a fixed expense
//  marks it paid automatically; here you can also link a transaction by hand.
//

import SwiftUI

/// Summary on the Movements tab: "3 of 5 paid · $X pending".
struct FixedExpensesCard: View {
    @Environment(MoneyStore.self) private var store
    let period: BudgetPeriod

    var body: some View {
        let status = store.fixedStatus(in: period)
        if !status.isEmpty {
            let complete = status.filter(\.isComplete).count
            let budget = status.reduce(Decimal(0)) { $0 + $1.expense.amount }
            let spent = status.reduce(Decimal(0)) { $0 + $1.spent }
            let remaining = status.reduce(Decimal(0)) { $0 + $1.remaining }
            let over = status.filter(\.isOver).count
            NavigationLink { FixedExpensesView(period: period) } label: {
                HStack(spacing: AppSpacing.md) {
                    ProgressRing(progress: budget > 0 ? NSDecimalNumber(decimal: spent / budget).doubleValue : 0,
                                 tint: over > 0 ? AppColors.negative : .mint, lineWidth: 4)
                        .frame(width: 34, height: 34)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Fixed expenses · \(complete) of \(status.count) complete")
                            .font(AppTypography.subheadline.weight(.semibold))
                            .foregroundStyle(AppColors.primaryText)
                        Text(remaining > 0 ? "\(MoneyStore.format(remaining, currency: "COP")) left of \(MoneyStore.format(budget, currency: "COP"))" : "All complete")
                            .font(AppTypography.caption)
                            .foregroundStyle(remaining > 0 ? AppColors.warning : AppColors.positive)
                        if over > 0 {
                            Text("\(over) over budget").font(AppTypography.caption).foregroundStyle(AppColors.negative)
                        }
                    }
                }
            }
        }
    }
}

struct FixedExpensesView: View {
    @Environment(MoneyStore.self) private var store
    let period: BudgetPeriod
    @State private var editing: FixedExpense?
    @State private var creating = false
    @State private var linking: FixedExpense?

    var body: some View {
        let status = store.fixedStatus(in: period)
        List {
            Section {
                let total = status.reduce(Decimal(0)) { $0 + $1.expense.amount }
                let spent = status.reduce(Decimal(0)) { $0 + $1.spent }
                LabeledContent("Budgeted", value: MoneyStore.format(total, currency: "COP"))
                LabeledContent("Spent", value: MoneyStore.format(spent, currency: "COP"))
                LabeledContent("Left", value: MoneyStore.format(status.reduce(Decimal(0)) { $0 + $1.remaining }, currency: "COP"))
            } header: {
                Text("\(period.title()) · \(period.rangeText())")
            }

            if status.isEmpty {
                Section {
                    Text("Add the things you pay every period (rent, internet, gym…). Then create a rule from one of those payments and link it, so it's marked paid on its own next time.")
                        .font(AppTypography.subheadline)
                        .foregroundStyle(AppColors.secondaryText)
                }
            }

            ForEach(status) { item in
                Section {
                    Button { editing = item.expense } label: { row(item) }
                    ForEach(item.payments.sorted { $0.date < $1.date }) { t in
                        NavigationLink { TransactionDetailView(transactionId: t.id) } label: {
                            HStack {
                                Image(systemName: "checkmark.circle.fill").foregroundStyle(AppColors.positive)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(t.title).font(AppTypography.subheadline).lineLimit(1)
                                    Text(t.date.formatted(date: .abbreviated, time: .shortened)).font(.caption2).foregroundStyle(AppColors.secondaryText)
                                }
                                Spacer()
                                Text(t.amountText ?? "").font(AppTypography.subheadline.monospacedDigit())
                            }
                        }
                        .swipeActions {
                            Button("Unlink") { Task { await store.update(t, TransactionEdit(fixedExpense: .clear)) } }.tint(.orange)
                        }
                    }
                    Button { linking = item.expense } label: {
                        Label(item.payments.isEmpty ? "Link a payment…" : "Link another payment…", systemImage: "link")
                    }
                    let rules = store.rules(paying: item.expense)
                    if !rules.isEmpty {
                        Label("\(rules.count) rule\(rules.count == 1 ? "" : "s") add here: \(rules.map(\.summary).joined(separator: "; "))", systemImage: "wand.and.stars")
                            .font(AppTypography.caption)
                            .foregroundStyle(AppColors.secondaryText)
                            .lineLimit(3)
                    }
                }
            }
        }
        .navigationTitle("Fixed Expenses")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar { ToolbarItem(placement: .primaryAction) { Button { creating = true } label: { Image(systemName: "plus") } } }
        .sheet(isPresented: $creating) { NavigationStack { FixedExpenseEditor(expense: nil) } }
        .sheet(item: $editing) { e in NavigationStack { FixedExpenseEditor(expense: e) } }
        .sheet(item: $linking) { e in NavigationStack { LinkPaymentView(expense: e, period: period) } }
    }

    private func row(_ item: MoneyStore.FixedStatus) -> some View {
        VStack(alignment: .leading, spacing: AppSpacing.xs) {
            HStack(spacing: AppSpacing.md) {
                if let category = store.category(id: item.expense.categoryId) {
                    CategoryBadge(category)
                } else {
                    CategoryBadge(icon: "pin.fill", tint: .mint)
                }
                VStack(alignment: .leading, spacing: 2) {
                    Text(item.expense.name).font(AppTypography.headline).foregroundStyle(AppColors.primaryText)
                    Text(statusText(item))
                        .font(AppTypography.caption)
                        .foregroundStyle(item.isOver ? AppColors.negative : (item.isComplete ? AppColors.positive : AppColors.secondaryText))
                }
                Spacer()
                VStack(alignment: .trailing, spacing: 1) {
                    Text(MoneyStore.format(item.spent, currency: "COP"))
                        .font(AppTypography.subheadline.weight(.semibold).monospacedDigit())
                        .foregroundStyle(AppColors.primaryText)
                    Text("of \(MoneyStore.format(item.expense.amount, currency: "COP"))")
                        .font(.caption2.monospacedDigit())
                        .foregroundStyle(AppColors.secondaryText)
                }
            }
            ProgressView(value: min(item.progress, 1))
                .tint(item.isOver ? AppColors.negative : (item.isComplete ? AppColors.positive : .mint))
        }
    }

    private func statusText(_ item: MoneyStore.FixedStatus) -> String {
        if item.isOver { return tr("Over budget by \(MoneyStore.format(item.overBy, currency: "COP"))") }
        if item.isComplete { return tr("Complete · \(item.payments.count) payment\(item.payments.count == 1 ? "" : "s")") }
        var parts: [String] = []
        parts.append(tr("\(MoneyStore.format(item.remaining, currency: "COP")) left"))
        if !item.payments.isEmpty { parts.append(tr("\(item.payments.count) payment\(item.payments.count == 1 ? "" : "s")")) }
        if item.payments.isEmpty, let day = item.expense.dueDay { parts.append(tr("due around day \(day)")) }
        return parts.joined(separator: " · ")
    }
}

/// Pick the transaction that paid a fixed expense; closest amount first.
private struct LinkPaymentView: View {
    @Environment(MoneyStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    let expense: FixedExpense
    let period: BudgetPeriod

    /// What's left of the budget this period (or the whole amount before any payment).
    private var target: Int {
        let status = store.fixedStatus(in: period).first { $0.expense.id == expense.id }
        let left = status.map { NSDecimalNumber(decimal: $0.remaining * 100).intValue } ?? expense.amountMinor
        return left > 0 ? left : expense.amountMinor
    }

    var body: some View {
        let candidates = store.transactions
            .filter { $0.isOutgoing && $0.amountMinor != nil && $0.date >= period.start && $0.date < period.end && $0.fixedExpenseId == nil }
            .sorted { abs(($0.amountMinor ?? 0) - target) < abs(($1.amountMinor ?? 0) - target) }
        List {
            Section {
                ForEach(candidates.prefix(40)) { t in
                    Button {
                        Task {
                            await store.update(t, TransactionEdit(fixedExpense: .set(expense.id)))
                            dismiss()
                        }
                    } label: {
                        TransactionRow(transaction: t, category: store.category(id: t.categoryId))
                    }
                }
            } footer: {
                Text("Closest to \(MoneyStore.format(Decimal(target) / 100, currency: "COP")) (what's left) first. Each one you link adds up. To link future ones automatically, create a rule from a payment (one per store if needed) and choose this fixed expense.")
            }
        }
        .navigationTitle("Add to \(expense.name)")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } } }
    }
}

struct FixedExpenseEditor: View {
    @Environment(MoneyStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    let expense: FixedExpense?

    @State private var name: String
    @State private var amountText: String
    @State private var categoryId: String?
    @State private var hasDueDay: Bool
    @State private var dueDay: Int
    @State private var active: Bool
    @State private var confirmDelete = false

    init(expense: FixedExpense?) {
        self.expense = expense
        _name = State(initialValue: expense?.name ?? "")
        _amountText = State(initialValue: expense.map { CurrencyFormatting.text(minor: $0.amountMinor) } ?? "")
        _categoryId = State(initialValue: expense?.categoryId)
        _hasDueDay = State(initialValue: expense?.dueDay != nil)
        _dueDay = State(initialValue: expense?.dueDay ?? 1)
        _active = State(initialValue: expense?.active ?? true)
    }

    var body: some View {
        Form {
            Section {
                TextField("Name (Rent, Internet, Gym…)", text: $name)
                LabeledContent("Amount per period") {
                    CurrencyTextField("$ 0", text: $amountText).multilineTextAlignment(.trailing)
                }
                NavigationLink {
                    CategoryPickerView(selectedId: categoryId) { categoryId = $0?.id }
                } label: {
                    LabeledContent("Category", value: store.category(id: categoryId)?.name ?? tr("None"))
                }
            }
            Section {
                Toggle("Usual due day", isOn: $hasDueDay)
                if hasDueDay { Stepper("Day \(dueDay)", value: $dueDay, in: 1...31) }
                Toggle("Active", isOn: $active)
            } footer: {
                Text("Turn off Active to stop expecting it (e.g. a subscription you cancelled) without losing its history.")
            }
            if let expense {
                Section {
                    Button("Delete Fixed Expense", role: .destructive) { confirmDelete = true }
                } footer: {
                    Text("Its rules and payments stay; they're just no longer linked to it.")
                }
                .confirmationDialog("Delete “\(expense.name)”?", isPresented: $confirmDelete, titleVisibility: .visible) {
                    Button("Delete", role: .destructive) {
                        Task {
                            await store.deleteFixedExpense(expense)
                            dismiss()
                        }
                    }
                }
            }
            if let error = store.errorMessage {
                Section { Text(error).foregroundStyle(AppColors.negative).font(AppTypography.caption) }
            }
        }
        .navigationTitle(expense == nil ? "New Fixed Expense" : "Edit Fixed Expense")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
            ToolbarItem(placement: .confirmationAction) {
                Button("Save") {
                    guard let minor = AmountInput.minorUnits(amountText) else { return }
                    let draft = FixedExpenseDraft(name: name.trimmingCharacters(in: .whitespaces), amountMinor: minor, categoryId: categoryId,
                                                  dueDay: hasDueDay ? dueDay : nil, active: active)
                    Task { if await store.saveFixedExpense(id: expense?.id, draft) { dismiss() } }
                }
                .disabled(name.trimmingCharacters(in: .whitespaces).isEmpty || AmountInput.minorUnits(amountText) == nil)
            }
        }
    }
}
