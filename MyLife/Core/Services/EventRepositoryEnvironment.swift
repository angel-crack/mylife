//
//  EventRepositoryEnvironment.swift
//  MyLife
//

import SwiftUI

private struct EventRepositoryKey: EnvironmentKey {
    static let defaultValue: EventRepository? = nil
}

extension EnvironmentValues {
    var eventRepository: EventRepository? {
        get { self[EventRepositoryKey.self] }
        set { self[EventRepositoryKey.self] = newValue }
    }
}
