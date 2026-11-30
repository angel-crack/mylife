//
//  ManualEntryView.swift
//  MyLife
//
//  A movement without a bank message: cash paid or received.
//

import SwiftUI

struct ManualEntryView: View {
    @Environment(MoneyStore.self) private var store
    @Environment(\.dismiss) private var dismiss

    @State private var amountText = ""
    @State private var direction = "out"
    @State private var description = ""
    @State private var date = Date()
    @State private var categoryId: String?
    @State private var note = ""
    @State private var isSaving = false
    @FocusState private var amountFocused: Bool

    private var amountMinor: Int? { AmountInput.minorUnits(amountText) }
    private var canSave: Bool {
        amountMinor != nil && !description.trimmingCharacters(in: .whitespaces).isEmpty && !isSaving
    }

    var body: some View {
        Form {
            Section {
                Picker("Direction", selection: $direction) {
                    Text("Paid").tag("out")
                    Text("Received").tag("in")
                }
                .pickerStyle(.segmented)
                TextField("Amount", text: $amountText)
                    .keyboardType(.decimalPad)
                    .focused($amountFocused)
                    .font(.system(.title, design: .rounded).weight(.semibold).monospacedDigit())
                if let amountMinor {
                    Text(MoneyStore.format(Decimal(amountMinor) / 100, currency: "COP"))
                        .font(AppTypography.caption)
                        .foregroundStyle(AppColors.secondaryText)
                }
            }

            Section {
                TextField(direction == "out" ? "What was it? (e.g. Taxi, Almuerzo)" : "From? (e.g. Venta, Préstamo)", text: $description)
                DatePicker("When", selection: $date, in: ...Date())
                NavigationLink {
                    CategoryPickerView(selectedId: categoryId, preferredKind: direction == "out" ? "expense" : "income") { categoryId = $0?.id }
                } label: {
                    HStack {
                        Text("Category")
                        Spacer()
                        if let category = store.category(id: categoryId) {
                            CategoryBadge(category, size: 22)
                            Text(category.name).foregroundStyle(AppColors.secondaryText)
                        } else {
                            Text("Automatic (rules)").foregroundStyle(AppColors.secondaryText)
                        }
                    }
                }
                TextField("Note", text: $note, axis: .vertical).lineLimit(1...4)
            } footer: {
                Text("Cash entries count in your totals like any other movement. Without a category, your rules pick one.")
            }

            if let error = store.errorMessage {
                Section { Text(error).foregroundStyle(AppColors.negative).font(AppTypography.caption) }
            }
        }
        .navigationTitle("Cash Entry")
        .navigationBarTitleDisplayMode(.inline)
        .onAppear { amountFocused = true }
        .toolbar {
            ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
            ToolbarItem(placement: .confirmationAction) {
                Button("Save") { Task { await save() } }.disabled(!canSave)
            }
        }
    }

    private func save() async {
        guard let amountMinor else { return }
        isSaving = true
        defer { isSaving = false }
        let trimmedNote = note.trimmingCharacters(in: .whitespacesAndNewlines)
        let draft = ManualDraft(
            amountMinor: amountMinor,
            direction: direction,
            description: description.trimmingCharacters(in: .whitespaces),
            occurredAt: date,
            categoryId: categoryId,
            note: trimmedNote.isEmpty ? nil : trimmedNote
        )
        if await store.createManual(draft) { dismiss() }
    }
}
