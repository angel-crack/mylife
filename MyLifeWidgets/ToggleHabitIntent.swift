//
//  ToggleHabitIntent.swift
//  MyLifeWidgets
//
//  A tap on a habit in a widget. It runs in the widget extension, so it doesn't
//  wait for the app to launch: the widget shows the new value at once, the
//  server gets it in the background, and the app saves it in its own database
//  the next time it runs (see HabitWidgetActions).
//

import AppIntents
import Foundation

struct ToggleHabitIntent: AppIntent {
    static let title: LocalizedStringResource = "Log Habit"
    static let description = IntentDescription("Marks a habit for today, as a tap on the Dashboard does.")
    static let isDiscoverable = false

    @Parameter(title: "Habit ID")
    var habitId: String

    init() {}

    init(habitId: UUID) {
        self.habitId = habitId.uuidString
    }

    func perform() async throws -> some IntentResult {
        guard let id = UUID(uuidString: habitId) else { return .result() }
        await HabitWidgetActions.shared.tap(id)
        return .result()
    }
}
