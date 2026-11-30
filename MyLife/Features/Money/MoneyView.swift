//
//  MoneyView.swift
//  MyLife
//

import SwiftUI

struct MoneyView: View {
    @Environment(AuthService.self) private var auth
    @State private var store: MoneyStore
    @State private var tab: Tab = .movements
    @State private var addingCash = false
    @State private var dropTarget: String?

    enum Tab: Hashable { case movements, duplicates }

    init(eventRepository: EventRepository?) {
        _store = State(initialValue: MoneyStore(eventRepository: eventRepository))
    }

    var body: some View {
        NavigationStack {
            Group {
                if auth.state == .signedIn {
                    VStack(spacing: 0) {
                        Picker("View", selection: $tab) {
                            Text("Movements").tag(Tab.movements)
                            Text(store.duplicateGroups.isEmpty ? "Duplicates" : "Duplicates (\(store.duplicateGroups.count))").tag(Tab.duplicates)
                        }
                        .pickerStyle(.segmented)
                        .padding(.horizontal, AppSpacing.lg)
                        .padding(.vertical, AppSpacing.sm)
                        if tab == .movements { transactionList } else { DuplicatesView() }
                    }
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
                        Button { addingCash = true } label: { Image(systemName: "plus") }
                            .accessibilityLabel("New Cash Entry")
                    }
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
        .overlay(alignment: .bottom) { undoToast }
        .sheet(isPresented: $addingCash) {
            NavigationStack { ManualEntryView() }.environment(store)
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

            if !store.duplicateGroups.isEmpty {
                Section {
                    Button { tab = .duplicates } label: {
                        Label("\(store.duplicateGroups.count) possible duplicate\(store.duplicateGroups.count == 1 ? "" : "s") to review", systemImage: "link")
                            .foregroundStyle(AppColors.warning)
                    }
                }
                .font(AppTypography.subheadline)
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
                        // Long-press and drag a row onto another: the dragged one is merged into it.
                        .draggable(t.id) {
                            TransactionRow(transaction: t, category: store.category(id: t.categoryId))
                                .padding()
                                .frame(width: 320)
                                .background(AppColors.surfaceGrouped, in: RoundedRectangle(cornerRadius: 12))
                        }
                        .dropDestination(for: String.self) { ids, _ in
                            guard let dragged = ids.first, dragged != t.id else { return false }
                            Task { await store.merge(dragged, into: t) }
                            return true
                        } isTargeted: { targeted in
                            dropTarget = targeted ? t.id : (dropTarget == t.id ? nil : dropTarget)
                        }
                        .listRowBackground(dropTarget == t.id ? AppColors.accent.opacity(0.18) : nil)
                        .swipeActions {
                            Button(role: .destructive) {
                                Task { await store.delete(t) }
                            } label: {
                                Label("Delete", systemImage: "trash")
                            }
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

extension MoneyView {
    @ViewBuilder
    fileprivate var undoToast: some View {
        if let removal = store.lastRemoval {
            HStack(spacing: AppSpacing.md) {
                Text(removal.message)
                    .font(AppTypography.subheadline)
                    .lineLimit(2)
                Spacer(minLength: 0)
                Button("Undo") { Task { await store.undoLastRemoval() } }
                    .font(AppTypography.subheadline.weight(.semibold))
            }
            .padding(AppSpacing.md)
            .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 14))
            .padding(.horizontal, AppSpacing.lg)
            .padding(.bottom, AppSpacing.xl)
            .transition(.move(edge: .bottom).combined(with: .opacity))
            .animation(.snappy, value: store.lastRemoval)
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
                if transaction.isSuspectedDuplicate {
                    Label("Possible duplicate", systemImage: "link")
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(AppColors.warning)
                }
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
        default: transaction.isManual ? "banknote" : (transaction.instrumentType == "credit_card" ? "creditcard.fill" : "cart.fill")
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
