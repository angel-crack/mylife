//
//  EventFactory.swift
//  MyLife
//
//  Single place that builds `Event` values, so every future data collector
//  (HealthKit, Core Location, Shortcuts, a backend sync) constructs events
//  the same way instead of each rolling its own initializer call.
//

import Foundation

enum EventFactory {
    static func create(
        type: EventType,
        source: EventSource,
        timestamp: Date = Date(),
        sourceEventId: String? = nil
    ) -> Event {
        Event(timestamp: timestamp, type: type, source: source, sourceEventId: sourceEventId)
    }

    static func create<Payload: Encodable>(
        type: EventType,
        source: EventSource,
        timestamp: Date = Date(),
        sourceEventId: String? = nil,
        payload: Payload
    ) -> Event {
        let payloadData = try? JSONEncoder().encode(payload)
        return Event(
            timestamp: timestamp,
            type: type,
            source: source,
            sourceEventId: sourceEventId,
            payloadData: payloadData
        )
    }
}
