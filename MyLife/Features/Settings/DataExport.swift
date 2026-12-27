//
//  DataExport.swift
//  MyLife
//
//  A copy of what only lives on this iPhone: Timeline, places, visits, drives
//  and the whole history of the habits. Money is on the server.
//

import Foundation
import SwiftData

enum DataExport {
    private struct File: Encodable {
        struct Moment: Encodable { let time: Date; let type: String; let source: String; let details: [String: String]? }
        struct Place: Encodable { let id: UUID; let name: String; let latitude: Double; let longitude: Double; let radius: Double; let automatic: Bool; let removed: Bool; let mergedInto: UUID? }
        struct Visit: Encodable { let arrival: Date; let departure: Date?; let latitude: Double; let longitude: Double; let accuracy: Double; let place: UUID? }
        struct Drive: Encodable { let start: Date; let end: Date; let meters: Double; let route: [TrackPoint] }
        struct HabitDay: Encodable { let date: Date; let value: Double }
        struct HabitFile: Encodable { let name: String; let target: Double; let unit: String?; let days: [HabitDay] }

        let app = "Dawn"
        let exportedAt = Date()
        let events: [Moment]
        let places: [Place]
        let visits: [Visit]
        let drives: [Drive]
        let habits: [HabitFile]
    }

    static func write(_ context: ModelContext, habits: [Habit]) throws -> URL {
        let events = try context.fetch(FetchDescriptor<PersistedEvent>(sortBy: [SortDescriptor(\.timestamp)])).compactMap(\.event).filter { !$0.isSample }
        let file = File(
            events: events.map { .init(time: $0.timestamp, type: $0.type.rawValue, source: $0.source.rawValue, details: details($0)) },
            places: try context.fetch(FetchDescriptor<PersistedPlace>()).map {
                .init(id: $0.id, name: $0.name, latitude: $0.latitude, longitude: $0.longitude, radius: $0.radius,
                      automatic: $0.isAutomatic == true, removed: $0.isRemoved == true, mergedInto: $0.mergedInto)
            },
            visits: try context.fetch(FetchDescriptor<PersistedVisit>(sortBy: [SortDescriptor(\.arrival)])).map {
                .init(arrival: $0.arrival, departure: $0.departure, latitude: $0.latitude, longitude: $0.longitude, accuracy: $0.accuracy, place: $0.placeId)
            },
            drives: try context.fetch(FetchDescriptor<PersistedDrive>(sortBy: [SortDescriptor(\.start)])).map {
                .init(start: $0.start, end: $0.end, meters: $0.distance, route: $0.points)
            },
            habits: habits.map { h in .init(name: h.name, target: h.target, unit: h.unit, days: h.history.map { .init(date: $0.date, value: $0.value) }) }
        )
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        let url = FileManager.default.temporaryDirectory.appending(path: "Dawn \(Date().formatted(.iso8601.year().month().day())).json")
        try encoder.encode(file).write(to: url, options: [.atomic, .completeFileProtection])
        return url
    }

    private static func details(_ event: Event) -> [String: String]? {
        guard let data = event.payloadData, let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return nil }
        return object.mapValues { "\($0)" }
    }
}
