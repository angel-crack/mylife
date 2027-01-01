//
//  SleepAnalysis.swift
//  MyLife
//
//  Turns raw sleep samples (from HealthKit, possibly from several devices at
//  once) into nights with stages and a 0–100 quality score. Pure logic, no
//  HealthKit import, so it can be tested on its own.
//

import Foundation

enum SleepStage: Int, Codable, CaseIterable, Comparable {
    // Raw values are priorities among samples of the same kind of source
    // (see SleepAnalysis.flatten for how sources with stages win first).
    case inBed = 0, awake, asleep, core, rem, deep

    static func < (a: SleepStage, b: SleepStage) -> Bool { a.rawValue < b.rawValue }

    var isAsleep: Bool { self == .asleep || self == .core || self == .rem || self == .deep }

    var label: String {
        switch self {
        case .inBed: tr("In bed")
        case .awake: tr("Awake")
        case .asleep: tr("Asleep")
        case .core: String(localized: "sleep.light", defaultValue: "Light", comment: "Sleep stage")
        case .rem: "REM"
        case .deep: tr("Deep")
        }
    }
}

struct SleepSegment: Hashable, Codable {
    let stage: SleepStage
    let start: Date
    let end: Date
    /// Which app/device recorded it (HealthKit source bundle id); "" when merged.
    var source: String = ""

    var duration: TimeInterval { end.timeIntervalSince(start) }
}

struct SleepNight: Identifiable, Hashable, Codable {
    /// The day the night ends (you wake up), at local midnight.
    let date: Date
    /// Non-overlapping, in time order.
    let segments: [SleepSegment]

    var id: Date { date }
    var start: Date { segments.first?.start ?? date }
    var end: Date { segments.last?.end ?? date }

    /// First and last moment actually asleep (falls back to the whole span).
    var sleepOnset: Date { segments.first(where: { $0.stage.isAsleep })?.start ?? start }
    var wakeUp: Date { segments.last(where: { $0.stage.isAsleep })?.end ?? end }

    func time(in stage: SleepStage) -> TimeInterval {
        segments.filter { $0.stage == stage }.reduce(0) { $0 + $1.duration }
    }

    var asleep: TimeInterval { segments.filter { $0.stage.isAsleep }.reduce(0) { $0 + $1.duration } }
    var awake: TimeInterval { time(in: .awake) }
    var deep: TimeInterval { time(in: .deep) }
    var rem: TimeInterval { time(in: .rem) }
    var core: TimeInterval { time(in: .core) }
    /// From the first moment asleep to the last, including time awake in between.
    var sleepWindow: TimeInterval { wakeUp.timeIntervalSince(sleepOnset) }
    /// Stage data exists (Apple Watch); otherwise only asleep/in bed (iPhone, other apps).
    var hasStages: Bool { deep + rem + core > 0 }

    /// The night as it's drawn: time in bed and short holes are awake, and stretches
    /// under two minutes join the one before (the Watch records many). For numbers use
    /// the real segments.
    var graph: [SleepSegment] {
        var out: [SleepSegment] = []
        func add(_ stage: SleepStage, _ start: Date, _ end: Date) {
            guard end > start else { return }
            if let last = out.last, last.end == start, last.stage == stage || end.timeIntervalSince(start) < 120 {
                out[out.count - 1] = SleepSegment(stage: last.stage, start: last.start, end: end)
            } else {
                out.append(SleepSegment(stage: stage, start: start, end: end))
            }
        }
        for s in segments {
            if let last = out.last, s.start > last.end, s.start.timeIntervalSince(last.end) <= Self.longestHole { add(.awake, last.end, s.start) }
            add(s.stage == .inBed ? .awake : s.stage, s.start, s.end)
        }
        return out
    }

    /// From going to bed to getting up, without the hours between two separate sleeps.
    var total: TimeInterval {
        zip(segments, segments.dropFirst()).reduce(segments.reduce(0) { $0 + $1.duration }) { sum, pair in
            let hole = pair.1.start.timeIntervalSince(pair.0.end)
            return hole <= Self.longestHole ? sum + hole : sum
        }
    }

    private static let longestHole: TimeInterval = 2 * 3600

    /// Share of the sleep window spent asleep.
    var efficiency: Double {
        sleepWindow > 0 ? min(asleep / sleepWindow, 1) : 0
    }

    /// Times awake for 2 minutes or more between falling asleep and waking up.
    var awakenings: Int {
        segments.filter { $0.stage == .awake && $0.duration >= 120 && $0.start > sleepOnset && $0.end < wakeUp }.count
    }

    var score: SleepScore { SleepScore(night: self) }
}

/// 0–100: duration (40), continuity/efficiency (25), deep + REM (25), interruptions (10).
/// Without stage data the other parts are scaled up to 100.
struct SleepScore: Hashable, Codable {
    let duration: Double
    let efficiency: Double
    let restoration: Double?
    let interruptions: Double
    let value: Int

