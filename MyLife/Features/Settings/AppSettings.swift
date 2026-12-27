//
//  AppSettings.swift
//  MyLife
//
//  What you choose in Settings, on this iPhone. Money's periods, budgets and
//  fixed expenses are not here: those live on the server.
//

import Foundation

enum AppSettings {
    enum Key {
        static let appearance = "appearanceMode"
        static let opensOn = "opensOn"
        static let todaySentence = "todayShowsSentence"
        static let todayHabits = "todayShowsHabits"
        static let todayDay = "todayShowsYourDay"
        static let todayLatest = "todayShowsLatest"
        static let todaySpending = "todayShowsSpending"
        static let widgetSpending = "widgetsShowSpending"
        static let mutedAlerts = "moneyAlertsMuted"
        static let timelineDays = "timelineDays"
        static let timelineNewestFirst = "timelineNewestFirst"
        static let timelineSample = "timelineShowsSample"
        static let autoPlaces = "placesRegisterThemselves"
        static let minimumStay = "placesMinimumStay"
        static let preciseArrival = "placesPreciseArrival"
        static let locationClearedAt = "locationClearedAt"
        static let sampleRemoved = "sampleDataRemoved"
        static let appLock = "appLockOn"
        static let appLockDelay = "appLockDelay"
    }

    private static var store: UserDefaults { .standard }

    /// On until you turn it off.
    static func isOn(_ key: String) -> Bool { store.object(forKey: key) as? Bool ?? true }

    static var minimumStay: TimeInterval { TimeInterval((store.object(forKey: Key.minimumStay) as? Int ?? 10) * 60) }
    static var mutedAlerts: Set<String> { Set(store.stringArray(forKey: Key.mutedAlerts) ?? []) }
    /// Nothing before this is rebuilt from the motion history.
    static var locationClearedAt: Date? { store.object(forKey: Key.locationClearedAt) as? Date }
    static var opensOn: AppTab { AppTab(rawValue: store.string(forKey: Key.opensOn) ?? "") ?? .today }
}

extension TimelineFilter {
    /// The one you set in Settings.
    static var saved: TimelineFilter {
        let d = UserDefaults.standard
        let period: TimelinePeriod = switch d.object(forKey: AppSettings.Key.timelineDays) as? Int ?? 3 {
        case 1: .today
        case 7: .last7Days
        case 30: .last30Days
        case 0: .all
        default: .last3Days
        }
        return TimelineFilter(period: period, showSampleData: d.bool(forKey: AppSettings.Key.timelineSample),
                              newestDayFirst: AppSettings.isOn(AppSettings.Key.timelineNewestFirst))
    }
}
