//
//  MyLifeApp.swift
//  MyLife
//
//  Created by Angel Ubarnes on 2/09/26.
//

import SwiftUI
import SwiftData

@main
struct MyLifeApp: App {
    let modelContainer: ModelContainer
    let eventRepository: EventRepository

    init() {
        do {
            let container = try PersistenceConfiguration.makeContainer()
            let repository = EventRepository(modelContext: container.mainContext)
            try repository.seedMockEventsIfNeeded(MockDataService().dailySummary(for: Date()).events)
            self.modelContainer = container
            self.eventRepository = repository
        } catch {
            fatalError("Unable to initialize local persistence: \(error)")
        }
    }

    var body: some Scene {
        WindowGroup {
            RootTabView(eventRepository: eventRepository)
        }
        .modelContainer(modelContainer)
        .environment(\.eventRepository, eventRepository)
    }
}
