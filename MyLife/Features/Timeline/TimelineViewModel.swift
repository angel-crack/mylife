//
//  TimelineViewModel.swift
//  MyLife
//

import Foundation

@Observable
final class TimelineViewModel {
    private let dataProvider: DataProviding

    private(set) var events: [Event]

    init(dataProvider: DataProviding = MockDataService()) {
        self.dataProvider = dataProvider
        self.events = Self.sorted(dataProvider.dailySummary(for: Date()).events)
    }

    func refresh() {
        events = Self.sorted(dataProvider.dailySummary(for: Date()).events)
    }

    private static func sorted(_ events: [Event]) -> [Event] {
        events.sorted { $0.timestamp < $1.timestamp }
    }
}
