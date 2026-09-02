//
//  SectionHeader.swift
//  MyLife
//
//  Reusable uppercase section heading with an optional trailing action.
//

import SwiftUI

struct SectionHeader: View {
    let title: String
    var actionTitle: String? = nil
    var action: (() -> Void)? = nil

    var body: some View {
        HStack {
            Text(title.uppercased())
                .font(AppTypography.sectionTitle)
                .foregroundStyle(AppColors.secondaryText)
                .tracking(0.5)

            Spacer()

            if let actionTitle, let action {
                Button(actionTitle, action: action)
                    .font(AppTypography.sectionTitle)
            }
        }
    }
}

#Preview {
    SectionHeader(title: "Today", actionTitle: "See All") {}
        .padding()
}
