//
//  WalletsView.swift
//  MyLife
//
//  Wallets: debit accounts, credit cards and cash, with how much each has now
//  (credit available, for a card), their sources, and whether messages from
//  them are still arriving.
//

import SwiftUI

enum WalletIcons {
    static let all = ["building.columns.fill", "creditcard.fill", "banknote.fill", "wallet.bifold.fill", "dollarsign.circle.fill",
                      "iphone", "bag.fill", "house.fill", "briefcase.fill", "giftcard.fill", "bitcoinsign.circle.fill", "eurosign.circle.fill"]
}

extension Wallet {
    var tint: Color { (CategoryColor(rawValue: color) ?? .blue).color }
}

func cop(_ amount: Decimal) -> String { MoneyStore.format(amount, currency: "COP") }
func cop(minor: Int) -> String { cop(Decimal(minor) / 100) }

struct WalletsView: View {
    @Environment(MoneyStore.self) private var store
    let period: MoneyPeriod
    @State private var creating: WalletDraft?

    var body: some View {
        let inPeriod = store.transactions.filter { MoneyFilter(period: period).matches($0) && $0.amountMinor != nil }
        List {
            Section {
                WalletsSummary()
                NavigationLink { DebtsView() } label: { Label("Debts with people", systemImage: "person.2") }
            }

            ForEach(Wallet.Kind.allCases) { kind in
                let wallets = store.wallets.filter { $0.type == kind }
                if !wallets.isEmpty {
                    Section(kind == .credit ? "Credit cards" : kind == .debit ? "Debit" : "Cash") {
                        ForEach(wallets) { wallet in
                            NavigationLink { WalletDetailView(walletId: wallet.id, period: period) } label: {
                                WalletRow(wallet: wallet, items: inPeriod.filter { store.walletId(for: $0) == wallet.id && $0.counts })
                            }
                        }
                    }
                }
            }

            let unassigned = inPeriod.filter { store.walletId(for: $0) == nil && $0.counts }
            if !unassigned.isEmpty {
                Section {
                    WalletRow(wallet: nil, items: unassigned)
                } footer: {
                    Text("\(period.label): movements no wallet claims. Add their bank, card or sender to a wallet.")
                }
            }

            let suggestions = suggestedWallets
            if !suggestions.isEmpty || !store.wallets.contains(where: \.isCash) {
                Section("Suggested") {
                    ForEach(suggestions, id: \.name) { draft in
                        Button {
                            creating = draft
                        } label: {
                            Label("Create “\(draft.name)” from \(draft.sources.count) source\(draft.sources.count == 1 ? "" : "s")", systemImage: "plus.circle")
                        }
                    }
                    if !store.wallets.contains(where: \.isCash) {
                        Button { creating = WalletDraft(name: "Efectivo", kind: "cash", icon: "banknote.fill", color: "green", sources: []) } label: {
                            Label("Create a Cash wallet", systemImage: "plus.circle")
                        }
                    }
                }
            }
        }
        .navigationTitle("Wallets")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button { creating = WalletDraft(name: "", kind: "debit", icon: "building.columns.fill", color: "blue", sources: []) } label: { Image(systemName: "plus") }
            }
        }
        .sheet(item: Binding(get: { creating.map(IdentifiedDraft.init) }, set: { creating = $0?.draft })) { item in
            NavigationStack { WalletEditor(walletId: nil, draft: item.draft) }
        }
    }

    /// One wallet per bank seen in your messages that no wallet covers yet, with its cards.
    private var suggestedWallets: [WalletDraft] {
        let covered = Set(store.wallets.flatMap(\.sources))
        let detected = store.detectedSources
        return detected.filter { $0.source.field == .institution && !covered.contains($0.source) }.map { bank in
            let cards = detected.filter { $0.source.field == .instrumentLast4 && $0.institution == bank.source.value }.map(\.source)
            return WalletDraft(name: bank.source.value.replacingOccurrences(of: "Banco de ", with: ""), kind: "debit",
                               icon: "building.columns.fill", color: "blue", sources: [bank.source] + cards)
        }
    }
}

/// Money you have, credit left, card debt and debts with people.
private struct WalletsSummary: View {
    @Environment(MoneyStore.self) private var store

