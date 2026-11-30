//
//  DashboardView.swift
//  MyLife
//

import SwiftUI
import SwiftData

struct DashboardView: View {
    @Environment(HealthStore.self) private var health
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
                        MetricCard(title: "Sleep", value: sleepText, subtitle: sleepSubtitle, symbolName: "moon.zzz.fill", tint: .indigo)
                            .frame(height: metricCardHeight)
                        MetricCard(title: "Activity", value: stepsText, subtitle: caloriesSubtitle, symbolName: "figure.walk", tint: .green)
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
            .task { await health.loadIfConnected() }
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

extension DashboardView {
    /// Real numbers once Apple Health is connected; the sample data otherwise.
    private var sleepText: String {
        if health.isConnected { return health.lastNight?.asleep.sleepText ?? "—" }
        return viewModel.sleepDurationText
    }

    private var sleepSubtitle: String? {
        guard let night = health.lastNight else { return nil }
        return "Score \(night.score.value) · \(night.score.label)"
    }

    private var stepsText: String {
        if health.isConnected { return "\(HealthMetric.steps.format(health.today?.steps ?? 0)) steps" }
        return "\(viewModel.stepsText) steps"
    }

    private var caloriesSubtitle: String? {
        guard health.isConnected, let today = health.today else { return nil }
        return "\(HealthMetric.activeEnergy.format(today.activeKcal)) active"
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
