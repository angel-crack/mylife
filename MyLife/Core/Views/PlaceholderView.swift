//
//  PlaceholderView.swift
//  MyLife
//
//  Shared "coming soon" screen used by features that aren't built yet.
//

import SwiftUI

struct PlaceholderView: View {
    let symbolName: String
    let title: String
    let message: String

    var body: some View {
        ContentUnavailableView {
            Label(title, systemImage: symbolName)
        } description: {
            Text(message)
        }
    }
}