    var body: some View {
        let cash = store.wallets.filter { !$0.isCredit }.compactMap { store.ledger(for: $0)?.currentMinor }.reduce(0, +)
        let cards = store.wallets.filter(\.isCredit)
        let available = cards.compactMap { store.ledger(for: $0)?.currentMinor }.reduce(0, +)
        let cardDebt = cards.compactMap { w in store.ledger(for: w).flatMap { s in w.creditLimitMinor.map { max($0 - s.currentMinor, 0) } } }.reduce(0, +)
        let owed = store.totalOwedToMe, owe = store.totalIOwe
        let net = Decimal(cash - cardDebt) / 100 + owed - owe
        VStack(alignment: .leading, spacing: AppSpacing.sm) {
            Text("Net").font(AppTypography.caption).foregroundStyle(AppColors.secondaryText)
            Text(cop(net))
                .font(.system(.title, design: .rounded).weight(.bold).monospacedDigit())
                .foregroundStyle(net < 0 ? AppColors.negative : AppColors.primaryText)
            Grid(alignment: .leading, horizontalSpacing: AppSpacing.lg, verticalSpacing: 4) {
                GridRow {
                    stat(tr("Accounts & cash"), cop(minor: cash), AppColors.primaryText)
                    stat(tr("Credit available"), cop(minor: available), AppColors.primaryText)
                }
                GridRow {
                    stat(tr("Card debt"), cop(minor: cardDebt), cardDebt > 0 ? AppColors.negative : AppColors.primaryText)
                    stat(tr("Owed to you · you owe"), "\(cop(owed)) · \(cop(owe))", AppColors.primaryText)
                }
            }
            Text("Net = accounts and cash − card debt + what people owe you − what you owe. Only wallets with a balance set count.")
                .font(.caption2)
                .foregroundStyle(AppColors.secondaryText)
        }
        .padding(.vertical, AppSpacing.xs)
    }

    private func stat(_ title: String, _ value: String, _ color: Color) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(value).font(AppTypography.subheadline.weight(.semibold).monospacedDigit()).foregroundStyle(color).lineLimit(1).minimumScaleFactor(0.7)
            Text(title).font(.caption2).foregroundStyle(AppColors.secondaryText)
        }
    }
}

private struct IdentifiedDraft: Identifiable {
    let draft: WalletDraft
    var id: String { draft.name + draft.kind }
}

struct WalletRow: View {
    @Environment(MoneyStore.self) private var store
    let wallet: Wallet?
    /// Movements in the period on screen.
    let items: [RemoteTransaction]

    var body: some View {
        let out = items.filter(\.isOutgoing).reduce(Decimal(0)) { $0 + ($1.amount ?? 0) }
        HStack(spacing: AppSpacing.md) {
            CategoryBadge(icon: wallet?.icon ?? "questionmark", tint: wallet?.tint ?? .gray, size: 38)
            VStack(alignment: .leading, spacing: 2) {
                Text(wallet?.name ?? tr("No wallet")).font(AppTypography.headline)
                Text(subtitle(out: out)).font(AppTypography.caption).foregroundStyle(AppColors.secondaryText).lineLimit(1)
                if let wallet, wallet.isCredit, let limit = wallet.creditLimitMinor, let state = store.ledger(for: wallet) {
                    ProgressView(value: Double(min(max(limit - state.currentMinor, 0), limit)), total: Double(limit))
                        .tint(usageTint(Double(limit - state.currentMinor) / Double(limit)))
                }
            }
            Spacer()
            VStack(alignment: .trailing, spacing: 2) {
                if let wallet, let state = store.ledger(for: wallet) {
                    Text(cop(minor: state.currentMinor))
                        .font(AppTypography.subheadline.weight(.semibold).monospacedDigit())
                        .foregroundStyle(state.currentMinor < 0 ? AppColors.negative : AppColors.primaryText)
                    Text(wallet.isCredit ? "available" : "now").font(.caption2).foregroundStyle(AppColors.secondaryText)
                } else if wallet != nil {
                    Text("Set balance").font(AppTypography.caption.weight(.semibold)).foregroundStyle(AppColors.accent)
                } else {
                    Text("−" + cop(out)).font(AppTypography.subheadline.weight(.semibold).monospacedDigit())
                }
            }
        }
    }

    private func subtitle(out: Decimal) -> String {
        guard let wallet else { return tr("\(items.count) movements") }
        let spent = tr("−\(cop(out)) in \(items.count) movement\(items.count == 1 ? "" : "s")")
        if wallet.isCash { return spent }
        if wallet.isCredit, let limit = wallet.creditLimit { return tr("Limit \(cop(limit)) · \(spent)") }
        return wallet.sources.isEmpty ? tr("No sources yet") : spent
    }
}

