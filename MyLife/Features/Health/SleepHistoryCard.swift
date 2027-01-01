//
//  SleepHistoryCard.swift
//  MyLife
//
//  Every night at its own time on the same clock, so you see how long you slept
//  and also how regular you are.
//

import SwiftUI

struct SleepHistoryCard: View {
    let nights: [SleepNight]
    let average: TimeInterval?
    let averageScore: Int?
    let spread: Double?
    let selected: SleepNight.ID?
    let onSelect: (SleepNight) -> Void

    @State private var showsAll = false

    var body: some View {
        let shown = showsAll ? nights : Array(nights.prefix(10))
        let clock = Clock(shown)
        AppCard {
            Text("History").font(AppTypography.headline)
            HStack(alignment: .top) {
                stat(average?.sleepText ?? "–", tr("a night"))
                stat(averageScore.map(String.init) ?? "–", tr("score"))
                stat(spread.map { "±\(Int($0.rounded())) min" } ?? "–", tr("bedtime"))
            }
            Text("Averages of your last 7 nights. A bedtime within ±30 min is a steady one.")
                .font(AppTypography.caption)
                .foregroundStyle(AppColors.secondaryText)

            VStack(spacing: 2) {
                axis(clock)
                ForEach(shown) { night in
                    Button { onSelect(night) } label: { row(night, clock) }.buttonStyle(.plain)
                }
            }
            .padding(.top, AppSpacing.sm)

            if nights.count > 10 {
                Button(showsAll ? "Show Less" : "Show All \(nights.count) Nights") { showsAll.toggle() }
                    .font(AppTypography.subheadline.weight(.medium))
                    .frame(maxWidth: .infinity)
                    .padding(.top, AppSpacing.xs)
            }
        }
    }

    private static let dayWidth: CGFloat = 44, valueWidth: CGFloat = 58, scoreWidth: CGFloat = 32

    private func row(_ night: SleepNight, _ clock: Clock) -> some View {
        HStack(spacing: AppSpacing.sm) {
            VStack(alignment: .leading, spacing: 0) {
                Text(night.date.formatted(.dateTime.weekday(.abbreviated))).font(AppTypography.caption).foregroundStyle(AppColors.secondaryText)
                Text(night.date.formatted(.dateTime.day())).font(AppTypography.subheadline.weight(.semibold).monospacedDigit())
            }
            .frame(width: Self.dayWidth, alignment: .leading)
            GeometryReader { geo in
                let w = geo.size.width
                ForEach(clock.ticks, id: \.self) { t in
                    Rectangle().fill(Color(.separator).opacity(0.5)).frame(width: 1).offset(x: w * clock.position(t))
                }
                // Clipped as a whole, so the night has round ends and its stages square ones.
                ZStack(alignment: .leading) {
                    ForEach(Array(night.graph.enumerated()), id: \.offset) { _, s in
                        Rectangle().fill(s.stage.color)
                            .frame(width: max(w * s.duration / clock.length, 1))
                            .offset(x: w * s.start.timeIntervalSince(night.start) / clock.length)
                    }
                }
                .frame(width: max(w * night.end.timeIntervalSince(night.start) / clock.length, 4), height: 14, alignment: .leading)
                .clipShape(RoundedRectangle(cornerRadius: 5, style: .continuous))
                .offset(x: w * clock.position(clock.offset(night.start, night)), y: (geo.size.height - 14) / 2)
            }
            Text(night.asleep.sleepText)
                .font(AppTypography.subheadline.monospacedDigit())
                .frame(width: Self.valueWidth, alignment: .trailing)
            Text("\(night.score.value)")
                .font(AppTypography.subheadline.weight(.bold).monospacedDigit())
                .foregroundStyle(night.score.color)
                .frame(width: Self.scoreWidth, alignment: .trailing)
        }
        .lineLimit(1)
        .minimumScaleFactor(0.8)
        .frame(height: 44)
        .padding(.horizontal, 6)
        .background(night.id == selected ? AnyShapeStyle(Color(.tertiarySystemFill)) : AnyShapeStyle(.clear), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        .padding(.horizontal, -6)
        .contentShape(Rectangle())
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(night.date.formatted(.dateTime.weekday(.wide).day().month())), \(night.asleep.sleepText), score \(night.score.value)")
        .accessibilityAddTraits(.isButton)
    }

    private func axis(_ clock: Clock) -> some View {
        HStack(spacing: AppSpacing.sm) {
            Color.clear.frame(width: Self.dayWidth, height: 1)
            GeometryReader { geo in
                ForEach(clock.ticks, id: \.self) { t in
                    Text(clock.label(t)).fixedSize().position(x: geo.size.width * clock.position(t), y: 7)
                }
            }
            .frame(height: 14)
            Text("Slept").frame(width: Self.valueWidth, alignment: .trailing)
            Text("Score").fixedSize().frame(width: Self.scoreWidth, alignment: .trailing)
        }
        .font(.caption2.monospacedDigit())
        .foregroundStyle(AppColors.secondaryText)
    }

    private func stat(_ value: String, _ title: String) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(value).font(.title3.weight(.semibold).monospacedDigit())
            Text(title).font(AppTypography.caption).foregroundStyle(AppColors.secondaryText)
        }
        .lineLimit(1)
        .minimumScaleFactor(0.7)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    /// The hours all the rows share, in seconds from noon of the day before.
    private struct Clock {
        let from: TimeInterval, to: TimeInterval
        var length: TimeInterval { to - from }

        init(_ nights: [SleepNight]) {
            let starts = nights.map { Self.noon($0).distance(to: $0.start) }, ends = nights.map { Self.noon($0).distance(to: $0.end) }
            from = ((starts.min() ?? 0) / 3600).rounded(.down) * 3600
            to = max(((ends.max() ?? 0) / 3600).rounded(.up) * 3600, from + 3600)
        }

        private static func noon(_ night: SleepNight) -> Date { night.date.addingTimeInterval(-12 * 3600) }
        func offset(_ date: Date, _ night: SleepNight) -> TimeInterval { Self.noon(night).distance(to: date) }
        func position(_ t: TimeInterval) -> Double { (t - from) / length }

        /// Three or four hours, far enough apart to be read.
        var ticks: [TimeInterval] {
            let step = max((length / 3600 / 3).rounded(), 1) * 3600
            return Array(stride(from: from + step / 2, to: to, by: step)).map { ($0 / 3600).rounded(.down) * 3600 }
        }

        func label(_ t: TimeInterval) -> String {
            Calendar.current.startOfDay(for: Date()).addingTimeInterval(t + 12 * 3600).formatted(.dateTime.hour())
        }
    }
}
