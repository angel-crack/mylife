//
//  MoneyAlerts.swift
//  MyLife
//
//  Notifications about the plan, sent from this iPhone the moment a bank
//  message is recorded. Nothing is scheduled: no movement, no alert.
//

import Foundation
import UIKit
import UserNotifications

@Observable
final class MoneyAlerts: NSObject {
    static let shared = MoneyAlerts()

    private(set) var isOn = UserDefaults.standard.bool(forKey: onKey)
    /// Asked once; the offer on the plan isn't shown again.
    private(set) var wasOffered = UserDefaults.standard.bool(forKey: offeredKey)
    /// Turned off for Dawn in the iPhone's Settings.
    private(set) var isBlocked = false
    /// A tapped alert: open Money.
    var opensMoney = false

    @ObservationIgnored private var seen: Set<String> {
        get { Set(UserDefaults.standard.stringArray(forKey: Self.seenKey) ?? []) }
        set { UserDefaults.standard.set(newValue.sorted(), forKey: Self.seenKey) }
    }

    private static let onKey = "moneyAlertsOn", offeredKey = "moneyAlertsOffered", seenKey = "moneyAlertsSeen"

    /// At launch, so a tap that opened the app is not lost.
    func start() { UNUserNotificationCenter.current().delegate = self }

    func refreshPermission() async {
        isBlocked = await UNUserNotificationCenter.current().notificationSettings().authorizationStatus == .denied
    }

    func turnOn() async {
        dismissOffer()
        let allowed = (try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound])) ?? false
        isBlocked = !allowed
        set(allowed)
    }

    func turnOff() { set(false) }

    func dismissOffer() {
        wasOffered = true
        UserDefaults.standard.set(true, forKey: Self.offeredKey)
    }

    private func set(_ on: Bool) {
        isOn = on
        UserDefaults.standard.set(on, forKey: Self.onKey)
    }

    // MARK: Checking

    /// After a bank message was recorded in the background.
    func check(after transaction: RemoteTransaction) async {
        guard isOn, transaction.isOutgoing, transaction.counts else { return }
        let store = MoneyStore(eventRepository: nil)
        guard await store.loadForPlan(), let check = store.alertCheck(), store.budgetCalendar.period(containing: transaction.date).key == store.currentPeriod.key else { return }
        let purchase = transaction.amountMinor.map { PlanAlertCheck.Purchase(minor: $0, place: transaction.title, categoryId: transaction.categoryId) }
        let result = check.next(after: purchase, seen: seen)
        if let alert = result.alert {
            let content = UNMutableNotificationContent()
            content.title = alert.title
            content.body = alert.body
            content.sound = .default
            content.threadIdentifier = "money"
            // If it can't be shown, it isn't counted as given.
            do { try await UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: alert.key, content: content, trigger: nil)) } catch { return }
        }
        seen = result.seen
    }

    /// With Money on screen the plan already says it: don't repeat it later.
    func markSeen(_ store: MoneyStore) {
        guard isOn, UIApplication.shared.applicationState == .active, let check = store.alertCheck() else { return }
        seen = check.current(seen: seen)
    }
}

// Completion-handler forms on purpose: the async ones finish off the main thread and UIKit aborts.
extension MoneyAlerts: UNUserNotificationCenterDelegate {
    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification,
                                            withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void) {
        completionHandler([.banner, .list, .sound])
    }

    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse,
                                            withCompletionHandler completionHandler: @escaping () -> Void) {
        DispatchQueue.main.async {
            MainActor.assumeIsolated { MoneyAlerts.shared.opensMoney = true }
            completionHandler()
        }
    }
}
