//
//  TransactionEventRecorder.swift
//  MyLife
//
//  Turns backend transactions into `.expenseDetected` Events so they show up in
//  the Timeline and Dashboard. Keyed by the backend id, so recording the same
//  transaction again (Shortcut retry, Money refresh) is a no-op.
//

import Foundation

/// Attached to `.expenseDetected` events created from bank notifications.
struct ExpensePayload: Codable, Hashable {
    let transactionId: String
    let amountMinor: Int
    let currency: String
    let merchant: String?
    let kind: String?
    let institution: String?
    let instrumentLast4: String?
}

enum TransactionEventRecorder {
    /// Records outgoing, parsed, non-excluded transactions. Returns how many were new.
    @discardableResult
    static func record(_ transactions: [RemoteTransaction], in repository: EventRepository) throws -> Int {
        var events: [Event] = []
        for t in transactions where t.parsed && t.isOutgoing && !t.excluded {
            guard let amountMinor = t.amountMinor else { continue }
            if try repository.contains(source: .shortcuts, sourceEventId: t.id) { continue }
            events.append(EventFactory.create(
                type: .expenseDetected,
                source: .shortcuts,
                timestamp: t.date,
                sourceEventId: t.id,
                payload: ExpensePayload(
                    transactionId: t.id,
                    amountMinor: amountMinor,
                    currency: t.currency ?? "COP",
                    merchant: t.merchantAlias ?? t.merchant,
                    kind: t.kind,
                    institution: t.institution,
                    instrumentLast4: t.instrumentLast4
                )
            ))
        }
        if !events.isEmpty { try repository.save(events) }
        return events.count
    }
}
