//
//  StatusBadge.swift
//  MyLife
//
//  Small pill badge for semantic statuses (not arbitrary colors/text).
//

import SwiftUI

enum StatusBadgeStyle {
    case completed
    case pending
    case detected
    case synced
    case warning
    case error

    var label: String {
        switch self {
        case .completed: return tr("Completed")
        case .pending: return tr("Pending")
        case .detected: return tr("Detected")
        case .synced: return tr("Synced")
        case .warning: return tr("Warning")
        case .error: return tr("Error")
        }
    }

    var color: Color {
        switch self {
        case .completed, .synced: return AppColors.positive
        case .pending, .detected: return AppColors.accent
        case .warning: return AppColors.warning
        case .error: return AppColors.negative
        }
    }
}

struct StatusBadge: View {
    let style: StatusBadgeStyle
    var text: String? = nil

    var body: some View {
        Text(text ?? style.label)
            .font(.caption.weight(.semibold))
            .foregroundStyle(style.color)
            .padding(.horizontal, AppSpacing.sm)
            .padding(.vertical, AppSpacing.xs)
            .background(style.color.opacity(0.15), in: Capsule())
    }
}

#Preview {
    HStack {
        StatusBadge(style: .completed)
        StatusBadge(style: .pending)
        StatusBadge(style: .error)
    }
    .padding()
}
