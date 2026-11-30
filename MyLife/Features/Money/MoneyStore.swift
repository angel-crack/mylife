//
//  MoneyStore.swift
//  MyLife
//
//  Transactions, categories and rules from the API, shared by every Money
//  screen so an edit in one place shows up everywhere.
//

import Foundation
import Observation

@Observable
final class MoneyStore {
    private(set) var transactions: [RemoteTransaction] = []
    private(set) var categories: [RemoteCategory] = []
    private(set) var rules: [RemoteRule] = []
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

    // MARK: Derived

    var monthStart: Date {
        calendar.dateInterval(of: .month, for: Date())?.start ?? Date()
    }

    private var thisMonth: [RemoteTransaction] {
        transactions.filter { $0.counts && $0.date >= monthStart }
    }

    var monthSpentText: String { Self.total(thisMonth.filter(\.isOutgoing)) }
    var monthIncomeText: String { Self.total(thisMonth.filter { !$0.isOutgoing }) }

    /// Recognized messages still missing something: no amount, or not recognized at all.
    var needsReviewCount: Int { transactions.filter { $0.isMissingAmount || !$0.parsed }.count }
    var uncategorizedCount: Int { transactions.filter { $0.categoryId == nil && !$0.isMissingAmount }.count }

    /// This month's spending per category, biggest first (uncategorized under nil).
    var monthSpendingByCategory: [(category: RemoteCategory?, total: Decimal, count: Int)] {
        let groups = Dictionary(grouping: thisMonth.filter(\.isOutgoing), by: \.categoryId)
        return groups.map { id, items in
            (id.flatMap { category(id: $0) }, items.reduce(Decimal(0)) { $0 + ($1.amount ?? 0) }, items.count)
        }
        .sorted { $0.total > $1.total }
    }

    var days: [(day: Date, items: [RemoteTransaction])] {
        Dictionary(grouping: transactions, by: { calendar.startOfDay(for: $0.date) })
            .map { ($0.key, $0.value.sorted { $0.date > $1.date }) }
            .sorted { $0.day > $1.day }
    }

    func category(id: String?) -> RemoteCategory? {
        guard let id else { return nil }
        return categories.first { $0.id == id }
    }

    func transaction(id: String) -> RemoteTransaction? {
        transactions.first { $0.id == id }
    }

    static func total(_ items: [RemoteTransaction]) -> String {
        let byCurrency = Dictionary(grouping: items, by: { $0.currency ?? "COP" })
            .mapValues { $0.reduce(Decimal(0)) { $0 + ($1.amount ?? 0) } }
        guard !byCurrency.isEmpty else { return format(0, currency: "COP") }
        return byCurrency.sorted { $0.key < $1.key }.map { format($0.value, currency: $0.key) }.joined(separator: " · ")
    }

    static func format(_ amount: Decimal, currency: String) -> String {
        amount.formatted(.currency(code: currency).precision(.fractionLength(0...2)))
    }

    // MARK: Loading

    func load() async {
        isLoading = true
        defer { isLoading = false }
        do {
            // Last three months is plenty for the list; older ones stay on the server.
            let from = calendar.date(byAdding: .month, value: -3, to: monthStart)
            async let txs = api.transactions(from: from)
            async let cats = api.categories()
            async let rls = api.rules()
            (transactions, categories, rules) = try await (txs, cats, rls)
            errorMessage = nil
            if let eventRepository { _ = try? TransactionEventRecorder.record(transactions, in: eventRepository) }
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    // MARK: Transactions

    @discardableResult
    func update(_ transaction: RemoteTransaction, _ edit: TransactionEdit) async -> Bool {
        await run {
            let updated = try await api.update(id: transaction.id, edit)
            replace(updated)
            if let eventRepository { _ = try? TransactionEventRecorder.record([updated], in: eventRepository) }
        }
    }

    func toggleExcluded(_ transaction: RemoteTransaction) async {
        await update(transaction, TransactionEdit(excluded: !transaction.excluded))
    }

    func search(_ conditions: [RuleCondition], matchAll: Bool, uncategorizedOnly: Bool) async -> SearchResult? {
        do {
            let result = try await api.search(conditions, matchAll: matchAll, uncategorizedOnly: uncategorizedOnly)
            errorMessage = nil
            return result
        } catch {
            errorMessage = error.localizedDescription
            return nil
        }
    }

    /// Applies one change to many transactions, then reloads the list. Returns how many changed.
    func bulkUpdate(ids: [String], category: TransactionEdit.Category?, excluded: Bool?) async -> Int? {
        var updated: Int?
        await run {
            updated = try await api.bulkUpdate(ids: ids, category: category, excluded: excluded)
            transactions = try await api.transactions(from: calendar.date(byAdding: .month, value: -3, to: monthStart))
            if let eventRepository { _ = try? TransactionEventRecorder.record(transactions, in: eventRepository) }
        }
        return updated
    }

    private func replace(_ updated: RemoteTransaction) {
        if let i = transactions.firstIndex(where: { $0.id == updated.id }) { transactions[i] = updated }
    }

    // MARK: Categories

    @discardableResult
    func addSuggestedCategories() async -> Bool {
        await run { categories = try await api.addSuggestedCategories() }
    }

    func saveCategory(id: String?, _ draft: CategoryDraft) async -> RemoteCategory? {
        var saved: RemoteCategory?
        await run {
            let category = if let id { try await api.updateCategory(id: id, draft) } else { try await api.createCategory(draft) }
            categories.removeAll { $0.id == category.id }
            categories.append(category)
            categories.sort { ($0.kind, $0.name.lowercased()) < ($1.kind, $1.name.lowercased()) }
            saved = category
        }
        return saved
    }

    func deleteCategory(_ category: RemoteCategory) async {
        await run {
            try await api.deleteCategory(id: category.id)
            // The server also removed its rules and uncategorized its transactions.
            (transactions, categories, rules) = (try await api.transactions(from: calendar.date(byAdding: .month, value: -3, to: monthStart)),
                                                 try await api.categories(), try await api.rules())
        }
    }

    // MARK: Rules

    func preview(_ conditions: [RuleCondition]) async -> RulePreview? {
        try? await api.previewRule(conditions)
    }

    /// Saves a rule; when `applyToExisting`, reloads transactions so the new categories show.
    func saveRule(id: String?, _ draft: RuleDraft) async -> RemoteRule? {
        var saved: RemoteRule?
        await run {
            let rule = if let id { try await api.updateRule(id: id, draft) } else { try await api.createRule(draft) }
            rules = try await api.rules()
            if draft.applyToExisting {
                transactions = try await api.transactions(from: calendar.date(byAdding: .month, value: -3, to: monthStart))
            }
            saved = rule
        }
        return saved
    }

    func deleteRule(_ rule: RemoteRule) async {
        await run {
            try await api.deleteRule(id: rule.id)
            rules.removeAll { $0.id == rule.id }
        }
    }

    // MARK: Helpers

    @discardableResult
    private func run(_ work: () async throws -> Void) async -> Bool {
        do {
            try await work()
            errorMessage = nil
            return true
        } catch {
            errorMessage = error.localizedDescription
            return false
        }
    }
}
