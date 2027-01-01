//
//  DawnWidgetViews.swift
//  MyLifeWidgets
//
//  The Home Screen widgets, drawn like Today: the sun's arc over a red sky and
//  the habits as circles. Everything on the sky is white, so it also works when
//  the Home Screen is tinted or clear.
//

import AppIntents
import SwiftUI
import WidgetKit

// MARK: The arc

/// The sun is the time of day; the white line is how much is done.
struct WidgetArc: View {
    let now: Date
    let line: Double
    let value: String
    let caption: String
    var valueSize: CGFloat = 22

    /// 6:00 to midnight, like Today. Before 4:00 it's still the night before.
    private var sun: Double {
        let c = Calendar.current.dateComponents([.hour, .minute], from: now)
        let hour = Double(c.hour ?? 0) + Double(c.minute ?? 0) / 60
        return hour < 4 ? 1 : min(max((hour - 6) / 18, 0), 1)
    }

    var body: some View {
        GeometryReader { geo in
            let size = geo.size
            let stroke = StrokeStyle(lineWidth: 4, lineCap: .round)
            ZStack {
                WidgetArcLine().stroke(.white.opacity(0.35), style: stroke)
                if line > 0 { WidgetArcLine(end: line).stroke(.white, style: stroke) }
                // The hole keeps the line from touching the sun.
                Circle().frame(width: 25, height: 25).position(WidgetArcLine.point(sun, in: size)).blendMode(.destinationOut)
                Circle().fill(DawnColors.sun).frame(width: 18, height: 18).position(WidgetArcLine.point(sun, in: size)).widgetAccentable()
                VStack(spacing: -1) {
                    Text(value).font(.system(size: valueSize, weight: .bold)).lineLimit(1).minimumScaleFactor(0.6)
                        .frame(maxWidth: max(size.width - 58, 0))
                    Text(caption).font(.caption2).opacity(0.88).lineLimit(1).minimumScaleFactor(0.7)
                }
                .frame(width: max(size.width - 40, 0))
                .position(x: size.width / 2, y: size.height - valueSize * 0.85)
            }
            .compositingGroup()
        }
        .foregroundStyle(.white)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(value) \(caption)")
    }
}

/// Half an ellipse filling its box, drawn up to `end` (0…1).
struct WidgetArcLine: Shape {
    var end: Double = 1

    static func point(_ share: Double, in size: CGSize) -> CGPoint {
        let angle = Double.pi * (1 - share), inset = 11.0
        return CGPoint(x: size.width / 2 + (size.width / 2 - inset) * cos(angle), y: size.height - inset - (size.height - 2 * inset) * sin(angle))
    }

    func path(in rect: CGRect) -> Path {
        Path { p in
            p.move(to: Self.point(0, in: rect.size))
            for i in 1...48 { p.addLine(to: Self.point(end * Double(i) / 48, in: rect.size)) }
        }
    }
}

// MARK: Habits

struct HabitsWidgetContent: View {
    let family: WidgetFamily
    let date: Date
    let snapshot: WidgetSnapshot

    private var items: [WidgetSnapshot.HabitItem] { snapshot.habits(on: date) }
    /// Not done first (in their order), then done, so a tap can also undo.
    private var habits: [WidgetSnapshot.HabitItem] { items.filter { !$0.isDone } + items.filter(\.isDone) }