func usageTint(_ usage: Double) -> Color {
    usage > 0.8 ? AppColors.negative : usage > 0.5 ? AppColors.warning : AppColors.positive
}

/// Each source with how many messages and when the last one arrived.
struct SourceHealthList: View {
    @Environment(MoneyStore.self) private var store
    let sources: [Wallet.Source]

    var body: some View {
        let detected = Dictionary(uniqueKeysWithValues: store.detectedSources.map { ($0.source, $0) })
        if sources.isEmpty {
            Text("No sources yet. Edit the wallet to add its bank or cards.").foregroundStyle(AppColors.secondaryText)
        }
        ForEach(sources, id: \.self) { source in
            let d = detected[source]
            let stale = d.map { Date().timeIntervalSince($0.lastSeen) > 3 * 86_400 } ?? true
            HStack {
                Image(systemName: stale ? "exclamationmark.circle.fill" : "checkmark.circle.fill")
                    .foregroundStyle(stale ? AppColors.warning : AppColors.positive)
                Text(source.label)
                Spacer()
                Text(d.map { "\($0.count) · last \($0.lastSeen.formatted(.relative(presentation: .named)))" } ?? "no messages yet")
                    .font(AppTypography.caption)
                    .foregroundStyle(AppColors.secondaryText)
            }
        }
    }
}

