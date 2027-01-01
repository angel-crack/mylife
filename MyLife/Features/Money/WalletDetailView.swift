//
//  WalletDetailView.swift
//  MyLife
//
//  One wallet: how much it has now (credit available, for a card), updating it
//  (the difference from what was expected is kept; on a card it's interest),
//  the card's cycle, and its movements.
//

import Charts
import SwiftUI

struct WalletDetailView: View {
    @Environment(MoneyStore.self) private var store
    let walletId: String
    let period: MoneyPeriod
    @State private var editing = false
    @State private var checkingIn = false

    var body: some View {
        if let wallet = store.wallet(id: walletId) {
            content(wallet)
        } else {
            EmptyStateView(symbolName: "wallet.bifold", title: tr("Wallet not found"), message: tr("It may have been deleted."))
        }
    }

    private func content(_ wallet: Wallet) -> some View {
        let state = store.ledger(for: wallet)
        let items = store.transactions
            .filter { MoneyFilter(period: period).matches($0) && (store.walletId(for: $0) == wallet.id || $0.transferWalletId == wallet.id) }
            .sorted { $0.date > $1.date }
        return List {
            Section { balanceHeader(wallet, state) }

            if wallet.isCredit {
                nextPaymentSection(wallet)
                creditSection(wallet, state)
            }

            historySection(wallet)

            Section {
                if items.isEmpty {
                    Text("Nothing in this period.").foregroundStyle(AppColors.secondaryText)
                }
                ForEach(items) { t in
                    NavigationLink { TransactionDetailView(transactionId: t.id) } label: {
                        VStack(alignment: .leading, spacing: 2) {
                            TransactionRow(transaction: t, category: store.category(id: t.categoryId))
                            if let transfer = transferLabel(t, in: wallet) {
                                Label(transfer, systemImage: "arrow.left.arrow.right")
                                    .font(.caption2.weight(.semibold))
                                    .foregroundStyle(AppColors.accent)
                                    .padding(.leading, 44)
                            }
                        }
                    }
                }
            } header: {
                Text("Movements · \(period.label)")
            }

            if !wallet.isCash {
                Section {
                    SourceHealthList(sources: wallet.sources)
                } header: {
                    Text("Sources")
                } footer: {
                    Text("When a source stops getting new messages, check its Shortcuts automation.")
                }
            }
        }
        .navigationTitle(wallet.name)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar { ToolbarItem(placement: .primaryAction) { Button("Edit") { editing = true } } }
        .sheet(isPresented: $editing) {
            NavigationStack { WalletEditor(walletId: wallet.id, draft: WalletDraft(wallet)) }
        }
        .sheet(isPresented: $checkingIn) {
            NavigationStack { CheckInView(wallet: wallet) }
        }
    }

    private func transferLabel(_ t: RemoteTransaction, in wallet: Wallet) -> String? {
        guard let other = t.transferWalletId else { return nil }
        if other == wallet.id {
            let from = store.wallet(id: store.walletId(for: t))?.name ?? tr("another wallet")
            return t.isOutgoing ? tr("From \(from)") : tr("To \(from)")
        }
        let to = store.wallet(id: other)?.name ?? tr("another wallet")
        return t.isOutgoing ? tr("To \(to)") : tr("From \(to)")
    }

    // MARK: Balance

