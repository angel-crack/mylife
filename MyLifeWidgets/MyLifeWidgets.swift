//
//  MyLifeWidgets.swift
//  MyLifeWidgets
//
//  Home and Lock Screen widgets. They read the snapshot the app writes to the
//  App Group (WidgetSnapshot); habit taps run ToggleHabitIntent in the app.
//

import AppIntents
import SwiftUI
import WidgetKit

@main
struct MyLifeWidgetsBundle: WidgetBundle {
    var body: some Widget {
        HabitsWidget()
        TodayWidget()
        LockScreenWidget()
    }
}

// MARK: Habits

struct HabitsWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: WidgetKinds.habits, provider: SnapshotProvider()) { entry in
            HabitsWidgetView(entry: entry)
                .containerBackground(DawnColors.sky(entry.date), for: .widget)
        }
        .configurationDisplayName("Habits")
        .description("Today's habits. Tap one to log it.")
        .supportedFamilies([.systemSmall, .systemMedium, .systemLarge])
    }
}

struct HabitsWidgetView: View {
    @Environment(\.widgetFamily) private var family
    let entry: SnapshotEntry

    var body: some View { HabitsWidgetContent(family: family, date: entry.date, snapshot: entry.snapshot) }
}

// MARK: Today

struct TodayWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: WidgetKinds.today, provider: SnapshotProvider()) { entry in
            TodayWidgetView(entry: entry)
                .containerBackground(DawnColors.sky(entry.date), for: .widget)
        }
        .configurationDisplayName("Today")
        .description("Sleep, activity, spending and habits at a glance.")
        .supportedFamilies([.systemSmall, .systemMedium])
    }
}

struct TodayWidgetView: View {
    @Environment(\.widgetFamily) private var family
    let entry: SnapshotEntry

    var body: some View { TodayWidgetContent(family: family, date: entry.date, snapshot: entry.snapshot) }
}

// MARK: Lock Screen

struct LockScreenWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: WidgetKinds.lockScreen, provider: SnapshotProvider()) { entry in
            LockScreenView(entry: entry)
                .containerBackground(.clear, for: .widget)
        }
        .configurationDisplayName("Dawn")
        .description("Habits done today, sleep and spending.")
        .supportedFamilies([.accessoryCircular, .accessoryRectangular, .accessoryInline])
    }
}

struct LockScreenView: View {
    @Environment(\.widgetFamily) private var family
    let entry: SnapshotEntry

    var body: some View {
        let s = entry.snapshot
        let fresh = Calendar.current.isDate(entry.date, inSameDayAs: s.day)
        let items = fresh ? s.habits : s.todaysHabits
        let done = items.filter(\.isDone).count
        let sleep = s.sleep.map { "\($0.asleepMinutes / 60)h\(String(format: "%02d", $0.asleepMinutes % 60))" }
        switch family {
        case .accessoryCircular:
            Gauge(value: Double(done), in: 0...Double(max(items.count, 1))) {
                Image(systemName: "checkmark")
            } currentValueLabel: {
                Text("\(done)/\(items.count)").monospacedDigit()
            }
            .gaugeStyle(.accessoryCircularCapacity)
        case .accessoryInline:
            Text("✓ \(done)/\(items.count)\(sleep.map { " · \($0)" } ?? "")")
        default:
            VStack(alignment: .leading, spacing: 1) {
                Label("\(done)/\(items.count) habits", systemImage: "checkmark.circle").font(.headline)
                if let sleep { Label("\(sleep) sleep · \(s.sleep?.score ?? 0)", systemImage: "moon.zzz") }
                if let sp = s.spending {
                    Label(tr("\((Double(fresh ? sp.todayMinor : 0) / 100).formatted(.currency(code: sp.currency).precision(.fractionLength(0)))) today"),
                          systemImage: "dollarsign.circle")
                }
            }
            .font(.caption)
            .widgetAccentable()
        }
    }
}