    var body: some View {
        if items.isEmpty {
            VStack(spacing: 6) {
                Image(systemName: "sun.horizon.fill").font(.title2)
                Text(snapshot.updatedAt == .distantPast ? "Open Dawn to load your habits." : "No habits yet.")
                    .font(.caption)
                    .multilineTextAlignment(.center)
            }
            .foregroundStyle(.white)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            switch family {
            case .systemLarge:
                let tight = habits.count > 8
                VStack(spacing: tight ? 12 : 18) {
                    arc(valueSize: 30).frame(height: tight ? 100 : 128)
                    grid(columns: 4, rows: 3, circle: tight ? 37 : 46, named: true)
                }
            case .systemMedium:
                HStack(spacing: 14) {
                    arc(valueSize: 20).frame(width: 116, height: 76)
                    grid(columns: 4, rows: 2, circle: 36, named: false)
                }
            default:
                VStack(spacing: 10) {
                    arc(valueSize: 22).frame(height: 84)
                    HStack(spacing: 0) {
                        ForEach(habits.prefix(4)) { h in
                            HabitButton(habit: h) { HabitCircle(habit: h, size: 30) }.frame(maxWidth: .infinity)
                        }
                    }
                    .frame(maxHeight: .infinity)
                }
            }
        }
    }

    private func arc(valueSize: CGFloat) -> some View {
        let left = items.filter { !$0.isDone }.count
        return WidgetArc(now: date, line: Double(items.count - left) / Double(items.count),
                         value: left == 0 ? tr("All done") : tr("\(left) left"), caption: tr("\(items.count - left) of \(items.count) done"), valueSize: valueSize)
    }

