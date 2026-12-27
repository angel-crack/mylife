//
//  LocationModels.swift
//  MyLife
//
//  On-device storage for places and drives (SwiftData). Nothing here is sent
//  to the server.
//

import Foundation
import SwiftData

/// An arrival/departure iOS reported (CLVisit). `departure` is nil while you're still there.
@Model
final class PersistedVisit {
    @Attribute(.unique) var id: UUID
    var arrival: Date
    var departure: Date?
    var latitude: Double
    var longitude: Double
    var accuracy: Double
    var createdAt: Date
    /// The place you said this visit was at (overrides the coordinates). Optional so older stores migrate.
    var placeId: UUID?

    init(id: UUID = UUID(), arrival: Date, departure: Date?, latitude: Double, longitude: Double, accuracy: Double) {
        self.id = id
        self.arrival = arrival
        self.departure = departure
        self.latitude = latitude
        self.longitude = longitude
        self.accuracy = accuracy
        self.createdAt = Date()
    }

    /// As a finished record (an ongoing visit ends "now").
    func record(now: Date = Date()) -> VisitRecord {
        VisitRecord(id: id, arrival: arrival, departure: max(departure ?? now, arrival), point: GeoPoint(latitude: latitude, longitude: longitude), placeId: placeId)
    }

    /// All visits as records, oldest first. iOS sometimes never reports a departure:
    /// that visit ended, at the latest, when the next one started.
    static func records(_ visits: [PersistedVisit], now: Date = Date()) -> [VisitRecord] {
        let sorted = visits.sorted { $0.arrival < $1.arrival }
        return sorted.enumerated().map { i, v in v.record(now: i + 1 < sorted.count ? sorted[i + 1].arrival : now) }
    }
}

/// A place ("Home", "Gym"…): a center and a radius. Registered on its own or by you.
@Model
final class PersistedPlace {
    @Attribute(.unique) var id: UUID
    var name: String
    var icon: String
    var colorToken: String
    var latitude: Double
    var longitude: Double
    var radius: Double
    var createdAt: Date
    /// Purchases made while you were here that weren't yours or weren't here
    /// (someone else paying with your card). Optional so older stores migrate.
    var unlinkedTransactionIds: [String]?
    /// Fixed-expense payments you chose to count here anyway (they aren't
    /// linked to places by default: paying a bill isn't about where you are).
    var linkedTransactionIds: [String]?
    /// Registered by the app and not corrected yet.
    var isAutomatic: Bool?
    /// Still waiting for a name (there was no connection when it was registered).
    var needsName: Bool?
    /// You removed it. It's kept so the same spot isn't registered again.
    var isRemoved: Bool?
    /// It turned out to be another place: visits here count there.
    var mergedInto: UUID?

    init(id: UUID = UUID(), name: String, icon: String, colorToken: String, latitude: Double, longitude: Double, radius: Double) {
        self.id = id
        self.name = name
        self.icon = icon
        self.colorToken = colorToken
        self.latitude = latitude
        self.longitude = longitude
        self.radius = radius
        self.createdAt = Date()
    }

    var isVisible: Bool { isRemoved != true && mergedInto == nil }
    var isUnconfirmed: Bool { isAutomatic == true && isVisible }
    var area: PlaceArea { PlaceArea(id: id, center: GeoPoint(latitude: latitude, longitude: longitude), radius: radius) }
}

/// A raw location fix, kept ~45 days to rebuild routes; drives keep their own copy.
@Model
final class PersistedLocationPoint {
    var timestamp: Date
    var latitude: Double
    var longitude: Double
    var accuracy: Double
    var speed: Double

    init(timestamp: Date, latitude: Double, longitude: Double, accuracy: Double, speed: Double) {
        self.timestamp = timestamp
        self.latitude = latitude
        self.longitude = longitude
        self.accuracy = accuracy
        self.speed = speed
    }

    var track: TrackPoint { TrackPoint(time: timestamp, point: GeoPoint(latitude: latitude, longitude: longitude), accuracy: accuracy) }
}

@Model
final class PersistedDrive {
    @Attribute(.unique) var id: UUID
    var start: Date
    var end: Date
    var distance: Double
    var pointsData: Data?

    init(id: UUID = UUID(), segment: DriveSegment) {
        self.id = id
        self.start = segment.start
        self.end = segment.end
        self.distance = segment.distance
        self.pointsData = try? JSONEncoder().encode(segment.points)
    }

    func update(from segment: DriveSegment) {
        start = segment.start
        end = segment.end
        distance = segment.distance
        pointsData = try? JSONEncoder().encode(segment.points)
    }

    var points: [TrackPoint] {
        guard let pointsData else { return [] }
        return (try? JSONDecoder().decode([TrackPoint].self, from: pointsData)) ?? []
    }

    var duration: TimeInterval { end.timeIntervalSince(start) }
}
