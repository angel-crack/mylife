//
//  AppearanceMode.swift
//  MyLife
//

import SwiftUI

enum AppearanceMode: String, CaseIterable, Identifiable {
    case system
    case light
    case dark

    var id: String { rawValue }

    var label: String {
        switch self {
        case .system: return tr("System")
        case .light: return String(localized: "appearance.light", defaultValue: "Light", comment: "Light mode")
        case .dark: return String(localized: "appearance.dark", defaultValue: "Dark", comment: "Dark mode")
        }
    }

    var colorScheme: ColorScheme? {
        switch self {
        case .system: return nil
        case .light: return .light
        case .dark: return .dark
        }
    }
}