    init(night: SleepNight) {
        let hours = night.asleep / 3600
        let durationPart: Double = switch hours {
        case ..<4: 0
        case 4..<7: 40 * (hours - 4) / 3
        case 7...9: 40
        default: max(0, 40 - (hours - 9) * 10)
        }
        let effPart = 25 * min(max((night.efficiency - 0.75) / 0.15, 0), 1)
        let interruptionsPart = max(0, 10 - 2 * Double(max(night.awakenings - 1, 0)))
        var restorationPart: Double?
        if night.hasStages, night.asleep > 0 {
            let deepShare = night.deep / night.asleep, remShare = night.rem / night.asleep
            restorationPart = 12.5 * min(deepShare / 0.13, 1) + 12.5 * min(remShare / 0.20, 1)
        }
        let total = durationPart + effPart + interruptionsPart + (restorationPart ?? 0)
        let max = restorationPart == nil ? 75.0 : 100.0
        duration = durationPart
        efficiency = effPart
        restoration = restorationPart
        interruptions = interruptionsPart
        value = Int((total / max * 100).rounded())
    }

    var label: String {
        switch value {
        case 85...: tr("Excellent")
        case 70..<85: tr("Good")
        case 50..<70: tr("Fair")
        default: tr("Poor")
        }
    }
}

enum SleepAnalysis {
    /// Overlapping samples flattened into one timeline. Where sources overlap, one
    /// that records stages (Apple Watch: core/deep/REM/awake) wins over one that
    /// only says asleep/in bed (iPhone, other apps), so the Watch's "awake at 3:00"
    /// isn't hidden by the iPhone's "asleep". Within the same kind, the higher
    /// stage wins.
    static func flatten(_ samples: [SleepSegment]) -> [SleepSegment] {
        let valid = samples.filter { $0.end > $0.start }
        let staged = Set(valid.filter { $0.stage == .core || $0.stage == .deep || $0.stage == .rem }.map(\.source))
        func rank(_ s: SleepSegment) -> (Int, Int) { (staged.contains(s.source) ? 1 : 0, s.stage.rawValue) }
        let bounds = Set(valid.flatMap { [$0.start, $0.end] }).sorted()
        guard bounds.count > 1 else { return [] }
        var out: [SleepSegment] = []
        for (a, b) in zip(bounds, bounds.dropFirst()) {
            let covering = valid.filter { $0.start <= a && $0.end >= b }
            guard let stage = covering.max(by: { rank($0) < rank($1) })?.stage else { continue }
            if let last = out.last, last.stage == stage, last.end == a {
                out[out.count - 1] = SleepSegment(stage: stage, start: last.start, end: b)
            } else {
                out.append(SleepSegment(stage: stage, start: a, end: b))
            }
        }
        return out
    }

    /// Groups a flattened timeline into nights: pieces less than `maxGap` apart
    /// belong together; groups with under `minAsleep` of sleep (naps) are dropped.
    static func nights(from samples: [SleepSegment], calendar: Calendar = .current,
                       maxGap: TimeInterval = 2 * 3600, minAsleep: TimeInterval = 3 * 3600) -> [SleepNight] {
        var groups: [[SleepSegment]] = []
        for seg in flatten(samples) {
            if let last = groups.last?.last, seg.start.timeIntervalSince(last.end) <= maxGap {
                groups[groups.count - 1].append(seg)
            } else {
                groups.append([seg])
            }
        }
        var byDay: [Date: [SleepSegment]] = [:]
        for group in groups {
            let asleep = group.filter { $0.stage.isAsleep }.reduce(0) { $0 + $1.duration }
            guard asleep >= minAsleep, let end = group.last?.end else { continue }
            byDay[calendar.startOfDay(for: end), default: []].append(contentsOf: group)
        }
        return byDay.map { SleepNight(date: $0.key, segments: $0.value.sorted { $0.start < $1.start }) }
            .sorted { $0.date > $1.date }
    }

    /// Spread of bedtimes (minutes, standard deviation) — lower is more regular.
    static func bedtimeSpread(_ nights: [SleepNight], calendar: Calendar = .current) -> Double? {
        guard nights.count >= 3 else { return nil }
        // Minutes from 18:00, so 23:30 and 00:30 are close, not 23 hours apart.
        let minutes = nights.map { night -> Double in
            let c = calendar.dateComponents([.hour, .minute], from: night.sleepOnset)
            let m = Double((c.hour ?? 0) * 60 + (c.minute ?? 0))
            return m < 18 * 60 ? m + 6 * 60 : m - 18 * 60
        }
        let mean = minutes.reduce(0, +) / Double(minutes.count)
        return (minutes.map { ($0 - mean) * ($0 - mean) }.reduce(0, +) / Double(minutes.count)).squareRoot()
    }
}
