//
//  EmptyStateView.swift
//  MyLife
//
//  Reusable empty/placeholder state used by features that have no data yet.
//

import SwiftUI

struct EmptyStateView: View {
    let symbolName: String
    let title: String
    let message: String
    var actionTitle: String? = nil
    var action: (() -> Void)? = nil

    var body: some View {
        ContentUnavailableView {
            Label(title, systemImage: symbolName)
        } description: {
            Text(message)
        } actions: {
            if let actionTitle, let action {
                Button(actionTitle, action: action)
            }
        }
    }
}

#Preview {
    EmptyStateView(
        symbolName: "heart.fill",
        title: "Health",
        message: "HealthKit-powered insights are coming soon."
    )
}