    private func balanceHeader(_ wallet: Wallet, _ state: WalletLedger.State?) -> some View {
        VStack(spacing: AppSpacing.sm) {
            CategoryBadge(icon: wallet.icon, tint: wallet.tint, size: 48)
            if let state {
                Text(cop(minor: state.currentMinor))
                    .font(.system(.largeTitle, design: .rounded).weight(.bold).monospacedDigit())
                    .foregroundStyle(state.currentMinor < 0 ? AppColors.negative : AppColors.primaryText)
                Text(wallet.isCredit ? "Credit available" : "Balance now")
                    .font(AppTypography.subheadline)
                    .foregroundStyle(AppColors.secondaryText)
                Text("\(cop(minor: state.anchorMinor)) on \(state.anchorAt.formatted(date: .abbreviated, time: .shortened)) · −\(cop(minor: state.outMinor)) · +\(cop(minor: state.inMinor))")
                    .font(.caption2.monospacedDigit())
                    .foregroundStyle(AppColors.secondaryText)
                    .multilineTextAlignment(.center)
            } else {
                Text(wallet.isCredit ? "How much credit is available?" : "How much is there now?")
                    .font(AppTypography.headline)
                Text(wallet.isCredit
                     ? "Set it once from your bank's app; purchases take from it and paying the card adds back."
                     : "Set it once; every movement after adds to it or takes from it.")
                    .font(AppTypography.caption)
                    .foregroundStyle(AppColors.secondaryText)
                    .multilineTextAlignment(.center)
            }
            Button {
                checkingIn = true
            } label: {
                Label(state == nil ? "Set Balance" : wallet.isCredit ? "Update Available Credit" : "Update Balance", systemImage: "checkmark.arrow.trianglehead.counterclockwise")
            }
            .buttonStyle(.borderedProminent)
            .padding(.top, AppSpacing.xs)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, AppSpacing.sm)
    }

    // MARK: Credit card

    @ViewBuilder
    private func nextPaymentSection(_ wallet: Wallet) -> some View {
        if let due = store.cardDue(for: wallet) {
            Section {
                LabeledContent("Statement", value: cop(minor: due.amountMinor))
                if due.paidMinor > 0 { LabeledContent("Already paid", value: cop(minor: due.paidMinor)) }
                if due.leftMinor == 0 {
                    Label("Paid in full", systemImage: "checkmark.circle.fill").foregroundStyle(AppColors.positive)
                } else if let by = due.by {
                    LabeledContent("Pay by") { dueText(by) }
                }
            } header: {
                Text("To pay now")
            }
        }
        if let e = store.cardEstimate(for: wallet) {
            Section {
                VStack(alignment: .leading, spacing: 2) {
                    Text(e.low == e.high ? cop(minor: e.low) : "\(cop(minor: e.low)) – \(cop(minor: e.high))")
                        .font(.system(.title2, design: .rounded).weight(.bold).monospacedDigit())
                        .lineLimit(1)
                        .minimumScaleFactor(0.6)
                    if let by = store.nextCardDue(for: wallet) {
                        Text("To pay around \(by.formatted(.dateTime.day().month(.wide)))")
                            .font(AppTypography.caption)
                            .foregroundStyle(AppColors.secondaryText)
                    }
                }
                LabeledContent("Bought since the cutoff", value: cop(minor: e.purchases))
                if e.installments > 0 { LabeledContent("Installments", value: cop(minor: e.installments)) }
                if let rate = wallet.interestRate {
                    LabeledContent("Interest (\(rate.formatted(.number.precision(.fractionLength(0...2))))% a year)", value: cop(minor: e.interest))
                }
                if e.fees > 0 { LabeledContent("Monthly fees", value: cop(minor: e.fees)) }
                LabeledContent("Already certain") { Text(cop(minor: e.committed)).fontWeight(.semibold) }
                LabeledContent("Until the next cutoff", value: e.restLow == e.restHigh ? "+\(cop(minor: e.restLow))" : "+\(cop(minor: e.restLow)) – \(cop(minor: e.restHigh))")
                if wallet.interestRate == nil || wallet.statement == nil {
                    Button("Add the interest and last statement") { editing = true }
                }
            } header: {
                Text("Next payment (estimate)")
            } footer: {
                Text("What's left of the cycle goes by how much you buy a day with this card, in this cycle and the last one. It assumes you pay the current statement on time and buy in one installment.")
            }
        }
    }

