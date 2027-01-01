//
//  WatchStore.swift
//  MyLifeWatch
//
//  The watch's copy of the iPhone's snapshot (habits, sleep, activity,
//  spending), kept in the watch's App Group so the complications read it too.
//  A habit tap shows at once and goes to the iPhone, which saves it, uploads
//  it and answers with a fresh snapshot.
//

import Foundation
import Observation
import WatchConnectivity
import WidgetKit

@MainActor
@Observable
final class WatchStore: NSObject {
    static let shared = WatchStore()

    private(set) var snapshot: WidgetSnapshot = WidgetSnapshotStore.load()
    /// Habits tapped here that the iPhone hasn't confirmed yet.
    private(set) var unconfirmed: Set<UUID> = []
    private(set) var phoneReachable = false

    func activate() {
        guard WCSession.isSupported() else { return }
        WCSession.default.delegate = self
        WCSession.default.activate()
    }

    var habits: [WidgetSnapshot.HabitItem] {
        Calendar.current.isDateInToday(snapshot.day) ? snapshot.habits : snapshot.todaysHabits
    }

    func tap(_ habit: WidgetSnapshot.HabitItem) {
        guard let value = habit.valueAfterTap else { return }
        WidgetSnapshotStore.setHabit(habit.id, value: value, syncing: true)
        snapshot = WidgetSnapshotStore.load()
        unconfirmed.insert(habit.id)
        WidgetCenter.shared.reloadAllTimelines()
        let message: [String: Any] = [
            "tap": habit.id.uuidString, "value": value,
            "day": Calendar.current.startOfDay(for: Date()).timeIntervalSince1970,
        ]
        let session = WCSession.default
        guard session.activationState == .activated else { return }
        if session.isReachable {
            session.sendMessage(message, replyHandler: { reply in
                let data = reply["snapshot"] as? Data
                Task { @MainActor in WatchStore.shared.receive(data, confirming: habit.id) }
            }, errorHandler: { _ in
                // Not answered: queue it, it's delivered when the iPhone is around.
                session.transferUserInfo(message)
            })
        } else {
            session.transferUserInfo(message)
        }
    }

    /// Asks the iPhone for the latest (when the app opens).
    func requestUpdate() {
        let session = WCSession.default
        guard session.activationState == .activated, session.isReachable else { return }
        session.sendMessage(["refresh": true], replyHandler: { reply in
            let data = reply["snapshot"] as? Data
            Task { @MainActor in WatchStore.shared.receive(data, confirming: nil) }
        }, errorHandler: nil)
    }

    fileprivate func receive(_ data: Data?, confirming id: UUID?) {
        if let id { unconfirmed.remove(id) }
        guard let data, let fresh = try? JSONDecoder().decode(WidgetSnapshot.self, from: data) else { return }
        AppLanguage.follow(fresh.language)
        // Keep taps the iPhone hasn't seen yet.
        var merged = fresh
        for i in merged.habits.indices where unconfirmed.contains(merged.habits[i].id) {
            if let mine = snapshot.habits.first(where: { $0.id == merged.habits[i].id }) {
                merged.habits[i].value = mine.value
                merged.habits[i].syncing = true
            }
        }
        snapshot = merged
        WidgetSnapshotStore.save(merged)
        WidgetCenter.shared.reloadAllTimelines()
    }

    fileprivate func setReachable(_ value: Bool) { phoneReachable = value }
}

extension WatchStore: WCSessionDelegate {
    nonisolated func session(_ session: WCSession, activationDidCompleteWith activationState: WCSessionActivationState, error: Error?) {
        let reachable = session.isReachable
        let context = session.receivedApplicationContext["snapshot"] as? Data
        Task { @MainActor in
            WatchStore.shared.setReachable(reachable)
            WatchStore.shared.receive(context, confirming: nil)
            WatchStore.shared.requestUpdate()
        }
    }

    nonisolated func sessionReachabilityDidChange(_ session: WCSession) {
        let reachable = session.isReachable
        Task { @MainActor in
            WatchStore.shared.setReachable(reachable)
            if reachable { WatchStore.shared.requestUpdate() }
        }
    }

    nonisolated func session(_ session: WCSession, didReceiveApplicationContext applicationContext: [String: Any]) {
        let data = applicationContext["snapshot"] as? Data
        Task { @MainActor in WatchStore.shared.receive(data, confirming: nil) }
    }

    /// Complication updates from the iPhone (higher priority, limited per day).
    nonisolated func session(_ session: WCSession, didReceiveUserInfo userInfo: [String: Any] = [:]) {
        let data = userInfo["snapshot"] as? Data
        Task { @MainActor in WatchStore.shared.receive(data, confirming: nil) }
    }
}
