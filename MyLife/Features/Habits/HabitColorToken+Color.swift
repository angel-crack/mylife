//
//  HabitColorToken+Color.swift
//  MyLife
//
//  Maps the model's semantic color token to an actual SwiftUI Color.
//  Kept in Features so Core/Models stays free of UI framework imports.
//

import SwiftUI

extension HabitColorToken {
    var color: Color {
        switch self {
        case .purple: return .purple
        case .amber: return .orange
        case .blue: return .blue
        case .red: return .red
        case .green: return .green
        case .teal: return .teal
        }
    }
}
