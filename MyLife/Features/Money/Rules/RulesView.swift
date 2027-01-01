//
//  RulesView.swift
//  MyLife
//

import SwiftUI

/// Every categorization rule, in the order they're checked (first match wins).
struct RulesView: View {
    @Environment(MoneyStore.self) private var store
    @State private var editing: RemoteRule?
    @State private var creating = false

    var body: some View {
        List {
            if store.rules.isEmpty {
                Section {
                    Text("Rules put new transactions in a category automatically. Open a transaction and tap **Create Rule** to make one from it.")
                        .font(AppTypography.subheadline)
                        .foregroundStyle(AppColors.secondaryText)
                }
            } else {
                Section {
                    ForEach(store.rules) { rule in
                        Button { editing = rule } label: { RuleRow(rule: rule, category: store.category(id: rule.categoryId)) }
                    }
                    .onDelete { offsets in
                        let doomed = offsets.map { store.rules[$0] }
                        Task { for rule in doomed { await store.deleteRule(rule) } }
                    }
                } footer: {
                    Text("Checked top to bottom; the first match wins. Newer rules are on top. A category you pick by hand is never changed by a rule.")
                }
            }
        }
        .navigationTitle("Rules")
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button { creating = true } label: { Image(systemName: "plus") }
                    .accessibilityLabel("New Rule")
            }
        }
        .sheet(isPresented: $creating) { NavigationStack { RuleEditorView() } }
        .sheet(item: $editing) { rule in NavigationStack { RuleEditorView(rule: rule) } }
    }
}

private struct RuleRow: View {
    let rule: RemoteRule
    let category: RemoteCategory?

    var body: some View {
        HStack(spacing: AppSpacing.md) {
            if let category {
                CategoryBadge(category)
            } else {
                CategoryBadge(icon: "questionmark", tint: .gray)
            }
            VStack(alignment: .leading, spacing: 2) {
                Text(rule.summary)
                    .font(AppTypography.subheadline)
                    .foregroundStyle(AppColors.primaryText)
                    .lineLimit(2)
                HStack(spacing: AppSpacing.xs) {
                    Image(systemName: "arrow.turn.down.right")
                    Text(category?.name ?? tr("Missing category"))
                    if let alias = rule.merchantAlias { Text("· as “\(alias)”") }
                    if rule.excluded == true { Text("· excluded") }
                }
                .font(AppTypography.caption)
                .foregroundStyle(AppColors.secondaryText)
            }
        }
    }
}
