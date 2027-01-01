//
//  DebtsView.swift
//  MyLife
//
//  Debts with people: what they owe you (a share of something you paid) and
//  what you owe them. Payments back are linked to the movement that carried
//  the money, and one payment can cover several debts, oldest first.
//

import SwiftUI

extension Person {
    var tint: Color { (CategoryColor(rawValue: color) ?? .blue).color }
}

struct PersonAvatar: View {
    let person: Person
    var size: CGFloat = 36

    var body: some View {
        Text(person.initials)
            .font(.system(size: size * (person.emoji == nil ? 0.42 : 0.55), weight: .semibold, design: .rounded))
            .foregroundStyle(.white)
            .frame(width: size, height: size)
            .background(person.tint.gradient, in: Circle())
    }
}

struct DebtsView: View {
    @Environment(MoneyStore.self) private var store
    @State private var addingPerson = false
    @State private var showSettled = false

    var body: some View {
        let people = store.people.map { ($0, store.net(for: $0)) }
        let owesMe = people.filter { $0.1 > 0 }.sorted { $0.1 > $1.1 }
        let iOwe = people.filter { $0.1 < 0 }.sorted { $0.1 < $1.1 }
        let even = people.filter { $0.1 == 0 }
        List {
            Section {
                HStack {
                    total(tr("Owed to you"), store.totalOwedToMe, AppColors.positive)
                    Divider()
                    total("You owe", store.totalIOwe, AppColors.negative)
                }
                .padding(.vertical, AppSpacing.xs)
            }
            if store.people.isEmpty {
                Section {
                    Text("Add the people you share expenses with. Then, from any movement, split it with them or mark it as a payment back.")
                        .foregroundStyle(AppColors.secondaryText)
                    Button { addingPerson = true } label: { Label("Add Person", systemImage: "person.badge.plus") }
                }
            }
            if !owesMe.isEmpty {
                Section("Owe you") { ForEach(owesMe, id: \.0.id) { row($0.0, $0.1) } }
            }
            if !iOwe.isEmpty {
                Section("You owe") { ForEach(iOwe, id: \.0.id) { row($0.0, $0.1) } }
            }
            if !even.isEmpty {
                Section("Even") { ForEach(even, id: \.0.id) { row($0.0, $0.1) } }
            }
        }
        .navigationTitle("Debts")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button { addingPerson = true } label: { Image(systemName: "person.badge.plus") }
            }
        }
        .sheet(isPresented: $addingPerson) {
            NavigationStack { PersonEditor(person: nil) }
        }
    }

    private func total(_ title: String, _ amount: Decimal, _ color: Color) -> some View {
        VStack(spacing: 2) {
            Text(cop(amount)).font(AppTypography.headline.monospacedDigit()).foregroundStyle(amount > 0 ? color : AppColors.primaryText)
            Text(title).font(AppTypography.caption).foregroundStyle(AppColors.secondaryText)
        }
        .frame(maxWidth: .infinity)
    }

    private func row(_ person: Person, _ net: Decimal) -> some View {
        NavigationLink { PersonDetailView(personId: person.id) } label: {
            HStack(spacing: AppSpacing.md) {
                PersonAvatar(person: person)
                VStack(alignment: .leading, spacing: 2) {
                    Text(person.name).font(AppTypography.headline)
                    let open = store.debts(of: person).filter { !$0.settled }.count
                    Text(open == 0 ? "All settled" : "\(open) open").font(AppTypography.caption).foregroundStyle(AppColors.secondaryText)
                }
                Spacer()
                if net != 0 {
                    Text(cop(abs(net)))
                        .font(AppTypography.subheadline.weight(.semibold).monospacedDigit())
                        .foregroundStyle(net > 0 ? AppColors.positive : AppColors.negative)
                }
            }
        }
    }
}

// MARK: Person

