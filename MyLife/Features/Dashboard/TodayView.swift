//
//  TodayView.swift
//  MyLife
//
//  The first screen: the sun's arc always on top, and under it what matters at
//  this hour. Morning: how you slept. Day: habits. Evening: how the day closed.
//

import SwiftUI
import SwiftData

struct TodayView: View {
    @Environment(HealthStore.self) private var health
    @Environment(MobilityStore.self) private var mobility
    @Environment(TabSelectionStore.self) private var tabSelection
    @Environment(\.scenePhase) private var scenePhase
    @State private var viewModel: TodayViewModel
    @AppStorage(AppSettings.Key.todaySentence) private var showsSentence = true
    @AppStorage(AppSettings.Key.todayHabits) private var showsHabits = true
    @AppStorage(AppSettings.Key.todayDay) private var showsDay = true
    @AppStorage(AppSettings.Key.todayLatest) private var showsLatest = true
    @AppStorage(AppSettings.Key.todaySpending) private var showsSpending = true

    init(repository: EventRepository, habitRepository: HabitRepository) {
        _viewModel = State(initialValue: TodayViewModel(repository: repository, habitRepository: habitRepository))
    }

    var body: some View {
        NavigationStack {
            // The sun moves every minute. (SwiftUI's: the app has its own TimelineView.)
            SwiftUI.TimelineView(.everyMinute) { time in
                content(max(time.date, Date()))
            }
            .background(AppColors.groupedBackground)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    NavigationLink { SettingsView() } label: { Image(systemName: AppIcons.settings) }
                        .accessibilityLabel("Settings")
                }
            }
        }
        .task {
            await health.loadIfConnected()
            await AutoHabitEngine.shared.sync()
        }
        .onAppear { viewModel.refresh() }
        .onChange(of: scenePhase) { _, phase in
            guard phase == .active else { return }
            viewModel.refresh()
            Task { await health.loadIfConnected() }
        }
    }

    private func content(_ now: Date) -> some View {
        let part = Self.forcedPart ?? DayPart(now)
        let center = center(part)
        return ScrollView {
            VStack(alignment: .leading, spacing: AppSpacing.xl) {
                VStack(alignment: .leading, spacing: AppSpacing.lg) {
                    if showsSentence, let sentence = sentence(part) {
                        Text(sentence).foregroundStyle(.secondary).padding(.horizontal, AppSpacing.xs)
                    }
                    SunArc(now: now, moments: moments(now), value: center.value, caption: center.caption)
                }
                switch part {
                case .morning:
                    if let night = lastNight { sleepSection(night) }
                    habitsSection(viewModel.habits, title: tr("Habits"))
                    daySection(showsSleep: lastNight == nil)
                case .day:
                    habitsSection(viewModel.habits, title: tr("Habits"))
                    daySection(showsSleep: true)
                case .evening:
                    habitsSection(viewModel.habits.filter { !$0.isCompletedToday }, title: tr("Still open"))
                    daySection(showsSleep: true)
                }
                if showsLatest { momentsSection }
            }
            .padding(.horizontal, AppSpacing.lg)
            .padding(.bottom, AppSpacing.xl)
        }
        .refreshable {
            viewModel.refresh()
            await health.loadIfConnected()
        }
        .navigationTitle(part.greeting)
        .toolbarTitleDisplayMode(.inlineLarge)
    }

    /// For checking a screen at another hour: `-dayPart morning|day|evening`.
    private static let forcedPart: DayPart? = {
        #if DEBUG
        switch UserDefaults.standard.string(forKey: "dayPart") {
        case "morning": return .morning
        case "day": return .day
        case "evening": return .evening
        default: return nil
        }
        #else
        return nil
        #endif
    }()
}

// MARK: - What it says

private extension TodayView {
    var habitCount: Int { viewModel.habits.count }

    func center(_ part: DayPart) -> (value: String, caption: String) {
        if part == .morning, let night = lastNight { return (night.asleep.sleepText, tr("asleep")) }
        guard habitCount > 0 else { return ("\(viewModel.todaysEvents.count)", viewModel.todaysEvents.count == 1 ? tr("moment today") : tr("moments today")) }
        let left = habitCount - viewModel.doneHabits
        if left == 0 { return (tr("All done"), tr("\(habitCount) of \(habitCount) habits")) }
        if part == .evening { return (tr("\(viewModel.doneHabits) of \(habitCount)"), tr("habits done")) }
        return (tr("\(left) left"), left == 1 ? tr("habit for today") : tr("habits for today"))
    }

