//
//  AppColors.swift
//  MyLife
//
//  Semantic colors mapped to native system colors so Light/Dark Mode and
//  increased-contrast accessibility settings are handled automatically.
//

import SwiftUI

enum AppColors {
    static let primaryText = Color.primary
    static let secondaryText = Color.secondary

    static let background = Color(.systemBackground)
    static let groupedBackground = Color(.systemGroupedBackground)
    static let surface = Color(.secondarySystemBackground)
    static let surfaceGrouped = Color(.secondarySystemGroupedBackground)

    static let accent = Color.accentColor
    static let positive = Color.green
    static let negative = Color.red
    static let warning = Color.orange

    // Dawn's own colors. Yellow is only the sun.
    static let sun = Color(red: 1, green: 0.773, blue: 0.192)
    static let daySky = Color(red: 0.788, green: 0.227, blue: 0.169)
    static let nightSky = Color(red: 0.29, green: 0.09, blue: 0.071)
}