struct PersonDetailView: View {
    @Environment(MoneyStore.self) private var store
    let personId: String
    @State private var addingDebt: Debt.Direction?
    @State private var paying: Debt.Direction?
    @State private var editing = false

    var body: some View {
        if let person = store.person(id: personId) {
            content(person)
        } else {
            EmptyStateView(symbolName: "person.crop.circle.badge.questionmark", title: tr("Not found"), message: tr("This person was deleted."))
        }
    }

    private func content(_ person: Person) -> some View {
        let debts = store.debts(of: person)
        let net = store.net(for: person)
        return List {
            Section {
                VStack(spacing: AppSpacing.sm) {
                    PersonAvatar(person: person, size: 56)
                    Text(net == 0 ? "Even" : cop(abs(net)))
                        .font(.system(.largeTitle, design: .rounded).weight(.bold).monospacedDigit())
                        .foregroundStyle(net > 0 ? AppColors.positive : net < 0 ? AppColors.negative : AppColors.primaryText)
                    Text(net > 0 ? "\(person.name) owes you" : net < 0 ? "You owe \(person.name)" : "Nothing pending")
                        .font(AppTypography.subheadline)
                        .foregroundStyle(AppColors.secondaryText)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, AppSpacing.sm)
            }
            Section {
                Menu {
                    Button { addingDebt = .owedToMe } label: { Label("\(person.name) owes me…", systemImage: "arrow.down.left") }
                    Button { addingDebt = .iOwe } label: { Label("I owe \(person.name)…", systemImage: "arrow.up.right") }
                } label: {
                    Label("Add Debt", systemImage: "plus.circle")
                }
                if debts.contains(where: { $0.direction == .owedToMe && !$0.settled }) {
                    Button { paying = .owedToMe } label: { Label("\(person.name) paid me…", systemImage: "arrow.down.circle") }
                }
                if debts.contains(where: { $0.direction == .iOwe && !$0.settled }) {
                    Button { paying = .iOwe } label: { Label("I paid \(person.name)…", systemImage: "arrow.up.circle") }
                }
            }
            ForEach(Debt.Direction.allCases) { direction in
                let open = debts.filter { $0.direction == direction && !$0.settled }
                if !open.isEmpty {
                    Section(direction == .owedToMe ? "Owes you" : "You owe") {
                        ForEach(open) { DebtRow(debt: $0) }
                    }
                }
            }
            let settled = debts.filter(\.settled)
            if !settled.isEmpty {
                Section("Settled") {
                    ForEach(settled) { DebtRow(debt: $0).opacity(0.6) }
                }
            }
        }
        .navigationTitle(person.name)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar { ToolbarItem(placement: .primaryAction) { Button("Edit") { editing = true } } }
        .sheet(isPresented: $editing) { NavigationStack { PersonEditor(person: person) } }
        .sheet(item: $addingDebt) { direction in
            NavigationStack { DebtEditor(personId: person.id, direction: direction, transaction: nil) }
        }
        .sheet(item: $paying) { direction in
            NavigationStack { PaymentView(target: .person(person, direction)) }
        }
    }
}

struct DebtRow: View {
    @Environment(MoneyStore.self) private var store
    let debt: Debt

    var body: some View {
        NavigationLink { DebtDetailView(debtId: debt.id) } label: {
            VStack(alignment: .leading, spacing: 4) {
                HStack {
                    Text(debt.description).font(AppTypography.subheadline.weight(.semibold)).lineLimit(1)
                    Spacer()
                    Text(cop(debt.settled ? debt.amount : debt.remaining)).font(AppTypography.subheadline.monospacedDigit())
                }
                if debt.paidMinor > 0 && !debt.settled {
                    ProgressView(value: debt.progress).tint(debt.direction == .owedToMe ? AppColors.positive : AppColors.accent)
                }
                Text("\(debt.at.formatted(date: .abbreviated, time: .omitted))\(debt.paidMinor > 0 && !debt.settled ? tr(" · \(cop(debt.paid)) of \(cop(debt.amount)) paid") : "")\(debt.transactionId != nil ? tr(" · from a movement") : "")")
                    .font(.caption2)
                    .foregroundStyle(AppColors.secondaryText)
            }
        }
    }
}

