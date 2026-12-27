//
//  MyLifeApp.swift
//  MyLife
//
//  Created by Angel Ubarnes on 2/09/26.
//

import SwiftUI
import SwiftData
import AppIntents

@main
struct MyLifeApp: App {
    let modelContainer: ModelContainer
    let eventRepository: EventRepository
    let habitRepository: HabitRepository
    /// Shared by every tab: an expense opens from the Timeline, a place from Money.
    let money: MoneyStore
    let mobility: MobilityStore

    init() {
        MoneyAlerts.shared.start()
        do {
            let container = try PersistenceConfiguration.makeContainer()
            let repository = EventRepository(modelContext: container.mainContext)
            let habitRepository = HabitRepository(modelContext: container.mainContext)
            try repository.seedMockEventsIfNeeded(MockDataService().dailySummary(for: Date()).events)
            try habitRepository.seedMockHabitsIfNeeded(MockDataService().dailySummary(for: Date()).habits)
            self.modelContainer = container
            self.eventRepository = repository
            self.habitRepository = habitRepository
            self.money = MoneyStore(eventRepository: repository)
            self.mobility = MobilityStore(context: container.mainContext)
            // App Intents (Report Transaction) run in this process and get these via @Dependency.
            AppDependencyManager.shared.add(dependency: repository)
            // Sleep from Apple Health shows up in the Timeline as bedtime / wake-up events.
            HealthStore.shared.eventRepository = repository
            // Visits and drives: iOS may relaunch the app in the background for these.
            LocationTracker.shared.configure(container: container, eventRepository: repository)
            // Habit Store habits fill themselves from Health, Money and Drives.
            AutoHabitEngine.shared.configure(habitRepository: habitRepository, eventRepository: repository, context: container.mainContext)
            // Home and Lock Screen widgets read a snapshot the app keeps current.
            WidgetSync.shared.configure(habitRepository: habitRepository, eventRepository: repository)
        } catch {
            fatalError("Unable to initialize local persistence: \(error)")
        }
    }

    var body: some Scene {
        WindowGroup {
            RootTabView(eventRepository: eventRepository, habitRepository: habitRepository)
        }
        .modelContainer(modelContainer)
        .environment(\.eventRepository, eventRepository)
        .environment(\.habitRepository, habitRepository)
        .environment(AuthService.shared)
        .environment(HealthStore.shared)
        .environment(LocationTracker.shared)
        .environment(money)
        .environment(mobility)
    }
}
