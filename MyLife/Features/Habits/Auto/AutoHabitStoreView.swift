//
//  AutoHabitStoreView.swift
//  MyLife
//
//  The Habit Store: pick a template that fills itself, adjust it, add it.
//

import SwiftUI

struct AutoHabitStoreView: View {
    /// Templates already in use (shown as "Added").
    let addedTemplateIds: Set<String>
    let onAdd: (AutoHabitTemplate, [String: Double], String, HabitColorToken) -> Void

    var body: some View {
        List {
            Section {
                Text("These habits fill themselves from data Dawn already collects. Pick one, set your goal, and it's tracked every day without tapping.")
                    .font(AppTypography.subheadline)
                    .foregroundStyle(AppColors.secondaryText)
            }
            ForEach(AutoHabitSource.allCases) { source in
                let templates = AutoHabitCatalog.all.filter { $0.source == source }
                if !templates.isEmpty {
                    Section {
                        ForEach(templates) { template in
                            if template.comingSoon {
                                TemplateRow(template: template, badge: tr("Coming soon"))
                            } else {
                                NavigationLink {
                                    AutoHabitConfigView(template: template, existing: nil, onSave: onAdd)
                                } label: {
                                    TemplateRow(template: template, badge: addedTemplateIds.contains(template.id) ? tr("Added") : nil)
                                }
                            }
                        }
                    } header: {
                        Label(source.title, systemImage: source.symbol)
                    } footer: {
                        if source == .negentropix {
                            Text("Stats your devices send to your Negentropix server (like an e-reader) will fill habits here.")
                        }
                    }
                }
            }
        }
        .navigationTitle("Habit Store")
        .navigationBarTitleDisplayMode(.inline)
    }
}

private struct TemplateRow: View {
    let template: AutoHabitTemplate
    let badge: String?

    var body: some View {
        HStack(spacing: AppSpacing.md) {
            Image(systemName: template.symbol)
                .font(.title3)
                .foregroundStyle(.white)
                .frame(width: 40, height: 40)
                .background(template.color.color.gradient, in: RoundedRectangle(cornerRadius: 10))
            VStack(alignment: .leading, spacing: 2) {
                Text(template.title).font(AppTypography.headline)
                Text(template.summary).font(AppTypography.caption).foregroundStyle(AppColors.secondaryText).lineLimit(2)
            }
            Spacer(minLength: 0)
            if let badge {
                Text(badge)
                    .font(.caption2.weight(.semibold))
                    .padding(.horizontal, 7)
                    .padding(.vertical, 3)
                    .background(AppColors.surface, in: Capsule())
                    .foregroundStyle(AppColors.secondaryText)
            }
        }
        .opacity(template.comingSoon ? 0.55 : 1)
    }
}

/// Set a template's goal, name and color; preview the last 7 days from real data.
struct AutoHabitConfigView: View {
    let template: AutoHabitTemplate
    /// When editing an automatic habit that already exists.
    let existing: Habit?
    let onSave: (AutoHabitTemplate, [String: Double], String, HabitColorToken) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var settings: [String: Double]
    @State private var name: String
    @State private var nameEdited: Bool
    @State private var color: HabitColorToken
    private let engine = AutoHabitEngine.shared

    init(template: AutoHabitTemplate, existing: Habit?, onSave: @escaping (AutoHabitTemplate, [String: Double], String, HabitColorToken) -> Void) {
        self.template = template
        self.existing = existing
        self.onSave = onSave
        let settings = existing?.autoLink?.settings ?? template.defaultSettings
        _settings = State(initialValue: settings)
        _name = State(initialValue: existing?.name ?? template.name(settings))
        _nameEdited = State(initialValue: existing != nil)
        _color = State(initialValue: existing?.colorToken ?? template.color)
    }

    private var lastWeek: [Date] {
        let today = Calendar.current.startOfDay(for: Date())
        return (0..<7).reversed().map { Calendar.current.date(byAdding: .day, value: -$0, to: today)! }
    }

