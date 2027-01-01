//
//  CategoriesView.swift
//  MyLife
//

import SwiftUI

/// All categories, split into expenses and income, with what each holds this month.
struct CategoriesView: View {
    @Environment(MoneyStore.self) private var store
    @State private var editing: RemoteCategory?
    @State private var creating = false

    var body: some View {
        List {
            if store.categories.isEmpty {
                Section {
                    VStack(alignment: .leading, spacing: AppSpacing.sm) {
                        Text("No categories yet")
                            .font(AppTypography.headline)
                        Text("Start with a suggested set (food, transport, bills, salary…) and rename or delete what you don't need.")
                            .font(AppTypography.subheadline)
                            .foregroundStyle(AppColors.secondaryText)
                        Button("Add Suggested Categories") { Task { await store.addSuggestedCategories() } }
                            .buttonStyle(.borderedProminent)
                            .padding(.top, AppSpacing.xs)
                    }
                    .padding(.vertical, AppSpacing.xs)
                }
            }

            section("Expenses", kind: "expense")
            section("Income", kind: "income")

            if let error = store.errorMessage {
                Section { Text(error).foregroundStyle(AppColors.negative).font(AppTypography.caption) }
            }
        }
        .navigationTitle("Categories")
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button { creating = true } label: { Image(systemName: "plus") }
                    .accessibilityLabel("New Category")
            }
        }
        .sheet(isPresented: $creating) {
            NavigationStack { CategoryEditorView() }
        }
        .sheet(item: $editing) { category in
            NavigationStack { CategoryEditorView(category: category) }
        }
    }

    @ViewBuilder
    private func section(_ title: String, kind: String) -> some View {
        let items = store.categories.filter { $0.kind == kind }
        if !items.isEmpty {
            Section(title) {
                ForEach(items) { category in
                    Button { editing = category } label: {
                        HStack(spacing: AppSpacing.md) {
                            CategoryBadge(category)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(category.name).foregroundStyle(AppColors.primaryText)
                                Text(detail(for: category))
                                    .font(AppTypography.caption)
                                    .foregroundStyle(AppColors.secondaryText)
                            }
                            Spacer()
                            Image(systemName: "chevron.right")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(.tertiary)
                        }
                    }
                }
            }
        }
    }

    private func detail(for category: RemoteCategory) -> String {
        let txs = store.transactions.filter { $0.categoryId == category.id && $0.counts }
        let rules = store.rules.filter { $0.categoryId == category.id }.count
        var parts = [tr("\(txs.count) transaction\(txs.count == 1 ? "" : "s")")]
        if rules > 0 { parts.append(tr("\(rules) rule\(rules == 1 ? "" : "s")")) }
        return parts.joined(separator: " · ")
    }
}

/// Pick a category for a transaction or a rule (or create one on the spot).
struct CategoryPickerView: View {
    @Environment(MoneyStore.self) private var store
    @Environment(\.dismiss) private var dismiss

    let selectedId: String?
    var allowsNone = true
    /// Which kind to list first (income for money received).
    var preferredKind = "expense"
    let onPick: (RemoteCategory?) -> Void

    @State private var creating = false

    var body: some View {
        List {
            if allowsNone {
                Button {
                    onPick(nil)
                    dismiss()
                } label: {
                    row(icon: "circle.dashed", tint: .gray, name: tr("Uncategorized"), selected: selectedId == nil)
                }
            }
            ForEach(kindsInOrder, id: \.self) { kind in
                let items = store.categories.filter { $0.kind == kind }
                if !items.isEmpty {
                    Section(kind == "income" ? "Income" : "Expenses") {
                        ForEach(items) { category in
                            Button {
                                onPick(category)
                                dismiss()
                            } label: {
                                row(icon: category.icon, tint: category.tint, name: category.name, selected: category.id == selectedId)
                            }
                        }
                    }
                }
            }
            Section {
                Button { creating = true } label: { Label("New Category…", systemImage: "plus") }
                if store.categories.isEmpty {
                    Button { Task { await store.addSuggestedCategories() } } label: {
                        Label("Add Suggested Categories", systemImage: "sparkles")
                    }
                }
            }
        }
        .navigationTitle("Category")
        .navigationBarTitleDisplayMode(.inline)
        .sheet(isPresented: $creating) {
            NavigationStack {
                CategoryEditorView(defaultKind: preferredKind) { created in
                    onPick(created)
                    dismiss()
                }
            }
        }
    }

    private var kindsInOrder: [String] {
        preferredKind == "income" ? ["income", "expense"] : ["expense", "income"]
    }

    private func row(icon: String, tint: Color, name: String, selected: Bool) -> some View {
        HStack(spacing: AppSpacing.md) {
            CategoryBadge(icon: icon, tint: tint)
            Text(name).foregroundStyle(AppColors.primaryText)
            Spacer()
            if selected {
                Image(systemName: "checkmark").foregroundStyle(AppColors.accent).fontWeight(.semibold)
            }
        }
    }
}
