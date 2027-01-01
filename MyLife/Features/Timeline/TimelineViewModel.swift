//
//  TimelineViewModel.swift
//  MyLife
//

import Foundation

@Observable
final class TimelineViewModel {
    private let dataProvider: DataProviding
    private let eventRepository: EventRepository

    private(set) var events: [Event]
    private(set) var errorMessage: String?

    init(repository: EventRepository, dataProvider: DataProviding = MockDataService()) {
        self.dataProvider = dataProvider
        self.eventRepository = repository
        self.events = []
        self.errorMessage = nil
        load()
    }

    func refresh() {
        load()
    }

    private func load() {
        do {
            events = try eventRepository.fetchEvents()
            errorMessage = nil
        } catch {
            events = []
            errorMessage = tr("Unable to load activity: \(error.localizedDescription)")
        }
    }
}