    /// One sentence with what's really known; nothing when there's nothing to say.
    func sentence(_ part: DayPart) -> String? {
        if part == .morning {
            guard let night = lastNight else { return nil }
            // The nights before this one, or it would be compared with itself.
            let before = health.nights.filter { $0.date < night.date }.prefix(7)
            guard before.count >= 3 else { return tr("Your night scored \(night.score.value), \(night.score.label.lowercased()).") }
            let minutes = Int((night.asleep - before.map(\.asleep).reduce(0, +) / Double(before.count)) / 60)
            if abs(minutes) < 10 { return tr("You slept about as much as usual.") }
            return minutes > 0 ? tr("You slept \(TimeInterval(abs(minutes) * 60).sleepText) more than your usual night.")
                : tr("You slept \(TimeInterval(abs(minutes) * 60).sleepText) less than your usual night.")
        }
        var parts: [String] = []
        if part == .day, let night = lastNight { parts.append(tr("slept \(night.asleep.sleepText)")) }
        if let today = health.today, today.steps > 0 { parts.append(tr("walked \(HealthMetric.steps.format(today.steps)) steps")) }
        let spent = expenses(since: Calendar.current.startOfDay(for: Date()))
        if showsSpending, !spent.isEmpty { parts.append(tr("spent \(total(spent))")) }
        guard !parts.isEmpty else { return nil }
        let sentence = tr("You \(parts.formatted(.list(type: .and))).")
        return sentence.prefix(1).uppercased() + sentence.dropFirst()
    }

    /// The night that ended today. Until Health has it, the one before must not pass for it.
    var lastNight: SleepNight? { health.lastNight.flatMap { Calendar.current.isDateInToday($0.date) ? $0 : nil } }

    /// What goes on the arc: one dot for each thing that happened.
    func moments(_ now: Date) -> [Date] {
        viewModel.todaysEvents
            .filter { ![.sleepStarted, .tripEnded, .locationChanged].contains($0.type) && $0.timestamp <= now }
            .map(\.timestamp)
    }

    /// Expenses recorded from your bank messages and cash entries (not the sample data).
    func expenses(since start: Date) -> [ExpensePayload] {
        guard AuthService.shared.state == .signedIn else { return [] }
        return viewModel.events
            .filter { $0.type == .expenseDetected && !$0.isSample && $0.timestamp >= start }
            .compactMap { $0.payload(as: ExpensePayload.self) }
    }

    func total(_ items: [ExpensePayload]) -> String {
        let byCurrency = Dictionary(grouping: items, by: \.currency).mapValues { $0.reduce(Decimal(0)) { $0 + Decimal($1.amountMinor) / 100 } }
        guard !byCurrency.isEmpty else { return MoneyStore.format(0, currency: "COP") }
        return byCurrency.sorted { $0.key < $1.key }.map { MoneyStore.format($0.value, currency: $0.key) }.joined(separator: " + ")
    }
}

// MARK: - Sections

private extension TodayView {
    func sleepSection(_ night: SleepNight) -> some View {
        TodaySection(title: tr("Last night")) {
            NavigationLink { SleepDetailView() } label: {
                TodayRow(title: tr("Score \(night.score.value), \(night.score.label.lowercased())"),
                         detail: tr("\(night.sleepOnset.shortTimeString) to \(night.wakeUp.shortTimeString)"), value: tr("See your night"))
            }
        }
    }

    @ViewBuilder
    func habitsSection(_ habits: [Habit], title: String) -> some View {
        if showsHabits, !habits.isEmpty {
            VStack(alignment: .leading, spacing: AppSpacing.sm) {
                TodayHeader(title: title, value: tr("\(viewModel.doneHabits) of \(habitCount)")) { tabSelection.selection = .habits }
                TodayHabits(habits: habits, store: viewModel)
            }
        }
    }

