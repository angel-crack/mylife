//
//  HabitDetailView.swift
//  MyLife
//
//  Shown when tapping a habit card: a calendar of past achievements plus
//  the ability to edit the habit's properties or delete it.
//

import SwiftUI

struct HabitDetailView: View {
    let habitID: UUID
    let viewModel: HabitsViewModel

    @Environment(\.dismiss) private var dismiss
    @State private var isPresentingEdit = false
    @State private var isPresentingDeleteConfirmation = false

    private var habit: Habit? {
        viewModel.habits.first { $0.id == habitID }
    }

    var body: some View {
        ScrollView {
            if let habit {
                VStack(alignment: .leading, spacing: AppSpacing.lg) {
                    header(for: habit)
                    AppCard {
                        HabitMonthCalendarView(habit: habit)
                    }
                }
                .padding()
            }
        }
        .background(AppColors.groupedBackground)
        .navigationTitle(habit?.name ?? tr("Habit"))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Menu {
                    Button {
                        isPresentingEdit = true
                    } label: {
                        Label("Edit", systemImage: "pencil")
                    }
                    Button(role: .destructive) {
                        isPresentingDeleteConfirmation = true
                    } label: {
                        Label("Delete", systemImage: "trash")
                    }
                } label: {
                    Image(systemName: "ellipsis.circle")
                }
            }
        }
        .sheet(isPresented: $isPresentingEdit) {
            if let habit {
                if let link = habit.autoLink, let template = AutoHabitCatalog.template(link.templateId) {
                    // Automatic habits are edited through their Habit Store settings.
                    NavigationStack {
                        AutoHabitConfigView(template: template, existing: habit) { template, settings, name, color in
                            viewModel.saveAutoHabit(template, settings: settings, name: name, color: color, replacing: habit)
                        }
                        .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cancel") { isPresentingEdit = false } } }
                    }
                } else {
                    AddHabitView(habit: habit) { draft in
                        viewModel.updateHabit(habitID, with: draft)
                    }
                }
            }
        }
        .confirmationDialog("Delete this habit?", isPresented: $isPresentingDeleteConfirmation, titleVisibility: .visible) {
            Button("Delete", role: .destructive) {
                viewModel.deleteHabit(habitID)
                dismiss()
            }
            Button("Cancel", role: .cancel) {}
        }
    }

    private func header(for habit: Habit) -> some View {
        AppCard {
            HStack(alignment: .top, spacing: AppSpacing.md) {
                HabitIconView(icon: habit.icon)
                    .font(.largeTitle)
                    .foregroundStyle(habit.colorToken.color)
                    .frame(width: 56, height: 56)
                    .background(habit.colorToken.color.opacity(0.15), in: Circle())

                VStack(alignment: .leading, spacing: 4) {
                    Text(habit.name)
                        .font(AppTypography.title)
                        .foregroundStyle(AppColors.primaryText)

                    if let description = habit.descriptionText, !description.isEmpty {
                        Text(description)
                            .font(AppTypography.subheadline)
                            .foregroundStyle(AppColors.secondaryText)
                    }

                    HStack(spacing: AppSpacing.xs) {
                        StatusBadge(style: habit.direction == .quit ? .warning : .completed, text: habit.direction.label)
                        StatusBadge(style: .pending, text: habit.category.label)
                    }
                    .padding(.top, 2)
                }

                Spacer()
            }
        }
    }
}

#Preview {
    let viewModel = HabitsViewModel()
    return NavigationStack {
        HabitDetailView(habitID: viewModel.habits[0].id, viewModel: viewModel)
    }
}