    private func dueText(_ due: Date) -> some View {
        Text(due.formatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated)))
            .foregroundStyle(due < Date() ? AppColors.secondaryText : Calendar.current.dateComponents([.day], from: Date(), to: due).day ?? 99 <= 3 ? AppColors.warning : AppColors.primaryText)
    }

    @ViewBuilder
    private func creditSection(_ wallet: Wallet, _ state: WalletLedger.State?) -> some View {
        Section {
            if let limit = wallet.creditLimitMinor {
                LabeledContent("Credit limit", value: cop(minor: limit))
                if let state {
                    let used = max(limit - state.currentMinor, 0)
                    LabeledContent("Used", value: cop(minor: used))
                    ProgressView(value: Double(min(used, limit)), total: Double(limit)) {
                        Text(tr("\(Int((Double(used) / Double(limit) * 100).rounded()))% of the limit"))
                            .font(AppTypography.caption)
                    }
                    .tint(usageTint(Double(used) / Double(limit)))
                }
            } else {
                Text("Add the credit limit (Edit) to see how much of it you're using.")
                    .font(AppTypography.caption)
                    .foregroundStyle(AppColors.secondaryText)
            }
            if let cycle = store.cycle(for: wallet) {
                let lastEnd = cycle.lastCutoff.addingTimeInterval(-1)
                let previousStart = Calendar.current.date(byAdding: .month, value: -1, to: cycle.lastCutoff)!
                LabeledContent("This cycle", value: "\(cycle.lastCutoff.formatted(.dateTime.day().month(.abbreviated))) – \(cycle.nextCutoff.addingTimeInterval(-1).formatted(.dateTime.day().month(.abbreviated)))")
                LabeledContent("Spent this cycle", value: cop(store.cardSpending(wallet, from: cycle.lastCutoff, to: Date().addingTimeInterval(1))))
                LabeledContent("Last statement (to \(lastEnd.formatted(.dateTime.day().month(.abbreviated))))",
                               value: cop(store.cardSpending(wallet, from: previousStart, to: cycle.lastCutoff)))
                // With the statement saved, "To pay now" already says it.
                if store.cardDue(for: wallet) == nil, let due = cycle.due {
                    LabeledContent("Pay by") { dueText(due) }
                }
            }
        } header: {
            Text("Card")
        } footer: {
            Text("Paying the card from another wallet: open that payment and set “Moves money to” this card. It gives the credit back and doesn't count as spending.")
        }

        let interest = store.interestByMonth(wallet)
        if !interest.isEmpty {
            Section {
                Chart(interest) { m in
                    BarMark(x: .value("Month", m.month, unit: .month), y: .value("Interest", NSDecimalNumber(decimal: m.amount).doubleValue))
                        .foregroundStyle(AppColors.negative.gradient)
                }
                .chartYAxis { AxisMarks { v in AxisValueLabel { if let d = v.as(Double.self) { Text(cop(Decimal(d))) } } } }
                .frame(height: 140)
                LabeledContent("Total", value: cop(interest.reduce(Decimal(0)) { $0 + $1.amount }))
                LabeledContent("Average per month", value: cop(interest.reduce(Decimal(0)) { $0 + $1.amount } / Decimal(interest.count)))
            } header: {
                Text("Interest & fees")
            } footer: {
                Text("Each time you update the credit available, anything less than expected counts as interest and fees.")
            }
        }
    }

    // MARK: History

    @ViewBuilder
    private func historySection(_ wallet: Wallet) -> some View {
        let history = store.adjustments(for: wallet)
        if !history.isEmpty {
            Section {
                ForEach(history.prefix(12)) { a in
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(cop(a.amount)).font(AppTypography.subheadline.monospacedDigit())
                            Text(a.at.formatted(date: .abbreviated, time: .shortened)).font(.caption2).foregroundStyle(AppColors.secondaryText)
                        }
                        Spacer()
                        if let diff = a.difference, diff != 0 {
                            VStack(alignment: .trailing, spacing: 2) {
                                Text((diff > 0 ? "+" : "−") + cop(abs(diff)))
                                    .font(AppTypography.subheadline.monospacedDigit())
                                    .foregroundStyle(diff < 0 ? AppColors.negative : AppColors.positive)
                                Text(CheckInView.meaning(of: diff, credit: wallet.isCredit)).font(.caption2).foregroundStyle(AppColors.secondaryText)
                            }
                        } else if a.difference == 0 {
                            Text("As expected").font(AppTypography.caption).foregroundStyle(AppColors.positive)
                        } else {
                            Text("Starting point").font(AppTypography.caption).foregroundStyle(AppColors.secondaryText)
                        }
                    }
                    .swipeActions {
                        if a.id == history.first?.id {
                            Button("Undo", role: .destructive) { Task { await store.undoCheckIn(a) } }
                        }
                    }
                }
            } header: {
                Text("Balance updates")
            } footer: {
                Text("Swipe the latest one to undo it.")
            }
        }
    }
}

