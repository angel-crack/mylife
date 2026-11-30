//
//  MobilityAnalysis.swift
//  MyLife
//
//  Pure logic for drives and places (no CoreLocation/CoreMotion imports) so it
//  can be tested on its own: distances, drives from motion + location points,
//  grouping visits into places, and linking spending to the place you were at.
//

import Foundation

struct GeoPoint: Codable, Hashable {
    let latitude: Double
    let longitude: Double

    /// Great-circle distance in meters.
    func distance(to other: GeoPoint) -> Double {
        let r = 6_371_000.0
        let dLat = (other.latitude - latitude) * .pi / 180
        let dLon = (other.longitude - longitude) * .pi / 180
        let a = sin(dLat / 2) * sin(dLat / 2)
            + cos(latitude * .pi / 180) * cos(other.latitude * .pi / 180) * sin(dLon / 2) * sin(dLon / 2)
        return 2 * r * atan2(a.squareRoot(), (1 - a).squareRoot())
    }
}

struct TrackPoint: Codable, Hashable {
    let time: Date
    let point: GeoPoint
    let accuracy: Double
}

/// A stretch the motion coprocessor classified as "in a vehicle".
struct MotionInterval: Hashable {
    let start: Date
    let end: Date
}

struct DriveSegment: Hashable, Codable {
    let start: Date
    let end: Date
    let points: [TrackPoint]

    var duration: TimeInterval { end.timeIntervalSince(start) }
    var distance: Double {
        zip(points, points.dropFirst()).reduce(0) { $0 + $1.0.point.distance(to: $1.1.point) }
    }
}

struct VisitRecord: Hashable, Codable {
    let id: UUID
    let arrival: Date
    let departure: Date
    let point: GeoPoint

    var duration: TimeInterval { departure.timeIntervalSince(arrival) }
}

struct PlaceArea: Hashable, Codable, Identifiable {
    let id: UUID
    let center: GeoPoint
    let radius: Double

    func contains(_ p: GeoPoint) -> Bool { center.distance(to: p) <= radius }
}

/// A group of visits at roughly the same spot that hasn't been named yet.
struct PlaceSuggestion: Hashable, Identifiable {
    let center: GeoPoint
    let visits: [VisitRecord]

    var id: String { "\(center.latitude),\(center.longitude)" }
    var totalTime: TimeInterval { visits.reduce(0) { $0 + $1.duration } }
}

struct SpendItem: Hashable {
    let id: String
    let date: Date
    let amount: Decimal
}

enum MobilityAnalysis {
    // MARK: Drives

    /// Drives from "automotive" intervals: pauses under `maxGap` (traffic lights,
    /// a quick stop) join two intervals; drives shorter than `minDuration` are dropped.
    static func drives(from intervals: [MotionInterval], points: [TrackPoint],
                       maxGap: TimeInterval = 180, minDuration: TimeInterval = 180) -> [DriveSegment] {
        var merged: [MotionInterval] = []
        for interval in intervals.sorted(by: { $0.start < $1.start }) where interval.end > interval.start {
            if let last = merged.last, interval.start.timeIntervalSince(last.end) <= maxGap {
                merged[merged.count - 1] = MotionInterval(start: last.start, end: max(last.end, interval.end))
            } else {
                merged.append(interval)
            }
        }
        let sortedPoints = points.sorted { $0.time < $1.time }
        return merged.filter { $0.end.timeIntervalSince($0.start) >= minDuration }.map { interval in
            // A minute of slack on each side catches the points that start and end the route.
            let route = sortedPoints.filter { $0.time >= interval.start.addingTimeInterval(-60) && $0.time <= interval.end.addingTimeInterval(60) }
            return DriveSegment(start: interval.start, end: interval.end, points: route)
        }
    }

    // MARK: Places

    /// Visits at least `minDuration` long, grouped greedily: each joins the first
    /// group whose center is within `radius`, else starts a new one. Biggest first.
    static func cluster(_ visits: [VisitRecord], radius: Double = 150, minDuration: TimeInterval = 600) -> [PlaceSuggestion] {
        var groups: [(center: GeoPoint, visits: [VisitRecord])] = []
        for visit in visits.filter({ $0.duration >= minDuration }).sorted(by: { $0.duration > $1.duration }) {
            if let i = groups.firstIndex(where: { $0.center.distance(to: visit.point) <= radius }) {
                groups[i].visits.append(visit)
                // Center weighted by time spent, so a long stay pulls it toward where you really were.
                let total = groups[i].visits.reduce(0) { $0 + $1.duration }
                let lat = groups[i].visits.reduce(0) { $0 + $1.point.latitude * $1.duration } / total
                let lon = groups[i].visits.reduce(0) { $0 + $1.point.longitude * $1.duration } / total
                groups[i].center = GeoPoint(latitude: lat, longitude: lon)
            } else {
                groups.append((visit.point, [visit]))
            }
        }
        return groups.map { PlaceSuggestion(center: $0.center, visits: $0.visits) }
            .sorted { $0.totalTime > $1.totalTime }
    }

    /// The named place a visit belongs to: the closest one whose area contains it.
    static func place(for visit: VisitRecord, in places: [PlaceArea]) -> PlaceArea? {
        places.filter { $0.contains(visit.point) }.min { $0.center.distance(to: visit.point) < $1.center.distance(to: visit.point) }
    }

    /// Suggestions after removing visits that already belong to a named place.
    static func suggestions(_ visits: [VisitRecord], excluding places: [PlaceArea], radius: Double = 150) -> [PlaceSuggestion] {
        cluster(visits.filter { place(for: $0, in: places) == nil }, radius: radius)
    }

    // MARK: Spending

    /// Spending made during a visit (with a few minutes' margin: the bank's clock
    /// and the visit's edges are approximate). Each item goes to at most one visit.
    static func spending(during visits: [VisitRecord], items: [SpendItem], margin: TimeInterval = 300) -> [UUID: [SpendItem]] {
        var out: [UUID: [SpendItem]] = [:]
        let sorted = visits.sorted { $0.arrival < $1.arrival }
        for item in items {
            if let visit = sorted.first(where: { item.date >= $0.arrival.addingTimeInterval(-margin) && item.date <= $0.departure.addingTimeInterval(margin) }) {
                out[visit.id, default: []].append(item)
            }
        }
        return out
    }
}
