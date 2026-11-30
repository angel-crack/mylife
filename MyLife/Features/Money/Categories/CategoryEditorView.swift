//
//  CategoryEditorView.swift
//  MyLife
//

import SwiftUI

/// Create or edit a category: name, expense/income, icon and color.
struct CategoryEditorView: View {
    @Environment(MoneyStore.self) private var store
    @Environment(\.dismiss) private var dismiss

    let category: RemoteCategory?
    var onSaved: ((RemoteCategory) -> Void)?

    @State private var name: String
    @State private var kind: String
    @State private var icon: String
    @State private var color: CategoryColor
    @State private var isSaving = false
    @State private var confirmDelete = false

    init(category: RemoteCategory? = nil, defaultKind: String = "expense", onSaved: ((RemoteCategory) -> Void)? = nil) {
        self.category = category
        self.onSaved = onSaved
        _name = State(initialValue: category?.name ?? "")
        _kind = State(initialValue: category?.kind ?? defaultKind)
        _icon = State(initialValue: category?.icon ?? "tag.fill")
        _color = State(initialValue: CategoryColor(rawValue: category?.color ?? "") ?? .blue)
    }

    private var trimmedName: String { name.trimmingCharacters(in: .whitespacesAndNewlines) }

    var body: some View {
        Form {
            Section {
                HStack(spacing: AppSpacing.md) {
                    CategoryBadge(icon: icon, tint: color.color, size: 44)
                    TextField("Name", text: $name)
                        .font(AppTypography.headline)
                        .submitLabel(.done)
                }
                Picker("Type", selection: $kind) {
                    Text("Expense").tag("expense")
                    Text("Income").tag("income")
                }
                .pickerStyle(.segmented)
            }

            Section("Color") {
                LazyVGrid(columns: Array(repeating: GridItem(.flexible()), count: 6), spacing: AppSpacing.md) {
                    ForEach(CategoryColor.allCases) { token in
                        Circle()
                            .fill(token.color.gradient)
                            .frame(width: 34, height: 34)
                            .overlay {
                                if token == color {
                                    Image(systemName: "checkmark").font(.caption.bold()).foregroundStyle(.white)
                                }
                            }
                            .onTapGesture { color = token }
                            .accessibilityLabel(token.rawValue)
                            .accessibilityAddTraits(token == color ? .isSelected : [])
                    }
                }
                .padding(.vertical, AppSpacing.xs)
            }

            Section("Icon") {
                LazyVGrid(columns: Array(repeating: GridItem(.flexible()), count: 6), spacing: AppSpacing.md) {
                    ForEach(CategoryIcons.all, id: \.self) { symbol in
                        Image(systemName: symbol)
                            .font(.title3)
                            .frame(width: 40, height: 40)
                            .foregroundStyle(symbol == icon ? .white : AppColors.primaryText)
                            .background(symbol == icon ? AnyShapeStyle(color.color.gradient) : AnyShapeStyle(AppColors.surface), in: RoundedRectangle(cornerRadius: 10))
                            .onTapGesture { icon = symbol }
                            .accessibilityLabel(symbol)
                    }
                }
                .padding(.vertical, AppSpacing.xs)
            }

            if let error = store.errorMessage {
                Section { Text(error).foregroundStyle(AppColors.negative).font(AppTypography.caption) }
            }

            if category != nil {
                Section {
                    Button("Delete Category", role: .destructive) { confirmDelete = true }
                } footer: {
                    Text("Its rules are deleted too, and its transactions become uncategorized.")
                }
            }
        }
        .navigationTitle(category == nil ? "New Category" : "Edit Category")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .confirmationAction) {
                Button("Save") { Task { await save() } }
                    .disabled(trimmedName.isEmpty || isSaving)
            }
        }
        .confirmationDialog("Delete “\(category?.name ?? "")”?", isPresented: $confirmDelete, titleVisibility: .visible) {
            Button("Delete", role: .destructive) {
                Task {
                    if let category { await store.deleteCategory(category) }
                    dismiss()
                }
            }
        }
    }

    private func save() async {
        isSaving = true
        defer { isSaving = false }
        let draft = CategoryDraft(name: trimmedName, icon: icon, color: color.rawValue, kind: kind)
        if let saved = await store.saveCategory(id: category?.id, draft) {
            onSaved?(saved)
            dismiss()
        }
    }
}
