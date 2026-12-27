//
//  DawnColors.swift
//  MyLife (app and widgets)
//
//  Dawn's own colors. Yellow is only the sun.
//

import SwiftUI

nonisolated enum DawnColors {
    static let sun = Color(red: 1, green: 0.773, blue: 0.192)
    static let daySky = Color(red: 0.788, green: 0.227, blue: 0.169)
    static let nightSky = Color(red: 0.29, green: 0.09, blue: 0.071)

    /// The same sky as Today: dark from 19:00 until 4:00.
    static func sky(_ date: Date, calendar: Calendar = .current) -> Color {
        (4..<19).contains(calendar.component(.hour, from: date)) ? daySky : nightSky
    }
}
