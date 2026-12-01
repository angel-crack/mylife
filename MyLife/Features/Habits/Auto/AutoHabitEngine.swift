//
//  AutoHabitEngine.swift
//  MyLife
//
//  Computes automatic habits' daily values from their sources and writes them
//  into the habits' history. Only days the source actually has data for are
//  written; others are left as they are.
//

import Foundation
import Observation
import SwiftData

@Observable
final class AutoHabitEngine {
    static let shared = AutoHabitEngine()

    private(set) var lastSync: Date?

    @ObservationIgnored private var habitRepository: HabitRepository?
    @ObservationIgnored private var eventRepository: EventRepository?
    @ObservationIgnored private var context: ModelContext?
    @ObservationIgnored private var health: HealthStore { .shared }

    func configure(habitRepository: HabitRepository, eventRepository: EventRepository, context: ModelContext) {
        self.habitRepository = habitRepository
        self.eventRepository = eventRepository
        self.context = context
    }

    // MARK: Availability

    /// Why a template can't fill itself right now, or nil when it can.
    func unavailableReason(_ template: AutoHabitTemplate) -> String? {
        if template.comingSoon { return "Coming soon" }
        switch template.source {
        case .appleHealth: return health.isConnected ? nil : "Connect Apple Health in the Health tab"
        case .money: return AuthService.shared.state == .signedIn ? nil : "Sign in under Money"
        case .drives: return LocationTracker.shared.isEnabled ? nil : "Turn on Drives & places in Timeline"
        case .negentropix: return "Coming soon"
        }
    }

    // MARK: Values

    /// Value per day (start of day) for the days the source has data.
    func values(for template: AutoHabitTemplate, settings: [String: Double], days: [Date]) -> [Date: Double] {
        let cal = Calendar.current
        let wanted = Set(days.map { cal.startOfDay(for: $0) })
        var out: [Date: Double] = [:]
        switch template.id {
        case "health.sleepDuration":
            for night in health.nights where wanted.contains(night.date) { out[night.date] = (night.asleep / 3600 * 10).rounded() / 10 }
        case "health.bedtime":
            let target = template.value("bedtime", in: settings) * 60
            for night in health.nights where wanted.contains(night.date) {
                out[night.date] = Self.minutesAfterNoonBaseline(night.sleepOnset, calendar: cal) <= target ? 1 : 0
            }
        case "health.steps":
            for day in health.activity where wanted.contains(day.date) && day.steps > 0 { out[day.date] = day.steps.rounded() }
        case "health.activeEnergy":
            for day in health.activity where wanted.contains(day.date) && day.activeKcal > 0 { out[day.date] = day.activeKcal.rounded() }
        case "health.exercise":
            for day in health.activity where wanted.contains(day.date) && (day.exerciseMin > 0 || day.steps > 0) { out[day.date] = day.exerciseMin.rounded() }
        case "health.distance":
            for day in health.activity where wanted.contains(day.date) && day.distanceKm > 0 { out[day.date] = (day.distanceKm * 10).rounded() / 10 }
        case "money.dailyLimit":
            let limit = template.value("limit", in: settings)
            let expenses = ((try? eventRepository?.fetchEvents()) ?? []).filter { $0.type == .expenseDetected && !$0.isSample }
            guard let first = expenses.map(\.timestamp).min().map({ cal.startOfDay(for: $0) }) else { break }
            var spent: [Date: Double] = [:]
            for e in expenses {
                if let p = e.payload(as: ExpensePayload.self) { spent[cal.startOfDay(for: e.timestamp), default: 0] += Double(p.amountMinor) / 100 }
            }
            // Only from the first day with money data: before that "no spending" means "no data".
            for day in wanted where day >= first { out[day] = (spent[day] ?? 0) <= limit ? 1 : 0 }
        case "drives.dailyLimit":
            let limit = template.value("minutes", in: settings) * 60
            let drives = (try? context?.fetch(FetchDescriptor<PersistedDrive>())) ?? []
            guard let first = drives.map(\.start).min().map({ cal.startOfDay(for: $0) }) else { break }
            var driven: [Date: Double] = [:]
            for d in drives { driven[cal.startOfDay(for: d.start), default: 0] += d.duration }
            for day in wanted where day >= first { out[day] = (driven[day] ?? 0) <= limit ? 1 : 0 }
        default:
            break
        }
        return out
    }

    /// Minutes since 00:00 of the bedtime's evening: 23:30 → 1410, 00:30 → 1470 (24:30).
    /// Anything before noon counts as after midnight.
    static func minutesAfterNoonBaseline(_ date: Date, calendar: Calendar) -> Double {
        let c = calendar.dateComponents([.hour, .minute], from: date)
        let m = Double((c.hour ?? 0) * 60 + (c.minute ?? 0))
        return m < 12 * 60 ? m + 24 * 60 : m
    }

    // MARK: Sync

    /// Fills every automatic habit from its source. Cheap; called on launch,
    /// foreground, and after Health or Money reload.
    func sync() async {
        guard let habitRepository, let habits = try? habitRepository.fetchHabits() else { return }
        // Fresh Health data, without reloading on every screen change.
        if health.lastUpdated.map({ Date().timeIntervalSince($0) > 120 }) ?? true { await health.loadIfConnected() }
        var changed: [Habit] = []
        for var habit in habits {
            guard let link = habit.autoLink, let template = AutoHabitCatalog.template(link.templateId),
                  unavailableReason(template) == nil else { continue }
            let recent = habit.history.suffix(31).map(\.date)
            let values = values(for: template, settings: link.settings, days: recent)
            var touched = false
            for i in habit.history.indices {
                let day = Calendar.current.startOfDay(for: habit.history[i].date)
                if let v = values[day], habit.history[i].value != v {
                    habit.history[i].value = v
                    touched = true
                }
            }
            if touched { changed.append(habit) }
        }
        if !changed.isEmpty { try? habitRepository.save(changed) }
        lastSync = Date()
    }
}
