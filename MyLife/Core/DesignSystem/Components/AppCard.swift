//
//  AppCard.swift
//  MyLife
//
//  Generic card container used as the base surface for dashboard metrics,
//  lists, and other grouped content throughout the app.
//

import SwiftUI

struct AppCard<Content: View>: View {
    @ViewBuilder let content: Content

    init(@ViewBuilder content: () -> Content) {
        self.content = content()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: AppSpacing.sm) {
            content
        }
        .padding(AppSpacing.lg)
        .frame(maxWidth: .infinity, alignment: .leading)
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
