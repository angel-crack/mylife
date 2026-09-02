//
//  ProgressRing.swift
//  MyLife
//
//  Reusable circular progress indicator for goals, habits, and similar metrics.
//

import SwiftUI

struct ProgressRing: View {
    let progress: Double
    var valueText: String? = nil
    var label: String? = nil
    var tint: Color = AppColors.accent
    var lineWidth: CGFloat = 8

    private var clampedProgress: Double {
        min(max(progress, 0), 1)
    }

    var body: some View {
        ZStack {
            Circle()
                .stroke(tint.opacity(0.15), lineWidth: lineWidth)

            Circle()
                .trim(from: 0, to: clampedProgress)
                .stroke(tint, style: StrokeStyle(lineWidth: lineWidth, lineCap: .round))
                .rotationEffect(.degrees(-90))
                .animation(.easeOut, value: clampedProgress)

            VStack(spacing: 2) {
                if let valueText {
                    Text(valueText)
                        .font(.headline.bold())
                        .foregroundStyle(AppColors.primaryText)
                }
                if let label {
                    Text(label)
                        .font(.caption2)
                        .foregroundStyle(AppColors.secondaryText)
                }
            }
        }
    }
}

#Preview {
    ProgressRing(progress: 0.75, valueText: "6/8", label: "Habits", tint: .teal)
        .frame(width: 120, height: 120)
        .padding()
}
