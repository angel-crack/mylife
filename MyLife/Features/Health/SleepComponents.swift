//
//  SleepComponents.swift
//  MyLife
//

import SwiftUI

extension SleepStage {
    var color: Color {
        switch self {
        case .deep: .indigo
        case .core: .blue
        case .rem: .cyan
        case .asleep: .blue
        case .awake: .orange
        case .inBed: .gray
        }
    }
}

extension SleepScore {
    var color: Color {
        switch value {
        case 85...: .green
        case 70..<85: .mint
        case 50..<70: .orange
        default: .red
        }
    }
}

extension TimeInterval {
    /// "7h 32m"
    var sleepText: String {
        let minutes = Int((self / 60).rounded())
        return minutes >= 60 ? "\(minutes / 60)h \(minutes % 60)m" : "\(minutes)m"
    }
}

/// The night as a horizontal timeline: one colored stretch per stage.
struct SleepTimelineBar: View {
    let night: SleepNight
    var height: CGFloat = 14

    var body: some View {
        GeometryReader { geo in
            let span = max(night.end.timeIntervalSince(night.start), 1)
            ZStack(alignment: .leading) {
                Capsule().fill(AppColors.surface)
                ForEach(Array(night.segments.enumerated()), id: \.offset) { _, seg in
                    Rectangle()
                        .fill(seg.stage.color.opacity(seg.stage == .inBed ? 0.35 : 1))
                        .frame(width: max(1, geo.size.width * seg.duration / span))
                        .offset(x: geo.size.width * seg.start.timeIntervalSince(night.start) / span)
                }
            }
            .clipShape(Capsule())
        }
        .frame(height: height)
        .accessibilityElement()
        .accessibilityLabel("Sleep stages from \(night.start.formatted(date: .omitted, time: .shortened)) to \(night.end.formatted(date: .omitted, time: .shortened))")
    }
}

/// Minutes and share per stage, as a legend.
struct SleepStageLegend: View {
    let night: SleepNight

    var body: some View {
        let stages: [SleepStage] = night.hasStages ? [.deep, .core, .rem, .awake] : [.asleep, .awake]
        HStack(alignment: .top, spacing: AppSpacing.md) {
            ForEach(stages, id: \.self) { stage in
                let t = stage == .asleep ? night.asleep : night.time(in: stage)
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 4) {
                        Circle().fill(stage.color).frame(width: 8, height: 8)
                        Text(stage.label).font(AppTypography.caption).foregroundStyle(AppColors.secondaryText)
                    }
                    Text(t.sleepText).font(AppTypography.subheadline.weight(.semibold).monospacedDigit())
                    if stage != .awake, night.asleep > 0 {
                        Text((t / night.asleep).formatted(.percent.precision(.fractionLength(0))))
                            .font(AppTypography.caption)
                            .foregroundStyle(AppColors.secondaryText)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
    }
}

/// Headline numbers for one night: duration and times on the left, a compact
/// score ring on the right, efficiency and awakenings as labelled chips.
struct SleepNightSummary: View {
    let night: SleepNight

    var body: some View {
        let score = night.score
        VStack(alignment: .leading, spacing: AppSpacing.md) {
            HStack(alignment: .center, spacing: AppSpacing.md) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(night.asleep.sleepText)
                        .font(.system(.largeTitle, design: .rounded).weight(.bold).monospacedDigit())
                    Text("\(night.sleepOnset.formatted(date: .omitted, time: .shortened)) – \(night.wakeUp.formatted(date: .omitted, time: .shortened))")
                        .font(AppTypography.subheadline)
                        .foregroundStyle(AppColors.secondaryText)
                }
                Spacer(minLength: 0)
                VStack(spacing: 4) {
                    ProgressRing(progress: Double(score.value) / 100, valueText: "\(score.value)", tint: score.color, lineWidth: 5)
                        .frame(width: 56, height: 56)
                    Text(score.label)
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(score.color)
                }
                .accessibilityElement(children: .combine)
                .accessibilityLabel("Sleep score \(score.value), \(score.label)")
            }
            HStack(spacing: AppSpacing.sm) {
                chip("gauge.with.dots.needle.67percent", "Efficiency", night.efficiency.formatted(.percent.precision(.fractionLength(0))))
                chip("eye", "Awakenings", "\(night.awakenings)")
                Spacer(minLength: 0)
            }
        }
    }

    private func chip(_ icon: String, _ title: String, _ value: String) -> some View {
        HStack(spacing: 5) {
            Image(systemName: icon).foregroundStyle(AppColors.secondaryText)
            Text(title).foregroundStyle(AppColors.secondaryText)
            Text(value).fontWeight(.semibold).monospacedDigit()
        }
        .font(AppTypography.caption)
        .padding(.horizontal, AppSpacing.sm)
        .padding(.vertical, 5)
        .background(AppColors.surface, in: Capsule())
    }
}