struct PersonEditor: View {
    @Environment(MoneyStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    let person: Person?
    var onSave: ((Person) -> Void)?
    @State private var name = ""
    @State private var emoji = ""
    @State private var color = "blue"
    @State private var confirmDelete = false

    var body: some View {
        Form {
            Section {
                TextField("Name", text: $name)
                TextField("Emoji (optional)", text: $emoji)
                    .onChange(of: emoji) { _, new in if new.count > 1 { emoji = String(new.suffix(1)) } }
            }
            Section("Color") {
                LazyVGrid(columns: Array(repeating: GridItem(.flexible()), count: 6), spacing: AppSpacing.md) {
                    ForEach(CategoryColor.allCases) { token in
                        Circle().fill(token.color.gradient).frame(width: 30, height: 30)
                            .overlay { if token.rawValue == color { Image(systemName: "checkmark").font(.caption.bold()).foregroundStyle(.white) } }
                            .onTapGesture { color = token.rawValue }
                    }
                }
            }
            if let person {
                Section {
                    Button("Delete \(person.name)", role: .destructive) { confirmDelete = true }
                } footer: {
                    Text("Their debts are deleted too. Movements stay.")
                }
                .confirmationDialog("Delete \(person.name) and their debts?", isPresented: $confirmDelete, titleVisibility: .visible) {
                    Button("Delete", role: .destructive) { Task { await store.deletePerson(person); dismiss() } }
                }
            }
        }
        .navigationTitle(person == nil ? "New Person" : "Edit Person")
        .navigationBarTitleDisplayMode(.inline)
        .onAppear {
            if let person { (name, emoji, color) = (person.name, person.emoji ?? "", person.color) }
            else { color = CategoryColor.allCases.randomElement()?.rawValue ?? "blue" }
        }
        .toolbar {
            ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
            ToolbarItem(placement: .confirmationAction) {
                Button("Save") {
                    Task {
                        let e = emoji.trimmingCharacters(in: .whitespaces)
                        if let saved = await store.savePerson(id: person?.id, name: name.trimmingCharacters(in: .whitespaces), emoji: e.isEmpty ? nil : e, color: color) {
                            onSave?(saved)
                            dismiss()
                        }
                    }
                }
                .disabled(name.trimmingCharacters(in: .whitespaces).isEmpty)
            }
        }
    }
}

// MARK: Debt

struct DebtDetailView: View {
    @Environment(MoneyStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    let debtId: String
    @State private var paying = false
    @State private var editing = false
    @State private var confirmDelete = false

    var body: some View {
        if let debt = store.debts.first(where: { $0.id == debtId }) {
            List {
                Section {
                    VStack(spacing: AppSpacing.xs) {
                        Text(cop(debt.remaining))
                            .font(.system(.largeTitle, design: .rounded).weight(.bold).monospacedDigit())
                        Text(debt.settled ? "Settled" : "left of \(cop(debt.amount))").foregroundStyle(AppColors.secondaryText)
                        ProgressView(value: debt.progress).tint(debt.direction == .owedToMe ? AppColors.positive : AppColors.accent)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, AppSpacing.xs)
                    if let p = store.person(id: debt.personId) {
                        LabeledContent(debt.direction == .owedToMe ? "Owed by" : "Owed to", value: p.name)
                    }
                    LabeledContent("Date", value: debt.at.formatted(date: .abbreviated, time: .omitted))
                    if let id = debt.transactionId {
                        if store.transaction(id: id) != nil {
                            NavigationLink { TransactionDetailView(transactionId: id) } label: {
                                LabeledContent("From", value: store.transaction(id: id)?.title ?? tr("Movement"))
                            }
                        } else {
                            LabeledContent("From", value: tr("An older movement"))
                        }
                    }
                    if let note = debt.note { Text(note).font(AppTypography.subheadline) }
                }
                Section {
                    if debt.payments.isEmpty {
                        Text("No payments yet.").foregroundStyle(AppColors.secondaryText)
                    }
                    ForEach(debt.payments.sorted { $0.at > $1.at }) { p in
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(p.transactionId.flatMap { store.transaction(id: $0)?.title } ?? p.note ?? (p.transactionId == nil ? tr("Recorded by hand") : tr("Movement")))
                                    .font(AppTypography.subheadline)
                                Text(p.at.formatted(date: .abbreviated, time: .shortened)).font(.caption2).foregroundStyle(AppColors.secondaryText)
                            }
                            Spacer()
                            Text(cop(p.amount)).font(AppTypography.subheadline.monospacedDigit())
                        }
                        .swipeActions {
                            Button("Remove", role: .destructive) { Task { await store.removePayment(p, from: debt) } }
                        }
                    }
                    if !debt.settled {
                        Button { paying = true } label: { Label("Record Payment", systemImage: "plus.circle") }
                    }
                } header: {
                    Text("Payments")
                }
                Section {
                    Button("Delete Debt", role: .destructive) { confirmDelete = true }
                }
            }
            .navigationTitle(debt.description)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .primaryAction) { Button("Edit") { editing = true } } }
            .sheet(isPresented: $paying) { NavigationStack { PaymentView(target: .debt(debt)) } }
            .sheet(isPresented: $editing) { NavigationStack { DebtEditor(editing: debt) } }
            .confirmationDialog("Delete “\(debt.description)”?", isPresented: $confirmDelete, titleVisibility: .visible) {
                Button("Delete", role: .destructive) { Task { await store.deleteDebt(debt); dismiss() } }
            }
        } else {
            EmptyStateView(symbolName: "checkmark.circle", title: tr("Not found"), message: tr("This debt was deleted."))
        }
    }
}

