//
//  Localized.swift
//  MyLife (app, widgets and watch)
//
//  English and Spanish. The texts are in Localizable.xcstrings, keyed by the
//  English. SwiftUI translates literals by itself; anything that is a String
//  (built, returned or stored) goes through `tr`.
//

import Foundation

nonisolated func tr(_ text: String.LocalizationValue) -> String { String(localized: text) }

/// For words that arrive as data (a unit, a saved name): translated if known, the same if not.
nonisolated func trKnown(_ word: String) -> String { Bundle.main.localizedString(forKey: word, value: word, table: nil) }

nonisolated enum AppLanguage {
    /// The language on screen: "en" or "es".
    static var current: String { Bundle.main.preferredLocalizations.first ?? "en" }

    /// The iPhone lets you choose a language for Dawn; the watch doesn't have that
    /// setting, so it follows the iPhone's. It takes effect the next time it starts.
    static func follow(_ language: String?) {
        guard let language, Bundle.main.localizations.contains(language), language != current else { return }
        let region = Locale.current.region?.identifier
        UserDefaults.standard.set([region.map { "\(language)-\($0)" } ?? language], forKey: "AppleLanguages")
    }
}
