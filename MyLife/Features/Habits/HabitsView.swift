//
//  HabitsView.swift
//  MyLife
//

import SwiftUI

struct HabitsView: View {
    @State private var viewModel = HabitsViewModel()
    @State private var isPresentingAddHabit = false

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
            .sheet(isPresented: $isPresentingAddHabit) {
                AddHabitView { draft in
                    viewModel.addHabit(from: draft)
                }
            }
        }
    }
}

#Preview {
    HabitsView()
}
