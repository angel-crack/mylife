//
//  PersistenceConfiguration.swift
//  MyLife
//

import SwiftData

@MainActor
enum PersistenceConfiguration {
    /// With the App Group entitlement, SwiftData keeps the default store in the
    /// group container (it moved the existing one there on the first launch with
    /// widgets, 2026-12-07). Don't pass `groupContainer: .none` now: that would
    /// open the old copy in the app's own container and hide newer data.
    static func makeContainer() throws -> ModelContainer {
        try ModelContainer(
            for: PersistedEvent.self, PersistedHabit.self,
            PersistedVisit.self, PersistedPlace.self, PersistedLocationPoint.self, PersistedDrive.self
        )
    }
}
