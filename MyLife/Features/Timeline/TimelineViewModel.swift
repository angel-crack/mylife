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
        self.events = dataProvider.dailySummary(for: Date()).events
    }

    func refresh() {
        events = dataProvider.dailySummary(for: Date()).events
    }
}
