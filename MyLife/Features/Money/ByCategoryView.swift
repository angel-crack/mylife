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
    /// Categories start collapsed: the summary first, open the ones you want.
    @State private var expanded: Set<String> = []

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
                HStack(alignment: .firstTextBaseline) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(MoneyStore.format(total, currency: "COP"))
                            .font(.system(.title, design: .rounded).weight(.bold).monospacedDigit())
                        Text([showIncome ? tr("Received") : tr("Spent"), filter.period.label,
                              groups.count == 1 ? tr("1 category") : tr("\(groups.count) categories")].joined(separator: " · "))
                            .font(AppTypography.caption)
                            .foregroundStyle(AppColors.secondaryText)
                    }
                    Spacer()
                    if !groups.isEmpty {
                        Button(expanded.isEmpty ? "Expand All" : "Collapse All") {
                            withAnimation(.snappy) { expanded = expanded.isEmpty ? Set(groups.map(\.id)) : [] }
                        }
                        .font(AppTypography.caption.weight(.semibold))
                    }
                }
                if total > 0 { shareBar(groups, total: total) }
            }

            Section {
                MoneyFilterBar(filter: $filter, showsDirection: false)
                    .listRowInsets(EdgeInsets())
                    .listRowBackground(Color.clear)
                    .listRowSeparator(.hidden)
                Picker("Show", selection: $showIncome) {
                    Text("Expenses").tag(false)
                    Text("Income").tag(true)
                }
                .pickerStyle(.segmented)
                .listRowInsets(EdgeInsets())
                .listRowBackground(Color.clear)
                .listRowSeparator(.hidden)
            }
            .listSectionSpacing(AppSpacing.md)

            if groups.isEmpty && !store.isLoading {
                Section {
                    Text("Nothing in this period with these filters.")
                        .font(AppTypography.subheadline)
                        .foregroundStyle(AppColors.secondaryText)
                }
            }

            ForEach(groups) { group in
                Section {
                    if expanded.contains(group.id) {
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
                if expanded.contains(group.id) { expanded.remove(group.id) } else { expanded.insert(group.id) }
            }
        } label: {
            HStack(spacing: AppSpacing.sm) {
                Image(systemName: "chevron.right")
                    .font(.caption.weight(.bold))
                    .rotationEffect(.degrees(expanded.contains(group.id) ? 90 : 0))
                if let category = group.category {
                    CategoryBadge(category, size: 22)
                } else {
                    CategoryBadge(icon: "circle.dashed", tint: .gray, size: 22)
                }
                Text(group.category?.name ?? tr("Uncategorized"))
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
        .accessibilityHint(expanded.contains(group.id) ? "Collapses the category" : "Expands the category")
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
