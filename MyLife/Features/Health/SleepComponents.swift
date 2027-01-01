//
//  SleepComponents.swift
//  MyLife
//

import SwiftUI
import UIKit

extension SleepStage {
    var color: Color {
        switch self {
        case .deep: Self.color(light: 0x36427F, dark: 0x4A58A0)
        case .core, .asleep: Self.color(light: 0x6B8CC0, dark: 0x6B8CC0)
        case .rem: Self.color(light: 0x9CC8FA, dark: 0x9CC8FA)
        // Nearly white at night; on a white card it has to be gray.
        case .awake, .inBed: Self.color(light: 0xC6CBD5, dark: 0xF1F3F6)
        }
    }

    /// The same blue, dark enough to be read on white.
    var textColor: Color { self == .rem ? Self.color(light: 0x2F62A8, dark: 0x9CC8FA) : color }

    private static func color(light: Int, dark: Int) -> Color {
        Color(uiColor: UIColor { traits in
            let hex = traits.userInterfaceStyle == .dark ? dark : light
            return UIColor(red: CGFloat(hex >> 16 & 255) / 255, green: CGFloat(hex >> 8 & 255) / 255, blue: CGFloat(hex & 255) / 255, alpha: 1)
        })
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
                chip("gauge.with.dots.needle.67percent", tr("Efficiency"), night.efficiency.formatted(.percent.precision(.fractionLength(0))))
                chip("eye", tr("Awakenings"), "\(night.awakenings)")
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
