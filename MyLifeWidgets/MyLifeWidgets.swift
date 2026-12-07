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

// MARK: Timeline

struct SnapshotEntry: TimelineEntry {
    let date: Date
    let snapshot: WidgetSnapshot
}

struct SnapshotProvider: TimelineProvider {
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

// MARK: Habits

struct HabitsWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: WidgetKinds.habits, provider: SnapshotProvider()) { entry in
            HabitsWidgetView(entry: entry)
                .containerBackground(.fill.tertiary, for: .widget)
        }
        .configurationDisplayName("Habits")
        .description("Today's habits. Tap one to log it.")
        .supportedFamilies([.systemSmall, .systemMedium, .systemLarge])
    }
}

struct HabitsWidgetView: View {
    @Environment(\.widgetFamily) private var family
    let entry: SnapshotEntry

    private var snapshot: WidgetSnapshot { entry.snapshot }

    /// Not done first (in their order), then done, so a tap can also undo.
    private var habits: [WidgetSnapshot.HabitItem] {
        let all = Calendar.current.isDate(entry.date, inSameDayAs: snapshot.day) ? snapshot.habits : snapshot.todaysHabits
        return all.filter { !$0.isDone } + all.filter(\.isDone)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            header
            if snapshot.habits.isEmpty {
                Spacer()
                Text(snapshot.updatedAt == .distantPast ? "Open MyLife to load your habits." : "No habits yet.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Spacer()
            } else {
                switch family {
                case .systemLarge: list(Array(habits.prefix(7)))
                case .systemMedium: grid(Array(habits.prefix(8)), columns: 4)
                default: grid(Array(habits.prefix(4)), columns: 2)
                }
            }
        }
    }

    private var header: some View {
        let items = Calendar.current.isDate(entry.date, inSameDayAs: snapshot.day) ? snapshot.habits : snapshot.todaysHabits
        let done = items.filter(\.isDone).count
        return HStack(spacing: 6) {
            Ring(progress: items.isEmpty ? 0 : Double(done) / Double(items.count), tint: .teal, lineWidth: 3)
                .frame(width: 16, height: 16)
            Text("Habits").font(.subheadline.weight(.semibold))
            Spacer(minLength: 0)
            Text("\(done)/\(items.count)").font(.subheadline.weight(.semibold).monospacedDigit())
        }
    }

    private func grid(_ items: [WidgetSnapshot.HabitItem], columns: Int) -> some View {
        let rows = stride(from: 0, to: items.count, by: columns).map { Array(items[$0..<min($0 + columns, items.count)]) }
        return VStack(spacing: 6) {
            ForEach(rows.indices, id: \.self) { r in
                HStack(spacing: 6) {
                    ForEach(rows[r]) { HabitTile(habit: $0) }
                    ForEach(0..<(columns - rows[r].count), id: \.self) { _ in Color.clear }
                }
            }
            if rows.count < 2 { Color.clear }
        }
    }

    private func list(_ items: [WidgetSnapshot.HabitItem]) -> some View {
        VStack(spacing: 6) {
            ForEach(items) { habit in
                HabitButton(habit: habit) {
                    HStack(spacing: 10) {
                        FillIcon(habit: habit).font(.system(size: 18, weight: .semibold)).frame(width: 28)
                        VStack(alignment: .leading, spacing: 3) {
                            Text(habit.name).font(.subheadline.weight(.medium)).lineLimit(1)
                            ProgressView(value: habit.progress).tint(habit.tint)
                        }
                        if habit.syncing == true {
                            Image(systemName: "arrow.up.circle").font(.caption2).foregroundStyle(.secondary)
                        }
                        Text(habit.caption)
                            .font(.caption.weight(.semibold).monospacedDigit())
                            .foregroundStyle(habit.isDone ? habit.tint : .secondary)
                            .frame(minWidth: 44, alignment: .trailing)
                    }
                    .padding(.horizontal, 8)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(habit.tint.opacity(habit.isDone ? 0.22 : 0.1), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                }
            }
            ForEach(0..<max(0, 7 - items.count), id: \.self) { _ in Color.clear }
        }
    }
}

/// A habit as a square: its icon fills with today's progress; a tap logs it.
struct HabitTile: View {
    let habit: WidgetSnapshot.HabitItem

