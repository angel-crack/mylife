//
//  PersistedEvent.swift
//  MyLife
//

import Foundation
import SwiftData

/// SwiftData storage record for the Event domain value.
/// Raw enum values and payload Data keep the schema stable and migration-friendly.
@Model
final class PersistedEvent {
    @Attribute(.unique) var id: UUID
    var timestamp: Date
    var typeRawValue: String
    var sourceRawValue: String
    var sourceEventId: String?
    var createdAt: Date
    var payloadData: Data?

    init(event: Event) {
        self.id = event.id
        self.timestamp = event.timestamp
        self.typeRawValue = event.type.rawValue
        self.sourceRawValue = event.source.rawValue
        self.sourceEventId = event.sourceEventId
        self.createdAt = event.createdAt
        self.payloadData = event.payloadData
    }

    var event: Event? {
        guard let type = EventType(rawValue: typeRawValue),
              let source = EventSource(rawValue: sourceRawValue) else { return nil }
        return Event(
            id: id,
            timestamp: timestamp,
            type: type,
            source: source,
            sourceEventId: sourceEventId,
            createdAt: createdAt,
            payloadData: payloadData
        )
    }

    func update(from event: Event) {
        timestamp = event.timestamp
        typeRawValue = event.type.rawValue
        sourceRawValue = event.source.rawValue
        sourceEventId = event.sourceEventId
        createdAt = event.createdAt
        payloadData = event.payloadData
    }
}
