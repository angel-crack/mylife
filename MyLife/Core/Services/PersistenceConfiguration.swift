//
//  PersistenceConfiguration.swift
//  MyLife
//

import SwiftData

@MainActor
enum PersistenceConfiguration {
    static func makeContainer() throws -> ModelContainer {
        try ModelContainer(for: PersistedEvent.self, PersistedHabit.self)
    }
}
