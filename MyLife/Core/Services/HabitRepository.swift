//
//  HabitRepository.swift
//  MyLife
//

import Foundation
import SwiftData

@MainActor
final class HabitRepository {
    private let modelContext: ModelContext

    init(modelContext: ModelContext) {
        self.modelContext = modelContext
    }

    func fetchHabits() throws -> [Habit] {
        let records = try modelContext.fetch(FetchDescriptor<PersistedHabit>())
        return records.compactMap(\.habit)
    }

    func save(_ habit: Habit) throws {
        if let record = try record(for: habit.id) {
            record.update(from: habit)
        } else {
            modelContext.insert(PersistedHabit(habit: habit))
        }
        try modelContext.save()
    }

    func save(_ habits: [Habit]) throws {
        for habit in habits {
            if let record = try record(for: habit.id) {
                record.update(from: habit)
            } else {
                modelContext.insert(PersistedHabit(habit: habit))
            }
        }
        try modelContext.save()
    }

    func delete(_ habit: Habit) throws {
        if let record = try record(for: habit.id) {
            modelContext.delete(record)
            try modelContext.save()
        }
    }

    func seedMockHabitsIfNeeded(_ habits: [Habit]) throws {
        guard try modelContext.fetchCount(FetchDescriptor<PersistedHabit>()) == 0 else { return }
        try save(habits)
    }

    private func record(for id: UUID) throws -> PersistedHabit? {
        var descriptor = FetchDescriptor<PersistedHabit>(
            predicate: #Predicate<PersistedHabit> { record in record.id == id }
        )
        descriptor.fetchLimit = 1
        return try modelContext.fetch(descriptor).first
    }
}
