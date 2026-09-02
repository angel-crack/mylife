//
//  EventRow.swift
//  MyLife
//
//  Shared row used by Dashboard and Timeline.
//

import SwiftUI

struct EventRow: View {
    let event: Event

    var body: some View {
        HStack(spacing: AppSpacing.md) {
            Text(event.timestamp.shortTimeString)
                .font(AppTypography.subheadline.monospacedDigit())
                .foregroundStyle(AppColors.secondaryText)
                .frame(width: 52, alignment: .leading)

            Image(systemName: event.type.symbolName)
                .foregroundStyle(.tint)
                .frame(width: 20)

            VStack(alignment: .leading, spacing: 2) {
                Text(event.title)
                    .font(AppTypography.body)
                if let subtitle = event.subtitle {
                    Text(subtitle)
                        .font(AppTypography.caption)
                        .foregroundStyle(AppColors.secondaryText)
                }
            }

            Spacer()
        }
        .padding(.vertical, AppSpacing.sm)
    }
}
