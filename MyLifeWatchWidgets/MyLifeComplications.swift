//
//  MyLifeComplications.swift
//  MyLifeWatchWidgets
//
//  Complications for building a MyLife watch face: Habits, Sleep, Spending and
//  a large "Today" summary. They read the snapshot the watch app keeps (sent
//  by the iPhone) and open the matching page of the watch app.
//

import SwiftUI
import WidgetKit

@main
struct MyLifeComplications: WidgetBundle {
    var body: some Widget {
        HabitsComplication()
        SleepComplication()
        SpendingComplication()
        TodayComplication()
    }
}

private extension SnapshotEntry {
    var fresh: Bool { Calendar.current.isDate(date, inSameDayAs: snapshot.day) }
    var habits: [WidgetSnapshot.HabitItem] { fresh ? snapshot.habits : snapshot.todaysHabits }
    var done: Int { habits.filter(\.isDone).count }
    var sleepText: String? { snapshot.sleep.map { "\($0.asleepMinutes / 60)h\(String(format: "%02d", $0.asleepMinutes % 60))" } }
    var spentToday: Int? { snapshot.spending.map { fresh ? $0.todayMinor : 0 } }
}

/// "$45k", "$1,2M": short enough for a circle.
private func shortMoney(_ minor: Int) -> String {
    let amount = Double(minor) / 100
    if amount >= 1_000_000 { return "$\((amount / 1_000_000).formatted(.number.precision(.fractionLength(0...1))))M" }
    if amount >= 1_000 { return tr("$\(Int((amount / 1_000).rounded()))k") }
    return "$\(Int(amount))"
}

private func fullMoney(_ minor: Int, _ currency: String) -> String {
    (Double(minor) / 100).formatted(.currency(code: currency).precision(.fractionLength(0)))
}

// MARK: Habits

struct HabitsComplication: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "MyLifeWatchHabits", provider: SnapshotProvider()) { entry in
            HabitsComplicationView(entry: entry)
                .containerBackground(.clear, for: .widget)
                .widgetURL(URL(string: "mylife://habits"))
        }
        .configurationDisplayName("Habits")
        .description("How many of today's habits are done.")
        .supportedFamilies([.accessoryCircular, .accessoryCorner, .accessoryRectangular, .accessoryInline])
    }
}

struct HabitsComplicationView: View {
    @Environment(\.widgetFamily) private var family
    let entry: SnapshotEntry

    var body: some View {
        let total = max(entry.habits.count, 1)
        switch family {
        case .accessoryCircular:
            Gauge(value: Double(entry.done), in: 0...Double(total)) {
                Image(systemName: "checkmark")
            } currentValueLabel: {
                Text("\(entry.done)/\(entry.habits.count)").monospacedDigit()
            }
            .gaugeStyle(.accessoryCircularCapacity)
            .tint(.teal)
        case .accessoryCorner:
            Image(systemName: "checkmark.circle.fill")
                .font(.title2)
                .widgetLabel {
                    Gauge(value: Double(entry.done), in: 0...Double(total)) {
                        Text("Habits")
                    } currentValueLabel: {
                        Text("\(entry.done)")
                    } minimumValueLabel: {
                        Text("0")
                    } maximumValueLabel: {
                        Text("\(entry.habits.count)")
                    }
                    .tint(.teal)
                }
        case .accessoryInline:
            Label("\(entry.done)/\(entry.habits.count) habits", systemImage: "checkmark.circle")
        default:
            let next = entry.habits.filter { !$0.isDone }.prefix(2)
            VStack(alignment: .leading, spacing: 2) {
                HStack {
                    Text("Habits").font(.headline).widgetAccentable()
                    Spacer()
                    Text("\(entry.done)/\(entry.habits.count)").font(.headline.monospacedDigit())
                }
                if next.isEmpty {
                    Label(entry.habits.isEmpty ? "Open Dawn" : "All done", systemImage: "checkmark.seal.fill")
                        .font(.caption)
                } else {
                    ForEach(Array(next)) { h in
                        HStack(spacing: 4) {
                            Group {
                                if h.iconKind == "emoji" { Text(h.iconValue) } else { Image(systemName: h.iconValue) }
                            }
                            .frame(width: 14)
                            Text(h.name).lineLimit(1)
                            Spacer(minLength: 2)
                            Text(h.caption).monospacedDigit().foregroundStyle(.secondary)
                        }
                        .font(.caption)
                    }
                }
            }
        }
    }
}

// MARK: Sleep

struct SleepComplication: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "MyLifeWatchSleep", provider: SnapshotProvider()) { entry in
            SleepComplicationView(entry: entry)
                .containerBackground(.clear, for: .widget)
                .widgetURL(URL(string: "mylife://today"))
        }
        .configurationDisplayName("Sleep")
        .description("Last night's sleep and score.")
        .supportedFamilies([.accessoryCircular, .accessoryCorner, .accessoryRectangular, .accessoryInline])
    }
}

struct SleepComplicationView: View {
    @Environment(\.widgetFamily) private var family
    let entry: SnapshotEntry

