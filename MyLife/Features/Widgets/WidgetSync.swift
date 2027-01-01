//
//  WidgetSync.swift
//  MyLife
//
//  Keeps the widgets current: after any habit change, a Health load or new
//  spending, writes a fresh WidgetSnapshot to the App Group and asks WidgetKit
//  to redraw. Also saves habit taps made in a widget (the widget shows them and
//  sends them to the server itself; the app keeps them in its database).
//

import Foundation
import WidgetKit

@MainActor
final class WidgetSync {
    static let shared = WidgetSync()

    fileprivate private(set) var habitRepository: HabitRepository?
    private var eventRepository: EventRepository?
    private var observer: NSObjectProtocol?
    private var pending: Task<Void, Never>?

    func configure(habitRepository: HabitRepository, eventRepository: EventRepository) {
        self.habitRepository = habitRepository
        self.eventRepository = eventRepository
        observer = NotificationCenter.default.addObserver(forName: HabitRepository.didChange, object: nil, queue: .main) { _ in
            MainActor.assumeIsolated { WidgetSync.shared.refreshSoon() }
        }
        // A widget tap while the app is running: save it now.
        CFNotificationCenterAddObserver(CFNotificationCenterGetDarwinNotifyCenter(), nil, { _, _, _, _, _ in
            Task { @MainActor in WidgetSync.shared.applyPendingTaps() }
        }, HabitTapSignal.name as CFString, nil, .deliverImmediately)
        WatchBridge.shared.activate()
        applyPendingTaps()
        refresh()
    }

    /// Coalesces bursts of changes (Health loads several things at once).
    func refreshSoon() {
        pending?.cancel()
        pending = Task {
            try? await Task.sleep(for: .milliseconds(400))
            guard !Task.isCancelled else { return }
            refresh()
        }
    }

    func refresh(force: Bool = false) {
        // Taps from a widget first, so the snapshot never goes back to an older value.
        applyPendingTaps()
        var snapshot = makeSnapshot()
        var stored = WidgetSnapshotStore.load()
        stored.updatedAt = snapshot.updatedAt
        // Unchanged: don't spend WidgetKit's reload budget.
        guard force || snapshot != stored else { return }
        let habitsChanged = snapshot.habits.map(\.value) != stored.habits.map(\.value)
        snapshot.updatedAt = Date()
        WidgetSnapshotStore.save(snapshot)
        WidgetCenter.shared.reloadAllTimelines()
        WatchBridge.shared.send(snapshot, urgent: habitsChanged)
    }

    /// Saves habit taps made in a widget into the app's database (then uploaded as usual).
    func applyPendingTaps() {
        let taps = PendingHabitTaps.load()
        guard !taps.isEmpty, let repository = habitRepository, var habits = try? repository.fetchHabits() else { return }
        PendingHabitTaps.clear()
        var changed: [Habit] = []
        for tap in taps {
            guard let i = habits.firstIndex(where: { $0.id == tap.habitId }), !habits[i].isAutomatic,
                  let d = habits[i].history.firstIndex(where: { Calendar.current.isDate($0.date, inSameDayAs: tap.day) }) else { continue }
            habits[i].history[d].value = tap.value
            changed.append(habits[i])
        }
        if !changed.isEmpty { try? repository.save(changed) }
    }

    // MARK: Snapshot

    private func makeSnapshot(now: Date = Date()) -> WidgetSnapshot {
        let calendar = Calendar.current
        let habits = ((try? habitRepository?.fetchHabits()) ?? []).map(Self.item)
        let health = HealthStore.shared
        let sleep = health.lastNight.map {
            WidgetSnapshot.Sleep(asleepMinutes: Int($0.asleep / 60), score: $0.score.value, label: $0.score.label)
        }
        let activity = health.today.map { WidgetSnapshot.Activity(steps: Int($0.steps), activeKcal: Int($0.activeKcal)) }
        return WidgetSnapshot(updatedAt: now, day: calendar.startOfDay(for: now), habits: habits,
                              sleep: health.isConnected ? sleep : nil, activity: health.isConnected ? activity : nil,
                              spending: spending(now: now, calendar: calendar), language: AppLanguage.current)
    }

    /// Spending recorded from bank messages and cash entries (as on the Dashboard).
    private func spending(now: Date, calendar: Calendar) -> WidgetSnapshot.Spending? {
        guard AppSettings.isOn(AppSettings.Key.widgetSpending), AuthService.shared.state == .signedIn, let events = try? eventRepository?.fetchEvents() else { return nil }
        let monthStart = calendar.dateInterval(of: .month, for: now)?.start ?? now
        let dayStart = calendar.startOfDay(for: now)
        let expenses = events
            .filter { $0.type == .expenseDetected && !$0.isSample && $0.timestamp >= monthStart }
            .compactMap { e in e.payload(as: ExpensePayload.self).map { (e.timestamp, $0) } }
        let today = expenses.filter { $0.0 >= dayStart }
        return WidgetSnapshot.Spending(todayMinor: today.reduce(0) { $0 + $1.1.amountMinor }, todayCount: today.count,
                                       monthMinor: expenses.reduce(0) { $0 + $1.1.amountMinor },
                                       currency: expenses.first?.1.currency ?? "COP")
    }

    fileprivate static func item(_ habit: Habit) -> WidgetSnapshot.HabitItem {
        let (kind, value): (String, String) = switch habit.icon {
        case .symbol(let s): ("symbol", s)
        case .emoji(let e): ("emoji", e)
        }
        let tap = switch habit.tapBehavior {
        case .toggle: "toggle"
        case .increment: "increment"
        case .complete: "complete"
        }
        return WidgetSnapshot.HabitItem(id: habit.id, name: habit.name, iconKind: kind, iconValue: value, color: habit.colorToken.rawValue,
                                        value: habit.todayValue, target: habit.target, unit: habit.unit.map(trKnown), tap: tap, isAutomatic: habit.isAutomatic)
    }
}