struct WalletEditor: View {
    @Environment(MoneyStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    let walletId: String?
    @State var draft: WalletDraft
    @State private var newField: Wallet.Source.Field = .instrumentLast4
    @State private var newValue = ""
    @State private var limitText = ""
    @State private var rateText = ""
    @State private var feesText = ""
    @State private var hasStatement = false
    @State private var cutoffDate = Date()
    @State private var dueDate = Date()
    @State private var paymentText = ""
    @State private var deferredText = ""
    @State private var installmentsText = ""
    @State private var confirmDelete = false
    @State private var copied: String?

    private var kind: Wallet.Kind { Wallet.Kind(rawValue: draft.kind) ?? .debit }

    var body: some View {
        Form {
            Section {
                HStack(spacing: AppSpacing.md) {
                    CategoryBadge(icon: draft.icon, tint: (CategoryColor(rawValue: draft.color) ?? .blue).color, size: 40)
                    TextField("Name (Bancolombia, Visa, Efectivo…)", text: $draft.name).font(AppTypography.headline)
                }
                Picker("Type", selection: Binding(get: { kind }, set: { new in
                    // Follow the type with the icon unless one was picked by hand.
                    if Wallet.Kind.allCases.map(\.defaultIcon).contains(draft.icon) { draft.icon = new.defaultIcon }
                    draft.kind = new.rawValue
                })) {
                    ForEach(Wallet.Kind.allCases) { Text($0.label).tag($0) }
                }
                .pickerStyle(.segmented)
            } footer: {
                Text(kindHelp)
            }

            if kind == .credit {
                Section {
                    LabeledContent("Credit limit") {
                        CurrencyTextField("$ 0", text: $limitText).multilineTextAlignment(.trailing)
                    }
                    Picker("Cutoff day", selection: $draft.cutoffDay) {
                        Text("Not set").tag(Int?.none)
                        ForEach(1...31, id: \.self) { Text("\($0)").tag(Optional($0)) }
                    }
                    Picker("Payment due day", selection: $draft.dueDay) {
                        Text("Not set").tag(Int?.none)
                        ForEach(1...31, id: \.self) { Text("\($0)").tag(Optional($0)) }
                    }
                } header: {
                    Text("Card")
                } footer: {
                    Text("The statement closes at the end of the cutoff day. Set the credit available from the card's screen; purchases take from it and payments add back.")
                }
            }

            if kind == .credit { estimateSections }

            Section("Look") {
                LazyVGrid(columns: Array(repeating: GridItem(.flexible()), count: 6), spacing: AppSpacing.md) {
                    ForEach(WalletIcons.all, id: \.self) { symbol in
                        Image(systemName: symbol).font(.title3).frame(width: 40, height: 40)
                            .foregroundStyle(symbol == draft.icon ? .white : AppColors.primaryText)
                            .background(symbol == draft.icon ? AnyShapeStyle((CategoryColor(rawValue: draft.color) ?? .blue).color.gradient) : AnyShapeStyle(AppColors.surface), in: RoundedRectangle(cornerRadius: 10))
                            .onTapGesture { draft.icon = symbol }
                    }
                    ForEach(CategoryColor.allCases) { token in
                        Circle().fill(token.color.gradient).frame(width: 30, height: 30)
                            .overlay { if token.rawValue == draft.color { Image(systemName: "checkmark").font(.caption.bold()).foregroundStyle(.white) } }
                            .onTapGesture { draft.color = token.rawValue }
                    }
                }
                .padding(.vertical, AppSpacing.xs)
            }

            if kind != .cash {
                sourcesSection
                shortcutSetup
            }

            if let walletId, let wallet = store.wallet(id: walletId) {
                Section {
                    Button("Delete Wallet", role: .destructive) { confirmDelete = true }
                } footer: {
                    Text("Movements stay; they just aren't in this wallet anymore. Its balance history is deleted.")
                }
                .confirmationDialog("Delete “\(wallet.name)”?", isPresented: $confirmDelete, titleVisibility: .visible) {
                    Button("Delete", role: .destructive) {
                        Task {
                            await store.deleteWallet(wallet)
                            dismiss()
                        }
                    }
                }
            }
            if let error = store.errorMessage {
                Section { Text(error).foregroundStyle(AppColors.negative).font(AppTypography.caption) }
            }
        }
        .navigationTitle(walletId == nil ? "New Wallet" : "Edit Wallet")
        .navigationBarTitleDisplayMode(.inline)
        .onAppear {
            if limitText.isEmpty, let minor = draft.creditLimitMinor { limitText = CurrencyFormatting.text(minor: minor) }
            fillEstimate()
        }
        .toolbar {
            ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
            ToolbarItem(placement: .confirmationAction) {
                Button("Save") {
                    var d = draft
                    d.name = d.name.trimmingCharacters(in: .whitespaces)
                    if kind == .cash { d.sources = [] }
                    d.creditLimitMinor = AmountInput.minorUnits(limitText)
                    d.interestRate = rate
                    d.monthlyFeesMinor = AmountInput.minorUnits(feesText)
                    d.statement = statement
                    Task { if await store.saveWallet(id: walletId, d) { dismiss() } }
                }
                .disabled(draft.name.trimmingCharacters(in: .whitespaces).isEmpty || (kind == .credit && (badRate || (hasStatement && statement == nil))))
            }
        }
    }

    // MARK: Next payment

    @ViewBuilder
    private var estimateSections: some View {
        Section {
            LabeledContent("Interest (% a year)") {
                TextField("0", text: $rateText).keyboardType(.decimalPad).multilineTextAlignment(.trailing)
            }
            amountRow("Monthly fees", $feesText)
        } header: {
            Text("Interest & fees")
        } footer: {
            Text("The effective annual rate (E.A.) on your statement. Fees are what the card charges every month: handling fee and insurance.")
        }
        Section {
            Toggle("Last statement", isOn: $hasStatement)
            if hasStatement {
                DatePicker("Cutoff date", selection: $cutoffDate, displayedComponents: .date)
                DatePicker("Pay by", selection: $dueDate, displayedComponents: .date)
                amountRow("Payment", $paymentText)
                amountRow("Left in installments", $deferredText)
                amountRow("Installments each month", $installmentsText)
            }
        } footer: {
            Text("Copy it from the statement when it arrives. Left in installments is what you'll still owe after this payment; each month is the sum of the installments of those purchases.")
        }
    }

    private func amountRow(_ title: LocalizedStringKey, _ text: Binding<String>) -> some View {
        LabeledContent(title) { CurrencyTextField("$ 0", text: text).multilineTextAlignment(.trailing) }
    }

    private var rate: Double? { Double(rateText.trimmingCharacters(in: .whitespaces).replacingOccurrences(of: ",", with: ".")) }
    private var badRate: Bool { !rateText.isEmpty && !(rate.map { (0...100).contains($0) } ?? false) }

    private var statement: Wallet.Statement? {
        guard hasStatement, let payment = AmountInput.minorUnits(paymentText) else { return nil }
        return Wallet.Statement(cutoff: store.statementText(cutoffDate), due: store.statementText(dueDate), paymentMinor: payment,
                                deferredMinor: AmountInput.minorUnits(deferredText) ?? 0, installmentsMinor: AmountInput.minorUnits(installmentsText) ?? 0)
    }

    private func fillEstimate() {
        if rateText.isEmpty, let r = draft.interestRate { rateText = r.formatted(.number.grouping(.never).precision(.fractionLength(0...2))) }
        if feesText.isEmpty, let minor = draft.monthlyFeesMinor { feesText = CurrencyFormatting.text(minor: minor) }
        guard !hasStatement, let s = draft.statement else { return }
        hasStatement = true
        if let day = store.statementDay(s.cutoff) { cutoffDate = day }
        dueDate = s.due.flatMap(store.statementDay) ?? cutoffDate
        paymentText = CurrencyFormatting.text(minor: s.paymentMinor)
        if s.deferredMinor > 0 { deferredText = CurrencyFormatting.text(minor: s.deferredMinor) }
        if s.installmentsMinor > 0 { installmentsText = CurrencyFormatting.text(minor: s.installmentsMinor) }
    }

    private var kindHelp: String {
        switch kind {
        case .debit: tr("A bank account or debit card. Set how much it has; every movement after adds or takes from it.")
        case .credit: tr("A credit card. Purchases take from the credit available; paying the card gives it back. Differences when you update it are interest and fees.")
        case .cash: tr("Cash in your pocket. Entries made by hand go here; set how much you have now and then.")
        }
    }

    private var sourcesSection: some View {
        Section {
            ForEach(store.detectedSources) { d in
                let on = draft.sources.contains(d.source)
                Button {
                    if on { draft.sources.removeAll { $0 == d.source } } else { draft.sources.append(d.source) }
                } label: {
                    HStack {
                        Image(systemName: on ? "checkmark.circle.fill" : "circle").foregroundStyle(on ? AppColors.accent : AppColors.secondaryText)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(d.source.label).foregroundStyle(AppColors.primaryText)
                            Text("\(d.institution.map { $0 + " · " } ?? "")\(d.count) messages · last \(d.lastSeen.formatted(.relative(presentation: .named)))")
                                .font(AppTypography.caption).foregroundStyle(AppColors.secondaryText)
                        }
                    }
                }
            }
            ForEach(draft.sources.filter { s in !store.detectedSources.contains { $0.source == s } }, id: \.self) { s in
                HStack {
                    Image(systemName: "checkmark.circle.fill").foregroundStyle(AppColors.accent)
                    Text(s.label)
                    Spacer()
                    Button(role: .destructive) { draft.sources.removeAll { $0 == s } } label: { Image(systemName: "minus.circle") }
                }
            }
            HStack {
                Picker("", selection: $newField) {
                    Text("Bank").tag(Wallet.Source.Field.institution)
                    Text("Card ending").tag(Wallet.Source.Field.instrumentLast4)
                    Text("SMS sender").tag(Wallet.Source.Field.sender)
                }
                .labelsHidden()
                .fixedSize()
                TextField("Value", text: $newValue).autocorrectionDisabled()
                Button("Add") {
                    draft.sources.append(.init(field: newField, value: newValue.trimmingCharacters(in: .whitespaces)))
                    newValue = ""
                }
                .disabled(newValue.trimmingCharacters(in: .whitespaces).isEmpty)
            }
        } header: {
            Text("Sources")
        } footer: {
            Text("A movement goes to this wallet when its bank, card or SMS sender matches. A card or sender beats a whole bank, so a credit card can have its own wallet: add its last 4 digits.")
        }
    }

