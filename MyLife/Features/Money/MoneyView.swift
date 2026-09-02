//
//  MoneyView.swift
//  MyLife
//

import SwiftUI

struct MoneyView: View {
    var body: some View {
        NavigationStack {
            PlaceholderView(
                symbolName: "dollarsign.circle.fill",
                title: "Money",
                message: "Expense tracking and budgeting are coming soon."
            )
            .navigationTitle("Money")
        }
    }
}

#Preview {
    MoneyView()
}