/// A new debt (optionally a share of a movement) or editing one.
struct DebtEditor: View {
    @Environment(MoneyStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    private let existing: Debt?
    @State private var personId: String?
    @State private var direction: Debt.Direction
    @State private var transaction: RemoteTransaction?
    @State private var description = ""
    @State private var amountText = ""
    @State private var note = ""
    @State private var date = Date()
    @State private var pickingTransaction = false
    @State private var addingPerson = false

    init(personId: String?, direction: Debt.Direction, transaction: RemoteTransaction?) {
        existing = nil
        _personId = State(initialValue: personId)
        _direction = State(initialValue: direction)
        _transaction = State(initialValue: transaction)
    }

    init(editing debt: Debt) {
        existing = debt
        _personId = State(initialValue: debt.personId)
        _direction = State(initialValue: debt.direction)
        _description = State(initialValue: debt.description)
        _amountText = State(initialValue: CurrencyFormatting.text(minor: debt.amountMinor))
        _note = State(initialValue: debt.note ?? "")
    }

    var body: some View {
        Form {
            if existing == nil {
                Section {
                    Picker("Who", selection: $personId) {
                        Text("Choose…").tag(String?.none)
                        ForEach(store.people) { Text($0.name).tag(Optional($0.id)) }
                    }
                    Button { addingPerson = true } label: { Label("New Person", systemImage: "person.badge.plus") }
                    Picker("Direction", selection: $direction) {
                        Text("Owes me").tag(Debt.Direction.owedToMe)
                        Text("I owe").tag(Debt.Direction.iOwe)
                    }
                    .pickerStyle(.segmented)
                }
                Section {
                    if let transaction {
                        HStack {
                            TransactionRow(transaction: transaction, category: store.category(id: transaction.categoryId))
                            Button { self.transaction = nil } label: { Image(systemName: "xmark.circle.fill").foregroundStyle(AppColors.secondaryText) }
                                .buttonStyle(.plain)
                        }
                        if let minor = transaction.amountMinor {
                            HStack {
                                ForEach([(1, 2, "½"), (1, 3, "⅓"), (1, 4, "¼"), (1, 1, tr("All"))], id: \.2) { n, d, label in
                                    Button(label) { amountText = CurrencyFormatting.text(minor: minor * n / d) }
                                        .buttonStyle(.bordered)
                                }
                            }
                        }
                    } else {
                        Button { pickingTransaction = true } label: { Label("Pick a Movement…", systemImage: "list.bullet.rectangle") }
                    }
                } header: {
                    Text("From a movement (optional)")
                } footer: {
                    Text("Something you paid where part was theirs: pick it and choose their share.")
                }
            }
            Section {
                TextField("What for (dinner, rent…)", text: $description)
                CurrencyTextField("$ 0", text: $amountText).font(AppTypography.body.monospacedDigit())
                if existing == nil && transaction == nil { DatePicker("When", selection: $date, in: ...Date(), displayedComponents: .date) }
                TextField("Note", text: $note, axis: .vertical).lineLimit(1...3)
            }
            if let error = store.errorMessage {
                Section { Text(error).foregroundStyle(AppColors.negative).font(AppTypography.caption) }
            }
        }
        .navigationTitle(existing == nil ? "New Debt" : "Edit Debt")
        .navigationBarTitleDisplayMode(.inline)
        .onChange(of: transaction) { _, t in
            if let t, description.isEmpty { description = t.title }
        }
        .onAppear { if let transaction, description.isEmpty { description = transaction.title } }
        .sheet(isPresented: $pickingTransaction) {
            NavigationStack {
                TransactionPicker(title: tr("Pick a Movement"), outgoing: direction == .owedToMe) { transaction = $0 }
            }
        }
        .sheet(isPresented: $addingPerson) {
            NavigationStack { PersonEditor(person: nil) { personId = $0.id } }
        }
        .toolbar {
            ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
            ToolbarItem(placement: .confirmationAction) {
                Button("Save") { Task { await save() } }
                    .disabled(personId == nil || AmountInput.minorUnits(amountText) == nil || description.trimmingCharacters(in: .whitespaces).isEmpty)
            }
        }
    }

    private func save() async {
        guard let personId, let minor = AmountInput.minorUnits(amountText) else { return }
        let d = description.trimmingCharacters(in: .whitespaces)
        let n = note.trimmingCharacters(in: .whitespacesAndNewlines)
        let ok: Bool
        if let existing {
            ok = await store.updateDebt(existing, description: d, amountMinor: minor, note: n.isEmpty ? nil : n)
        } else {
            ok = await store.createDebt(DebtDraft(personId: personId, direction: direction, description: d, amountMinor: minor,
                                                  transactionId: transaction?.id, at: transaction?.date ?? date, note: n.isEmpty ? nil : n))
        }
        if ok { dismiss() }
    }
}

// MARK: Payments

/// A payment toward one debt, or spread over a person's open debts.
struct PaymentView: View {
    enum Target {
        case debt(Debt)
        case person(Person, Debt.Direction)
    }

