//
//  TabSelection.swift
//  MyLife
//
//  Shared tab selection so other screens (e.g. Dashboard widgets) can
//  programmatically switch the active tab.
//

import Foundation

enum AppTab: Hashable {
    case dashboard
    case timeline
    case money
    case health
    case habits
}

@Observable
final class TabSelectionStore {
    var selection: AppTab = .dashboard
}
