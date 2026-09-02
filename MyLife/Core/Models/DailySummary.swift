//
//  DailySummary.swift
//  MyLife
//

import Foundation

/// Everything the UI needs to render a single day, bundled together so
/// data sources only have to expose one entry point.
struct DailySummary {
    let date: Date
    let sleepSession: SleepSession?
    let stepCount: Int
    let workouts: [Workout]
    let trips: [Trip]
    let transactions: [Transaction]
    let habits: [Habit]
    let events: [Event]
}
