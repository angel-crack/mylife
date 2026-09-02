//
//  DashboardViewModel.swift
//  MyLife
//

import Foundation

@Observable
final class DashboardViewModel {
    private let dataProvider: DataProviding

    private(set) var summary: DailySummary

    init(dataProvider: DataProviding = MockDataService()) {
        self.dataProvider = dataProvider
        self.summary = dataProvider.dailySummary(for: Date())
    }

    func refresh() {
        summary = dataProvider.dailySummary(for: Date())
    }

    var greeting: String {
        let hour = Calendar.current.component(.hour, from: Date())
        switch hour {
        case 5..<12: return "Good morning"
        case 12..<17: return "Good afternoon"
        default: return "Good evening"
        }
    }

    var sleepDurationText: String {
        summary.sleepSession?.duration.hoursAndMinutesString ?? "--"
    }

    var stepsText: String {
        summary.stepCount.formatted()
    }

    var totalSpendingText: String {
        let total = summary.transactions.reduce(Decimal(0)) { $0 + $1.amount }
        return total.formatted(.currency(code: "USD"))
    }

    var todaysEvents: [Event] {
        summary.events
    }

    var habits: [Habit] {
        summary.habits
    }

    var completedHabitsText: String {
        "\(habits.filter(\.isCompletedToday).count) / \(habits.count)"
    }
}