/// "There's this much now": shows what the app expected and what the difference means.
struct CheckInView: View {
    @Environment(MoneyStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    let wallet: Wallet
    @State private var amountText = ""
    @FocusState private var focused: Bool

    static func meaning(of difference: Decimal, credit: Bool) -> String {
        if credit { return difference < 0 ? "Interest & fees" : tr("Unrecorded payment or refund") }
        return difference < 0 ? tr("Unrecorded spending") : tr("Unrecorded money in")
    }

    var body: some View {
        let expected = store.ledger(for: wallet)?.currentMinor
        let entered = AmountInput.minorUnits(amountText) ?? (amountText.isEmpty ? nil : 0)
        Form {
            Section {
                CurrencyTextField("$ 0", text: $amountText)
                    .focused($focused)
                    .font(.system(.title, design: .rounded).weight(.semibold).monospacedDigit())
            } header: {
                Text(wallet.isCredit ? "Credit available now" : "Balance now")
            } footer: {
                Text(wallet.isCredit
                     ? "Look it up in your bank's app (“cupo disponible”). From now on purchases take from it and payments add back."
                     : wallet.isCash ? "Count what's in your wallet. Cash entries take from it until you update it again." : "Look it up in your bank's app. Every movement after adds to it or takes from it.")
            }
            if let expected {
                Section {
                    LabeledContent("Expected", value: cop(minor: expected))
                    if let entered {
                        let diff = Decimal(entered - expected) / 100
                        LabeledContent("Difference") {
                            Text(diff == 0 ? tr("None") : (diff > 0 ? "+" : "−") + cop(abs(diff)))
                                .foregroundStyle(diff < 0 ? AppColors.negative : diff > 0 ? AppColors.positive : AppColors.secondaryText)
                                .monospacedDigit()
                        }
                        if diff != 0 {
                            Label(Self.meaning(of: diff, credit: wallet.isCredit), systemImage: diff < 0 && wallet.isCredit ? "percent" : "info.circle")
                                .font(AppTypography.caption)
                                .foregroundStyle(AppColors.secondaryText)
                        }
                    }
                } footer: {
                    Text(wallet.isCredit
                         ? "The difference is kept in the card's history; less credit than expected adds up as interest and fees month by month."
                         : "The difference is kept in the wallet's history.")
                }
            }
            if let error = store.errorMessage {
                Section { Text(error).foregroundStyle(AppColors.negative).font(AppTypography.caption) }
            }
        }
        .navigationTitle(wallet.name)
        .navigationBarTitleDisplayMode(.inline)
        .onAppear { focused = true }
        .toolbar {
            ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
            ToolbarItem(placement: .confirmationAction) {
                Button("Save") {
                    guard let minor = entered else { return }
                    Task { if await store.checkIn(wallet, amountMinor: minor) { dismiss() } }
                }
                .disabled(entered == nil)
            }
        }
    }
}
