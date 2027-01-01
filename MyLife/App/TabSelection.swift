//
//  TabSelection.swift
//  MyLife
//
//  Shared tab selection so other screens (e.g. Today) can
//  programmatically switch the active tab.
//

import Foundation

enum AppTab: String, Hashable, CaseIterable {
    case today
    case timeline
    case money
    case health
    case habits

    var label: String { trKnown(rawValue.capitalized) }
}

@Observable
final class TabSelectionStore {
    var selection: AppTab = AppSettings.opensOn

    #if DEBUG
    /// To open a screen directly when checking it on a device: `-tab money`.
    init() {
        switch UserDefaults.standard.string(forKey: "tab") {
        case "timeline": selection = .timeline
        case "money": selection = .money
        case "health": selection = .health
        case "habits": selection = .habits
        default: break
        }
    }
    #endif
}