    @Environment(MoneyStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    let target: Target
    var transaction: RemoteTransaction?
    @State private var linked: RemoteTransaction?
    @State private var amountText = ""
    @State private var date = Date()
    @State private var note = ""
    @State private var picking = false
    @State private var leftover: Int?

    private var direction: Debt.Direction {
        switch target {
        case .debt(let d): d.direction
        case .person(_, let dir): dir
        }
    }

    private var owed: Int {
        switch target {
        case .debt(let d): d.remainingMinor
        case .person(let p, let dir): store.debts(of: p).filter { $0.direction == dir }.reduce(0) { $0 + $1.remainingMinor }
        }
    }

    var body: some View {
        Form {
            Section {
                LabeledContent(direction == .owedToMe ? "They owe" : "You owe", value: cop(minor: owed))
                CurrencyTextField("$ 0", text: $amountText).font(AppTypography.body.monospacedDigit())
                Button("Everything (\(cop(minor: owed)))") { amountText = CurrencyFormatting.text(minor: owed) }
                if linked == nil { DatePicker("When", selection: $date, in: ...Date()) }
            } footer: {
                if case .person = target { Text("Covers their oldest debts first.") }
            }
            Section {
                if let linked {
                    HStack {
                        TransactionRow(transaction: linked, category: store.category(id: linked.categoryId))
                        Button { self.linked = nil } label: { Image(systemName: "xmark.circle.fill").foregroundStyle(AppColors.secondaryText) }
                            .buttonStyle(.plain)
                    }
                } else {
                    Button { picking = true } label: { Label(direction == .owedToMe ? "Link the Transfer or Deposit…" : "Link the Payment…", systemImage: "link") }
                    TextField("Note (e.g. cash)", text: $note)
                }
            } header: {
                Text("Movement")
            } footer: {
                Text(direction == .owedToMe
                     ? "Link the money that came in so it isn't counted as income. Leave it empty if it was cash you didn't record."
                     : "Link the transfer or payment you made.")
            }
            if let leftover, leftover > 0 {
                Section { Label("\(cop(minor: leftover)) more than was owed; it wasn't applied.", systemImage: "info.circle").foregroundStyle(AppColors.warning) }
            }
            if let error = store.errorMessage {
                Section { Text(error).foregroundStyle(AppColors.negative).font(AppTypography.caption) }
            }
        }
        .navigationTitle(direction == .owedToMe ? "Payment Received" : "Payment Made")
        .navigationBarTitleDisplayMode(.inline)
        .onAppear {
            linked = transaction
            if let minor = transaction?.amountMinor { amountText = CurrencyFormatting.text(minor: minor) }
        }
        .onChange(of: linked) { _, t in
            if let minor = t?.amountMinor { amountText = CurrencyFormatting.text(minor: minor) }
        }
        .sheet(isPresented: $picking) {
            NavigationStack { TransactionPicker(title: tr("Link Movement"), outgoing: direction == .iOwe) { linked = $0 } }
        }
        .toolbar {
            ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
            ToolbarItem(placement: .confirmationAction) {
                Button("Save") { Task { await save() } }.disabled(AmountInput.minorUnits(amountText) == nil)
            }
        }
    }

    private func save() async {
        guard let minor = AmountInput.minorUnits(amountText) else { return }
        let at = linked?.date ?? date
        let n = note.trimmingCharacters(in: .whitespaces)
        switch target {
        case .debt(let d):
            if await store.addPayment(to: d, amountMinor: min(minor, d.remainingMinor), transaction: linked, at: at, note: n.isEmpty ? nil : n) { dismiss() }
        case .person(let p, let dir):
            guard let left = await store.settle(p, direction: dir, amountMinor: minor, transaction: linked, at: at) else { return }
            if left > 0 { leftover = left } else { dismiss() }
        }
    }
}

/// Recent movements to link: money out for a share or a payment you made, money in for a payment back.
struct TransactionPicker: View {
    @Environment(MoneyStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    let title: String
    let outgoing: Bool
    let onPick: (RemoteTransaction) -> Void
    @State private var search = ""

    var body: some View {
        let items = store.transactions
            .filter { $0.amountMinor != nil && $0.isOutgoing == outgoing }
            .filter { search.isEmpty || $0.title.localizedCaseInsensitiveContains(search) || $0.body.localizedCaseInsensitiveContains(search) }
            .sorted { $0.date > $1.date }
            .prefix(150)
        List(Array(items)) { t in
            Button {
                onPick(t)
                dismiss()
            } label: {
                TransactionRow(transaction: t, category: store.category(id: t.categoryId))
            }
            .buttonStyle(.plain)
        }
        .searchable(text: $search)
        .navigationTitle(title)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } } }
    }
}

