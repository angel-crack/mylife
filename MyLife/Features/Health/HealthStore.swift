//
//  HealthStore.swift
//  MyLife
//
//  What the Health tab and the Dashboard show from Apple Health: nights of
//  sleep, daily activity and energy, and mobility trends. Read on demand
//  (on open, pull to refresh, back to foreground); nothing leaves the phone.
//

import Foundation
import Observation

struct DailyActivity: Identifiable, Hashable {
    let date: Date
    var steps: Double = 0
    var distanceKm: Double = 0
    var activeKcal: Double = 0
    var restingKcal: Double = 0
    var exerciseMin: Double = 0
    var flights: Double = 0

    var id: Date { date }
    var totalKcal: Double { activeKcal + restingKcal }
}

struct MobilityReading: Identifiable, Hashable {
    let metric: HealthMetric
    let latest: Double?
    let latestDate: Date?
    /// Daily averages, last 30 days and the 30 before.
    let average30: Double?
    let previous30: Double?
    let daily: [Date: Double]

    var id: String { metric.rawValue }

    /// Relative change vs the previous 30 days (nil without both periods).
    var change: Double? {
        guard let a = average30, let b = previous30, b != 0 else { return nil }
        return (a - b) / b
    }
}

@Observable
final class HealthStore {
    static let shared = HealthStore()

    enum State: Equatable { case unavailable, notConnected, loading, ready, failed(String) }

    private(set) var state: State
    private(set) var nights: [SleepNight] = []
    private(set) var activity: [DailyActivity] = []
    private(set) var mobility: [MobilityReading] = []
    private(set) var restingHeartRate: MobilityReading?
    private(set) var lastUpdated: Date?

    private let service: HealthKitService
    private let calendar: Calendar
    private static let connectedKey = "healthConnected"

    var eventRepository: EventRepository?

    init(service: HealthKitService = .shared, calendar: Calendar = .current) {
        self.service = service
        self.calendar = calendar
        if !service.isAvailable {
            state = .unavailable
        } else {
            state = UserDefaults.standard.bool(forKey: Self.connectedKey) ? .loading : .notConnected
        }
    }

    var isConnected: Bool { state != .unavailable && state != .notConnected }

    // MARK: Derived

    var lastNight: SleepNight? {
        guard let night = nights.first, calendar.dateComponents([.day], from: night.date, to: calendar.startOfDay(for: Date())).day ?? 99 <= 1 else { return nil }
        return night
    }

    var today: DailyActivity? { activity.first { calendar.isDateInToday($0.date) } }

    /// Last 7 nights (most recent first) and their averages.
    var week: [SleepNight] { Array(nights.prefix(7)) }
    var weekAverageAsleep: TimeInterval? { week.isEmpty ? nil : week.map(\.asleep).reduce(0, +) / Double(week.count) }
    var weekAverageScore: Int? { week.isEmpty ? nil : week.map(\.score.value).reduce(0, +) / week.count }
    var weekBedtimeSpread: Double? { SleepAnalysis.bedtimeSpread(week, calendar: calendar) }

    func activity(lastDays days: Int) -> [DailyActivity] {
        Array(activity.prefix(days)).reversed()
    }

    // MARK: Loading

    func connect() async {
        do {
            try await service.requestAuthorization()
            UserDefaults.standard.set(true, forKey: Self.connectedKey)
            await load()
        } catch {
            state = .failed(error.localizedDescription)
        }
    }

    func loadIfConnected() async {
        guard UserDefaults.standard.bool(forKey: Self.connectedKey), service.isAvailable else { return }
        await load()
    }

    func load() async {
        if state != .ready { state = .loading }
        let now = Date()
        let start30 = calendar.date(byAdding: .day, value: -30, to: calendar.startOfDay(for: now))!
        let start60 = calendar.date(byAdding: .day, value: -60, to: calendar.startOfDay(for: now))!
        do {
            // Sleep: a day earlier so the first night's bedtime is included.
            async let segments = service.sleepSegments(from: calendar.date(byAdding: .day, value: -1, to: start30)!)
            async let activityDays = loadActivity(from: start30)
            async let mobilityReadings = loadMobility(from: start60, split: start30)
            nights = SleepAnalysis.nights(from: try await segments, calendar: calendar)
            activity = try await activityDays
            let readings = try await mobilityReadings
            mobility = readings.filter { $0.metric != .restingHeartRate && ($0.latest != nil || $0.average30 != nil) }
            restingHeartRate = readings.first { $0.metric == .restingHeartRate && ($0.latest != nil || $0.average30 != nil) }
            lastUpdated = now
            state = .ready
            recordSleepEvents()
            WidgetSync.shared.refreshSoon()
        } catch {
            state = .failed(error.localizedDescription)
        }
    }

    private func loadActivity(from start: Date) async throws -> [DailyActivity] {
        async let steps = service.daily(.steps, from: start)
        async let distance = service.daily(.distance, from: start)
        async let active = service.daily(.activeEnergy, from: start)
        async let resting = service.daily(.restingEnergy, from: start)
        async let exercise = service.daily(.exercise, from: start)
        async let flights = service.daily(.flights, from: start)
        let (s, d, a, r, e, f) = try await (steps, distance, active, resting, exercise, flights)
        var days: [DailyActivity] = []
        var day = calendar.startOfDay(for: Date())
        while day >= start {
            days.append(DailyActivity(date: day, steps: s[day] ?? 0, distanceKm: d[day] ?? 0, activeKcal: a[day] ?? 0,
                                      restingKcal: r[day] ?? 0, exerciseMin: e[day] ?? 0, flights: f[day] ?? 0))
            day = calendar.date(byAdding: .day, value: -1, to: day)!
        }
        return days  // newest first
    }

    private func loadMobility(from start: Date, split: Date) async throws -> [MobilityReading] {
        let metrics: [HealthMetric] = [.walkingSpeed, .stepLength, .asymmetry, .doubleSupport, .steadiness, .sixMinuteWalk, .restingHeartRate]
        var out: [MobilityReading] = []
        for metric in metrics {
            async let dailyValues = service.daily(metric, from: start)
            async let latestValue = service.latest(metric)
            let (values, latest) = try await (dailyValues, latestValue)
            let recent = values.filter { $0.key >= split }.map(\.value)
            let before = values.filter { $0.key < split }.map(\.value)
            out.append(MobilityReading(
                metric: metric,
                latest: latest?.value,
                latestDate: latest?.date,
                average30: recent.isEmpty ? nil : recent.reduce(0, +) / Double(recent.count),
                previous30: before.isEmpty ? nil : before.reduce(0, +) / Double(before.count),
                daily: values.filter { $0.key >= split }
            ))
        }
        return out
    }

    /// Bedtime and wake-up as Timeline events (once per night).
    private func recordSleepEvents() {
        guard let repo = eventRepository else { return }
        var new: [Event] = []
        for night in nights {
            let key = Int(night.date.timeIntervalSince1970)
            for (type, time, id) in [(EventType.sleepStarted, night.sleepOnset, "hk-sleep-start-\(key)"), (.sleepEnded, night.wakeUp, "hk-sleep-end-\(key)")] {
                if (try? repo.contains(source: .healthKit, sourceEventId: id)) == true { continue }
                new.append(EventFactory.create(type: type, source: .healthKit, timestamp: time, sourceEventId: id))
            }
        }
        if !new.isEmpty { try? repo.save(new) }
    }
}
