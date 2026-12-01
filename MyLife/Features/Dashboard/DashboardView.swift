//
//  DashboardView.swift
//  MyLife
//

import SwiftUI
import SwiftData

struct DashboardView: View {
    @Environment(HealthStore.self) private var health
    @Environment(TabSelectionStore.self) private var tabSelection
    @State private var viewModel: DashboardViewModel
    // Tall enough for icon, title, value and a subtitle line.
    private let topRowHeight: CGFloat = 156
    // Room for the 2×2 habit grid.
    private let bottomRowHeight: CGFloat = 212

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

                    // Two rows × two columns: same height within a row, same width within a column.
                    VStack(spacing: AppSpacing.md) {
                        HStack(spacing: AppSpacing.md) {
                            Group {
                                if health.isConnected {
                                    NavigationLink { SleepDetailView() } label: { sleepCard }
                                } else {
                                    Button { tabSelection.selection = .health } label: { sleepCard }
                                }
                            }
                            .buttonStyle(.plain)
                            Button { tabSelection.selection = .health } label: {
                                MetricCard(title: "Activity", value: stepsText, subtitle: caloriesSubtitle, symbolName: "figure.walk", tint: .green, fillsHeight: true)
                            }
                            .buttonStyle(.plain)
                        }
                        .frame(height: topRowHeight)

                        HStack(spacing: AppSpacing.md) {
                            Button { tabSelection.selection = .money } label: {
                                MetricCard(title: "Spent today", value: spendingText, subtitle: spendingSubtitle, symbolName: "dollarsign.circle.fill", tint: .orange, fillsHeight: true)
                            }
                            .buttonStyle(.plain)
                            HabitsMiniCard(habits: viewModel.habits, progress: viewModel.habitsProgress, progressText: viewModel.habitsProgressText, habitStore: viewModel)
                        }
                        .frame(height: bottomRowHeight)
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
            .task {
                await health.loadIfConnected()
                await AutoHabitEngine.shared.sync()
            }
            .onAppear { viewModel.refresh() }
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
    private var sleepCard: some View {
        MetricCard(title: "Sleep", value: sleepText, subtitle: sleepSubtitle, symbolName: "moon.zzz.fill", tint: .indigo, fillsHeight: true)
    }

    /// Expenses recorded from your bank messages and cash entries (not the sample data).
    private func realExpenses(since start: Date) -> [ExpensePayload] {
        viewModel.events
            .filter { $0.type == .expenseDetected && !$0.isSample && $0.timestamp >= start }
            .compactMap { $0.payload(as: ExpensePayload.self) }
    }

    private func total(_ items: [ExpensePayload]) -> String {
        let byCurrency = Dictionary(grouping: items, by: \.currency).mapValues { $0.reduce(Decimal(0)) { $0 + Decimal($1.amountMinor) / 100 } }
        guard !byCurrency.isEmpty else { return MoneyStore.format(0, currency: "COP") }
        return byCurrency.sorted { $0.key < $1.key }.map { MoneyStore.format($0.value, currency: $0.key) }.joined(separator: " · ")
    }

    private var spendingText: String {
        guard AuthService.shared.state == .signedIn else { return "—" }
        return total(realExpenses(since: Calendar.current.startOfDay(for: Date())))
    }

    private var spendingSubtitle: String? {
        guard AuthService.shared.state == .signedIn else { return "Sign in under Money" }
        let monthStart = Calendar.current.dateInterval(of: .month, for: Date())?.start ?? Date()
        let today = realExpenses(since: Calendar.current.startOfDay(for: Date())).count
        return "\(today) purchase\(today == 1 ? "" : "s") · month \(total(realExpenses(since: monthStart)))"
    }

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
