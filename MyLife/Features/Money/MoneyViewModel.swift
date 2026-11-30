//
//  MoneyViewModel.swift
//  MyLife
//

import Foundation
import Observation

@Observable
final class MoneyViewModel {
    private(set) var transactions: [RemoteTransaction] = []
    private(set) var isLoading = false
    var errorMessage: String?

    private let api: MyLifeAPI
    private let eventRepository: EventRepository?
    private let calendar: Calendar

    init(api: MyLifeAPI = .shared, eventRepository: EventRepository?, calendar: Calendar = .current) {
        self.api = api
        self.eventRepository = eventRepository
        self.calendar = calendar
    }

    var monthStart: Date {
        calendar.dateInterval(of: .month, for: Date())?.start ?? Date()
    }

    /// Spending this month, per currency (almost always only COP).
    var monthSpentText: String {
        let spent = transactions.filter { $0.parsed && $0.isOutgoing && !$0.excluded && $0.date >= monthStart }
        let byCurrency = Dictionary(grouping: spent, by: { $0.currency ?? "COP" })
            .mapValues { $0.reduce(Decimal(0)) { $0 + ($1.amount ?? 0) } }
        guard !byCurrency.isEmpty else { return Decimal(0).formatted(.currency(code: "COP").precision(.fractionLength(0))) }
        return byCurrency.sorted { $0.key < $1.key }
            .map { $0.value.formatted(.currency(code: $0.key).precision(.fractionLength(0...2))) }
            .joined(separator: " · ")
    }

    var needsReviewCount: Int { transactions.filter { !$0.parsed }.count }

    /// Grouped by local day, newest first.
    var days: [(day: Date, items: [RemoteTransaction])] {
        Dictionary(grouping: transactions, by: { calendar.startOfDay(for: $0.date) })
            .map { ($0.key, $0.value.sorted { $0.date > $1.date }) }
            .sorted { $0.day > $1.day }
    }

    func load() async {
        isLoading = true
        defer { isLoading = false }
        do {
            // Last three months is plenty for the list; older ones stay on the server.
            let from = calendar.date(byAdding: .month, value: -3, to: monthStart)
            transactions = try await api.transactions(from: from)
            errorMessage = nil
            if let eventRepository { _ = try? TransactionEventRecorder.record(transactions, in: eventRepository) }
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func toggleExcluded(_ transaction: RemoteTransaction) async {
        do {
            let updated = try await api.setExcluded(!transaction.excluded, id: transaction.id)
            if let i = transactions.firstIndex(where: { $0.id == updated.id }) { transactions[i] = updated }
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}