    var body: some View {
        let reason = engine.unavailableReason(template)
        Form {
            Section {
                HStack(spacing: AppSpacing.md) {
                    Image(systemName: template.symbol)
                        .font(.title2)
                        .foregroundStyle(.white)
                        .frame(width: 48, height: 48)
                        .background(color.color.gradient, in: RoundedRectangle(cornerRadius: 12))
                    VStack(alignment: .leading, spacing: 2) {
                        TextField("Name", text: $name, onEditingChanged: { if $0 { nameEdited = true } })
                            .font(AppTypography.headline)
                        Label(template.source.title, systemImage: template.source.symbol)
                            .font(AppTypography.caption)
                            .foregroundStyle(AppColors.secondaryText)
                    }
                }
                Text(template.summary).font(AppTypography.caption).foregroundStyle(AppColors.secondaryText)
            }

            Section("Goal") {
                ForEach(template.settings) { setting in
                    VStack(alignment: .leading, spacing: AppSpacing.xs) {
                        HStack {
                            Text(setting.label)
                            Spacer()
                            Text(setting.text(settings[setting.key] ?? setting.defaultValue))
                                .font(AppTypography.body.weight(.semibold).monospacedDigit())
                        }
                        Slider(value: Binding(
                            get: { settings[setting.key] ?? setting.defaultValue },
                            set: { settings[setting.key] = $0; if !nameEdited { name = template.name(settings) } }
                        ), in: setting.range, step: setting.step)
                    }
                }
            }

            Section("Color") {
                HStack {
                    ForEach(HabitColorToken.allCases, id: \.self) { token in
                        Circle().fill(token.color.gradient).frame(width: 30, height: 30)
                            .overlay { if token == color { Image(systemName: "checkmark").font(.caption.bold()).foregroundStyle(.white) } }
                            .onTapGesture { color = token }
                            .frame(maxWidth: .infinity)
                    }
                }
            }

            Section {
                if let reason {
                    Label(reason, systemImage: "exclamationmark.circle").foregroundStyle(AppColors.warning)
                } else {
                    preview
                }
            } header: {
                Text("Last 7 days")
            } footer: {
                Text("Filled automatically every day; you won't tap this habit. Days without data stay empty.")
            }
        }
        .navigationTitle(existing == nil ? template.title : tr("Edit Habit"))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .confirmationAction) {
                Button(existing == nil ? "Add" : "Save") {
                    onSave(template, settings, name.trimmingCharacters(in: .whitespaces).isEmpty ? template.name(settings) : name, color)
                    dismiss()
                }
            }
        }
    }

    private var preview: some View {
        let kind = template.kind(settings)
        let values = engine.values(for: template, settings: settings, days: lastWeek)
        return HStack(spacing: 6) {
            ForEach(lastWeek, id: \.self) { day in
                let value = values[day]
                let ratio: Double = switch kind {
                case .boolean: (value ?? 0) >= 1 ? 1 : 0
                case .metric(let target, _): target > 0 ? min((value ?? 0) / target, 1) : 0
                }
                VStack(spacing: 4) {
                    ZStack {
                        Circle().fill(AppColors.surface)
                        Circle().trim(from: 0, to: value == nil ? 0 : ratio)
                            .stroke(color.color, style: StrokeStyle(lineWidth: 4, lineCap: .round))
                            .rotationEffect(.degrees(-90))
                        if value != nil, ratio >= 1 { Image(systemName: "checkmark").font(.caption2.bold()).foregroundStyle(color.color) }
                    }
                    .frame(width: 30, height: 30)
                    Text(day.formatted(.dateTime.weekday(.narrow))).font(.caption2).foregroundStyle(AppColors.secondaryText)
                    Text(value.map { short($0, kind) } ?? "–").font(.system(size: 9).monospacedDigit()).foregroundStyle(AppColors.secondaryText)
                }
                .frame(maxWidth: .infinity)
            }
        }
    }

    private func short(_ v: Double, _ kind: HabitKind) -> String {
        if case .boolean = kind { return v >= 1 ? "✓" : "✗" }
        return v >= 1000 ? tr("\((v / 1000).formatted(.number.precision(.fractionLength(1))))k") : v.formatted(.number.precision(.fractionLength(0...1)))
    }
}
