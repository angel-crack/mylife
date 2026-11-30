//
//  SleepDetailView.swift
//  MyLife
//

import Charts
import SwiftUI

/// Sleep over the last weeks: stages per night, weekly averages, score breakdown.
struct SleepDetailView: View {
    @Environment(HealthStore.self) private var health
    @State private var selected: SleepNight?

    private var chartNights: [SleepNight] { Array(health.nights.prefix(14)).reversed() }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: AppSpacing.lg) {
                if health.nights.isEmpty {
                    EmptyStateView(symbolName: "bed.double", title: "No sleep data",
                                   message: "Wear your Apple Watch to bed or set up Sleep in the Health app; nights appear here the next morning.")
                } else {
                    weekCard
                    chartCard
                    if let night = selected ?? health.nights.first { nightCard(night) }
                    historyCard
                    explanationCard
                }
            }
            .padding()
        }
        .background(AppColors.groupedBackground)
        .navigationTitle("Sleep")
        .navigationBarTitleDisplayMode(.inline)
    }

    private var weekCard: some View {
        AppCard {
            Text("Last 7 nights").font(AppTypography.headline)
            HStack {
                stat("Average sleep", health.weekAverageAsleep?.sleepText ?? "—")
                stat("Average score", health.weekAverageScore.map(String.init) ?? "—")
                stat("Bedtime spread", health.weekBedtimeSpread.map { "±\(Int($0.rounded())) min" } ?? "—")
            }
            Text("Adults need 7–9 hours. A steady bedtime (within ±30 min) helps more than catching up on weekends.")
                .font(AppTypography.caption)
                .foregroundStyle(AppColors.secondaryText)
        }
    }

    private var chartCard: some View {
        AppCard {
            Text("Stages per night").font(AppTypography.headline)
            Chart {
                ForEach(chartNights) { night in
                    let stages: [SleepStage] = night.hasStages ? [.deep, .core, .rem, .awake] : [.asleep, .awake]
                    ForEach(stages, id: \.self) { stage in
                        BarMark(
                            x: .value("Night", night.date, unit: .day),
                            y: .value("Hours", (stage == .asleep ? night.asleep : night.time(in: stage)) / 3600)
                        )
                        .foregroundStyle(by: .value("Stage", stage.label))
                        .opacity(selected == nil || selected?.id == night.id ? 1 : 0.4)
                    }
                }
                RuleMark(y: .value("Goal", 7))
                    .lineStyle(StrokeStyle(lineWidth: 1, dash: [4, 4]))
                    .foregroundStyle(AppColors.secondaryText)
                    .annotation(position: .top, alignment: .leading) { Text("7h").font(.caption2).foregroundStyle(AppColors.secondaryText) }
            }
            .chartForegroundStyleScale([
                SleepStage.deep.label: SleepStage.deep.color, SleepStage.core.label: SleepStage.core.color,
                SleepStage.rem.label: SleepStage.rem.color, SleepStage.awake.label: SleepStage.awake.color,
                SleepStage.asleep.label: SleepStage.asleep.color,
            ])
            .chartXAxis { AxisMarks(values: .stride(by: .day, count: 2)) { _ in AxisValueLabel(format: .dateTime.day().month(.narrow)) } }
            .chartOverlay { proxy in
                GeometryReader { geo in
                    Rectangle().fill(.clear).contentShape(Rectangle())
                        .onTapGesture { location in
                            guard let plot = proxy.plotFrame else { return }
                            let x = location.x - geo[plot].origin.x
                            if let date: Date = proxy.value(atX: x) {
                                let day = Calendar.current.startOfDay(for: date)
                                selected = health.nights.first { Calendar.current.isDate($0.date, inSameDayAs: day) }
                            }
                        }
                }
            }
            .frame(height: 200)
            Text("Tap a bar to see that night.").font(AppTypography.caption).foregroundStyle(AppColors.secondaryText)
        }
    }

    private func nightCard(_ night: SleepNight) -> some View {
        AppCard {
            Text(night.date.formatted(.dateTime.weekday(.wide).day().month())).font(AppTypography.headline)
            SleepNightSummary(night: night)
            SleepTimelineBar(night: night)
            HStack {
                Text(night.start.formatted(date: .omitted, time: .shortened))
                Spacer()
                Text(night.end.formatted(date: .omitted, time: .shortened))
            }
            .font(.caption2)
            .foregroundStyle(AppColors.secondaryText)
            SleepStageLegend(night: night)
            Divider()
            scoreBreakdown(night.score)
        }
    }

    private func scoreBreakdown(_ score: SleepScore) -> some View {
        VStack(alignment: .leading, spacing: AppSpacing.xs) {
            Text("Score breakdown").font(AppTypography.subheadline.weight(.semibold))
            breakdownRow("Duration", score.duration, of: 40)
            breakdownRow("Continuity", score.efficiency, of: 25)
            if let restoration = score.restoration { breakdownRow("Deep + REM", restoration, of: 25) }
            breakdownRow("Interruptions", score.interruptions, of: 10)
            if score.restoration == nil {
                Text("No stage data for this night (no Apple Watch), so the score uses the other parts only.")
                    .font(AppTypography.caption).foregroundStyle(AppColors.secondaryText)
            }
        }
    }

    private func breakdownRow(_ title: String, _ value: Double, of max: Double) -> some View {
        HStack {
            Text(title).font(AppTypography.caption)
            ProgressView(value: value, total: max).tint(value / max >= 0.8 ? .green : (value / max >= 0.5 ? .orange : .red))
            Text("\(Int(value.rounded()))/\(Int(max))").font(AppTypography.caption.monospacedDigit()).foregroundStyle(AppColors.secondaryText)
        }
    }

    private var historyCard: some View {
        AppCard {
            Text("History").font(AppTypography.headline)
            ForEach(health.nights) { night in
                Button { selected = night } label: {
                    HStack {
                        Text(night.date.formatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated)))
                            .frame(width: 92, alignment: .leading)
                        Text(night.asleep.sleepText).monospacedDigit()
                        Spacer()
                        Text("\(night.score.value)")
                            .font(AppTypography.subheadline.weight(.semibold).monospacedDigit())
                            .foregroundStyle(night.score.color)
                    }
                    .font(AppTypography.subheadline)
                    .foregroundStyle(AppColors.primaryText)
                }
                if night.id != health.nights.last?.id { Divider() }
            }
        }
    }

    private var explanationCard: some View {
        AppCard {
            Text("How the score works").font(AppTypography.headline)
            Text("""
            • Duration (40): full marks for 7–9 hours asleep.
            • Continuity (25): time asleep between falling asleep and waking up; 90% or more is full marks.
            • Deep + REM (25): about 13% deep and 20% REM is full marks (needs Apple Watch).
            • Interruptions (10): one short wake-up is normal; each extra one costs points.
            """)
            .font(AppTypography.caption)
            .foregroundStyle(AppColors.secondaryText)
        }
    }

    private func stat(_ title: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(value).font(AppTypography.headline.monospacedDigit())
            Text(title).font(AppTypography.caption).foregroundStyle(AppColors.secondaryText)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}
