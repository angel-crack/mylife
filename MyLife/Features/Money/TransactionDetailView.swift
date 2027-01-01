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
    @State private var confirmDelete = false
    @State private var cashDescription = ""
    @State private var cashDate = Date()
    @State private var splitting = false
    @State private var addingDebt = false
    @State private var payingPerson: Person?
    @FocusState private var focused: Field?
    @Environment(\.dismiss) private var dismiss

    private enum Field { case amount, alias, note, description }

    var body: some View {
        if let t = store.transaction(id: transactionId) {
            content(t)
        } else {
            EmptyStateView(symbolName: "questionmark.circle", title: tr("Not found"), message: tr("This transaction is no longer here."))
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
                    Text(t.amountText ?? tr("No amount"))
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

            if let group = store.duplicateGroup(for: t) {
                Section {
                    Label("Possible duplicate of \(group.transactions.count - 1) other message\(group.transactions.count == 2 ? "" : "s") with the same amount, seconds apart.", systemImage: "link")
                        .foregroundStyle(AppColors.warning)
                    Button("Keep this one, remove the others") { Task { await store.resolve(group, keep: t) } }
                    Button("Not duplicates") { Task { await store.resolve(group, keep: nil) } }
                }
                .font(AppTypography.subheadline)
            }

            if t.isManual {
                Section {
                    TextField("Description", text: $cashDescription)
                        .focused($focused, equals: .description)
                        .submitLabel(.done)
                        .onSubmit { Task { await saveCash(t) } }
                    CurrencyTextField(t.amountMinor.map { CurrencyFormatting.text(minor: $0) } ?? "$ 0", text: $amountText)
                        .focused($focused, equals: .amount)
                        .font(AppTypography.body.monospacedDigit())
                    Picker("Direction", selection: $direction) {
                        Text("Paid").tag("out")
                        Text("Received").tag("in")
                    }
                    .pickerStyle(.segmented)
                    DatePicker("When", selection: $cashDate, in: ...Date())
                    Button("Save Changes") { Task { await saveCash(t) } }
                } header: {
                    Text("Cash entry")
                } footer: {
                    Text("Leave the amount empty to keep \(t.amountText ?? tr("the current one")).")
                }
            } else if t.isMissingAmount {
                Section {
                    CurrencyTextField("$ 0", text: $amountText)
                        .focused($focused, equals: .amount)
                        .font(AppTypography.body.monospacedDigit())
                    Picker("Direction", selection: $direction) {
                        Text("Money out").tag("out")
                        Text("Money in").tag("in")
                    }
                    .pickerStyle(.segmented)
                    Button("Save Amount") { Task { await saveAmount(t) } }
                        .disabled(AmountInput.minorUnits(amountText) == nil)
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
                if !store.wallets.isEmpty {
                    Picker(selection: Binding(
                        get: { t.walletId },
                        set: { id in
                            let w: TransactionEdit.Category = if let id { .set(id) } else { .clear }
                            Task { await store.update(t, TransactionEdit(wallet: w)) }
                        }
                    )) {
                        Text(store.wallet(id: store.walletId(for: t)).map { "Automatic (\($0.name))" } ?? "Automatic (none)").tag(String?.none)
                        ForEach(store.wallets) { w in Text(w.name).tag(Optional(w.id)) }
                    } label: {
                        Label("Wallet", systemImage: "wallet.bifold")
                    }
                }
                if t.isOutgoing, !store.fixedExpenses.isEmpty {
                    Picker(selection: Binding(
                        get: { t.fixedExpenseId },
                        set: { id in
                            let link: TransactionEdit.Category = if let id { .set(id) } else { .clear }
                            Task { await store.update(t, TransactionEdit(fixedExpense: link)) }
                        }
                    )) {
                        Text("None").tag(String?.none)
                        ForEach(store.fixedExpenses.filter { $0.active || $0.id == t.fixedExpenseId }) { e in Text(e.name).tag(Optional(e.id)) }
                    } label: {
                        Label("Pays fixed expense", systemImage: "pin")
                    }
                }
                let projects = (store.projects ?? []).filter { $0.isOpen || $0.id == t.projectId }
                if !projects.isEmpty {
                    Picker(selection: Binding(
                        get: { t.projectId },
                        set: { id in
                            let link: TransactionEdit.Category = if let id { .set(id) } else { .clear }
                            Task { await store.update(t, TransactionEdit(project: link)) }
                        }
                    )) {
                        Text("None").tag(String?.none)
                        ForEach(projects) { p in Text(p.name).tag(Optional(p.id)) }
                    } label: {
                        Label(t.isOutgoing ? "Paid from project" : "Money back to project", systemImage: "target")
                    }
                }
            } footer: {
                Text("A rule puts future transactions like this one in a category automatically.")
            }

            WhereaboutsSection(date: t.date, title: t.title, transactionId: t.id, amount: t.amountText)

            if t.amountMinor != nil { linksSection(t) }

            Section {
                if !t.isManual {
                    TextField("Name (shown instead of \(t.merchant ?? tr("the merchant")))", text: $alias)
                        .focused($focused, equals: .alias)
                        .submitLabel(.done)
                        .onSubmit { Task { await saveText(t) } }
                }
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

            if !t.isManual { messageSection(t) }

            Section {
                Button("Delete", role: .destructive) { confirmDelete = true }
            } footer: {
                Text(t.isManual ? "You can undo this right after." : "The same bank message won't be added again. You can undo this right after.")
            }

            if let error = store.errorMessage {
                Section { Text(error).foregroundStyle(AppColors.negative).font(AppTypography.caption) }
            }
        }
        .navigationTitle(t.title)
        .navigationBarTitleDisplayMode(.inline)
        .confirmationDialog("Delete “\(t.title)”?", isPresented: $confirmDelete, titleVisibility: .visible) {
            Button("Delete", role: .destructive) {
                Task {
                    await store.delete(t)
                    dismiss()
                }
            }
        }
        .onAppear {
            alias = t.merchantAlias ?? ""
            note = t.note ?? ""
            direction = t.direction ?? (t.kind == "transfer_in" || t.kind == "income" ? "in" : "out")
            cashDescription = t.merchant ?? ""
            cashDate = t.date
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
        .sheet(isPresented: $splitting) { NavigationStack { SplitView(transaction: t) } }
        .sheet(isPresented: $addingDebt) {
            NavigationStack { DebtEditor(personId: nil, direction: t.isOutgoing ? .owedToMe : .iOwe, transaction: t) }
        }
        .sheet(item: $payingPerson) { p in
            NavigationStack { PaymentView(target: .person(p, t.isOutgoing ? .iOwe : .owedToMe), transaction: t) }
        }
    }

    /// Money moved between your wallets, and debts with people.
    @ViewBuilder
    private func linksSection(_ t: RemoteTransaction) -> some View {
        let own = store.walletId(for: t)
        let others = store.wallets.filter { $0.id != own }
        let linked = store.debts(for: t)
        Section {
            if t.transferWalletId == nil, let card = store.looksLikeCardPayment(t) {
                Button {
                    Task { await store.update(t, TransactionEdit(transferWallet: .set(card.id))) }
                } label: {
                    Label("Looks like paying \(card.name). Link it", systemImage: "sparkles")
                }
            }
            if !others.isEmpty {
                Picker(selection: Binding(
                    get: { t.transferWalletId },
                    set: { id in
                        let link: TransactionEdit.Category = if let id { .set(id) } else { .clear }
                        Task { await store.update(t, TransactionEdit(transferWallet: link)) }
                    }
                )) {
                    Text("None").tag(String?.none)
                    ForEach(others) { w in Text(w.name).tag(Optional(w.id)) }
                } label: {
                    Label(t.isOutgoing ? "Moves money to" : "Came from", systemImage: "arrow.left.arrow.right")
                }
            }

            ForEach(linked.shares) { d in
                NavigationLink { DebtDetailView(debtId: d.id) } label: {
                    Label(debtText(d),
                          systemImage: "person.2")
                }
            }
            ForEach(linked.payments, id: \.payment.id) { item in
                NavigationLink { DebtDetailView(debtId: item.debt.id) } label: {
                    Label("Pays \(cop(item.payment.amount)) of “\(item.debt.description)” · \(store.person(id: item.debt.personId)?.name ?? "")",
                          systemImage: "checkmark.circle")
                }
            }
            if linked.payments.isEmpty, let p = store.suggestedPayer(for: t) {
                Button { payingPerson = p } label: {
                    Label(t.isOutgoing ? "Looks like paying \(p.name) back. Link it" : "Looks like \(p.name) paying you back. Link it", systemImage: "sparkles")
                }
            }
            if t.transferWalletId == nil {
                Menu {
                    if t.isOutgoing {
                        Button { splitting = true } label: { Label("Split with People…", systemImage: "person.3") }
                    }
                    Button { addingDebt = true } label: {
                        Label(t.isOutgoing ? "Someone Owes Me Part…" : "I Owe Someone for This…", systemImage: "person.badge.plus")
                    }
                    if !store.people.isEmpty {
                        Menu(t.isOutgoing ? "Payment to…" : "Payment from…") {
                            ForEach(store.people) { p in Button(p.name) { payingPerson = p } }
                        }
                    }
                } label: {
                    Label("Debts…", systemImage: "person.2.circle")
                }
            }
        } header: {
            Text("Wallets & people")
        } footer: {
            Text(t.transferWalletId != nil
                 ? "Moving your own money (like paying a card) isn't counted as spending."
                 : t.isOutgoing ? "Paying a credit card or withdrawing cash? Set where the money went. Shared it? Split it with people."
                               : "Someone paying you back? Link it to their debt so it isn't counted as income.")
        }
    }

    private func messageSection(_ t: RemoteTransaction) -> some View {
            Section("Message") {
                Text(t.body)
                    .font(AppTypography.subheadline)
                    .textSelection(.enabled)
                detailRow(tr("From"), t.sender ?? t.source.uppercased())
                if let institution = t.institution { detailRow(tr("Bank"), institution) }
                if let last4 = t.instrumentLast4 { detailRow(t.instrumentType == "account" ? tr("Account") : tr("Card"), "•••\(last4.suffix(4))") }
                if let counterparty = t.counterpartyAccount { detailRow(tr("To"), counterparty) }
                detailRow("Received", t.receivedAt.formatted(date: .abbreviated, time: .shortened))
            }
    }

    private func debtText(_ d: Debt) -> String {
        let name = store.person(id: d.personId)?.name ?? tr("Someone")
        return (d.direction == .owedToMe ? tr("\(name) owes you \(cop(d.remaining))") : tr("You owe \(name) \(cop(d.remaining))")) + (d.settled ? tr(" · settled") : "")
    }

    private func detailRow(_ label: String, _ value: String) -> some View {
        HStack {
            Text(label).foregroundStyle(AppColors.secondaryText)
            Spacer()
            Text(value).multilineTextAlignment(.trailing)
        }
        .font(AppTypography.subheadline)
    }

    private func saveAmount(_ t: RemoteTransaction) async {
        guard let minor = AmountInput.minorUnits(amountText) else { return }
        focused = nil
        if await store.update(t, TransactionEdit(amountMinor: minor, direction: direction)) { amountText = "" }
    }

    private func saveCash(_ t: RemoteTransaction) async {
        focused = nil
        var edit = TransactionEdit()
        let description = cashDescription.trimmingCharacters(in: .whitespaces)
        if !description.isEmpty, description != t.merchant { edit.description = description }
        if let minor = AmountInput.minorUnits(amountText), minor != t.amountMinor { edit.amountMinor = minor }
        if direction != t.direction { edit.direction = direction }
        if abs(cashDate.timeIntervalSince(t.date)) > 30 { edit.occurredAt = cashDate }
        guard edit.description != nil || edit.amountMinor != nil || edit.direction != nil || edit.occurredAt != nil else { return }
        if await store.update(t, edit) { amountText = "" }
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
