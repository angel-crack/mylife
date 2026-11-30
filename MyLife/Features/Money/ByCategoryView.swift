//
//  ByCategoryView.swift
//  MyLife
//
//  Spending (or income) per category for the chosen period: one collapsible
//  section per category, its movements in chronological order.
//

import SwiftUI

struct ByCategoryView: View {
    @Environment(MoneyStore.self) private var store
    @Binding var filter: MoneyFilter
    @State private var showIncome = false
    @State private var collapsed: Set<String> = []

    private struct Group: Identifiable {
        let id: String  // category id or MoneyFilter.uncategorized
        let category: RemoteCategory?
        let items: [RemoteTransaction]
        var total: Decimal { items.filter(\.counts).reduce(0) { $0 + ($1.amount ?? 0) } }
    }

    private func groups() -> (groups: [Group], total: Decimal) {
        var f = filter
        f.direction = showIncome ? .in : .out
        let items = store.filtered(f)
        let grouped = Dictionary(grouping: items, by: { $0.categoryId ?? MoneyFilter.uncategorized })
        let groups = grouped.map { id, txs in
            Group(id: id, category: store.category(id: id), items: txs)
        }
        // Biggest first; uncategorized always last.
        .sorted { a, b in
            if (a.category == nil) != (b.category == nil) { return a.category != nil }
            return a.total > b.total
        }
        return (groups, groups.reduce(0) { $0 + $1.total })
    }

    var body: some View {
        let (groups, total) = groups()
        List {
            Section {
                MoneyFilterBar(filter: $filter, showsDirection: false)
                    .listRowInsets(EdgeInsets())
                    .listRowBackground(Color.clear)
                Picker("Show", selection: $showIncome) {
                    Text("Expenses").tag(false)
                    Text("Income").tag(true)
                }
                .pickerStyle(.segmented)
                .listRowBackground(Color.clear)
                .listRowInsets(EdgeInsets(top: 0, leading: AppSpacing.lg, bottom: 0, trailing: AppSpacing.lg))
            }

            Section {
                HStack(alignment: .firstTextBaseline) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(MoneyStore.format(total, currency: "COP"))
                            .font(.system(.title, design: .rounded).weight(.bold).monospacedDigit())
                        Text("\(showIncome ? "Received" : "Spent") · \(filter.period.label) · \(groups.count) categor\(groups.count == 1 ? "y" : "ies")")
                            .font(AppTypography.caption)
                            .foregroundStyle(AppColors.secondaryText)
                    }
                    Spacer()
                    if !groups.isEmpty {
                        Button(collapsed.count == groups.count ? "Expand All" : "Collapse All") {
                            collapsed = collapsed.count == groups.count ? [] : Set(groups.map(\.id))
                        }
                        .font(AppTypography.caption.weight(.semibold))
                    }
                }
                if total > 0 { shareBar(groups, total: total) }
            }

            if groups.isEmpty && !store.isLoading {
                Section {
                    Text("Nothing in this period with these filters.")
                        .font(AppTypography.subheadline)
                        .foregroundStyle(AppColors.secondaryText)
                }
            }

            ForEach(groups) { group in
                Section {
                    if !collapsed.contains(group.id) {
                        ForEach(group.items) { t in
                            NavigationLink {
                                TransactionDetailView(transactionId: t.id)
                            } label: {
                                TransactionRow(transaction: t, category: group.category)
                            }
                        }
                    }
                } header: {
                    header(group, total: total)
                }
            }
        }
        .listStyle(.insetGrouped)
        .refreshable { await store.load() }
        .task(id: filter.period) { await store.ensureLoaded(filter.period) }
    }

    private func header(_ group: Group, total: Decimal) -> some View {
        Button {
            withAnimation(.snappy) {
                if collapsed.contains(group.id) { collapsed.remove(group.id) } else { collapsed.insert(group.id) }
            }
        } label: {
            HStack(spacing: AppSpacing.sm) {
                Image(systemName: "chevron.right")
                    .font(.caption.weight(.bold))
                    .rotationEffect(.degrees(collapsed.contains(group.id) ? 0 : 90))
                if let category = group.category {
                    CategoryBadge(category, size: 22)
                } else {
                    CategoryBadge(icon: "circle.dashed", tint: .gray, size: 22)
                }
                Text(group.category?.name ?? "Uncategorized")
                    .font(AppTypography.subheadline.weight(.semibold))
                    .foregroundStyle(AppColors.primaryText)
                Text("\(group.items.count)")
                    .font(AppTypography.caption)
                    .foregroundStyle(AppColors.secondaryText)
                Spacer()
                VStack(alignment: .trailing, spacing: 0) {
                    Text(MoneyStore.format(group.total, currency: "COP"))
                        .font(AppTypography.subheadline.weight(.semibold).monospacedDigit())
                        .foregroundStyle(AppColors.primaryText)
                    if total > 0 {
                        Text(NSDecimalNumber(decimal: group.total / total).doubleValue.formatted(.percent.precision(.fractionLength(0))))
                            .font(.caption2)
                            .foregroundStyle(AppColors.secondaryText)
                    }
                }
            }
            .textCase(nil)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityHint(collapsed.contains(group.id) ? "Expands the category" : "Collapses the category")
    }

    /// One bar split by category share.
    private func shareBar(_ groups: [Group], total: Decimal) -> some View {
        GeometryReader { geo in
            HStack(spacing: 1) {
                ForEach(groups) { group in
                    let share = NSDecimalNumber(decimal: group.total / total).doubleValue
                    Rectangle()
                        .fill(group.category?.tint ?? .gray)
                        .frame(width: max(0, geo.size.width * share - 1))
                }
            }
        }
        .frame(height: 10)
        .clipShape(Capsule())
        .accessibilityHidden(true)
    }
}
