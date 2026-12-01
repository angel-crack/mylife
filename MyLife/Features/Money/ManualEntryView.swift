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
    @State private var walletId: String?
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
                CurrencyTextField("$ 0", text: $amountText)
                    .focused($amountFocused)
                    .font(.system(.title, design: .rounded).weight(.semibold).monospacedDigit())
            }

            Section {
                TextField(direction == "out" ? "What was it? (e.g. Taxi, Almuerzo)" : "From? (e.g. Venta, Préstamo)", text: $description)
                DatePicker("When", selection: $date, in: ...Date())
                if !store.wallets.isEmpty {
                    Picker("Wallet", selection: $walletId) {
                        Text("Default").tag(String?.none)
                        ForEach(store.wallets.sorted { ($0.isCash ? 0 : 1) < ($1.isCash ? 0 : 1) }) { w in Text(w.name).tag(Optional(w.id)) }
                    }
                }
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
        .onAppear {
            amountFocused = true
            walletId = store.wallets.first(where: \.isCash)?.id
        }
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
            note: trimmedNote.isEmpty ? nil : trimmedNote,
            walletId: walletId
        )
        if await store.createManual(draft) { dismiss() }
    }
}
