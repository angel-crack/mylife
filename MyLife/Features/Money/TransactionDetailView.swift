//
//  TransactionDetailView.swift
//  MyLife
//
//  One transaction: pick its category, type a missing amount, rename it,
//  exclude it, or turn it into a rule for the next time.
//

import SwiftUI

struct TransactionDetailView: View {
    @Environment(MoneyStore.self) private var store
    let transactionId: String

    @State private var amountText = ""
    @State private var direction = "out"
    @State private var alias = ""
    @State private var note = ""
    @State private var creatingRule = false
    @FocusState private var focused: Field?

    private enum Field { case amount, alias, note }

    var body: some View {
        if let t = store.transaction(id: transactionId) {
            content(t)
        } else {
            EmptyStateView(symbolName: "questionmark.circle", title: "Not found", message: "This transaction is no longer here.")
        }
    }

    private func content(_ t: RemoteTransaction) -> some View {
        Form {
            Section {
                VStack(spacing: AppSpacing.sm) {
                    if let category = store.category(id: t.categoryId) {
                        CategoryBadge(category, size: 52)
                    } else {
                        CategoryBadge(icon: t.isMissingAmount ? "exclamationmark" : "circle.dashed", tint: t.isMissingAmount ? AppColors.warning : .gray, size: 52)
                    }
                    Text(t.amountText ?? "No amount")
                        .font(.system(.largeTitle, design: .rounded).weight(.bold).monospacedDigit())
                        .foregroundStyle(t.isMissingAmount ? AppColors.warning : (t.isOutgoing ? AppColors.primaryText : AppColors.positive))
                        .strikethrough(t.excluded)
                    Text(t.title).font(AppTypography.headline).multilineTextAlignment(.center)
                    Text(t.date.formatted(date: .complete, time: .shortened))
                        .font(AppTypography.caption)
                        .foregroundStyle(AppColors.secondaryText)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, AppSpacing.sm)
            }

            if t.isMissingAmount {
                Section {
                    TextField("Amount", text: $amountText)
                        .keyboardType(.decimalPad)
                        .focused($focused, equals: .amount)
                        .font(AppTypography.body.monospacedDigit())
                    Picker("Direction", selection: $direction) {
                        Text("Money out").tag("out")
                        Text("Money in").tag("in")
                    }
                    .pickerStyle(.segmented)
                    Button("Save Amount") { Task { await saveAmount(t) } }
                        .disabled(minorUnits(amountText) == nil)
                } header: {
                    Text("Amount")
                } footer: {
                    Text(t.parsed ? "The bank didn't include the amount in this message." : "This message wasn't recognized; enter what it was for.")
                }
            }

            Section {
                NavigationLink {
                    CategoryPickerView(selectedId: t.categoryId, preferredKind: t.isOutgoing ? "expense" : "income") { picked in
                        let category: TransactionEdit.Category = if let picked { .set(picked.id) } else { .clear }
                        Task { await store.update(t, TransactionEdit(category: category)) }
                    }
                } label: {
                    HStack {
                        Text("Category")
                        Spacer()
                        if let category = store.category(id: t.categoryId) {
                            Text(category.name).foregroundStyle(AppColors.secondaryText)
                        } else {
                            Text("Uncategorized").foregroundStyle(AppColors.secondaryText)
                        }
                    }
                }
                if t.categorySource == "rule", let rule = store.rules.first(where: { $0.id == t.ruleId }) {
                    Label("Set by rule: \(rule.summary)", systemImage: "wand.and.stars")
                        .font(AppTypography.caption)
                        .foregroundStyle(AppColors.secondaryText)
                }
                Button { creatingRule = true } label: {
                    Label("Create Rule…", systemImage: "wand.and.stars")
                }
            } footer: {
                Text("A rule puts future transactions like this one in a category automatically.")
            }

            Section {
                TextField("Name (shown instead of \(t.merchant ?? "the merchant"))", text: $alias)
                    .focused($focused, equals: .alias)
                    .submitLabel(.done)
                    .onSubmit { Task { await saveText(t) } }
                TextField("Note", text: $note, axis: .vertical)
                    .focused($focused, equals: .note)
                    .lineLimit(1...4)
                Toggle("Exclude from totals", isOn: Binding(
                    get: { t.excluded },
                    set: { value in Task { await store.update(t, TransactionEdit(excluded: value)) } }
                ))
            } footer: {
                Text("Exclude transfers between your own accounts so they don't count as spending.")
            }

            Section("Message") {
                Text(t.body)
                    .font(AppTypography.subheadline)
                    .textSelection(.enabled)
                detailRow("From", t.sender ?? t.source.uppercased())
                if let institution = t.institution { detailRow("Bank", institution) }
                if let last4 = t.instrumentLast4 { detailRow(t.instrumentType == "account" ? "Account" : "Card", "•••\(last4.suffix(4))") }
                if let counterparty = t.counterpartyAccount { detailRow("To", counterparty) }
                detailRow("Received", t.receivedAt.formatted(date: .abbreviated, time: .shortened))
            }

            if let error = store.errorMessage {
                Section { Text(error).foregroundStyle(AppColors.negative).font(AppTypography.caption) }
            }
        }
        .navigationTitle(t.title)
        .navigationBarTitleDisplayMode(.inline)
        .onAppear {
            alias = t.merchantAlias ?? ""
            note = t.note ?? ""
            direction = t.direction ?? (t.kind == "transfer_in" || t.kind == "income" ? "in" : "out")
        }
        .onChange(of: focused) { old, _ in
            if old == .alias || old == .note { Task { await saveText(t) } }
        }
        .toolbar {
            ToolbarItemGroup(placement: .keyboard) {
                Spacer()
                Button("Done") { focused = nil }
            }
        }
        .sheet(isPresented: $creatingRule) {
            NavigationStack { RuleEditorView(from: t, categoryId: t.categoryId) }
        }
    }

