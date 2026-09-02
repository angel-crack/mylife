//
//  Date+Formatting.swift
//  MyLife
//

import Foundation

extension Date {
    /// e.g. "06:58"
    var shortTimeString: String {
        Self.timeFormatter.string(from: self)
    }

    /// e.g. "M"
    var weekdayLetter: String {
        Self.weekdayFormatter.string(from: self)
    }

    /// e.g. "2"
    var dayNumberText: String {
        Self.dayFormatter.string(from: self)
    }

    private static let timeFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateFormat = "HH:mm"
        return formatter
    }()

    private static let weekdayFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateFormat = "EEEEE"
        return formatter
    }()

    private static let dayFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateFormat = "d"
        return formatter
    }()
}

extension TimeInterval {
    /// e.g. "7h 14m"
    var hoursAndMinutesString: String {
        let totalMinutes = Int(self / 60)
        let hours = totalMinutes / 60
        let minutes = totalMinutes % 60
        return "\(hours)h \(minutes)m"
    }
}
