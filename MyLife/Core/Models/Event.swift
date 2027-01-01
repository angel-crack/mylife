//
//  Event.swift
//  MyLife
//

import Foundation

/// The kind of thing that happened. Kept intentionally small; extend this
/// as new source integrations require new kinds of events, not speculatively.
enum EventType: String, Codable, CaseIterable, Hashable {
    case sleepStarted
    case sleepEnded
    case workoutStarted
    case workoutEnded
    case locationChanged
    case arrivedAtPlace
    case leftPlace
    case tripStarted
    case tripEnded
    case messageReceived
    case expenseDetected
    case habitCompleted
}

/// Where an event originated. Only `.mock` is populated today; future
/// collectors (HealthKit, Core Location, Shortcuts, a backend sync) will
/// stamp their own events with the matching case.
enum EventSource: String, Codable, CaseIterable, Hashable {
    case healthKit
    case coreLocation
    case shortcuts
    case manual
    case backend
    case mock
}

/// Something that happened at a specific point in time — the central
/// ingestion model every future data collector (HealthKit, Core Location,
/// Shortcuts, a backend sync, manual input) will eventually produce.
///
/// `Event` is a plain, SwiftData-friendly struct on purpose: every stored
/// property is a primitive, a `rawValue`-backed enum, or `Data` — no
/// associated-value enums or generics — so it can be dropped into a
/// `@Model` class later with no reshaping.
struct Event: Identifiable, Codable, Hashable {
    let id: UUID
    let timestamp: Date
    let type: EventType
    let source: EventSource
    /// The identifier this event had at its source (e.g. a HealthKit UUID),
    /// used later to detect duplicates between the backend and local data.
    let sourceEventId: String?
    let createdAt: Date

    /// Source-specific details (workout duration, coordinates, a message's
    /// sender, ...), pre-encoded as JSON `Data`. SwiftData model properties
    /// need a concrete, stable type, so rather than giving `Event` a generic
    /// or `Any` payload, each source encodes its own small `Codable` struct
    /// (see `WorkoutPayload`, `LocationPayload`, `MessagePayload` below) and
    /// `Event` just stores the resulting bytes. Callers decode it back with
    /// `payload(as:)` when they know what shape to expect.
    let payloadData: Data?

    init(
        id: UUID = UUID(),
        timestamp: Date,
        type: EventType,
        source: EventSource,
        sourceEventId: String? = nil,
        createdAt: Date = Date(),
        payloadData: Data? = nil
    ) {
        self.id = id
        self.timestamp = timestamp
        self.type = type
        self.source = source
        self.sourceEventId = sourceEventId
        self.createdAt = createdAt
        self.payloadData = payloadData
    }

    /// Example activity seeded on first launch. Some of it is stamped with a real
    /// source (HealthKit, Core Location) but its id starts with "mock-".
    var isSample: Bool { source == .mock || sourceEventId?.hasPrefix("mock-") == true }

    /// Attempts to decode the payload as a specific source-defined type.
    func payload<T: Decodable>(as type: T.Type) -> T? {
        guard let payloadData else { return nil }
        return try? JSONDecoder().decode(T.self, from: payloadData)
    }
}

extension EventType {
    var displayName: String {
        switch self {
        case .sleepStarted: return tr("Sleep Started")
        case .sleepEnded: return tr("Sleep Ended")
        case .workoutStarted: return tr("Workout Started")
        case .workoutEnded: return tr("Workout Ended")
        case .locationChanged: return tr("Location Changed")
        case .arrivedAtPlace: return tr("Arrived")
        case .leftPlace: return String(localized: "event.left", defaultValue: "Left", comment: "Left a place")
        case .tripStarted: return tr("Trip Started")
        case .tripEnded: return tr("Trip Ended")
        case .messageReceived: return tr("Message Received")
        case .expenseDetected: return tr("Expense Detected")
        case .habitCompleted: return tr("Habit Completed")
        }
    }

    var symbolName: String {
        switch self {
        case .sleepStarted, .sleepEnded: return "moon.zzz.fill"
        case .workoutStarted, .workoutEnded: return "figure.run"
        case .locationChanged: return "location.fill"
        case .arrivedAtPlace: return "mappin.circle.fill"
        case .leftPlace: return "figure.walk.departure"
        case .tripStarted, .tripEnded: return "car.fill"
        case .messageReceived: return "message.fill"
        case .expenseDetected: return "creditcard.fill"
        case .habitCompleted: return "checkmark.circle.fill"
        }
    }
}

extension EventSource {
    var displayName: String {
        switch self {
        case .healthKit: return tr("HealthKit")
        case .coreLocation: return tr("Core Location")
        case .shortcuts: return tr("Shortcuts")
        case .manual: return tr("Manual")
        case .backend: return tr("Backend")
        case .mock: return tr("Mock")
        }
    }
}

// MARK: - Example source-specific payloads

/// Attached to `.workoutStarted`/`.workoutEnded` events from HealthKit.
struct WorkoutPayload: Codable, Hashable {
    let activity: String
    let duration: TimeInterval
    let calories: Double
}

/// Attached to `.locationChanged`/`.arrivedAtPlace`/`.leftPlace` events from Core Location.
struct LocationPayload: Codable, Hashable {
    let latitude: Double
    let longitude: Double
}

/// Attached to `.messageReceived` events from Shortcuts/iMessage.
struct MessagePayload: Codable, Hashable {
    let sender: String
    let message: String
}

