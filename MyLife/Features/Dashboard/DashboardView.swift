//
//  DashboardView.swift
//  MyLife
//

import SwiftUI

struct DashboardView: View {
    @State private var viewModel = DashboardViewModel()
    private let metricCardHeight: CGFloat = 118

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: AppSpacing.lg) {
                    Text(viewModel.greeting)
                        .font(AppTypography.largeTitle)
                        .padding(.horizontal, AppSpacing.lg)

                    LazyVGrid(columns: [GridItem(.flexible(), spacing: AppSpacing.sm), GridItem(.flexible())], spacing: AppSpacing.sm) {
                        MetricCard(title: "Sleep", value: viewModel.sleepDurationText, symbolName: "moon.zzz.fill", tint: .indigo)
                            .frame(height: metricCardHeight)
                        MetricCard(title: "Activity", value: "\(viewModel.stepsText) steps", symbolName: "figure.walk", tint: .green)
                            .frame(height: metricCardHeight)
                        MetricCard(title: "Spending", value: viewModel.totalSpendingText, symbolName: "dollarsign.circle.fill", tint: .orange)
                            .frame(height: metricCardHeight)
                        HabitsMiniCard(habits: viewModel.incompleteHabits, progress: viewModel.habitsProgress, progressText: viewModel.habitsProgressText, habitStore: viewModel) { habit in
                            viewModel.toggleCompletion(for: habit)
                        }
                        .frame(height: metricCardHeight)
                    }
                    .padding(.horizontal, AppSpacing.lg)

                    VStack(alignment: .leading, spacing: AppSpacing.sm) {
                        SectionHeader(title: "Today's Activity")
                        TodaysActivityCard(events: viewModel.todaysEvents)
                    }
                    .padding(.horizontal, AppSpacing.lg)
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
