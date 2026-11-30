//
//  AppCard.swift
//  MyLife
//
//  Generic card container used as the base surface for dashboard metrics,
//  lists, and other grouped content throughout the app.
//

import SwiftUI

struct AppCard<Content: View>: View {
    /// Stretch the card's surface to the height it's given (cards side by side in a
    /// fixed-height row), content kept at the top. Off: the card hugs its content.
    var fillsHeight = false
    @ViewBuilder let content: Content

    init(fillsHeight: Bool = false, @ViewBuilder content: () -> Content) {
        self.fillsHeight = fillsHeight
        self.content = content()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: AppSpacing.sm) {
            content
        }
        .padding(AppSpacing.lg)
        .frame(maxWidth: .infinity, maxHeight: fillsHeight ? .infinity : nil, alignment: .topLeading)
        .background(AppColors.surfaceGrouped, in: RoundedRectangle(cornerRadius: AppRadius.medium, style: .continuous))
        .shadow(color: .black.opacity(0.04), radius: 3, y: 1)
    }
}

#Preview {
    AppCard {
        Text("Sleep")
    }
    .padding()
}
