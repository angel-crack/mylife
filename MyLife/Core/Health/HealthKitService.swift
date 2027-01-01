//
//  HealthKitService.swift
//  MyLife
//
//  Read-only access to Apple Health: sleep samples, daily totals (steps,
//  calories…) and mobility metrics. MyLife never writes to Health.
//

import Foundation
import HealthKit

/// A quantity MyLife reads, with how to aggregate and show it.
enum HealthMetric: String, CaseIterable, Identifiable {
    // Activity and energy: summed per day.
    case steps, distance, activeEnergy, restingEnergy, exercise, flights
    // Mobility: averaged per day (iPhone/Watch measure these while you walk).
    case walkingSpeed, stepLength, asymmetry, doubleSupport, steadiness, sixMinuteWalk
    // Heart, for sleep context.
    case restingHeartRate

    var id: String { rawValue }

    var identifier: HKQuantityTypeIdentifier {
        switch self {
        case .steps: .stepCount
        case .distance: .distanceWalkingRunning
        case .activeEnergy: .activeEnergyBurned
        case .restingEnergy: .basalEnergyBurned
        case .exercise: .appleExerciseTime
        case .flights: .flightsClimbed
        case .walkingSpeed: .walkingSpeed
        case .stepLength: .walkingStepLength
        case .asymmetry: .walkingAsymmetryPercentage
        case .doubleSupport: .walkingDoubleSupportPercentage
        case .steadiness: .appleWalkingSteadiness
        case .sixMinuteWalk: .sixMinuteWalkTestDistance
        case .restingHeartRate: .restingHeartRate
        }
    }

    var isCumulative: Bool {
        switch self {
        case .steps, .distance, .activeEnergy, .restingEnergy, .exercise, .flights: true
        default: false
        }
    }

    /// Unit values are read in, already converted to what's shown.
    var unit: HKUnit {
        switch self {
        case .steps, .flights: .count()
        case .distance: .meterUnit(with: .kilo)
        case .activeEnergy, .restingEnergy: .kilocalorie()
        case .exercise: .minute()
        case .walkingSpeed: HKUnit.meterUnit(with: .kilo).unitDivided(by: .hour())
        case .stepLength: .meterUnit(with: .centi)
        case .asymmetry, .doubleSupport, .steadiness: .percent()
        case .sixMinuteWalk: .meter()
        case .restingHeartRate: HKUnit.count().unitDivided(by: .minute())
        }
    }

    var title: String {
        switch self {
        case .steps: tr("Steps")
        case .distance: tr("Distance")
        case .activeEnergy: tr("Active energy")
        case .restingEnergy: tr("Resting energy")
        case .exercise: tr("Exercise")
        case .flights: tr("Flights climbed")
        case .walkingSpeed: tr("Walking speed")
        case .stepLength: tr("Step length")
        case .asymmetry: tr("Walking asymmetry")
        case .doubleSupport: tr("Double support time")
        case .steadiness: tr("Walking steadiness")
        case .sixMinuteWalk: tr("Six-minute walk")
        case .restingHeartRate: tr("Resting heart rate")
        }
    }

    var symbol: String {
        switch self {
        case .steps: "figure.walk"
        case .distance: "map"
        case .activeEnergy: "flame.fill"
        case .restingEnergy: "bed.double.fill"
        case .exercise: "figure.run"
        case .flights: "figure.stairs"
        case .walkingSpeed: "speedometer"
        case .stepLength: "ruler"
        case .asymmetry: "arrow.left.and.right"
        case .doubleSupport: "shoeprints.fill"
        case .steadiness: "figure.walk.motion"
        case .sixMinuteWalk: "stopwatch"
        case .restingHeartRate: "heart.fill"
        }
    }

    /// One line on what it means and which way is good.
    var explanation: String {
        switch self {
        case .walkingSpeed: tr("How fast you walk on flat ground. Higher is generally better.")
        case .stepLength: tr("Distance between your feet when you step. Longer usually means steadier walking.")
        case .asymmetry: tr("How often one step is faster or slower than the other. Lower is better; under 10% is typical.")
        case .doubleSupport: tr("Share of each step with both feet on the ground. Lower is better; 20–40% is typical.")
        case .steadiness: tr("Apple's estimate of your stability while walking. Higher is better.")
        case .sixMinuteWalk: tr("Estimated distance you could walk in six minutes. Higher is better.")
        case .restingHeartRate: tr("Your heart rate at rest. Lower usually means better fitness and recovery.")
        default: ""
        }
    }

