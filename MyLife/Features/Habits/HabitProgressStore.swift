//
//  HabitProgressStore.swift
//  MyLife
//
//  Common interface for anything that can read/mutate habit progress, so
//  shared editors (like the week editor) aren't tied to one specific
//  screen's ViewModel.
//

import Foundation

protocol HabitProgressStore: AnyObject {
    var habits: [Habit] { get }
    func setValue(for habit: Habit, date: Date, value: Double)
}