// MARK: Split

/// One movement shared with several people: equal shares (counting you or not) or amounts by hand.
struct SplitView: View {
    @Environment(MoneyStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    let transaction: RemoteTransaction
    @State private var selected: [String] = []
    @State private var includeMe = true
    @State private var amounts: [String: String] = [:]
    @State private var description = ""
    @State private var addingPerson = false

    private var direction: Debt.Direction { transaction.isOutgoing ? .owedToMe : .iOwe }

    var body: some View {
        let total = transaction.amountMinor ?? 0
        let assigned = selected.compactMap { AmountInput.minorUnits(amounts[$0] ?? "") }.reduce(0, +)
        Form {
            Section {
                LabeledContent("Total", value: cop(minor: total))
                TextField("What for", text: $description)
                Toggle("Include me in the split", isOn: $includeMe)
                    .onChange(of: includeMe) { _, _ in splitEqually() }
            } footer: {
                Text(transaction.isOutgoing
                     ? "You paid; each person you pick owes you their share."
                     : "Someone paid for you; you owe each person their share.")
            }
            Section {
                ForEach(store.people) { p in
                    let on = selected.contains(p.id)
                    HStack {
                        Button {
                            if on { selected.removeAll { $0 == p.id } } else { selected.append(p.id) }
                            splitEqually()
                        } label: {
                            HStack {
                                Image(systemName: on ? "checkmark.circle.fill" : "circle").foregroundStyle(on ? AppColors.accent : AppColors.secondaryText)
                                PersonAvatar(person: p, size: 28)
                                Text(p.name).foregroundStyle(AppColors.primaryText)
                            }
                        }
                        .buttonStyle(.plain)
                        Spacer()
                        if on {
                            CurrencyTextField("$ 0", text: Binding(get: { amounts[p.id] ?? "" }, set: { amounts[p.id] = $0 }))
                                .multilineTextAlignment(.trailing)
                                .frame(maxWidth: 140)
                        }
                    }
                }
                Button { addingPerson = true } label: { Label("New Person", systemImage: "person.badge.plus") }
            } header: {
                Text("With")
            } footer: {
                if !selected.isEmpty {
                    Text("\(cop(minor: assigned)) shared · your part \(cop(minor: max(total - assigned, 0)))")
                }
            }
            if let error = store.errorMessage {
                Section { Text(error).foregroundStyle(AppColors.negative).font(AppTypography.caption) }
            }
        }
        .navigationTitle("Split")
        .navigationBarTitleDisplayMode(.inline)
        .onAppear { if description.isEmpty { description = transaction.title } }
        .sheet(isPresented: $addingPerson) {
            NavigationStack { PersonEditor(person: nil) { p in selected.append(p.id); splitEqually() } }
        }
        .toolbar {
            ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
            ToolbarItem(placement: .confirmationAction) {
                Button("Save") {
                    let shares = selected.compactMap { id in AmountInput.minorUnits(amounts[id] ?? "").map { (personId: id, amountMinor: $0) } }
                    Task {
                        if await store.split(transaction, direction: direction, description: description.trimmingCharacters(in: .whitespaces), shares: shares) { dismiss() }
                    }
                }
                .disabled(selected.isEmpty || assigned == 0 || assigned > total || description.trimmingCharacters(in: .whitespaces).isEmpty)
            }
        }
    }

    private func splitEqually() {
        guard let total = transaction.amountMinor, !selected.isEmpty else { return }
        let parts = selected.count + (includeMe ? 1 : 0)
        // Whole pesos per share.
        let share = (total / parts / 100) * 100
        for id in selected { amounts[id] = CurrencyFormatting.text(minor: share) }
    }
}
