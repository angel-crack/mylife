//
//  HabitsView.swift
//  MyLife
//

import SwiftUI

struct HabitsView: View {
    @State private var viewModel = HabitsViewModel()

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
                ToolbarItem(placement: .topBarLeading) {
                    NavigationLink {
                        SettingsView()
                    } label: {
                        Image(systemName: AppIcons.settings)
                    }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Picker("View", selection: $viewModel.viewMode) {
                        Image(systemName: "rectangle.grid.1x2").tag(HabitsViewMode.cards)
                        Image(systemName: "tablecells").tag(HabitsViewMode.table)
                    }
                    .pickerStyle(.segmented)
                    .frame(width: 100)
                }
            }
        }
    }
}

#Preview {
    HabitsView()
}
