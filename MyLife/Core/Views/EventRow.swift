//
//  EventRow.swift
//  MyLife
//
//  Shared row used by Dashboard and Timeline: time, a colored badge per kind
//  of event, and the most useful detail its payload carries.
//

import SwiftUI

struct EventRow: View {
    let event: Event
    /// Name of the place for arrive/leave events, when it's one you named.
    var placeName: String?

    var body: some View {
        let kind = event.type.kind
        HStack(spacing: AppSpacing.md) {
            Text(event.timestamp.shortTimeString)
                .font(AppTypography.subheadline.monospacedDigit())
                .foregroundStyle(AppColors.secondaryText)
                .frame(width: 48, alignment: .leading)

            Image(systemName: event.type.symbolName)
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(.white)
                .frame(width: 30, height: 30)
                .background(kind.color.gradient, in: Circle())

            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(AppTypography.body)
                    .lineLimit(1)
                Text(detail)
                    .font(AppTypography.caption)
                    .foregroundStyle(AppColors.secondaryText)
                    .lineLimit(1)
            }

            Spacer(minLength: 0)

            if let trailing {
                Text(trailing)
                    .font(AppTypography.subheadline.weight(.semibold).monospacedDigit())
                    .foregroundStyle(kind.color)
            }
        }
        .padding(.vertical, AppSpacing.xs)
    }

    private var title: String {
        switch event.type {
        case .arrivedAtPlace: placeName.map { "Arrived at \($0)" } ?? "Arrived"
        case .leftPlace: placeName.map { "Left \($0)" } ?? "Left a place"
        case .expenseDetected: event.payload(as: ExpensePayload.self)?.merchant ?? "Expense"
        case .workoutStarted, .workoutEnded:
            event.payload(as: WorkoutPayload.self).map { "\($0.activity.capitalized) \(event.type == .workoutStarted ? "started" : "ended")" } ?? event.type.displayName
        case .tripStarted: "Started driving"
        case .tripEnded: "Stopped driving"
        case .sleepStarted: "Fell asleep"
        case .sleepEnded: "Woke up"
        default: event.type.displayName
        }
    }

    private var detail: String {
        switch event.type {
        case .expenseDetected:
            if let p = event.payload(as: ExpensePayload.self) {
                let text = [p.institution, p.instrumentLast4.map { "•••\($0.suffix(4))" }].compactMap { $0 }.joined(separator: " · ")
                if !text.isEmpty { return text }
            }
        case .workoutEnded:
            if let p = event.payload(as: WorkoutPayload.self) {
                return "\(Int(p.duration / 60)) min · \(Int(p.calories)) kcal"
            }
        default: break
        }
        return event.type.kind.label + (event.isSample ? " · sample" : "")
    }

    private var trailing: String? {
        guard event.type == .expenseDetected, let p = event.payload(as: ExpensePayload.self) else { return nil }
        return "−" + MoneyStore.format(Decimal(p.amountMinor) / 100, currency: p.currency)
    }
}
