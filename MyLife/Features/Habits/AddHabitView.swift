//
//  AddHabitView.swift
//  MyLife
//
//  Form for creating a new habit: icon/color, name/description, direction,
//  and an Advanced Settings section for streak objective, category, and
//  how progress gets registered (a single tap vs a custom metric).
//

import SwiftUI

/// Everything collected by the form; the ViewModel turns this into a real `Habit`.
struct NewHabitDraft {
    var name: String
    var description: String?
    var icon: HabitIcon
    var colorToken: HabitColorToken
    var direction: HabitDirection
    var category: HabitCategory
    var streakObjective: StreakObjective
    var kind: HabitKind
}

struct AddHabitView: View {
    let onSave: (NewHabitDraft) -> Void

    @Environment(\.dismiss) private var dismiss

    private enum IconMode: String, CaseIterable {
        case symbol = "Symbol"
        case emoji = "Emoji"
    }

    private enum RegistrationStyle: String, CaseIterable {
        case stepByStep = "Step by Step"
        case custom = "Custom"
    }

    private static let symbolChoices = [
        "drop.fill", "book.fill", "brain.head.profile", "figure.flexibility", "cube.fill",
        "pencil.and.list.clipboard", "figure.walk", "moon.fill", "dumbbell.fill", "heart.fill",
        "leaf.fill", "flame.fill", "cup.and.saucer.fill", "bed.double.fill", "bicycle",
        "book.closed.fill", "checklist", "star.fill", "sun.max.fill", "wind"
    ]
    private static let gridColumns = Array(repeating: GridItem(.flexible()), count: 5)

    @State private var name = ""
    @State private var description = ""
    @State private var iconMode: IconMode = .symbol
    @State private var selectedSymbol = AddHabitView.symbolChoices[0]
    @State private var emojiText = ""
    @State private var colorToken: HabitColorToken = .blue
    @State private var direction: HabitDirection = .build

    @State private var isAdvancedExpanded = false
    @State private var streakObjective: StreakObjective = .daily
    @State private var category: HabitCategory = .other
    @State private var registrationStyle: RegistrationStyle = .stepByStep
    @State private var customLabel = ""
    @State private var customTarget: Double = 1

    private var icon: HabitIcon {
        switch iconMode {
        case .symbol: return .symbol(selectedSymbol)
        case .emoji: return .emoji(emojiText.isEmpty ? "⭐️" : emojiText)
        }
    }

    private var isSaveDisabled: Bool {
        name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    var body: some View {
        NavigationStack {
            Form {
                iconAndColorSection
                detailsSection
                typeSection
                advancedSettingsSection
            }
            .navigationTitle("New Habit")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save", action: save)
                        .disabled(isSaveDisabled)
                }
            }
        }
    }

    private var iconAndColorSection: some View {
        Section("Icon & Color") {
            HStack {
                Spacer()
                HabitIconView(icon: icon)
                    .font(.largeTitle)
                    .foregroundStyle(colorToken.color)
                    .frame(width: 64, height: 64)
                    .background(colorToken.color.opacity(0.15), in: Circle())
                Spacer()
            }
            .padding(.vertical, AppSpacing.xs)

            Picker("Icon Type", selection: $iconMode) {
                ForEach(IconMode.allCases, id: \.self) { mode in
                    Text(mode.rawValue).tag(mode)
                }
            }
            .pickerStyle(.segmented)

            if iconMode == .symbol {
                LazyVGrid(columns: Self.gridColumns, spacing: AppSpacing.sm) {
                    ForEach(Self.symbolChoices, id: \.self) { symbol in
                        Button {
                            selectedSymbol = symbol
                        } label: {
                            Image(systemName: symbol)
                                .font(.title3)
                                .frame(width: 40, height: 40)
                                .foregroundStyle(selectedSymbol == symbol ? colorToken.color : AppColors.secondaryText)
                                .background(
                                    selectedSymbol == symbol ? colorToken.color.opacity(0.15) : AppColors.surface,
                                    in: Circle()
                                )
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.vertical, AppSpacing.xs)
            } else {
                TextField("Type an emoji", text: $emojiText)
                    .font(.title2)
                    .multilineTextAlignment(.center)
                    .onChange(of: emojiText) { _, newValue in
                        emojiText = String(newValue.prefix(1))
                    }
            }

            HStack(spacing: AppSpacing.sm) {
                ForEach(HabitColorToken.allCases, id: \.self) { token in
                    Button {
                        colorToken = token
                    } label: {
                        Circle()
                            .fill(token.color)
                            .frame(width: 28, height: 28)
                            .overlay {
                                if token == colorToken {
                                    Circle().strokeBorder(AppColors.primaryText, lineWidth: 2)
                                }
                            }
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.vertical, AppSpacing.xs)
        }
    }

    private var detailsSection: some View {
        Section("Details") {
            TextField("Name", text: $name)
            TextField("Description (optional)", text: $description, axis: .vertical)
                .lineLimit(2...4)
        }
    }

    private var typeSection: some View {
        Section("Type") {
            Picker("Type", selection: $direction) {
                ForEach(HabitDirection.allCases) { direction in
                    Text(direction.label).tag(direction)
                }
            }
            .pickerStyle(.segmented)
        }
    }

    private var advancedSettingsSection: some View {
        Section {
            DisclosureGroup("Advanced Settings", isExpanded: $isAdvancedExpanded) {
                Picker("Streak Objective", selection: $streakObjective) {
                    ForEach(StreakObjective.allCases) { objective in
                        Text(objective.label).tag(objective)
                    }
                }

                Picker("Category", selection: $category) {
                    ForEach(HabitCategory.allCases) { category in
                        Text(category.label).tag(category)
                    }
                }

                Picker("Registration", selection: $registrationStyle) {
                    ForEach(RegistrationStyle.allCases, id: \.self) { style in
                        Text(style.rawValue).tag(style)
                    }
                }
                .pickerStyle(.segmented)

                if registrationStyle == .custom {
                    TextField("Label (e.g. Pages Read)", text: $customLabel)
                    HStack {
                        Text("Target")
                        Spacer()
                        TextField("Target", value: $customTarget, format: .number)
                            .keyboardType(.decimalPad)
                            .multilineTextAlignment(.trailing)
                            .frame(width: 80)
                    }
                }
            }
        }
    }

    private func save() {
        let kind: HabitKind
        switch registrationStyle {
        case .stepByStep:
            kind = .boolean
        case .custom:
            let label = customLabel.trimmingCharacters(in: .whitespacesAndNewlines)
            kind = .metric(target: max(customTarget, 1), unit: label.isEmpty ? "times" : label)
        }

        let draft = NewHabitDraft(
            name: name.trimmingCharacters(in: .whitespacesAndNewlines),
            description: description.isEmpty ? nil : description,
            icon: icon,
            colorToken: colorToken,
            direction: direction,
            category: category,
            streakObjective: streakObjective,
            kind: kind
        )
        onSave(draft)
        dismiss()
    }
}

#Preview {
    AddHabitView { _ in }
}
