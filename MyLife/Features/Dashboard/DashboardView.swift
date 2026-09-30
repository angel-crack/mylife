//
//  DashboardView.swift
//  MyLife
//

import SwiftUI
import SwiftData

struct DashboardView: View {
    @State private var viewModel: DashboardViewModel
    private let metricCardHeight: CGFloat = 118

    init(repository: EventRepository, habitRepository: HabitRepository) {
        _viewModel = State(initialValue: DashboardViewModel(repository: repository, habitRepository: habitRepository))
    }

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
                        if let errorMessage = viewModel.eventErrorMessage {
                            EmptyStateView(symbolName: "exclamationmark.triangle", title: "Activity unavailable", message: errorMessage)
                        } else if viewModel.todaysEvents.isEmpty {
                            EmptyStateView(symbolName: "clock", title: "No activity yet", message: "MyLife will automatically collect your activity as data sources become connected.")
                        } else {
                            TodaysActivityCard(events: viewModel.todaysEvents)
                        }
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
    let container = try! ModelContainer(for: PersistedEvent.self, configurations: ModelConfiguration(isStoredInMemoryOnly: true))
    let habitContainer = try! ModelContainer(for: PersistedHabit.self, configurations: ModelConfiguration(isStoredInMemoryOnly: true))
    DashboardView(repository: EventRepository(modelContext: container.mainContext), habitRepository: HabitRepository(modelContext: habitContainer.mainContext))
}
