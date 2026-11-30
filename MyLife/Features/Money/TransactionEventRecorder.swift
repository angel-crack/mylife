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
    private static func shouldRecord(_ t: RemoteTransaction) -> Bool {
        t.parsed && t.isOutgoing && !t.excluded && t.amountMinor != nil
    }

    /// Removes expense events whose transaction is gone (deleted, merged, excluded)
    /// among those that happened since `since` — the span `transactions` covers.
    static func prune(keeping transactions: [RemoteTransaction], since: Date?, in repository: EventRepository) throws {
        let keep = Set(transactions.filter { shouldRecord($0) }.map(\.id))
        let stale = try repository.fetchEvents().filter { e in
            e.type == .expenseDetected && e.source == .shortcuts
                && e.timestamp >= (since ?? .distantPast)
                && !keep.contains(e.sourceEventId ?? "")
        }
        if !stale.isEmpty { try repository.delete(stale) }
    }

    /// Removes the event of one transaction (after it's deleted or merged away).
    static func remove(transactionId: String, in repository: EventRepository) throws {
        let events = try repository.fetchEvents().filter { $0.source == .shortcuts && $0.sourceEventId == transactionId }
        if !events.isEmpty { try repository.delete(events) }
    }

    /// Records outgoing, parsed, non-excluded transactions. Returns how many were new.
    @discardableResult
    static func record(_ transactions: [RemoteTransaction], in repository: EventRepository) throws -> Int {
        var events: [Event] = []
        for t in transactions where shouldRecord(t) {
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
