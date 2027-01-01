//
//  BulkEditView.swift
//  MyLife
//
//  Find transactions with filters (same matching as rules), pick all or some,
//  and give them one category — or turn the filter into a rule.
//

import SwiftUI

struct BulkEditView: View {
    @Environment(MoneyStore.self) private var store

    @State private var conditions: [RuleCondition] = [RuleCondition(field: .text, op: .contains, value: "")]
    @State private var matchAll = true
    @State private var uncategorizedOnly = true
    @State private var results: [RemoteTransaction] = []
    @State private var total = 0
    @State private var selected: Set<String> = []
    @State private var isSearching = false
    @State private var pickingCategory = false
    @State private var creatingRule = false
    @State private var message: String?
    @State private var remembering: MomentRequest?

    /// Conditions with a value; an empty filter lists everything.
    private var activeConditions: [RuleCondition] {
        conditions.filter { !$0.value.trimmingCharacters(in: .whitespaces).isEmpty }
    }

    private var searchKey: String {
        activeConditions.map { "\($0.field.rawValue)|\($0.op.rawValue)|\($0.value)" }.joined(separator: ";") + "\(matchAll)\(uncategorizedOnly)"
    }

    var body: some View {
        List {
            Section {
                ForEach($conditions) { $condition in
                    ConditionRow(condition: $condition)
                }
                .onDelete { conditions.remove(atOffsets: $0) }
                if conditions.count < 8 {
                    Button { conditions.append(RuleCondition(field: .merchant, op: .contains, value: "")) } label: {
                        Label("Add Filter", systemImage: "plus")
                    }
                }
                if conditions.count > 1 {
                    Picker("Combine", selection: $matchAll) {
                        Text("Match all (AND)").tag(true)
                        Text("Match any (OR)").tag(false)
                    }
                    .pickerStyle(.segmented)
                }
                Toggle("Only uncategorized", isOn: $uncategorizedOnly)
            } header: {
                Text("Filters")
            } footer: {
                Text("Upper/lower case and accents don't matter. “Any text” looks in the merchant, its name and the message.")
            }

            Section {
                if results.isEmpty && !isSearching {
                    Text(activeConditions.isEmpty && !uncategorizedOnly ? "Add a filter to narrow the list." : "Nothing matches.")
                        .foregroundStyle(AppColors.secondaryText)
                }
                ForEach(results) { t in
                    HStack(spacing: AppSpacing.md) {
                        Button { toggle(t.id) } label: { ResultRow(transaction: t, category: store.category(id: t.categoryId), selected: selected.contains(t.id)) }
                        Button { remembering = MomentRequest(id: t.id, date: t.date, title: t.title, amount: t.amountText) } label: {
                            Image(systemName: "clock.arrow.circlepath").font(.title3).foregroundStyle(AppColors.accent)
                        }
                        .accessibilityLabel("What was I doing?")
                    }
                    .buttonStyle(.borderless)
                }
            } header: {
                HStack {
                    Text(total > results.count ? "\(results.count) of \(total) results" : "\(total) result\(total == 1 ? "" : "s")")
                    Spacer()
                    if !results.isEmpty {
                        Button(selected.count == results.count ? "Select None" : "Select All") {
                            selected = selected.count == results.count ? [] : Set(results.map(\.id))
                        }
                        .font(AppTypography.caption.weight(.semibold))
                        .textCase(nil)
                    }
                }
            } footer: {
                if !results.isEmpty { Text("Don't remember one? Tap \(Image(systemName: "clock.arrow.circlepath")) to see where you were and what you were doing.") }
            }
        }
        .navigationTitle("Bulk Edit")
        .navigationBarTitleDisplayMode(.inline)
        .overlay(alignment: .top) {
            if isSearching { ProgressView().padding(.top, AppSpacing.sm) }
        }
        .safeAreaInset(edge: .bottom) { actionBar }
        .task(id: searchKey) {
            try? await Task.sleep(for: .milliseconds(350))
            guard !Task.isCancelled else { return }
            await runSearch()
        }
        .sheet(isPresented: $pickingCategory) {
            NavigationStack {
                CategoryPickerView(selectedId: nil) { picked in
                    let category: TransactionEdit.Category = if let picked { .set(picked.id) } else { .clear }
                    Task { await apply(category: category, excluded: nil, label: picked?.name ?? tr("Uncategorized")) }
                }
            }
        }
        .sheet(item: $remembering) { request in
            NavigationStack {
                MomentView(request: request)
                    .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { remembering = nil } } }
            }
        }
        .sheet(isPresented: $creatingRule) {
            NavigationStack { RuleEditorView(conditions: activeConditions, categoryId: nil) }
        }
    }

    private var actionBar: some View {
        VStack(spacing: AppSpacing.sm) {
            if let message {
                Label(message, systemImage: "checkmark.circle.fill")
                    .font(AppTypography.subheadline)
                    .foregroundStyle(AppColors.positive)
            }
            if let error = store.errorMessage {
                Text(error).font(AppTypography.caption).foregroundStyle(AppColors.negative)
            }
            HStack(spacing: AppSpacing.sm) {
                Button {
                    pickingCategory = true
                } label: {
                    Label(selected.isEmpty ? "Set Category" : "Set Category (\(selected.count))", systemImage: "tag.fill")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .disabled(selected.isEmpty)

                Menu {
                    Button { Task { await apply(category: nil, excluded: true, label: tr("Excluded")) } } label: {
                        Label("Exclude from Totals", systemImage: "eye.slash")
                    }
                    Button { Task { await apply(category: nil, excluded: false, label: tr("Included")) } } label: {
                        Label("Include in Totals", systemImage: "eye")
                    }
                    .disabled(selected.isEmpty)
                    Divider()
                    Button { creatingRule = true } label: {
                        Label("Create Rule from Filters", systemImage: "wand.and.stars")
                    }
                    .disabled(activeConditions.isEmpty || !matchAll)
                } label: {
                    Image(systemName: "ellipsis.circle").font(.title2)
                }
                .disabled(selected.isEmpty && (activeConditions.isEmpty || !matchAll))
            }
        }
        .padding(.horizontal, AppSpacing.lg)
        .padding(.vertical, AppSpacing.md)
        .background(.bar)
    }

    private func toggle(_ id: String) {
        if selected.contains(id) { selected.remove(id) } else { selected.insert(id) }
    }

    private func runSearch() async {
        isSearching = true
        defer { isSearching = false }
        guard let result = await store.search(activeConditions, matchAll: matchAll, uncategorizedOnly: uncategorizedOnly) else { return }
        results = result.transactions
        total = result.total
        // Keep only selections that are still in the results.
        selected.formIntersection(results.map(\.id))
    }

    private func apply(category: TransactionEdit.Category?, excluded: Bool?, label: String) async {
        let ids = Array(selected)
        guard !ids.isEmpty, let updated = await store.bulkUpdate(ids: ids, category: category, excluded: excluded) else { return }
        message = tr("\(label): \(updated) transaction\(updated == 1 ? "" : "s")")
        selected = []
        await runSearch()
        try? await Task.sleep(for: .seconds(3))
        message = nil
    }
}

