//
//  HabitRepositoryEnvironment.swift
//  MyLife
//

import SwiftUI

private struct HabitRepositoryKey: EnvironmentKey {
    static let defaultValue: HabitRepository? = nil
}

extension EnvironmentValues {
    var habitRepository: HabitRepository? {
        get { self[HabitRepositoryKey.self] }
        set { self[HabitRepositoryKey.self] = newValue }
    }
}