    /// iOS doesn't let apps create or read automations, so: the exact steps, the
    /// text to paste, and a button to open Shortcuts.
    private var shortcutSetup: some View {
        let banks = draft.sources.filter { $0.field == .institution }.map(\.value)
        let keyword = banks.first.map { $0.replacingOccurrences(of: "Banco de ", with: "") } ?? draft.name
        return Section {
            VStack(alignment: .leading, spacing: AppSpacing.xs) {
                Text("1. Shortcuts → Automation → + → Message")
                Text("2. Message Contains: **\(keyword)** · Run Immediately")
                Text("3. Add action **Report Transaction** (Dawn) · Message: Shortcut Input → Content")
            }
            .font(AppTypography.caption)
            Button {
                UIPasteboard.general.string = keyword
                copied = keyword
            } label: {
                Label(copied == keyword ? "Copied “\(keyword)”" : "Copy “\(keyword)”", systemImage: "doc.on.doc")
            }
            Button {
                if let url = URL(string: "shortcuts://") { UIApplication.shared.open(url) }
            } label: {
                Label("Open Shortcuts", systemImage: "arrow.up.forward.app")
            }
        } header: {
            Text("Get messages from this bank")
        } footer: {
            Text("iOS doesn't let apps create or read Shortcuts automations, so this one is set up by hand once. The Sources list shows when the last message arrived, so you'll know it's working.")
        }
    }
}