private struct ResultRow: View {
    let transaction: RemoteTransaction
    let category: RemoteCategory?
    let selected: Bool

    var body: some View {
        HStack(spacing: AppSpacing.md) {
            Image(systemName: selected ? "checkmark.circle.fill" : "circle")
                .font(.title3)
                .foregroundStyle(selected ? AppColors.accent : Color.secondary)
            VStack(alignment: .leading, spacing: 2) {
                Text(transaction.title).font(AppTypography.subheadline.weight(.semibold)).lineLimit(1)
                Text(detail).font(AppTypography.caption).foregroundStyle(AppColors.secondaryText).lineLimit(1)
            }
            Spacer(minLength: AppSpacing.sm)
            Text(transaction.amountText ?? "—")
                .font(AppTypography.subheadline.monospacedDigit())
                .foregroundStyle(transaction.isOutgoing ? AppColors.primaryText : AppColors.positive)
        }
        .foregroundStyle(AppColors.primaryText)
        .opacity(transaction.excluded ? 0.5 : 1)
    }

    private var detail: String {
        var parts = [transaction.date.formatted(.dateTime.day().month(.abbreviated).hour().minute())]
        parts.append(category?.name ?? tr("Uncategorized"))
        if let institution = transaction.institution { parts.append(institution) }
        if transaction.excluded { parts.append(tr("excluded")) }
        return parts.joined(separator: " · ")
    }
}
