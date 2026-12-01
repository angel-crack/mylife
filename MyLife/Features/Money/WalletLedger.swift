//
//  WalletLedger.swift
//  MyLife
//
//  Balances from a check-in: "there's this much now" (credit available, for a
//  card), then every movement after it adds or takes away. A transfer between
//  your own wallets (paying the card from debit, withdrawing cash) takes from
//  one and adds to the other. Also the credit-card cycle: cutoff and due dates
//  and what was spent since the last cutoff.
//

import Foundation

enum WalletLedger {
    /// What the ledger needs from a movement.
    struct Item: Hashable {
        let id: String
        let date: Date
        let amountMinor: Int
        let isOutgoing: Bool
        /// The wallet it came out of / went into.
        let walletId: String?
        /// The other wallet, when it moves money between your own wallets.
        let transferWalletId: String?
    }

    struct Movement: Hashable {
        let item: Item
        /// What it did to this wallet's balance (minor units, signed).
        let deltaMinor: Int
        let isTransfer: Bool
    }

    struct State: Hashable {
        let anchorMinor: Int
        let anchorAt: Date
        let movements: [Movement]
        var currentMinor: Int { anchorMinor + movements.reduce(0) { $0 + $1.deltaMinor } }
        var inMinor: Int { movements.filter { $0.deltaMinor > 0 }.reduce(0) { $0 + $1.deltaMinor } }
        var outMinor: Int { -movements.filter { $0.deltaMinor < 0 }.reduce(0) { $0 + $1.deltaMinor } }
    }

    /// What a movement does to `walletId`: money out of it subtracts, money into
    /// it adds; as the other side of a transfer, the opposite.
    static func delta(of item: Item, for walletId: String) -> Int? {
        if item.walletId == walletId {
            return item.isOutgoing ? -item.amountMinor : item.amountMinor
        }
        if item.transferWalletId == walletId {
            return item.isOutgoing ? item.amountMinor : -item.amountMinor
        }
        return nil
    }

    /// Balance now, from the check-in `anchorMinor` at `anchorAt` plus every movement after it.
    static func state(walletId: String, anchorMinor: Int, anchorAt: Date, items: [Item]) -> State {
        let movements = items
            .filter { $0.date > anchorAt && $0.walletId != $0.transferWalletId }
            .compactMap { item in delta(of: item, for: walletId).map { Movement(item: item, deltaMinor: $0, isTransfer: item.transferWalletId != nil) } }
            .sorted { $0.item.date > $1.item.date }
        return State(anchorMinor: anchorMinor, anchorAt: anchorAt, movements: movements)
    }

    // MARK: Credit card cycle

    struct Cycle: Hashable {
        /// The last cutoff (start of the current cycle) and the next one.
        let lastCutoff: Date
        let nextCutoff: Date
        /// When the statement closed at `lastCutoff` must be paid.
        let due: Date?
    }

    /// `day` of the month of `date`, clamped to the month's length, at start of day.
    static func day(_ day: Int, inMonthOf date: Date, calendar: Calendar) -> Date {
        let comps = calendar.dateComponents([.year, .month], from: date)
        let first = calendar.date(from: comps)!
        let length = calendar.range(of: .day, in: .month, for: first)!.count
        return calendar.date(byAdding: .day, value: min(day, length) - 1, to: first)!
    }

    /// The cycle containing `now`: a cutoff on `cutoffDay` closes the statement at the end of that day.
    static func cycle(cutoffDay: Int, dueDay: Int?, now: Date, calendar: Calendar) -> Cycle {
        // A cycle runs from the end of one cutoff day to the end of the next.
        let thisMonth = calendar.date(byAdding: .day, value: 1, to: day(cutoffDay, inMonthOf: now, calendar: calendar))!
        let last: Date, next: Date
        if now >= thisMonth {
            last = thisMonth
            let nm = calendar.date(byAdding: .month, value: 1, to: now)!
            next = calendar.date(byAdding: .day, value: 1, to: day(cutoffDay, inMonthOf: nm, calendar: calendar))!
        } else {
            next = thisMonth
            let pm = calendar.date(byAdding: .month, value: -1, to: now)!
            last = calendar.date(byAdding: .day, value: 1, to: day(cutoffDay, inMonthOf: pm, calendar: calendar))!
        }
        var due: Date?
        if let dueDay {
            // The first `dueDay` after the statement closed.
            let candidate = day(dueDay, inMonthOf: last, calendar: calendar)
            due = candidate >= last ? candidate : day(dueDay, inMonthOf: calendar.date(byAdding: .month, value: 1, to: last)!, calendar: calendar)
        }
        return Cycle(lastCutoff: last, nextCutoff: next, due: due)
    }
}
