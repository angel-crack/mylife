//
//  DataProviding.swift
//  MyLife
//

import Foundation

/// Abstraction the UI layer depends on. Today only `MockDataService`
/// implements this; HealthKit/CoreLocation/AWS-backed services will later
/// conform to the same protocol without any changes to the ViewModels.
protocol DataProviding {
    func dailySummary(for date: Date) -> DailySummary
}