    var body: some View {
        let score = Double(entry.snapshot.sleep?.score ?? 0)
        switch family {
        case .accessoryCircular:
            Gauge(value: score, in: 0...100) {
                Image(systemName: "moon.zzz.fill")
            } currentValueLabel: {
                Text(entry.sleepText ?? "—").monospacedDigit()
            }
            .gaugeStyle(.accessoryCircular)
            .tint(Gradient(colors: [.red, .orange, .indigo]))
        case .accessoryCorner:
            Image(systemName: "moon.zzz.fill")
                .font(.title2)
                .widgetLabel(entry.sleepText.map { "\($0) · \(Int(score))" } ?? "Sleep")
        case .accessoryInline:
            Label(entry.sleepText.map { "\($0) sleep · \(Int(score))" } ?? "No sleep data", systemImage: "moon.zzz")
        default:
            VStack(alignment: .leading, spacing: 2) {
                Label("Sleep", systemImage: "moon.zzz.fill").font(.headline).widgetAccentable()
                Text(entry.sleepText ?? "—").font(.title3.monospacedDigit())
                if let s = entry.snapshot.sleep {
                    Gauge(value: Double(s.score), in: 0...100) { Text("Score \(s.score) · \(s.label)") }
                        .gaugeStyle(.accessoryLinear)
                        .tint(.indigo)
                        .font(.caption)
                }
            }
        }
    }
}

// MARK: Spending

struct SpendingComplication: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "MyLifeWatchSpending", provider: SnapshotProvider()) { entry in
            SpendingComplicationView(entry: entry)
                .containerBackground(.clear, for: .widget)
                .widgetURL(URL(string: "mylife://today"))
        }
        .configurationDisplayName("Spent Today")
        .description("What you've spent today and this month.")
        .supportedFamilies([.accessoryCircular, .accessoryCorner, .accessoryRectangular, .accessoryInline])
    }
}

struct SpendingComplicationView: View {
    @Environment(\.widgetFamily) private var family
    let entry: SnapshotEntry

    var body: some View {
        let today = entry.spentToday
        switch family {
        case .accessoryCircular:
            ZStack {
                AccessoryWidgetBackground()
                VStack(spacing: 0) {
                    Image(systemName: "dollarsign").font(.caption.weight(.bold)).widgetAccentable()
                    Text(today.map(shortMoney) ?? "—").font(.system(size: 13, weight: .semibold).monospacedDigit())
                        .minimumScaleFactor(0.6)
                }
            }
        case .accessoryCorner:
            Image(systemName: "dollarsign.circle.fill")
                .font(.title2)
                .widgetLabel(today.map { "\(shortMoney($0)) today" } ?? "Spent")
        case .accessoryInline:
            Label(today.map { "\(shortMoney($0)) today" } ?? "Spending", systemImage: "dollarsign.circle")
        default:
            VStack(alignment: .leading, spacing: 2) {
                Label("Spent today", systemImage: "dollarsign.circle.fill").font(.headline).widgetAccentable()
                if let sp = entry.snapshot.spending {
                    Text(fullMoney(today ?? 0, sp.currency)).font(.title3.monospacedDigit()).minimumScaleFactor(0.7)
                    Text("Month \(fullMoney(sp.monthMinor, sp.currency))").font(.caption).foregroundStyle(.secondary)
                } else {
                    Text("Sign in under Money").font(.caption)
                }
            }
        }
    }
}

// MARK: Today (large)

struct TodayComplication: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "MyLifeWatchToday", provider: SnapshotProvider()) { entry in
            TodayComplicationView(entry: entry)
                .containerBackground(.clear, for: .widget)
                .widgetURL(URL(string: "mylife://habits"))
        }
        .configurationDisplayName("Dawn Today")
        .description("Habits, sleep, steps and spending in one place.")
        .supportedFamilies([.accessoryRectangular])
    }
}

struct TodayComplicationView: View {
    let entry: SnapshotEntry

    var body: some View {
        let s = entry.snapshot
        VStack(alignment: .leading, spacing: 1) {
            HStack(spacing: 4) {
                Image(systemName: "checkmark.circle.fill")
                Text("\(entry.done)/\(entry.habits.count) habits")
                Spacer(minLength: 0)
            }
            .font(.headline)
            .widgetAccentable()
            HStack(spacing: 8) {
                Label(entry.sleepText ?? "—", systemImage: "moon.zzz.fill")
                Label((entry.fresh ? s.activity : nil).map { compactSteps($0.steps) } ?? "—", systemImage: "figure.walk")
            }
            .font(.caption.monospacedDigit())
            Label(entry.spentToday.map { "\(shortMoney($0)) today" } ?? "—", systemImage: "dollarsign.circle.fill")
                .font(.caption.monospacedDigit())
        }
        .lineLimit(1)
        .minimumScaleFactor(0.7)
    }

    private func compactSteps(_ steps: Int) -> String {
        steps >= 10_000 ? tr("\((Double(steps) / 1000).formatted(.number.precision(.fractionLength(1))))k") : steps.formatted()
    }
}
