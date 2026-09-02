//
//  Trip.swift
//  MyLife
//

import Foundation

enum TripMode: String, Codable, CaseIterable, Hashable {
    case walking
    case driving
    case transit
    case cycling
    case unknown

    var symbolName: String {
        switch self {
        case .walking: return "figure.walk"
        case .driving: return "car.fill"
        case .transit: return "bus.fill"
        case .cycling: return "bicycle"
        case .unknown: return "questionmark.circle.fill"
        }
    }
}

/// A movement between two places, the basis of future Mobility tracking.
struct Trip: Identifiable, Codable, Hashable {
    let id: UUID
    let startDate: Date
    let endDate: Date
    let originName: String?
    let destinationName: String?
    let mode: TripMode

    init(
        id: UUID = UUID(),
        startDate: Date,
        endDate: Date,
        originName: String? = nil,
        destinationName: String? = nil,
        mode: TripMode = .unknown
    ) {
        self.id = id
        self.startDate = startDate
        self.endDate = endDate
        self.originName = originName
        self.destinationName = destinationName
        self.mode = mode
    }
}
