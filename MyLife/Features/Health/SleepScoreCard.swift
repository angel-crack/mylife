//
//  SleepScoreCard.swift
//  MyLife
//
//  Where the score comes from: what you did, what gives full marks, and the
//  points of each part.
//

import SwiftUI

struct SleepScoreCard: View {
    let night: SleepNight

    private struct Part: Identifiable {
        let title: String, icon: String, fact: String, goal: String
        let points: Double, max: Double
        var id: String { title }
        var lost: Double { max - points }
    }

    var body: some View {
        let score = night.score, parts = parts(score)
        let worst = parts.max { $0.lost < $1.lost }.flatMap { $0.lost >= 3 ? $0 : nil }
        AppCard {
            HStack(spacing: AppSpacing.lg) {
                ProgressRing(progress: Double(score.value) / 100, valueText: "\(score.value)", tint: score.color, lineWidth: 7)
                    .frame(width: 72, height: 72)
                VStack(alignment: .leading, spacing: 3) {
                    Text(score.label).font(AppTypography.title)
                    Text(worst.map { "\($0.title) cost you the most: \(Int($0.lost.rounded())) points." } ?? "Nothing took many points away.")
                        .font(AppTypography.subheadline)
                        .foregroundStyle(AppColors.secondaryText)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 0)
            }
            .accessibilityElement(children: .combine)
            VStack(spacing: AppSpacing.lg) {
                ForEach(parts) { row($0, isWorst: $0.id == worst?.id) }
            }
            .padding(.top, AppSpacing.md)
            if score.restoration == nil {
                Text("No stages for this night (no Apple Watch), so the score uses the other parts only.")
                    .font(AppTypography.caption).foregroundStyle(AppColors.secondaryText)
                    .padding(.top, AppSpacing.xs)
            }
        }
    }

    private func row(_ part: Part, isWorst: Bool) -> some View {
        let tint = isWorst ? AppColors.warning : SleepStage.core.color
        return HStack(alignment: .top, spacing: AppSpacing.md) {
            Image(systemName: part.icon)
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(tint)
                .frame(width: 30, height: 30)
                .background(tint.opacity(0.16), in: Circle())
            VStack(alignment: .leading, spacing: 6) {
                HStack(alignment: .firstTextBaseline) {
                    Text(part.title).font(AppTypography.subheadline.weight(.semibold))
                    Spacer()
                    Text("\(Int(part.points.rounded()))").font(AppTypography.subheadline.weight(.semibold).monospacedDigit())
                        + Text(" / \(Int(part.max))").font(AppTypography.caption.monospacedDigit()).foregroundStyle(AppColors.secondaryText)
                }
                GeometryReader { geo in
                    ZStack(alignment: .leading) {
                        Capsule().fill(tint.opacity(0.16))
                        Capsule().fill(tint).frame(width: part.points > 0 ? max(geo.size.width * part.points / part.max, 6) : 0)
                    }
                }
                .frame(height: 6)
                HStack {
                    Text(part.fact).foregroundStyle(AppColors.primaryText)
                    Spacer()
                    Text(part.goal).foregroundStyle(AppColors.secondaryText)
                }
                .font(AppTypography.caption)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
            }
        }
        .accessibilityElement(children: .combine)
    }

    private func parts(_ score: SleepScore) -> [Part] {
        let percent = { (v: Double) in v.formatted(.percent.precision(.fractionLength(0))) }
        var out = [
            Part(title: tr("Duration"), icon: "moon.zzz.fill", fact: tr("\(night.asleep.sleepText) asleep"), goal: tr("Goal 7 to 9 h"), points: score.duration, max: 40),
            Part(title: tr("Continuity"), icon: "waveform.path", fact: tr("Asleep \(percent(night.efficiency)) of the night"), goal: tr("Goal \(percent(0.9))"), points: score.efficiency, max: 25),
        ]
        if let restoration = score.restoration, night.asleep > 0 {
            out.append(Part(title: tr("Deep and REM"), icon: "brain.head.profile", fact: tr("Deep \(percent(night.deep / night.asleep)), REM \(percent(night.rem / night.asleep))"),
                            goal: tr("Goal \(percent(0.13)) and \(percent(0.2))"), points: restoration, max: 25))
        }
        let n = night.awakenings
        out.append(Part(title: tr("Interruptions"), icon: "eye.fill", fact: n == 0 ? tr("Didn't wake up") : tr("Woke up \(n) time\(n == 1 ? "" : "s")"), goal: tr("1 is normal"),
                        points: score.interruptions, max: 10))
        return out
    }
}
