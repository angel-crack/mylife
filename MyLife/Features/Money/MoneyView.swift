//
//  MoneyView.swift
//  MyLife
//

import SwiftUI

struct MoneyView: View {
    @Environment(AuthService.self) private var auth
    @State private var store: MoneyStore

    init(eventRepository: EventRepository?) {
        _store = State(initialValue: MoneyStore(eventRepository: eventRepository))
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
            .toolbar {
                if auth.state == .signedIn {
                    ToolbarItem(placement: .topBarTrailing) {
                        Menu {
                            NavigationLink { CategoriesView() } label: { Label("Categories", systemImage: "square.grid.2x2") }
                            NavigationLink { RulesView() } label: { Label("Rules", systemImage: "wand.and.stars") }
                            NavigationLink { BulkEditView() } label: { Label("Bulk Edit", systemImage: "checklist") }
                        } label: {
                            Image(systemName: "slider.horizontal.3")
                        }
                        .accessibilityLabel("Categories and Rules")
                    }
                }
            }
        }
        .environment(store)
        .task(id: auth.state) {
            if auth.state == .signedIn { await store.load() }
        }
    }

    private var transactionList: some View {
        List {
            Section {
                HStack(spacing: AppSpacing.sm) {
                    MetricCard(title: "Spent this month", value: store.monthSpentText, symbolName: "creditcard.fill", tint: .orange)
                    MetricCard(title: "Received", value: store.monthIncomeText, symbolName: "arrow.down.circle.fill", tint: .green)
                }
                .listRowInsets(EdgeInsets())
                .listRowBackground(Color.clear)
            }

            if store.needsReviewCount > 0 || store.uncategorizedCount > 0 {
                Section {
                    if store.needsReviewCount > 0 {
                        Label("\(store.needsReviewCount) need an amount or review", systemImage: "exclamationmark.bubble.fill")
                            .foregroundStyle(AppColors.warning)
                    }
                    if store.uncategorizedCount > 0 {
                        NavigationLink { BulkEditView() } label: {
                            Label("\(store.uncategorizedCount) without a category. Sort them in bulk, or tap one and **Create Rule** so the next ones sort themselves.", systemImage: "tag")
                                .foregroundStyle(AppColors.secondaryText)
                        }
                    }
                }
                .font(AppTypography.subheadline)
            }

            if !store.categories.isEmpty, !store.monthSpendingByCategory.isEmpty {
                Section("This month by category") {
                    ForEach(store.monthSpendingByCategory.prefix(6), id: \.category?.id) { item in
                        HStack(spacing: AppSpacing.md) {
                            if let category = item.category {
                                CategoryBadge(category, size: 26)
                            } else {
                                CategoryBadge(icon: "circle.dashed", tint: .gray, size: 26)
                            }
                            Text(item.category?.name ?? "Uncategorized")
                            Text("\(item.count)").font(AppTypography.caption).foregroundStyle(AppColors.secondaryText)
                            Spacer()
                            Text(MoneyStore.format(item.total, currency: "COP")).monospacedDigit()
                        }
                        .font(AppTypography.subheadline)
                    }
                }
            }

            if let error = store.errorMessage {
                Section {
                    Label(error, systemImage: "exclamationmark.triangle.fill")
                        .foregroundStyle(AppColors.negative)
                        .font(AppTypography.subheadline)
                }
            }

            if store.transactions.isEmpty && !store.isLoading && store.errorMessage == nil {
                Section {
                    Text("No transactions yet. Set up a Shortcuts automation that runs **Report Transaction** when your bank sends a message.")
                        .font(AppTypography.subheadline)
                        .foregroundStyle(AppColors.secondaryText)
                }
            }

            ForEach(store.days, id: \.day) { group in
                Section(group.day.formatted(.dateTime.weekday(.wide).day().month())) {
                    ForEach(group.items) { t in
                        NavigationLink {
                            TransactionDetailView(transactionId: t.id)
                        } label: {
                            TransactionRow(transaction: t, category: store.category(id: t.categoryId))
                        }
                        .swipeActions {
                            if !t.isMissingAmount {
                                Button(t.excluded ? "Include" : "Exclude") {
                                    Task { await store.toggleExcluded(t) }
                                }
                                .tint(t.excluded ? .green : .gray)
                            }
                        }
                    }
                }
            }
        }
        .listStyle(.insetGrouped)
        .refreshable { await store.load() }
        .overlay {
            if store.isLoading && store.transactions.isEmpty { ProgressView() }
        }
    }
}

private struct TransactionRow: View {
    let transaction: RemoteTransaction
    let category: RemoteCategory?

    var body: some View {
        HStack(alignment: .center, spacing: AppSpacing.md) {
            if let category {
                CategoryBadge(category)
            } else if transaction.isMissingAmount || !transaction.parsed {
                CategoryBadge(icon: "exclamationmark", tint: AppColors.warning)
            } else {
                CategoryBadge(icon: symbol, tint: .gray)
            }

            VStack(alignment: .leading, spacing: 2) {
                Text(transaction.title)
                    .font(AppTypography.headline)
                    .lineLimit(1)
                Text(detail)
                    .font(AppTypography.caption)
                    .foregroundStyle(AppColors.secondaryText)
                    .lineLimit(transaction.parsed ? 1 : 2)
            }

            Spacer(minLength: AppSpacing.sm)

            if let amount = transaction.amountText {
                Text(amount)
                    .font(AppTypography.body.monospacedDigit())
                    .foregroundStyle(transaction.isOutgoing ? AppColors.primaryText : AppColors.positive)
                    .strikethrough(transaction.excluded)
            } else {
                Text("Add amount")
                    .font(AppTypography.caption.weight(.semibold))
                    .foregroundStyle(AppColors.warning)
            }
        }
        .opacity(transaction.excluded ? 0.5 : 1)
    }

    private var symbol: String {
        switch transaction.kind {
        case "transfer_out", "transfer_in": "arrow.left.arrow.right"
        case "payment": "doc.text.fill"
        case "income": "banknote.fill"
        default: transaction.instrumentType == "credit_card" ? "creditcard.fill" : "cart.fill"
        }
    }

    private var detail: String {
        guard transaction.parsed else { return transaction.body }
        var parts: [String] = []
        if let category { parts.append(category.name) }
        if let institution = transaction.institution { parts.append(institution) }
        if let last4 = transaction.instrumentLast4 { parts.append("•••\(last4.suffix(4))") }
        parts.append(transaction.date.formatted(date: .omitted, time: .shortened))
        if transaction.excluded { parts.append("excluded") }
        return parts.joined(separator: " · ")
    }
}
