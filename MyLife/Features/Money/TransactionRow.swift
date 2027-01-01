//
//  TransactionRow.swift
//  MyLife
//
//  One movement in a list: category badge, title, details and amount.
//

import SwiftUI

struct TransactionRow: View {
    let transaction: RemoteTransaction
    let category: RemoteCategory?

    var body: some View {
        HStack(alignment: .center, spacing: AppSpacing.md) {
            if let category {
                CategoryBadge(category)
            } else if transaction.isMissingAmount || !transaction.parsed {
                CategoryBadge(icon: "exclamationmark", tint: AppColors.warning)
            } else {
                CategoryBadge(icon: symbol, tint: .gray)
            }

            VStack(alignment: .leading, spacing: 2) {
                Text(transaction.title)
                    .font(AppTypography.headline)
                    .lineLimit(1)
                Text(detail)
                    .font(AppTypography.caption)
                    .foregroundStyle(AppColors.secondaryText)
                    .lineLimit(transaction.parsed ? 1 : 2)
                if transaction.isSuspectedDuplicate {
                    Label("Possible duplicate", systemImage: "link")
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(AppColors.warning)
                }
            }

            Spacer(minLength: AppSpacing.sm)

            if let amount = transaction.amountText {
                Text(amount)
                    .font(AppTypography.body.monospacedDigit())
                    .foregroundStyle(transaction.isOutgoing ? AppColors.primaryText : AppColors.positive)
                    .strikethrough(transaction.excluded)
            } else {
                Text("Add amount")
                    .font(AppTypography.caption.weight(.semibold))
                    .foregroundStyle(AppColors.warning)
            }
        }
        .opacity(transaction.excluded ? 0.5 : 1)
    }

    private var symbol: String {
        switch transaction.kind {
        case "transfer_out", "transfer_in": "arrow.left.arrow.right"
        case "payment": "doc.text.fill"
        case "income": "banknote.fill"
        default: transaction.isManual ? "banknote" : (transaction.instrumentType == "credit_card" ? "creditcard.fill" : "cart.fill")
        }
    }

    private var detail: String {
        guard transaction.parsed else { return transaction.body }
        var parts: [String] = []
        if let category { parts.append(category.name) }
        if let institution = transaction.institution { parts.append(institution) }
        if let last4 = transaction.instrumentLast4 { parts.append("•••\(last4.suffix(4))") }
        parts.append(transaction.date.formatted(date: .omitted, time: .shortened))
        if transaction.excluded { parts.append(tr("excluded")) }
        return parts.joined(separator: " · ")
    }
}