    var body: some View {
        HabitButton(habit: habit) {
            VStack(spacing: 2) {
                FillIcon(habit: habit)
                    .font(.system(size: 20, weight: .semibold))
                    .frame(maxHeight: .infinity)
                Text(habit.caption)
                    .font(.system(size: 10, weight: .semibold).monospacedDigit())
                    .foregroundStyle(habit.isDone ? habit.tint : .secondary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
            }
            .padding(.vertical, 4)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(habit.tint.opacity(habit.isDone ? 0.24 : 0.11), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            .overlay(alignment: .topTrailing) {
                if habit.syncing == true {
                    Image(systemName: "arrow.up.circle").font(.system(size: 9, weight: .semibold)).foregroundStyle(.secondary).padding(3)
                } else if habit.isDone {
                    Image(systemName: "checkmark.circle.fill").font(.system(size: 9)).foregroundStyle(habit.tint).padding(3)
                } else if habit.isAutomatic {
                    Image(systemName: "sparkles").font(.system(size: 8, weight: .bold)).foregroundStyle(habit.tint).padding(4)
                }
            }
        }
    }
}

/// Logs the habit on tap; automatic habits (filled from data) just open the app.
struct HabitButton<Label: View>: View {
    let habit: WidgetSnapshot.HabitItem
    @ViewBuilder let label: () -> Label

    var body: some View {
        if habit.isAutomatic {
            label()
        } else {
            Button(intent: ToggleHabitIntent(habitId: habit.id)) { label() }
                .buttonStyle(.plain)
        }
    }
}

/// The icon drawn faint, with a solid copy revealed from the bottom up to the progress.
struct FillIcon: View {
    let habit: WidgetSnapshot.HabitItem

    var body: some View {
        ZStack {
            icon.foregroundStyle(habit.tint.opacity(0.3)).opacity(habit.iconKind == "emoji" ? 0.4 : 1)
            icon.foregroundStyle(habit.tint)
                .mask {
                    GeometryReader { geo in
                        Rectangle()
                            .frame(height: geo.size.height * habit.progress)
                            .frame(maxHeight: .infinity, alignment: .bottom)
                    }
                }
        }
    }

    @ViewBuilder private var icon: some View {
        if habit.iconKind == "emoji" { Text(habit.iconValue) } else { Image(systemName: habit.iconValue) }
    }
}

struct Ring: View {
    let progress: Double
    let tint: Color
    var lineWidth: CGFloat = 4

    var body: some View {
        ZStack {
            Circle().stroke(tint.opacity(0.25), lineWidth: lineWidth)
            Circle().trim(from: 0, to: progress).stroke(tint, style: StrokeStyle(lineWidth: lineWidth, lineCap: .round)).rotationEffect(.degrees(-90))
        }
    }
}

extension WidgetSnapshot.HabitItem {
    var tint: Color {
        switch color {
        case "purple": .purple
        case "amber": .orange
        case "blue": .blue
        case "red": .red
        case "green": .green
        default: .teal
        }
    }
}

// MARK: Today

struct TodayWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: WidgetKinds.today, provider: SnapshotProvider()) { entry in
            TodayWidgetView(entry: entry)
                .containerBackground(.fill.tertiary, for: .widget)
        }
        .configurationDisplayName("Today")
        .description("Sleep, activity, spending and habits at a glance.")
        .supportedFamilies([.systemSmall, .systemMedium])
    }
}

struct TodayWidgetView: View {
    @Environment(\.widgetFamily) private var family
    let entry: SnapshotEntry

    private var s: WidgetSnapshot { entry.snapshot }
    private var fresh: Bool { Calendar.current.isDate(entry.date, inSameDayAs: s.day) }

    var body: some View {
        let tiles = [sleep, activity, spending, habits]
        Grid(horizontalSpacing: 8, verticalSpacing: 8) {
            GridRow { tiles[0]; tiles[1] }
            GridRow { tiles[2]; tiles[3] }
        }
    }

    private var sleep: Stat {
        Stat(symbol: "moon.zzz.fill", tint: .indigo, title: "Sleep",
             value: s.sleep.map { "\($0.asleepMinutes / 60)h \($0.asleepMinutes % 60)m" } ?? "—",
             detail: s.sleep.map { "Score \($0.score)" }, compact: family == .systemSmall)
    }

