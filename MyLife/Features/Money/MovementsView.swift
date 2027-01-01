//
//  MovementsView.swift
//  MyLife
//
//  Every movement in the chosen period and filters, grouped by day.
//  Long-press and drag one onto another to merge it; swipe to delete or exclude.
//

import SwiftUI

struct MovementsView: View {
    @Environment(MoneyStore.self) private var store
    @Binding var filter: MoneyFilter
    @State private var dropTarget: String?

    var body: some View {
        let items = store.filtered(filter)
        List {
            Section {
                HStack(spacing: AppSpacing.sm) {
                    MetricCard(title: tr("Spent"), value: MoneyStore.total(items.filter { $0.counts && $0.isOutgoing }),
                               subtitle: filter.period.label, symbolName: "creditcard.fill", tint: .orange)
                    MetricCard(title: tr("Received"), value: MoneyStore.total(items.filter { $0.counts && !$0.isOutgoing }),
                               subtitle: tr("\(items.count) movement\(items.count == 1 ? "" : "s")"), symbolName: "arrow.down.circle.fill", tint: .green)
                }
                .listRowInsets(EdgeInsets())
                .listRowBackground(Color.clear)
                .listRowSeparator(.hidden)
            }

            if let budget = filter.period.budgetPeriod, !store.fixedExpenses.isEmpty {
                Section { FixedExpensesCard(period: budget) }
            }

            Section {
                MoneyFilterBar(filter: $filter)
                    .listRowInsets(EdgeInsets())
                    .listRowBackground(Color.clear)
                    .listRowSeparator(.hidden)
            }
            .listSectionSpacing(AppSpacing.md)

            hints

            if let error = store.errorMessage {
                Section {
                    Label(error, systemImage: "exclamationmark.triangle.fill")
                        .foregroundStyle(AppColors.negative)
                        .font(AppTypography.subheadline)
                }
            }

            if items.isEmpty && !store.isLoading {
                Section {
                    Text(store.transactions.isEmpty
                         ? "No transactions yet. Set up a Shortcuts automation that runs **Report Transaction** when your bank sends a message."
                         : "Nothing matches this period and these filters.")
                        .font(AppTypography.subheadline)
                        .foregroundStyle(AppColors.secondaryText)
                }
            }

            ForEach(store.days(items, newestFirst: filter.newestFirst), id: \.day) { group in
                Section(group.day.formatted(.dateTime.weekday(.wide).day().month())) {
                    ForEach(group.items) { t in row(t) }
                }
            }
        }
        .listStyle(.insetGrouped)
        .refreshable { await store.load() }
        .task(id: filter.period) { await store.ensureLoaded(filter.period) }
        .overlay {
            if store.isLoading && store.transactions.isEmpty { ProgressView() }
        }
    }

    @ViewBuilder
    private var hints: some View {
        let waiting = PendingReports.shared.items.count
        if waiting > 0 || !store.duplicateGroups.isEmpty || store.needsReviewCount > 0 || store.uncategorizedCount > 0 {
            Section {
                if waiting > 0 {
                    NavigationLink { PendingReportsView() } label: {
                        Label("\(waiting) message\(waiting == 1 ? "" : "s") waiting to be sent", systemImage: "icloud.slash")
                            .foregroundStyle(AppColors.warning)
                    }
                }
                if !store.duplicateGroups.isEmpty {
                    NavigationLink { DuplicatesView() } label: {
                        Label("\(store.duplicateGroups.count) possible duplicate\(store.duplicateGroups.count == 1 ? "" : "s") to review", systemImage: "link")
                            .foregroundStyle(AppColors.warning)
                    }
                }
                if store.needsReviewCount > 0 {
                    Button { showNeedsReview() } label: {
                        Label("\(store.needsReviewCount) need an amount or review", systemImage: "exclamationmark.bubble.fill")
                            .foregroundStyle(AppColors.warning)
                    }
                }
                if store.uncategorizedCount > 0 {
                    NavigationLink { BulkEditView() } label: {
                        Label("\(store.uncategorizedCount) without a category. Sort them in bulk.", systemImage: "tag")
                            .foregroundStyle(AppColors.secondaryText)
                    }
                }
            }
            .font(AppTypography.subheadline)
        }
    }

    /// Shows every movement the hint counts, also when they're outside the period on screen.
    private func showNeedsReview() {
        let pending = store.needsReview
        var f = MoneyFilter(period: filter.period, onlyNeedsReview: true, newestFirst: filter.newestFirst)
        if store.filtered(f).count < pending.count {
            let periods = Set(pending.map { store.budgetCalendar.period(containing: $0.date) })
            f.period = periods.count == 1 ? .budget(periods.first!) : .all
        }
        filter = f
    }

    private func row(_ t: RemoteTransaction) -> some View {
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
