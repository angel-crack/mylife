//
//  HabitHistoryStrip.swift
//  MyLife
//
//  Small strip of squares showing recent completion history for a habit.
//

import SwiftUI

struct HabitHistoryStrip: View {
    let history: [Bool]
    let tint: Color

    var body: some View {
        HStack(spacing: AppSpacing.xs) {
            ForEach(history.indices, id: \.self) { index in
                RoundedRectangle(cornerRadius: AppRadius.small / 2, style: .continuous)
                    .fill(history[index] ? tint : tint.opacity(0.15))
                    .frame(height: 20)
            }
        }
    }
}

#Preview {
    HabitHistoryStrip(history: [true, false, true, true, false, true, true], tint: .teal)
        .padding()
}
