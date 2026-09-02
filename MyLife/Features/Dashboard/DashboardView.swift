//
//  DashboardView.swift
//  MyLife
//

import SwiftUI

struct DashboardView: View {
    @State private var viewModel = DashboardViewModel()

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: AppSpacing.lg) {
                    Text(viewModel.greeting)
                        .font(AppTypography.largeTitle)
                        .padding(.horizontal)

                    LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: AppSpacing.lg) {
                        MetricCard(title: "Sleep", value: viewModel.sleepDurationText, symbolName: "moon.zzz.fill", tint: .indigo)
                        MetricCard(title: "Activity", value: "\(viewModel.stepsText) steps", symbolName: "figure.walk", tint: .green)
                        MetricCard(title: "Spending", value: viewModel.totalSpendingText, symbolName: "dollarsign.circle.fill", tint: .orange)
                        MetricCard(title: "Habits", value: viewModel.completedHabitsText, symbolName: "checkmark.circle.fill", tint: .teal)
                    }
                    .padding(.horizontal)

                    VStack(alignment: .leading, spacing: AppSpacing.sm) {
                        SectionHeader(title: "Today's Activity")
                        TodaysActivityCard(events: viewModel.todaysEvents)
                    }
                    .padding(.horizontal)
                }
                .padding(.vertical)
            }
            .navigationTitle("Dashboard")
            .navigationBarTitleDisplayMode(.inline)
            .background(AppColors.groupedBackground)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    NavigationLink {
                        SettingsView()
                    } label: {
                        Image(systemName: AppIcons.settings)
                    }
                }
            }
        }
    }
}

private struct TodaysActivityCard: View {
    let events: [Event]

    var body: some View {
        AppCard {
            ForEach(events) { event in
                EventRow(event: event)
                if event.id != events.last?.id {
                    Divider()
                }
            }
        }
    }
}

#Preview {
    DashboardView()
}
