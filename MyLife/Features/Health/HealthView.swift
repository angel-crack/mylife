//
//  HealthView.swift
//  MyLife
//

import SwiftUI

struct HealthView: View {
    var body: some View {
        NavigationStack {
            PlaceholderView(
                symbolName: "heart.fill",
                title: "Health",
                message: "HealthKit-powered insights are coming soon."
            )
            .navigationTitle("Health")
        }
    }
}

#Preview {
    HealthView()
}
