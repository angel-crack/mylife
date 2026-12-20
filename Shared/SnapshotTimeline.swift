//
//  SnapshotTimeline.swift
//  MyLife (iPhone widgets, Apple Watch complications)
//
//  One timeline for every widget and complication: the stored snapshot now,
//  and again at midnight so the new day's habits show as not done yet.
//

import WidgetKit

nonisolated struct SnapshotEntry: TimelineEntry {
    let date: Date
    let snapshot: WidgetSnapshot
}

nonisolated struct SnapshotProvider: TimelineProvider {
    func placeholder(in context: Context) -> SnapshotEntry { SnapshotEntry(date: Date(), snapshot: .preview) }

    func getSnapshot(in context: Context, completion: @escaping (SnapshotEntry) -> Void) {
        let stored = WidgetSnapshotStore.load()
        completion(SnapshotEntry(date: Date(), snapshot: context.isPreview && stored.habits.isEmpty ? .preview : stored))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<SnapshotEntry>) -> Void) {
        let now = Date()
        let snapshot = WidgetSnapshotStore.load()
        // A second entry at midnight shows the new day's habits as not done yet.
        let midnight = Calendar.current.startOfDay(for: now.addingTimeInterval(86_400))
        let entries = [SnapshotEntry(date: now, snapshot: snapshot), SnapshotEntry(date: midnight, snapshot: snapshot)]
        // The app reloads the widgets when something changes; this is only a fallback.
        completion(Timeline(entries: entries, policy: .after(now.addingTimeInterval(30 * 60))))
    }
}
