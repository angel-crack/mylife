//
//  PersistenceConfiguration.swift
//  MyLife
//

import SwiftData

@MainActor
enum PersistenceConfiguration {
    static func makeContainer() throws -> ModelContainer {
        try ModelContainer(
            for: PersistedEvent.self, PersistedHabit.self,
            PersistedVisit.self, PersistedPlace.self, PersistedLocationPoint.self, PersistedDrive.self
        )
    }
}
