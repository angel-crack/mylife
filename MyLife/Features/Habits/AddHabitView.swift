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
    private let isEditing: Bool
    /// Adds a Habit Store (automatic) habit; nil hides the store entry.
    var onAddAutomatic: ((AutoHabitTemplate, [String: Double], String, HabitColorToken) -> Void)?
    var addedTemplateIds: Set<String> = []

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

    @State private var name: String
    @State private var description: String
    @State private var iconMode: IconMode
    @State private var selectedSymbol: String
    @State private var emojiText: String
    @State private var colorToken: HabitColorToken
    @State private var direction: HabitDirection

    @State private var isAdvancedExpanded = false
    @State private var streakObjective: StreakObjective
    @State private var category: HabitCategory
    @State private var registrationStyle: RegistrationStyle
    @State private var customLabel: String
    @State private var customTarget: Double

    init(
        habit: Habit? = nil,
        onSave: @escaping (NewHabitDraft) -> Void,
        onAddAutomatic: ((AutoHabitTemplate, [String: Double], String, HabitColorToken) -> Void)? = nil,
        addedTemplateIds: Set<String> = []
    ) {
        self.onSave = onSave
        self.onAddAutomatic = onAddAutomatic
        self.addedTemplateIds = addedTemplateIds
        self.isEditing = habit != nil

        _name = State(initialValue: habit?.name ?? "")
        _description = State(initialValue: habit?.descriptionText ?? "")

        switch habit?.icon {
        case .symbol(let symbol):
            _iconMode = State(initialValue: .symbol)
            _selectedSymbol = State(initialValue: symbol)
            _emojiText = State(initialValue: "")
        case .emoji(let emoji):
            _iconMode = State(initialValue: .emoji)
            _selectedSymbol = State(initialValue: Self.symbolChoices[0])
            _emojiText = State(initialValue: emoji)
        case .none:
            _iconMode = State(initialValue: .symbol)
            _selectedSymbol = State(initialValue: Self.symbolChoices[0])
            _emojiText = State(initialValue: "")
        }

        _colorToken = State(initialValue: habit?.colorToken ?? .blue)
        _direction = State(initialValue: habit?.direction ?? .build)
        _streakObjective = State(initialValue: habit?.streakObjective ?? .daily)
        _category = State(initialValue: habit?.category ?? .other)

        switch habit?.kind {
        case .metric(let target, let unit):
            _registrationStyle = State(initialValue: .custom)
            _customLabel = State(initialValue: unit)
            _customTarget = State(initialValue: target)
        default:
            _registrationStyle = State(initialValue: .stepByStep)
            _customLabel = State(initialValue: "")
            _customTarget = State(initialValue: 1)
        }
    }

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
                if !isEditing, let onAddAutomatic {
                    Section {
                        NavigationLink {
                            AutoHabitStoreView(addedTemplateIds: addedTemplateIds) { template, settings, name, color in
                                onAddAutomatic(template, settings, name, color)
                                dismiss()
                            }
                        } label: {
                            HStack(spacing: AppSpacing.md) {
                                Image(systemName: "sparkles")
                                    .font(.title3)
                                    .foregroundStyle(.white)
                                    .frame(width: 40, height: 40)
                                    .background(LinearGradient(colors: [.purple, .blue], startPoint: .topLeading, endPoint: .bottomTrailing), in: RoundedRectangle(cornerRadius: 10))
                                VStack(alignment: .leading, spacing: 2) {
                                    Text("Habit Store").font(AppTypography.headline)
                                    Text("Habits that fill themselves: sleep, steps, calories, spending…")
                                        .font(AppTypography.caption)
                                        .foregroundStyle(AppColors.secondaryText)
                                }
                            }
                        }
                    } footer: {
                        Text("Or create your own below.")
                    }
                }
                iconAndColorSection
                detailsSection
                typeSection
                advancedSettingsSection
            }
            .navigationTitle(isEditing ? "Edit Habit" : "New Habit")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(isEditing ? "Update" : "Save", action: save)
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
                    Text(trKnown(mode.rawValue)).tag(mode)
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
                        Text(trKnown(style.rawValue)).tag(style)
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
