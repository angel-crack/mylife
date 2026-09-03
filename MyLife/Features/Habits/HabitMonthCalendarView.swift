//
//  HabitMonthCalendarView.swift
//  MyLife
//
//  A calendar grid for the current month with a dot marking days the habit
//  was achieved, using the same data as the card's mini heatmap.
//

import SwiftUI

struct HabitMonthCalendarView: View {
    let habit: Habit

    private static let weekdaySymbols = ["S", "M", "T", "W", "T", "F", "S"]
    private static let columns = Array(repeating: GridItem(.flexible()), count: 7)

    private var monthTitle: String {
        let formatter = DateFormatter()
        formatter.dateFormat = "MMMM yyyy"
        return formatter.string(from: Date())
    }

    private var daysGrid: [Date?] {
        let calendar = Calendar.current
        let today = Date()
        guard let monthInterval = calendar.dateInterval(of: .month, for: today) else { return [] }
        let firstOfMonth = monthInterval.start
        let weekday = calendar.component(.weekday, from: firstOfMonth)
        let leadingPadding = (weekday - calendar.firstWeekday + 7) % 7
        let dayCount = calendar.range(of: .day, in: .month, for: today)?.count ?? 30

        var days: [Date?] = Array(repeating: nil, count: leadingPadding)
        days.append(contentsOf: (0..<dayCount).map { calendar.date(byAdding: .day, value: $0, to: firstOfMonth) })
        return days
    }

    var body: some View {
        VStack(alignment: .leading, spacing: AppSpacing.sm) {
            Text(monthTitle)
                .font(AppTypography.headline)
                .foregroundStyle(AppColors.primaryText)

            LazyVGrid(columns: Self.columns, spacing: AppSpacing.xs) {
                ForEach(Self.weekdaySymbols.indices, id: \.self) { index in
                    Text(Self.weekdaySymbols[index])
                        .font(.caption2)
                        .foregroundStyle(AppColors.secondaryText)
                        .frame(maxWidth: .infinity)
                }
            }

            LazyVGrid(columns: Self.columns, spacing: AppSpacing.sm) {
                ForEach(daysGrid.indices, id: \.self) { index in
                    dayCell(for: daysGrid[index])
                }
            }
        }
    }

    @ViewBuilder
    private func dayCell(for date: Date?) -> some View {
        if let date {
            VStack(spacing: 4) {
                Text(date.dayNumberText)
                    .font(.caption)
                    .foregroundStyle(Calendar.current.isDateInToday(date) ? AppColors.primaryText : AppColors.secondaryText)
                Circle()
                    .fill(dotColor(for: date))
                    .frame(width: 6, height: 6)
            }
            .frame(maxWidth: .infinity)
        } else {
            Color.clear.frame(height: 28)
        }
    }

    private func dotColor(for date: Date) -> Color {
        guard let record = habit.history.first(where: { Calendar.current.isDate($0.date, inSameDayAs: date) }) else {
            return .clear
        }
        return habit.completionRatio(for: record) > 0 ? habit.colorToken.color : habit.colorToken.color.opacity(0.15)
    }
}

#Preview {
    HabitMonthCalendarView(
        habit: Habit(name: "Read", icon: .symbol("book.fill"), colorToken: .purple, kind: .boolean, history: (0..<30).map { _ in HabitDayRecord(date: Date(), value: Bool.random() ? 1 : 0) })
    )
    .padding()
}
