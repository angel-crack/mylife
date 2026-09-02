//
//  HabitIconView.swift
//  MyLife
//
//  Renders a habit's icon whether it's an SF Symbol or a user-typed emoji.
//

import SwiftUI

struct HabitIconView: View {
    let icon: HabitIcon

    var body: some View {
        switch icon {
        case .symbol(let name):
            Image(systemName: name)
        case .emoji(let emoji):
            Text(emoji)
        }
    }
}
