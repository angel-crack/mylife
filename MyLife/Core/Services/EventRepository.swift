//
//  EventRepository.swift
//  MyLife
//

import Foundation
import SwiftData

/// The only layer that reads or mutates SwiftData Event records.
@MainActor
final class EventRepository {
    private let modelContext: ModelContext

    init(modelContext: ModelContext) {
        self.modelContext = modelContext
    }

    func fetchEvents() throws -> [Event] {
        var descriptor = FetchDescriptor<PersistedEvent>(sortBy: [SortDescriptor(\.timestamp)])
        descriptor.fetchLimit = 10_000
        return try modelContext.fetch(descriptor).compactMap(\.event)
    }

    func fetchEvents(for date: Date, calendar: Calendar = .current) throws -> [Event] {
        let start = calendar.startOfDay(for: date)
        guard let end = calendar.date(byAdding: .day, value: 1, to: start) else { return [] }
        return try fetchEvents(from: start, to: end)
    }

    /// Oldest first; `end` not included.
    func fetchEvents(from start: Date, to end: Date) throws -> [Event] {
        let descriptor = FetchDescriptor<PersistedEvent>(
            predicate: #Predicate { record in
                record.timestamp >= start && record.timestamp < end
            },
            sortBy: [SortDescriptor(\.timestamp)]
        )
        return try modelContext.fetch(descriptor).compactMap(\.event)
    }

    func save(_ event: Event) throws {
        if let existing = try persistedRecord(for: event.id) {
            existing.update(from: event)
        } else {
            modelContext.insert(PersistedEvent(event: event))
        }
        try modelContext.save()
    }

    func save(_ events: [Event]) throws {
        for event in events {
            if let existing = try persistedRecord(for: event.id) {
                existing.update(from: event)
            } else {
                modelContext.insert(PersistedEvent(event: event))
            }
        }
        try modelContext.save()
    }

    func delete(_ event: Event) throws {
        if let record = try persistedRecord(for: event.id) {
            modelContext.delete(record)
            try modelContext.save()
        }
    }

    func delete(_ events: [Event]) throws {
        for event in events {
            if let record = try persistedRecord(for: event.id) {
                modelContext.delete(record)
            }
        }
        try modelContext.save()
    }

    func contains(source: EventSource, sourceEventId: String) throws -> Bool {
        var descriptor = FetchDescriptor<PersistedEvent>(
            predicate: #Predicate<PersistedEvent> { record in
                record.sourceRawValue == source.rawValue && record.sourceEventId == sourceEventId
            }
        )
        descriptor.fetchLimit = 1
        return try !modelContext.fetch(descriptor).isEmpty
    }

    func seedMockEventsIfNeeded(_ events: [Event]) throws {
        guard !events.isEmpty, !UserDefaults.standard.bool(forKey: AppSettings.Key.sampleRemoved) else { return }
        guard try modelContext.fetchCount(FetchDescriptor<PersistedEvent>()) == 0 else { return }
        try save(events)
    }

    private func persistedRecord(for id: UUID) throws -> PersistedEvent? {
        var descriptor = FetchDescriptor<PersistedEvent>(
            predicate: #Predicate<PersistedEvent> { record in record.id == id }
        )
        descriptor.fetchLimit = 1
        return try modelContext.fetch(descriptor).first
    }
}