    @ViewBuilder
    func daySection(showsSleep: Bool) -> some View {
        if showsDay { TodaySection(title: tr("Your day")) {
            if !health.isConnected {
                Button { tabSelection.selection = .health } label: {
                    TodayRow(title: tr("Connect Apple Health"), detail: tr("To see your sleep and steps here"), value: "")
                }
            } else {
                if showsSleep {
                    NavigationLink { SleepDetailView() } label: {
                        TodayRow(title: tr("Sleep"), detail: lastNight.map { tr("Score \($0.score.value), \($0.score.label.lowercased())") } ?? tr("No data for last night"),
                                 value: lastNight?.asleep.sleepText ?? "")
                    }
                    Divider()
                }
                Button { tabSelection.selection = .health } label: {
                    TodayRow(title: tr("Steps"), detail: health.today.map { tr("\(HealthMetric.activeEnergy.format($0.activeKcal)) active") } ?? tr("No data yet"),
                             value: HealthMetric.steps.format(health.today?.steps ?? 0))
                }
            }
            if showsSpending {
                Divider()
                Button { tabSelection.selection = .money } label: { spentRow }
            }
        } }
    }

    var spentRow: some View {
        guard AuthService.shared.state == .signedIn else { return TodayRow(title: tr("Spent"), detail: tr("Sign in under Money"), value: "") }
        let calendar = Calendar.current
        let month = expenses(since: calendar.dateInterval(of: .month, for: Date())?.start ?? Date())
        return TodayRow(title: tr("Spent"), detail: tr("\(total(month)) this month"), value: total(expenses(since: calendar.startOfDay(for: Date()))))
    }

    @ViewBuilder
    var momentsSection: some View {
        let latest = viewModel.todaysEvents.filter { showsSpending || $0.type != .expenseDetected }.sorted { $0.timestamp > $1.timestamp }
        if let message = viewModel.eventErrorMessage {
            Text(message).font(AppTypography.subheadline).foregroundStyle(.secondary)
        } else if !latest.isEmpty {
            VStack(alignment: .leading, spacing: AppSpacing.sm) {
                TodayHeader(title: tr("Latest"), value: latest.count > 4 ? tr("See all \(latest.count)") : tr("Timeline")) { tabSelection.selection = .timeline }
                VStack(spacing: AppSpacing.xs) {
                    ForEach(latest.prefix(4)) { event in
                        NavigationLink { EventDetailView(event: event) } label: { EventRow(event: event, placeName: mobility.place(for: event)?.name) }
                            .buttonStyle(.plain)
                        if event.id != latest.prefix(4).last?.id { Divider() }
                    }
                }
                .padding(.horizontal, AppSpacing.lg)
                .padding(.vertical, AppSpacing.sm)
                .background(AppColors.surfaceGrouped, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
            }
        }
    }
}

// MARK: - Pieces

private struct TodayHeader: View {
    let title: String
    let value: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack {
                Text(title).fontWeight(.semibold)
                Spacer()
                Text(value).monospacedDigit()
            }
            .font(AppTypography.subheadline)
            .foregroundStyle(Color.secondary)
            .padding(.horizontal, AppSpacing.xs)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(.isHeader)
    }
}

private struct TodaySection<Content: View>: View {
    let title: String
    @ViewBuilder let content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: AppSpacing.sm) {
            Text(title).font(AppTypography.subheadline.weight(.semibold)).foregroundStyle(.secondary)
                .padding(.horizontal, AppSpacing.xs).accessibilityAddTraits(.isHeader)
            VStack(spacing: 0) { content }
                .buttonStyle(.plain)
                .padding(.horizontal, AppSpacing.lg)
                .background(AppColors.surfaceGrouped, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
        }
    }
}

private struct TodayRow: View {
    let title: String
    let detail: String
    let value: String

    var body: some View {
        HStack(spacing: AppSpacing.md) {
            VStack(alignment: .leading, spacing: 1) {
                Text(title).fontWeight(.medium)
                Text(detail).font(.footnote).foregroundStyle(.secondary)
            }
            Spacer(minLength: 0)
            if value.isEmpty {
                Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(.tertiary)
            } else {
                Text(value).fontWeight(.semibold).monospacedDigit().lineLimit(1).minimumScaleFactor(0.8)
            }
        }
        .padding(.vertical, 10)
        .contentShape(Rectangle())
    }
}

#Preview {
    let container = try! ModelContainer(for: PersistedEvent.self, PersistedHabit.self, configurations: ModelConfiguration(isStoredInMemoryOnly: true))
    TodayView(repository: EventRepository(modelContext: container.mainContext), habitRepository: HabitRepository(modelContext: container.mainContext))
        .environment(HealthStore.shared)
        .environment(TabSelectionStore())
}
