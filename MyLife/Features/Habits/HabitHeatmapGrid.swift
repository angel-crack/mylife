//
//  HabitHeatmapGrid.swift
//  MyLife
//
//  Calendar-aligned mini heatmap: 7 rows (days of week) x a fixed number of
//  columns. Only the trailing columns hold real data for the last 30 days
//  (current month + tail of the previous month); the leading columns are
//  faint placeholders so the grid keeps a consistent width across cards.
//

import SwiftUI

struct HabitHeatmapGrid: View {
    let habit: Habit

    private let totalColumns = 40
    private let rowsPerColumn = 7
    private let cellSize: CGFloat = 6
    private let cellSpacing: CGFloat = 3

    var body: some View {
        HStack(spacing: cellSpacing) {
            ForEach(gridColumns.indices, id: \.self) { column in
                VStack(spacing: cellSpacing) {
                    ForEach(gridColumns[column].indices, id: \.self) { row in
                        cell(for: gridColumns[column][row])
                    }
                }
            }
        }
    }

    private func cell(for record: HabitDayRecord?) -> some View {
        RoundedRectangle(cornerRadius: 2, style: .continuous)
            .fill(color(for: record))
            .frame(width: cellSize, height: cellSize)
    }

    private func color(for record: HabitDayRecord?) -> Color {
        guard let record else { return habit.colorToken.color.opacity(0.06) }
        let ratio = habit.completionRatio(for: record)
        return ratio <= 0 ? habit.colorToken.color.opacity(0.12) : habit.colorToken.color.opacity(0.25 + ratio * 0.75)
    }

    /// Real history right-aligned, calendar-padded to full weeks, with faint
    /// placeholder columns prepended to reach `totalColumns`.
    private var gridColumns: [[HabitDayRecord?]] {
        let calendar = Calendar.current
        // The grid shows the last 30 days (the history keeps growing day by day).
        let recent = Array(habit.history.suffix(30))
        var padded: [HabitDayRecord?] = recent
        if let firstDate = recent.first?.date {
            let weekday = calendar.component(.weekday, from: firstDate)
            let leadingPadding = (weekday - calendar.firstWeekday + 7) % 7
            padded = Array(repeating: nil, count: leadingPadding) + padded
        }

        var realColumns: [[HabitDayRecord?]] = []
        var index = 0
        while index < padded.count {
            let end = min(index + rowsPerColumn, padded.count)
            var column = Array(padded[index..<end])
            while column.count < rowsPerColumn { column.append(nil) }
            realColumns.append(column)
            index += rowsPerColumn
        }

        let placeholderColumns = max(0, totalColumns - realColumns.count)
        let filler = Array(repeating: Array<HabitDayRecord?>(repeating: nil, count: rowsPerColumn), count: placeholderColumns)
        return filler + realColumns
    }
}

#Preview {
    HabitHeatmapGrid(
        habit: Habit(
            name: "Drink water",
            icon: .symbol("drop.fill"),
            colorToken: .blue,
            kind: .metric(target: 8, unit: "glasses"),
            history: (0..<30).map { _ in HabitDayRecord(date: Date(), value: Double.random(in: 0...9)) }
        )
    )
    .padding()
}
