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
        AppLanguage.follow(snapshot.language)
        // A second entry at midnight shows the new day's habits as not done yet.
        let midnight = Calendar.current.startOfDay(for: now.addingTimeInterval(86_400))
        var dates = [now]
        #if os(iOS)
        // The sun moves along the arc, and the sky darkens at 19:00.
        let half = 1800.0
        var next = Date(timeIntervalSinceReferenceDate: (now.timeIntervalSinceReferenceDate / half).rounded(.down) * half + half)
        while next < midnight { dates.append(next); next = next.addingTimeInterval(half) }
        #endif
        let entries = (dates + [midnight]).map { SnapshotEntry(date: $0, snapshot: snapshot) }
        // The app reloads the widgets when something changes; this is only a fallback.
        completion(Timeline(entries: entries, policy: .after(now.addingTimeInterval(30 * 60))))
    }
}
