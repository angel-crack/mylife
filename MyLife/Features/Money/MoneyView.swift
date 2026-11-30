//
//  MoneyView.swift
//  MyLife
//

import SwiftUI

struct MoneyView: View {
    @Environment(AuthService.self) private var auth
    @State private var viewModel: MoneyViewModel

    init(eventRepository: EventRepository?) {
        _viewModel = State(initialValue: MoneyViewModel(eventRepository: eventRepository))
    }

    var body: some View {
        NavigationStack {
            Group {
                if auth.state == .signedIn {
                    transactionList
                } else {
                    EmptyStateView(
                        symbolName: "person.crop.circle.badge.checkmark",
                        title: "Sign in to see your money",
                        message: auth.lastError ?? "Transactions reported from your bank notifications appear here.",
                        actionTitle: auth.state == .signingIn ? nil : "Sign In",
                        action: { Task { await auth.signIn() } }
                    )
                }
            }
            .navigationTitle("Money")
            .background(AppColors.groupedBackground)
        }
        .task(id: auth.state) {
            if auth.state == .signedIn { await viewModel.load() }
        }
    }

    private var transactionList: some View {
        List {
            Section {
                HStack(spacing: AppSpacing.sm) {
                    MetricCard(title: "Spent this month", value: viewModel.monthSpentText, symbolName: "creditcard.fill", tint: .orange)
                    if viewModel.needsReviewCount > 0 {
                        MetricCard(title: "Needs review", value: "\(viewModel.needsReviewCount)", symbolName: "exclamationmark.bubble.fill", tint: AppColors.warning)
                    }
                }
                .listRowInsets(EdgeInsets())
                .listRowBackground(Color.clear)
            }

            if let error = viewModel.errorMessage {
                Section {
                    Label(error, systemImage: "exclamationmark.triangle.fill")
                        .foregroundStyle(AppColors.negative)
                        .font(AppTypography.subheadline)
                }
            }

            if viewModel.transactions.isEmpty && !viewModel.isLoading && viewModel.errorMessage == nil {
                Section {
                    Text("No transactions yet. Set up a Shortcuts automation that runs **Report Transaction** when your bank sends a message.")
                        .font(AppTypography.subheadline)
                        .foregroundStyle(AppColors.secondaryText)
                }
            }

            ForEach(viewModel.days, id: \.day) { group in
                Section(group.day.formatted(.dateTime.weekday(.wide).day().month())) {
                    ForEach(group.items) { t in
                        TransactionRow(transaction: t)
                            .swipeActions {
                                if t.parsed {
                                    Button(t.excluded ? "Include" : "Exclude") {
                                        Task { await viewModel.toggleExcluded(t) }
                                    }
                                    .tint(t.excluded ? .green : .gray)
                                }
                            }
                    }
                }
            }
        }
        .listStyle(.insetGrouped)
        .refreshable { await viewModel.load() }
        .overlay {
            if viewModel.isLoading && viewModel.transactions.isEmpty { ProgressView() }
        }
    }
}

private struct TransactionRow: View {
    let transaction: RemoteTransaction

    var body: some View {
        HStack(alignment: .top, spacing: AppSpacing.md) {
            Image(systemName: symbol)
                .font(.title3)
                .foregroundStyle(transaction.parsed ? AppColors.accent : AppColors.warning)
                .frame(width: 28)

            VStack(alignment: .leading, spacing: AppSpacing.xs) {
                Text(transaction.title)
                    .font(AppTypography.headline)
                    .lineLimit(1)
                if transaction.parsed {
                    Text(detail)
                        .font(AppTypography.caption)
                        .foregroundStyle(AppColors.secondaryText)
                } else {
                    Text(transaction.body)
                        .font(AppTypography.caption)
                        .foregroundStyle(AppColors.secondaryText)
                        .lineLimit(3)
                }
            }

            Spacer(minLength: AppSpacing.sm)

            if let amount = transaction.amountText {
                Text(amount)
                    .font(AppTypography.body.monospacedDigit())
                    .foregroundStyle(transaction.isOutgoing ? AppColors.primaryText : AppColors.positive)
                    .strikethrough(transaction.excluded)
            }
        }
        .opacity(transaction.excluded ? 0.5 : 1)
    }

    private var symbol: String {
        guard transaction.parsed else { return "exclamationmark.bubble.fill" }
        switch transaction.kind {
        case "transfer_out", "transfer_in": return "arrow.left.arrow.right"
        case "payment": return "doc.text.fill"
        default: return transaction.instrumentType == "credit_card" ? "creditcard.fill" : "cart.fill"
        }
    }

    private var detail: String {
        var parts: [String] = []
        if let institution = transaction.institution { parts.append(institution) }
        if let last4 = transaction.instrumentLast4 { parts.append("•••\(last4.suffix(4))") }
        parts.append(transaction.date.formatted(date: .omitted, time: .shortened))
        if transaction.excluded { parts.append("excluded") }
        return parts.joined(separator: " · ")
    }
}