    /// Value as shown, e.g. "4.8 km/h", "12%".
    func format(_ value: Double) -> String {
        switch self {
        case .steps, .flights: value.formatted(.number.precision(.fractionLength(0)))
        case .distance: "\(value.formatted(.number.precision(.fractionLength(1)))) km"
        case .activeEnergy, .restingEnergy: "\(value.formatted(.number.precision(.fractionLength(0)))) kcal"
        case .exercise: "\(value.formatted(.number.precision(.fractionLength(0)))) min"
        case .walkingSpeed: "\(value.formatted(.number.precision(.fractionLength(1)))) km/h"
        case .stepLength: "\(value.formatted(.number.precision(.fractionLength(0)))) cm"
        case .asymmetry, .doubleSupport, .steadiness: (value).formatted(.percent.precision(.fractionLength(0)))
        case .sixMinuteWalk: "\(value.formatted(.number.precision(.fractionLength(0)))) m"
        case .restingHeartRate: "\(value.formatted(.number.precision(.fractionLength(0)))) bpm"
        }
    }

    /// For trends: whether a higher value is the good direction.
    var higherIsBetter: Bool {
        switch self {
        case .asymmetry, .doubleSupport, .restingHeartRate: false
        default: true
        }
    }
}

final class HealthKitService {
    static let shared = HealthKitService()

    private let store = HKHealthStore()

    var isAvailable: Bool { HKHealthStore.isHealthDataAvailable() }

    private var readTypes: Set<HKObjectType> {
        var types: Set<HKObjectType> = [HKCategoryType(.sleepAnalysis)]
        for metric in HealthMetric.allCases { types.insert(HKQuantityType(metric.identifier)) }
        return types
    }

    /// Shows Apple's permission sheet the first time (then it returns at once).
    /// Health never tells apps whether reading was allowed; missing data just comes back empty.
    func requestAuthorization() async throws {
        try await store.requestAuthorization(toShare: [], read: readTypes)
    }

    // MARK: Sleep

    func sleepSegments(from start: Date, to end: Date = Date()) async throws -> [SleepSegment] {
        let descriptor = HKSampleQueryDescriptor(
            predicates: [.categorySample(type: HKCategoryType(.sleepAnalysis), predicate: HKQuery.predicateForSamples(withStart: start, end: end))],
            sortDescriptors: [SortDescriptor(\.startDate)]
        )
        return try await descriptor.result(for: store).compactMap { sample in
            guard let stage = Self.stage(sample.value) else { return nil }
            return SleepSegment(stage: stage, start: sample.startDate, end: sample.endDate,
                                source: sample.sourceRevision.source.bundleIdentifier)
        }
    }

    private static func stage(_ raw: Int) -> SleepStage? {
        switch HKCategoryValueSleepAnalysis(rawValue: raw) {
        case .inBed: .inBed
        case .awake: .awake
        case .asleepUnspecified: .asleep
        case .asleepCore: .core
        case .asleepDeep: .deep
        case .asleepREM: .rem
        default: nil
        }
    }

    // MARK: Quantities

    /// One value per local day (sum or average depending on the metric), days without data left out.
    func daily(_ metric: HealthMetric, from start: Date, to end: Date = Date(), calendar: Calendar = .current) async throws -> [Date: Double] {
        let from = calendar.startOfDay(for: start)
        let descriptor = HKStatisticsCollectionQueryDescriptor(
            predicate: .quantitySample(type: HKQuantityType(metric.identifier), predicate: HKQuery.predicateForSamples(withStart: from, end: end)),
            options: metric.isCumulative ? .cumulativeSum : .discreteAverage,
            anchorDate: from,
            intervalComponents: DateComponents(day: 1)
        )
        let collection = try await descriptor.result(for: store)
        var out: [Date: Double] = [:]
        collection.enumerateStatistics(from: from, to: end) { stats, _ in
            let quantity = metric.isCumulative ? stats.sumQuantity() : stats.averageQuantity()
            if let quantity { out[calendar.startOfDay(for: stats.startDate)] = quantity.doubleValue(for: metric.unit) }
        }
        return out
    }

    /// Most recent sample (for sparse metrics like walking steadiness).
    func latest(_ metric: HealthMetric) async throws -> (value: Double, date: Date)? {
        let descriptor = HKSampleQueryDescriptor(
            predicates: [.quantitySample(type: HKQuantityType(metric.identifier))],
            sortDescriptors: [SortDescriptor(\.endDate, order: .reverse)],
            limit: 1
        )
        guard let sample = try await descriptor.result(for: store).first else { return nil }
        return (sample.quantity.doubleValue(for: metric.unit), sample.endDate)
    }
}