    private func grid(columns: Int, rows: Int, circle: CGFloat, named: Bool) -> some View {
        let shown = Array(habits.prefix(columns * rows))
        let lines = stride(from: 0, to: shown.count, by: columns).map { Array(shown[$0..<min($0 + columns, shown.count)]) }
        return VStack(spacing: named ? 10 : 8) {
            ForEach(lines.indices, id: \.self) { i in
                HStack(alignment: .top, spacing: 4) {
                    ForEach(lines[i]) { h in
                        HabitButton(habit: h) {
                            VStack(spacing: 3) {
                                HabitCircle(habit: h, size: circle)
                                if named { Text(h.name).font(.caption2.weight(.medium)).lineLimit(1).minimumScaleFactor(0.8) }
                                // Without its icon, a done habit needs its name.
                                Text(h.isDone && !named ? h.name : h.shortCaption)
                                    .font(.system(size: 10, weight: .medium).monospacedDigit())
                                    .opacity(0.88)
                                    .lineLimit(1)
                                    .minimumScaleFactor(0.7)
                            }
                            .foregroundStyle(.white)
                            .frame(maxWidth: .infinity)
                            .contentShape(Rectangle())
                        }
                    }
                    ForEach(0..<(columns - lines[i].count), id: \.self) { _ in Color.clear.frame(maxWidth: .infinity, maxHeight: 1) }
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .center)
    }
}

/// The same circle as in Today: a ring that fills, solid with a check once done.
private struct HabitCircle: View {
    let habit: WidgetSnapshot.HabitItem
    let size: CGFloat

    var body: some View {
        ZStack {
            if habit.isDone {
                // The check is cut out of the symbol, so the sky shows through.
                Image(systemName: "checkmark.circle.fill").resizable().scaledToFit()
            } else {
                Circle().strokeBorder(.white.opacity(0.35), lineWidth: 2.5)
                Circle().inset(by: 1.25).trim(from: 0, to: habit.progress)
                    .stroke(.white, style: StrokeStyle(lineWidth: 2.5, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                Group {
                    if habit.iconKind == "emoji" { Text(habit.iconValue) } else { Image(systemName: habit.iconValue) }
                }
                .font(.system(size: size * 0.4, weight: .medium))
            }
        }
        .foregroundStyle(.white)
        .frame(width: size, height: size)
        // Waiting for the server to confirm the tap.
        .opacity(habit.syncing == true ? 0.6 : 1)
        .contentShape(Circle())
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(habit.name)
        .accessibilityValue(habit.caption)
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

extension WidgetSnapshot {
    func habits(on date: Date) -> [HabitItem] {
        Calendar.current.isDate(date, inSameDayAs: day) ? habits : habits.map { var h = $0; h.value = 0; return h }
    }
}

extension WidgetSnapshot.HabitItem {
    /// Fits under a circle: "155/350", "Done", "Tap".
    var shortCaption: String {
        if isDone { return tr("Done") }
        guard tap == "complete" else { return caption }
        let number = { (v: Double) in
            v >= 1000 ? tr("\((v / 1000).formatted(.number.precision(.fractionLength(0...1))))k") : v.formatted(.number.precision(.fractionLength(0...1)))
        }
        return "\(number(value))/\(number(target))"
    }
}

// MARK: Today

struct TodayWidgetContent: View {
    let family: WidgetFamily
    let date: Date
    let snapshot: WidgetSnapshot

    private var fresh: Bool { Calendar.current.isDate(date, inSameDayAs: snapshot.day) }

    var body: some View {
        let items = snapshot.habits(on: date)
        let left = items.filter { !$0.isDone }.count
        let arc = WidgetArc(now: date, line: items.isEmpty ? 0 : Double(items.count - left) / Double(items.count),
                            value: items.isEmpty ? "Dawn" : left == 0 ? tr("All done") : tr("\(left) left"), caption: tr("habits today"))
        if family == .systemSmall {
            VStack(spacing: 8) {
                arc.frame(height: 84)
                VStack(spacing: 4) {
                    row("moon.zzz.fill", tr("Slept"), sleep)
                    // Spending can be hidden in Settings.
                    if snapshot.spending != nil { row("creditcard.fill", tr("Spent"), spent) } else { row("figure.walk", tr("Steps"), steps) }
                }
                .frame(maxHeight: .infinity)
            }
        } else {
            HStack(spacing: 18) {
                arc.frame(width: 132, height: 88)
                VStack(alignment: .leading, spacing: 0) {
                    big(tr("Slept"), sleep, snapshot.sleep.map { tr("Score \($0.score)") })
                    line
                    big(tr("Steps"), steps, fresh ? snapshot.activity.map { "\($0.activeKcal) kcal" } : nil)
                    if let sp = snapshot.spending {
                        line
                        big(tr("Spent"), spent, tr("\(money(sp.monthMinor, sp.currency)) this month"))
                    }
                }
            }
        }
    }

    private var line: some View { Rectangle().fill(.white.opacity(0.25)).frame(height: 0.5) }

    private var sleep: String { snapshot.sleep.map { "\($0.asleepMinutes / 60)h \($0.asleepMinutes % 60)m" } ?? "–" }
    private var steps: String { (fresh ? snapshot.activity?.steps.formatted() : nil) ?? "–" }
    private var spent: String { snapshot.spending.map { money(fresh ? $0.todayMinor : 0, $0.currency) } ?? "–" }

    private func row(_ symbol: String, _ title: String, _ value: String) -> some View {
        HStack(spacing: 5) {
            Image(systemName: symbol).font(.system(size: 9)).frame(width: 13)
            Text(title).opacity(0.88)
            Spacer(minLength: 4)
            Text(value).fontWeight(.semibold).monospacedDigit().minimumScaleFactor(0.7)
        }
        .font(.caption2)
        .lineLimit(1)
        .foregroundStyle(.white)
    }

    private func big(_ title: String, _ value: String, _ detail: String?) -> some View {
        HStack(alignment: .center) {
            VStack(alignment: .leading, spacing: 0) {
                Text(title).font(.subheadline.weight(.medium))
                if let detail { Text(detail).font(.caption2).opacity(0.8).minimumScaleFactor(0.8) }
            }
            Spacer(minLength: 6)
            Text(value).font(.headline.monospacedDigit()).minimumScaleFactor(0.6)
        }
        .lineLimit(1)
        .foregroundStyle(.white)
        .frame(maxHeight: .infinity)
    }

    private func money(_ minor: Int, _ currency: String) -> String {
        (Double(minor) / 100).formatted(.currency(code: currency).precision(.fractionLength(0)))
    }
}