    private func detailRow(_ label: String, _ value: String) -> some View {
        HStack {
            Text(label).foregroundStyle(AppColors.secondaryText)
            Spacer()
            Text(value).multilineTextAlignment(.trailing)
        }
        .font(AppTypography.subheadline)
    }

    /// "2.500.000", "2,500,000.50" or "2500000" → minor units, same rules as the server.
    private func minorUnits(_ text: String) -> Int? {
        let s = text.filter { $0.isNumber || $0 == "." || $0 == "," }
        guard let lastDigit = s.last, lastDigit.isNumber else { return nil }
        let separators = s.indices.filter { s[$0] == "." || s[$0] == "," }
        var whole = s, cents = "00"
        if let last = separators.last {
            let tail = s[s.index(after: last)...]
            if tail.count <= 2 {
                whole = String(s[..<last])
                cents = String(tail).padding(toLength: 2, withPad: "0", startingAt: 0)
            }
        }
        guard let units = Int(whole.filter(\.isNumber).isEmpty ? "0" : whole.filter(\.isNumber)), let c = Int(cents) else { return nil }
        let value = units * 100 + c
        return value > 0 ? value : nil
    }

    private func saveAmount(_ t: RemoteTransaction) async {
        guard let minor = minorUnits(amountText) else { return }
        focused = nil
        if await store.update(t, TransactionEdit(amountMinor: minor, direction: direction)) { amountText = "" }
    }

    private func saveText(_ t: RemoteTransaction) async {
        let a = alias.trimmingCharacters(in: .whitespaces), n = note.trimmingCharacters(in: .whitespacesAndNewlines)
        var edit = TransactionEdit()
        if a != (t.merchantAlias ?? "") { edit.merchantAlias = .some(a.isEmpty ? nil : a) }
        if n != (t.note ?? "") { edit.note = .some(n.isEmpty ? nil : n) }
        guard edit.merchantAlias != nil || edit.note != nil else { return }
        await store.update(t, edit)
    }
}
