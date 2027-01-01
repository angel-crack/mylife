//
//  SnapshotStyle.swift
//  MyLife (iPhone widgets, Apple Watch app and complications)
//
//  Drawing pieces for snapshot habits, shared by every place that shows them
//  outside the main app.
//

import SwiftUI

extension WidgetSnapshot.HabitItem {
    var tint: Color {
        switch color {
        case "purple": .purple
        case "amber": .orange
        case "blue": .blue
        case "red": .red
        case "green": .green
        default: .teal
        }
    }
}

/// The icon drawn faint, with a solid copy revealed from the bottom up to the progress.
struct FillIcon: View {
    let habit: WidgetSnapshot.HabitItem

    var body: some View {
        ZStack {
            icon.foregroundStyle(habit.tint.opacity(0.3)).opacity(habit.iconKind == "emoji" ? 0.4 : 1)
            icon.foregroundStyle(habit.tint)
                .mask {
                    GeometryReader { geo in
                        Rectangle()
                            .frame(height: geo.size.height * habit.progress)
                            .frame(maxHeight: .infinity, alignment: .bottom)
                    }
                }
        }
    }

    @ViewBuilder private var icon: some View {
        if habit.iconKind == "emoji" { Text(habit.iconValue) } else { Image(systemName: habit.iconValue) }
    }
}

struct Ring: View {
    let progress: Double
    let tint: Color
    var lineWidth: CGFloat = 4

    var body: some View {
        ZStack {
            Circle().stroke(tint.opacity(0.25), lineWidth: lineWidth)
            Circle().trim(from: 0, to: progress).stroke(tint, style: StrokeStyle(lineWidth: lineWidth, lineCap: .round)).rotationEffect(.degrees(-90))
        }
    }
}

// MARK: Preview data

extension WidgetSnapshot {
    nonisolated static let preview = WidgetSnapshot(
        updatedAt: Date(), day: Calendar.current.startOfDay(for: Date()),
        habits: [
            .init(id: UUID(), name: tr("Water"), iconKind: "symbol", iconValue: "drop.fill", color: "blue", value: 5, target: 8, unit: "glasses", tap: "increment", isAutomatic: false),
            .init(id: UUID(), name: tr("Read"), iconKind: "symbol", iconValue: "book.fill", color: "amber", value: 30, target: 30, unit: "min", tap: "complete", isAutomatic: true),
            .init(id: UUID(), name: tr("Meditate"), iconKind: "emoji", iconValue: "🧘", color: "purple", value: 0, target: 1, unit: nil, tap: "toggle", isAutomatic: false),
            .init(id: UUID(), name: tr("Sleep 8h"), iconKind: "symbol", iconValue: "bed.double.fill", color: "teal", value: 1, target: 1, unit: nil, tap: "toggle", isAutomatic: true),
        ],
        sleep: .init(asleepMinutes: 452, score: 84, label: tr("Good")),
        activity: .init(steps: 6_420, activeKcal: 380),
        spending: .init(todayMinor: 4_590_000, todayCount: 3, monthMinor: 128_000_000, currency: "COP")
    )
}
