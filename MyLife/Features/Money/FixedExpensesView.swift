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
            let paid = status.filter(\.isPaid)
            let pending = status.filter { !$0.isPaid }.reduce(Decimal(0)) { $0 + $1.expense.amount }
            NavigationLink { FixedExpensesView(period: period) } label: {
                HStack(spacing: AppSpacing.md) {
                    ProgressRing(progress: Double(paid.count) / Double(status.count), tint: .mint, lineWidth: 4)
                        .frame(width: 34, height: 34)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Fixed expenses · \(paid.count) of \(status.count) paid")
                            .font(AppTypography.subheadline.weight(.semibold))
                            .foregroundStyle(AppColors.primaryText)
                        Text(pending > 0 ? "\(MoneyStore.format(pending, currency: "COP")) still to pay" : "All paid this period")
                            .font(AppTypography.caption)
                            .foregroundStyle(pending > 0 ? AppColors.warning : AppColors.positive)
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
                let paid = status.filter(\.isPaid).reduce(Decimal(0)) { $0 + $1.paidAmount }
                LabeledContent("Budgeted", value: MoneyStore.format(total, currency: "COP"))
                LabeledContent("Paid", value: MoneyStore.format(paid, currency: "COP"))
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
                    if item.isPaid {
                        ForEach(item.payments) { t in
                            HStack {
                                Image(systemName: "checkmark.circle.fill").foregroundStyle(AppColors.positive)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(t.title).font(AppTypography.subheadline).lineLimit(1)
                                    Text(t.date.formatted(date: .abbreviated, time: .shortened)).font(.caption2).foregroundStyle(AppColors.secondaryText)
                                }
                                Spacer()
                                Text(t.amountText ?? "").font(AppTypography.subheadline.monospacedDigit())
                            }
                            .swipeActions {
                                Button("Unlink") { Task { await store.update(t, TransactionEdit(fixedExpense: .clear)) } }.tint(.orange)
                            }
                        }
                    } else {
                        Button { linking = item.expense } label: { Label("Link a payment…", systemImage: "link") }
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
        HStack(spacing: AppSpacing.md) {
            if let category = store.category(id: item.expense.categoryId) {
                CategoryBadge(category)
            } else {
                CategoryBadge(icon: "pin.fill", tint: .mint)
            }
            VStack(alignment: .leading, spacing: 2) {
                Text(item.expense.name).font(AppTypography.headline).foregroundStyle(AppColors.primaryText)
                Text(dueText(item))
                    .font(AppTypography.caption)
                    .foregroundStyle(item.isPaid ? AppColors.positive : AppColors.secondaryText)
            }
            Spacer()
            Text(MoneyStore.format(item.expense.amount, currency: "COP"))
                .font(AppTypography.subheadline.weight(.semibold).monospacedDigit())
                .foregroundStyle(AppColors.primaryText)
        }
    }

    private func dueText(_ item: MoneyStore.FixedStatus) -> String {
        if item.isPaid { return "Paid" }
        guard let day = item.expense.dueDay else { return "Pending" }
        return "Pending · due around day \(day)"
    }
}

/// Pick the transaction that paid a fixed expense; closest amount first.
private struct LinkPaymentView: View {
    @Environment(MoneyStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    let expense: FixedExpense
    let period: BudgetPeriod

    var body: some View {
        let candidates = store.transactions
            .filter { $0.isOutgoing && $0.amountMinor != nil && $0.date >= period.start && $0.date < period.end && $0.fixedExpenseId == nil }
            .sorted { abs(($0.amountMinor ?? 0) - expense.amountMinor) < abs(($1.amountMinor ?? 0) - expense.amountMinor) }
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
                Text("Closest to \(MoneyStore.format(expense.amount, currency: "COP")) first. To link future payments automatically, create a rule from one and choose this fixed expense.")
            }
        }
        .navigationTitle("Paid \(expense.name) with…")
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
                    LabeledContent("Category", value: store.category(id: categoryId)?.name ?? "None")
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
