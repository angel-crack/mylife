//
//  CashCard.swift
//  MyLife
//
//  What's left of the period's income once the credit card is paid.
//

import SwiftUI

struct CashCard: View {
    let cash: PlanMath.Cash

    var body: some View {
        VStack(alignment: .leading, spacing: AppSpacing.sm) {
            Text("After paying the card").fontWeight(.semibold).foregroundStyle(.secondary)
                .font(AppTypography.subheadline)
                .padding(.horizontal, AppSpacing.xs)
                .accessibilityAddTraits(.isHeader)
            VStack(spacing: 0) {
                PlanLine(title: tr("Income"), detail: tr("What the plan counts on"), value: money(cash.income))
                Divider()
                PlanLine(title: tr("Fixed expenses"), detail: tr("Without the ones paid by card"), value: "− \(money(cash.fixed))")
                Divider()
                if cash.projects != 0 {
                    PlanLine(title: tr("Projects"), detail: cash.projects > 0 ? tr("Set aside in this period") : tr("Left over from a finished one"),
                             value: "\(cash.projects > 0 ? "−" : "+") \(money(abs(cash.projects)))")
                    Divider()
                }
                PlanLine(title: tr("Spent without the card"), detail: tr("From accounts and cash"), value: "− \(money(cash.spent))")
                Divider()
                ForEach(cash.cards, id: \.name) { card in
                    PlanLine(title: card.name, detail: detail(card), value: "− \(money(card.minor))")
                    Divider()
                }
                HStack {
                    Text(cash.left < 0 ? "You would be short" : "Left from this period").fontWeight(.semibold)
                    Spacer()
                    Text(money(abs(cash.left))).fontWeight(.bold).monospacedDigit()
                        .foregroundStyle(cash.left < 0 ? AppColors.negative : Color.primary)
                }
                .padding(.vertical, AppSpacing.md)
            }
            .padding(.horizontal, AppSpacing.lg)
            .background(AppColors.surfaceGrouped, in: RoundedRectangle(cornerRadius: 20))
            Group {
                if !cash.missing.isEmpty {
                    Text("The payment of \(cash.missing.joined(separator: ", ")) isn't counted: save its statement in the wallet.")
                }
                Text("What you buy with the card now is paid next time, so it isn't here.")
            }
            .font(.footnote).foregroundStyle(.secondary)
            .padding(.horizontal, AppSpacing.xs)
        }
    }

    private func detail(_ card: CardPayment) -> String {
        guard let by = card.by?.formatted(.dateTime.day().month(.abbreviated)) else { return tr("Paid this period") }
        return card.isEstimate ? tr("Estimated payment, due \(by)") : tr("Due \(by)")
    }

    private func money(_ minor: Int) -> String { PlanText.money(minor) }
}
