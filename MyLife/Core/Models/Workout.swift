//
//  Workout.swift
//  MyLife
//

import Foundation

enum WorkoutType: String, Codable, CaseIterable, Hashable {
    case running
    case cycling
    case strength
    case walking
    case yoga
    case other

    var symbolName: String {
        switch self {
        case .running: return "figure.run"
        case .cycling: return "figure.outdoor.cycle"
        case .strength: return "figure.strengthtraining.traditional"
        case .walking: return "figure.walk"
        case .yoga: return "figure.yoga"
        case .other: return "figure.mixed.cardio"
        }
    }
}

struct Workout: Identifiable, Codable, Hashable {
    let id: UUID
    let type: WorkoutType
    let startDate: Date
    let endDate: Date
    let caloriesBurned: Double?
    let distanceMeters: Double?

    init(
        id: UUID = UUID(),
        type: WorkoutType,
        startDate: Date,
        endDate: Date,
        caloriesBurned: Double? = nil,
        distanceMeters: Double? = nil
    ) {
        self.id = id
        self.type = type
        self.startDate = startDate
        self.endDate = endDate
        self.caloriesBurned = caloriesBurned
        self.distanceMeters = distanceMeters
    }

    var duration: TimeInterval {
        endDate.timeIntervalSince(startDate)
    }
}
