//
//  MetricCard.swift
//  MyLife
//
//  Reusable dashboard metric tile (Sleep, Steps, Spending, Workout, etc.).
//

import SwiftUI

struct MetricCard: View {
    let title: String
    let value: String
    var subtitle: String? = nil
    var symbolName: String? = nil
    var tint: Color = AppColors.accent
    var fillsHeight = false

    var body: some View {
        AppCard(fillsHeight: fillsHeight) {
            if let symbolName {
                Image(systemName: symbolName)
                    .font(.title2)
                    .foregroundStyle(tint)
            }
            Text(title)
                .font(AppTypography.subheadline)
                .foregroundStyle(AppColors.secondaryText)
            Text(value)
                .font(AppTypography.title)
                .foregroundStyle(AppColors.primaryText)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
            if let subtitle {
                Text(subtitle)
                    .font(AppTypography.caption)
                    .foregroundStyle(AppColors.secondaryText)
            }
        }
    }
}

#Preview {
    MetricCard(title: "Sleep", value: "7h 14m", subtitle: "+42m vs average", symbolName: "moon.zzz.fill", tint: .indigo)
        .padding()
}
