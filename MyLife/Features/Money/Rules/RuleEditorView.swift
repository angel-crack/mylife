//
//  RuleEditorView.swift
//  MyLife
//
//  "When a transaction's <field> <is/contains> <value> → <category>".
//  Opened from a transaction (pre-filled from it) or from the Rules list.
//

import SwiftUI

struct RuleEditorView: View {
    @Environment(MoneyStore.self) private var store
    @Environment(\.dismiss) private var dismiss

    let rule: RemoteRule?

    @State private var conditions: [RuleCondition]
    @State private var categoryId: String?
    @State private var merchantAlias: String
    @State private var exclude: Bool
    @State private var applyToExisting = true
    @State private var preview: RulePreview?
    @State private var isSaving = false
    @State private var confirmDelete = false
    @State private var result: String?

    init(rule: RemoteRule) {
        self.rule = rule
        _conditions = State(initialValue: rule.conditions)
        _categoryId = State(initialValue: rule.categoryId)
        _merchantAlias = State(initialValue: rule.merchantAlias ?? "")
        _exclude = State(initialValue: rule.excluded ?? false)
    }

    /// A new rule suggested from a transaction.
    init(from transaction: RemoteTransaction, categoryId: String?) {
        rule = nil
        _conditions = State(initialValue: Self.suggestedConditions(for: transaction))
        _categoryId = State(initialValue: categoryId)
        _merchantAlias = State(initialValue: transaction.merchantAlias ?? "")
        _exclude = State(initialValue: transaction.excluded)
    }

    /// A new, empty rule (from the Rules list).
    init() {
        rule = nil
        _conditions = State(initialValue: [RuleCondition(field: .merchant, op: .contains, value: "")])
        _categoryId = State(initialValue: nil)
        _merchantAlias = State(initialValue: "")
        _exclude = State(initialValue: false)
    }

    /// The most telling thing about a transaction: who it was with, else the account, else the wording.
    static func suggestedConditions(for t: RemoteTransaction) -> [RuleCondition] {
        if let merchant = t.merchant, !merchant.isEmpty {
            return [RuleCondition(field: .merchant, op: .equals, value: merchant)]
        }
        if let account = t.counterpartyAccount, !account.isEmpty {
            return [RuleCondition(field: .counterpartyAccount, op: .equals, value: account)]
        }
        if t.parser == "bancolombia.international_in" {
            return [RuleCondition(field: .body, op: .contains, value: "transferencia internacional")]
        }
        let words = t.body.split(separator: " ").prefix(4).joined(separator: " ")
        return [RuleCondition(field: .body, op: .startsWith, value: words)]
    }

    private var validConditions: [RuleCondition] {
        conditions.filter { !$0.value.trimmingCharacters(in: .whitespaces).isEmpty }
    }

    private var canSave: Bool {
        categoryId != nil && !validConditions.isEmpty && validConditions.count == conditions.count && !isSaving
    }

    var body: some View {
        Form {
            Section {
                ForEach($conditions) { $condition in
                    ConditionRow(condition: $condition)
                }
                .onDelete { conditions.remove(atOffsets: $0) }
                if conditions.count < 5 {
                    Button { conditions.append(RuleCondition(field: .merchant, op: .contains, value: "")) } label: {
                        Label("Add Condition", systemImage: "plus")
                    }
                }
            } header: {
                Text("When a transaction matches")
            } footer: {
                Text("All conditions must match. Upper/lower case and accents don't matter.")
            }

            Section("Then") {
                NavigationLink {
                    CategoryPickerView(selectedId: categoryId, allowsNone: false) { categoryId = $0?.id }
                } label: {
                    HStack {
                        Text("Category")
                        Spacer()
                        if let category = store.category(id: categoryId) {
                            CategoryBadge(category, size: 22)
                            Text(category.name).foregroundStyle(AppColors.secondaryText)
                        } else {
                            Text("Choose").foregroundStyle(AppColors.warning)
                        }
                    }
                }
                TextField("Rename merchant to (optional)", text: $merchantAlias)
                Toggle("Exclude from totals", isOn: $exclude)
            }

            Section {
                Toggle("Also apply to existing transactions", isOn: $applyToExisting)
            } footer: {
                if let preview {
                    let kept = preview.matching - preview.changeable
                    Text("Matches \(preview.matching) stored transaction\(preview.matching == 1 ? "" : "s")"
                         + (kept > 0 ? "; \(kept) keep the category you picked by hand." : "."))
                }
            }

            if let result {
                Section { Label(result, systemImage: "checkmark.circle.fill").foregroundStyle(AppColors.positive) }
            }
            if let error = store.errorMessage {
                Section { Text(error).foregroundStyle(AppColors.negative).font(AppTypography.caption) }
            }
            if rule != nil {
                Section {
                    Button("Delete Rule", role: .destructive) { confirmDelete = true }
                } footer: {
                    Text("Transactions it already categorized keep their category.")
                }
            }
        }
        .navigationTitle(rule == nil ? "New Rule" : "Edit Rule")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .confirmationAction) {
                Button("Save") { Task { await save() } }.disabled(!canSave)
            }
        }
        .task(id: validConditions) {
            // Live count while typing (debounced).
            try? await Task.sleep(for: .milliseconds(350))
            guard !Task.isCancelled, !validConditions.isEmpty else { preview = nil; return }
            preview = await store.preview(validConditions)
        }
        .confirmationDialog("Delete this rule?", isPresented: $confirmDelete, titleVisibility: .visible) {
            Button("Delete", role: .destructive) {
                Task {
                    if let rule { await store.deleteRule(rule) }
                    dismiss()
                }
            }
        }
    }

    private func save() async {
        guard let categoryId else { return }
        isSaving = true
        defer { isSaving = false }
        let alias = merchantAlias.trimmingCharacters(in: .whitespaces)
        let draft = RuleDraft(
            name: nil,
            categoryId: categoryId,
            conditions: validConditions,
            merchantAlias: alias.isEmpty ? nil : alias,
            excluded: exclude ? true : nil,
            applyToExisting: applyToExisting
        )
        if let saved = await store.saveRule(id: rule?.id, draft) {
            if let applied = saved.applied, applied > 0 {
                result = "Applied to \(applied) transaction\(applied == 1 ? "" : "s")."
                try? await Task.sleep(for: .seconds(1))
            }
            dismiss()
        }
    }
}

private struct ConditionRow: View {
    @Binding var condition: RuleCondition

    var body: some View {
        VStack(alignment: .leading, spacing: AppSpacing.sm) {
            HStack {
                Picker("Field", selection: $condition.field) {
                    ForEach(RuleCondition.Field.allCases, id: \.self) { Text($0.label).tag($0) }
                }
                .labelsHidden()
                .fixedSize()
                Picker("Match", selection: $condition.op) {
                    ForEach(RuleCondition.Op.allCases, id: \.self) { Text($0.label).tag($0) }
                }
                .labelsHidden()
                .fixedSize()
                Spacer(minLength: 0)
            }
            TextField("Value", text: $condition.value)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .font(AppTypography.body.monospaced())
        }
        .padding(.vertical, AppSpacing.xs)
    }
}
