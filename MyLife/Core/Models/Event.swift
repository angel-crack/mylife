//
//  Event.swift
//  MyLife
//

import Foundation

/// The kind of thing that happened, used to pick an icon/label in the UI.
enum EventType: String, Codable, CaseIterable, Hashable {
    case sleepStart
    case sleepEnd
    case locationDeparture
    case locationArrival
    case workStart
    case workEnd
    case workoutStart
    case workoutEnd
    case expense
    case habit
}

/// Where an event originated from. Only `.mock` is populated today.
enum EventSource: String, Codable, CaseIterable, Hashable {
    case mock
    case healthKit
    case coreLocation
    case manual
    case shortcuts
    case aws
}

/// Something that happened at a specific point in time.
struct Event: Identifiable, Codable, Hashable {
    let id: UUID
    let timestamp: Date
    let type: EventType
    let source: EventSource
    let title: String
    let subtitle: String?
    let createdAt: Date

    init(
        id: UUID = UUID(),
        timestamp: Date,
        type: EventType,
        source: EventSource = .mock,
        title: String,
        subtitle: String? = nil,
        createdAt: Date = Date()
    ) {
        self.id = id
        self.timestamp = timestamp
        self.type = type
        self.source = source
        self.title = title
        self.subtitle = subtitle
        self.createdAt = createdAt
    }
}

extension EventType {
    var symbolName: String {
        switch self {
        case .sleepStart, .sleepEnd: return "moon.zzz.fill"
        case .locationDeparture: return "figure.walk.departure"
        case .locationArrival: return "figure.walk.arrival"
        case .workStart, .workEnd: return "briefcase.fill"
        case .workoutStart, .workoutEnd: return "figure.run"
        case .expense: return "creditcard.fill"
        case .habit: return "checkmark.circle.fill"
        }
    }
}
