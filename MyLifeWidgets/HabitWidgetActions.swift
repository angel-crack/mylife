//
//  HabitWidgetActions.swift
//  MyLifeWidgets
//
//  What a widget tap does, in order:
//  1. The new value goes into the snapshot and the widgets redraw right away
//     (marked "syncing").
//  2. The tap is queued for the app, which saves it in its database next time it
//     runs (a running app is told at once).
//  3. The value is sent to the server; once it answers, "syncing" goes away.
//     Without a valid token or connection it stays queued for the app, which
//     uploads it with the rest of the habits.
//

import Foundation
import WidgetKit

actor HabitWidgetActions {
    static let shared = HabitWidgetActions()

    func tap(_ id: UUID) async {
        // Serialized by the actor: quick taps in a row each see the previous one.
        let snapshot = WidgetSnapshotStore.load()
        guard let habit = snapshot.todaysHabits.first(where: { $0.id == id }), let value = habit.valueAfterTap else { return }
        let day = Calendar.current.startOfDay(for: Date())
        WidgetSnapshotStore.setHabit(id, value: value, syncing: true)
        PendingHabitTaps.append(.init(habitId: id, value: value, day: day))
        WidgetCenter.shared.reloadAllTimelines()
        HabitTapSignal.post()

        let confirmed = await send(id, value: value, day: day)
        // Only clear "syncing" if no newer tap changed the value meanwhile.
        if confirmed, WidgetSnapshotStore.load().habits.first(where: { $0.id == id })?.value == value {
            WidgetSnapshotStore.setHabit(id, value: value, syncing: false)
        }
    }

    /// PUT /v1/habits/{id}/days/{day}. True when the server stored it.
    private func send(_ id: UUID, value: Double, day: Date) async -> Bool {
        guard let token = SharedAuthToken.valid() else { return false }
        let f = DateFormatter()
        f.calendar = Calendar(identifier: .gregorian)
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = .current
        f.dateFormat = "yyyy-MM-dd"
        var req = URLRequest(url: AppConfig.apiBase.appending(path: "v1/habits/\(id.uuidString)/days/\(f.string(from: day))"))
        req.httpMethod = "PUT"
        req.timeoutInterval = 8
        req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.httpBody = try? JSONSerialization.data(withJSONObject: ["value": value])
        guard let (_, resp) = try? await URLSession.shared.data(for: req) else { return false }
        return (resp as? HTTPURLResponse)?.statusCode == 200
    }
}