    private var activity: Stat {
        let a = fresh ? s.activity : nil
        return Stat(symbol: "figure.walk", tint: .green, title: "Steps",
                    value: a.map { $0.steps.formatted() } ?? "—",
                    detail: a.map { "\($0.activeKcal) kcal" }, compact: family == .systemSmall)
    }

    private var spending: Stat {
        let sp = s.spending
        return Stat(symbol: "dollarsign.circle.fill", tint: .orange, title: "Spent today",
                    value: sp.map { money(fresh ? $0.todayMinor : 0, $0.currency) } ?? "—",
                    detail: sp.map { "Month \(money($0.monthMinor, $0.currency))" }, compact: family == .systemSmall)
    }

    private var habits: Stat {
        let items = fresh ? s.habits : s.todaysHabits
        let done = items.filter(\.isDone).count
        return Stat(symbol: "checkmark.circle.fill", tint: .teal, title: "Habits",
                    value: "\(done)/\(items.count)", detail: items.isEmpty ? nil : "\(items.count - done) to go", compact: family == .systemSmall)
    }

    private func money(_ minor: Int, _ currency: String) -> String {
        let amount = Double(minor) / 100
        if family == .systemSmall && amount >= 1_000_000 {
            return "$\((amount / 1_000_000).formatted(.number.precision(.fractionLength(0...1))))M"
        }
        if family == .systemSmall && amount >= 10_000 {
            return "$\(Int(amount / 1000))k"
        }
        return amount.formatted(.currency(code: currency).precision(.fractionLength(0)))
    }
}

struct Stat: View {
    let symbol: String
    let tint: Color
    let title: String
    let value: String
    let detail: String?
    let compact: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: 4) {
                Image(systemName: symbol).foregroundStyle(tint)
                if !compact { Text(title).foregroundStyle(.secondary) }
            }
            .font(.caption2.weight(.semibold))
            Text(value)
                .font((compact ? Font.subheadline : .headline).weight(.semibold).monospacedDigit())
                .lineLimit(1)
                .minimumScaleFactor(0.6)
            if !compact, let detail {
                Text(detail).font(.caption2).foregroundStyle(.secondary).lineLimit(1).minimumScaleFactor(0.7)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
    }
}

// MARK: Lock Screen

struct LockScreenWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: WidgetKinds.lockScreen, provider: SnapshotProvider()) { entry in
            LockScreenView(entry: entry)
                .containerBackground(.clear, for: .widget)
        }
        .configurationDisplayName("MyLife")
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
                    Label((Double(fresh ? sp.todayMinor : 0) / 100).formatted(.currency(code: sp.currency).precision(.fractionLength(0))) + " today",
                          systemImage: "dollarsign.circle")
                }
            }
            .font(.caption)
            .widgetAccentable()
        }
    }
}

// MARK: Preview data

extension WidgetSnapshot {
    static let preview = WidgetSnapshot(
        updatedAt: Date(), day: Calendar.current.startOfDay(for: Date()),
        habits: [
            .init(id: UUID(), name: "Water", iconKind: "symbol", iconValue: "drop.fill", color: "blue", value: 5, target: 8, unit: "glasses", tap: "increment", isAutomatic: false),
            .init(id: UUID(), name: "Read", iconKind: "symbol", iconValue: "book.fill", color: "amber", value: 30, target: 30, unit: "min", tap: "complete", isAutomatic: true),
            .init(id: UUID(), name: "Meditate", iconKind: "emoji", iconValue: "🧘", color: "purple", value: 0, target: 1, unit: nil, tap: "toggle", isAutomatic: false),
            .init(id: UUID(), name: "Sleep 8h", iconKind: "symbol", iconValue: "bed.double.fill", color: "teal", value: 1, target: 1, unit: nil, tap: "toggle", isAutomatic: true),
        ],
        sleep: .init(asleepMinutes: 452, score: 84, label: "Good"),
        activity: .init(steps: 6_420, activeKcal: 380),
        spending: .init(todayMinor: 4_590_000, todayCount: 3, monthMinor: 128_000_000, currency: "COP")
    )
}
