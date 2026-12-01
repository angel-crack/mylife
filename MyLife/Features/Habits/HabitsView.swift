//
//  HabitsView.swift
//  MyLife
//

import SwiftUI
import SwiftData

struct HabitsView: View {
    @State private var viewModel: HabitsViewModel
    @State private var isPresentingAddHabit = false

    init(repository: HabitRepository) {
        _viewModel = State(initialValue: HabitsViewModel(repository: repository))
    }

    var body: some View {
        NavigationStack {
            Group {
                switch viewModel.viewMode {
                case .cards:
                    HabitCardsView(viewModel: viewModel)
                case .table:
                    HabitsTableView(viewModel: viewModel)
                }
            }
            .background(AppColors.groupedBackground)
            .navigationTitle("Habits")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItemGroup(placement: .topBarLeading) {
                    NavigationLink {
                        SettingsView()
                    } label: {
                        Image(systemName: AppIcons.settings)
                    }

                    Button {
                        isPresentingAddHabit = true
                    } label: {
                        Image(systemName: AppIcons.add)
                    }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Picker("View", selection: $viewModel.viewMode) {
                        Image(systemName: "rectangle.grid.1x2").tag(HabitsViewMode.cards)
                        Image(systemName: "tablecells").tag(HabitsViewMode.table)
                    }
                    .pickerStyle(.segmented)
                    .fixedSize()
                }
            }
            .task { await AutoHabitEngine.shared.sync() }
            .sheet(isPresented: $isPresentingAddHabit) {
                AddHabitView(onSave: { draft in
                    viewModel.addHabit(from: draft)
                }, onAddAutomatic: { template, settings, name, color in
                    viewModel.saveAutoHabit(template, settings: settings, name: name, color: color)
                }, addedTemplateIds: Set(viewModel.habits.compactMap { $0.autoLink?.templateId }))
            }
        }
    }
}

#Preview {
    let container = try! ModelContainer(for: PersistedHabit.self, configurations: ModelConfiguration(isStoredInMemoryOnly: true))
    HabitsView(repository: HabitRepository(modelContext: container.mainContext))
}
