//
//  WatchBridge.swift
//  MyLife
//
//  Keeps the Apple Watch current: sends each new widget snapshot to the watch
//  (application context; a complication transfer now and then so the face
//  updates sooner), and saves habit taps made on the watch, which then upload
//  to the server like any other change.
//

import Foundation
import WatchConnectivity

@MainActor
final class WatchBridge: NSObject {
    static let shared = WatchBridge()

    private var lastComplicationPush: Date = .distantPast

    func activate() {
        guard WCSession.isSupported() else { return }
        WCSession.default.delegate = self
        WCSession.default.activate()
    }

    /// Sends the snapshot if a watch with MyLife is paired. `urgent` (a habit
    /// changed) uses the complication budget so the watch face updates now.
    func send(_ snapshot: WidgetSnapshot, urgent: Bool = false) {
        let session = WCSession.default
        guard WCSession.isSupported(), session.activationState == .activated, session.isPaired, session.isWatchAppInstalled,
              let data = try? JSONEncoder().encode(snapshot) else { return }
        try? session.updateApplicationContext(["snapshot": data, "sentAt": Date().timeIntervalSince1970])
        // About 50 of these a day: for habit changes, or every 20 minutes at most.
        if session.isComplicationEnabled, session.remainingComplicationUserInfoTransfers > 5,
           urgent || Date().timeIntervalSince(lastComplicationPush) > 20 * 60 {
            lastComplicationPush = Date()
            session.transferCurrentComplicationUserInfo(["snapshot": data])
        }
    }

    /// A tap on the watch: saved like a widget tap, then uploaded right away.
    fileprivate func handle(_ message: [String: Any]) async -> Data? {
        if let raw = message["tap"] as? String, let id = UUID(uuidString: raw), let value = message["value"] as? Double {
            let day = (message["day"] as? Double).map { Date(timeIntervalSince1970: $0) } ?? Calendar.current.startOfDay(for: Date())
            PendingHabitTaps.append(.init(habitId: id, value: value, day: day))
            WidgetSync.shared.refresh()  // saves pending taps, writes the snapshot, reloads widgets
            await AutoHabitEngine.shared.uploadHabits()
        } else {
            WidgetSync.shared.refresh()
        }
        return try? JSONEncoder().encode(WidgetSnapshotStore.load())
    }
}

extension WatchBridge: WCSessionDelegate {
    nonisolated func session(_ session: WCSession, activationDidCompleteWith activationState: WCSessionActivationState, error: Error?) {
        guard activationState == .activated else { return }
        Task { @MainActor in WatchBridge.shared.send(WidgetSnapshotStore.load()) }
    }

    nonisolated func sessionDidBecomeInactive(_ session: WCSession) {}

    nonisolated func sessionDidDeactivate(_ session: WCSession) {
        // Switched to another watch: start again with the new one.
        WCSession.default.activate()
    }

    nonisolated func sessionWatchStateDidChange(_ session: WCSession) {
        Task { @MainActor in WatchBridge.shared.send(WidgetSnapshotStore.load()) }
    }

    nonisolated func session(_ session: WCSession, didReceiveMessage message: [String: Any], replyHandler: @escaping ([String: Any]) -> Void) {
        nonisolated(unsafe) let message = message
        nonisolated(unsafe) let reply = replyHandler
        Task { @MainActor in
            let data = await WatchBridge.shared.handle(message)
            reply(data.map { ["snapshot": $0] } ?? [:])
        }
    }

    /// Taps queued while the iPhone wasn't reachable.
    nonisolated func session(_ session: WCSession, didReceiveUserInfo userInfo: [String: Any] = [:]) {
        nonisolated(unsafe) let info = userInfo
        Task { @MainActor in
            _ = await WatchBridge.shared.handle(info)
        }
    }
}
