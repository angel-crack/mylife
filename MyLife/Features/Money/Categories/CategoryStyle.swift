//
//  CategoryStyle.swift
//  MyLife
//
//  Colors and icons a category can use. The API stores the color as a token
//  (e.g. "orange") so the app decides the exact shade in light and dark mode.
//

import SwiftUI

enum CategoryColor: String, CaseIterable, Identifiable {
    case blue, green, orange, red, purple, pink, teal, indigo, yellow, mint, brown, gray

    var id: String { rawValue }

    var color: Color {
        switch self {
        case .blue: .blue
        case .green: .green
        case .orange: .orange
        case .red: .red
        case .purple: .purple
        case .pink: .pink
        case .teal: .teal
        case .indigo: .indigo
        case .yellow: .yellow
        case .mint: .mint
        case .brown: .brown
        case .gray: .gray
        }
    }
}

enum CategoryIcons {
    static let all: [String] = [
        "fork.knife", "cup.and.saucer.fill", "cart.fill", "bag.fill", "basket.fill", "car.fill",
        "fuelpump.fill", "bus.fill", "airplane", "house.fill", "bolt.fill", "drop.fill",
        "wifi", "phone.fill", "doc.text.fill", "creditcard.fill", "cross.case.fill", "pills.fill",
        "figure.run", "dumbbell.fill", "tv.fill", "gamecontroller.fill", "music.note", "book.fill",
        "graduationcap.fill", "gift.fill", "pawprint.fill", "tshirt.fill", "scissors", "wrench.and.screwdriver.fill",
        "repeat", "arrow.left.arrow.right", "banknote.fill", "briefcase.fill", "chart.line.uptrend.xyaxis", "building.columns.fill",
        "heart.fill", "person.2.fill", "plus.circle.fill", "tag.fill",
    ]
}

extension RemoteCategory {
    var tint: Color { (CategoryColor(rawValue: color) ?? .gray).color }
    var isIncome: Bool { kind == "income" }
}

/// The colored circle with a category's icon, used in lists and pickers.
struct CategoryBadge: View {
    let icon: String
    let tint: Color
    var size: CGFloat = 30

    var body: some View {
        Image(systemName: icon)
            .font(.system(size: size * 0.45, weight: .semibold))
            .foregroundStyle(.white)
            .frame(width: size, height: size)
            .background(tint.gradient, in: Circle())
    }
}

extension CategoryBadge {
    init(_ category: RemoteCategory, size: CGFloat = 30) {
        self.init(icon: category.icon, tint: category.tint, size: size)
    }
}
