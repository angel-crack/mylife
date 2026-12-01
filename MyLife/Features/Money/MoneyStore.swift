//
//  MoneyStore.swift
//  MyLife
//
//  Transactions, categories and rules from the API, shared by every Money
//  screen so an edit in one place shows up everywhere.
//

import Foundation
import Observation

struct Removal: Equatable {
    let id: String
    let message: String
}

/// "15.000", "15,000.50", "15000" → minor units, the same way the server reads bank amounts.
enum AmountInput {
    static func minorUnits(_ text: String) -> Int? {
        let s = text.filter { $0.isNumber || $0 == "." || $0 == "," }
        guard let lastDigit = s.last, lastDigit.isNumber else { return nil }
        let separators = s.indices.filter { s[$0] == "." || s[$0] == "," }
        var whole = s, cents = "00"
        if let last = separators.last {
            let tail = s[s.index(after: last)...]
            if tail.count <= 2 {
                whole = String(s[..<last])
                cents = String(tail).padding(toLength: 2, withPad: "0", startingAt: 0)
            }
        }
        let digits = whole.filter(\.isNumber)
        guard let units = Int(digits.isEmpty ? "0" : digits), let c = Int(cents) else { return nil }
        let value = units * 100 + c
        return value > 0 ? value : nil
    }
}

@Observable
final class MoneyStore {
    private(set) var transactions: [RemoteTransaction] = []
    private(set) var categories: [RemoteCategory] = []
    private(set) var rules: [RemoteRule] = []
    private(set) var duplicateGroups: [DuplicateGroup] = []
    private(set) var settings = MoneySettings()
    private(set) var fixedExpenses: [FixedExpense] = []
    /// The last delete or merge, offered for undo for a few seconds.
    private(set) var lastRemoval: Removal?
    private(set) var isLoading = false
    var errorMessage: String?
    /// Earliest date loaded from the server (nil = everything). Grows when a filter asks for older data.
    private(set) var loadedFrom: Date?

    private let api: MyLifeAPI
    private let eventRepository: EventRepository?
    private let calendar: Calendar

    init(api: MyLifeAPI = .shared, eventRepository: EventRepository?, calendar: Calendar = .current) {
        self.api = api
        self.eventRepository = eventRepository
        self.calendar = calendar
        let monthStart = calendar.dateInterval(of: .month, for: Date())?.start ?? Date()
        loadedFrom = calendar.date(byAdding: .month, value: -3, to: monthStart)
    }

    /// Makes sure transactions for `period` are loaded (fetches older ones if needed).
    func ensureLoaded(_ period: MoneyPeriod) async {
        let from = period.bounds(calendar: calendar).from
        guard let current = loadedFrom else { return }  // everything is loaded
        if let from, from >= current { return }
        loadedFrom = from.map { calendar.date(byAdding: .day, value: -1, to: $0)! }
        await load()
    }

    // MARK: Filtering

    func filtered(_ filter: MoneyFilter) -> [RemoteTransaction] {
        let items = transactions.filter { filter.matches($0, calendar: calendar) }
        return items.sorted { filter.newestFirst ? $0.date > $1.date : $0.date < $1.date }
    }

    /// Movements grouped by local day, in the filter's order.
    func days(_ items: [RemoteTransaction], newestFirst: Bool) -> [(day: Date, items: [RemoteTransaction])] {
        Dictionary(grouping: items, by: { calendar.startOfDay(for: $0.date) })
            .map { ($0.key, $0.value.sorted { newestFirst ? $0.date > $1.date : $0.date < $1.date }) }
            .sorted { newestFirst ? $0.day > $1.day : $0.day < $1.day }
    }

    /// Banks present in the loaded transactions (for the filter), "Cash" included.
    var institutions: [String] {
        Set(transactions.map { $0.institution ?? "Other" }).sorted()
    }

    // MARK: Derived

    /// Recognized messages still missing something: no amount, or not recognized at all.
    var needsReviewCount: Int { transactions.filter { $0.isMissingAmount || !$0.parsed }.count }
    var uncategorizedCount: Int { transactions.filter { $0.categoryId == nil && !$0.isMissingAmount }.count }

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
            async let txs = api.transactions(from: loadedFrom, limit: 5000)
            async let cats = api.categories()
            async let rls = api.rules()
            async let dups = api.duplicates()
            async let sets = api.moneySettings()
            async let fixed = api.fixedExpenses()
            (transactions, categories, rules, duplicateGroups) = try await (txs, cats, rls, dups)
            (settings, fixedExpenses) = try await (sets, fixed)
            errorMessage = nil
            if let eventRepository {
                _ = try? TransactionEventRecorder.record(transactions, in: eventRepository)
                try? TransactionEventRecorder.prune(keeping: transactions, since: loadedFrom, in: eventRepository)
            }
            // Spending changed: the daily-budget habit may change too.
            Task { await AutoHabitEngine.shared.sync() }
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
            transactions = try await api.transactions(from: loadedFrom, limit: 5000)
            if let eventRepository { _ = try? TransactionEventRecorder.record(transactions, in: eventRepository) }
        }
        return updated
    }

    private func replace(_ updated: RemoteTransaction) {
        if let i = transactions.firstIndex(where: { $0.id == updated.id }) { transactions[i] = updated }
    }

    // MARK: Hand entries

    func createManual(_ draft: ManualDraft) async -> Bool {
        await run {
            let created = try await api.createManual(draft)
            transactions.insert(created, at: 0)
            if let eventRepository { _ = try? TransactionEventRecorder.record([created], in: eventRepository) }
        }
    }

    // MARK: Delete, merge, undo

    func delete(_ transaction: RemoteTransaction) async {
        await run {
            try await api.deleteTransaction(id: transaction.id)
            transactions.removeAll { $0.id == transaction.id }
            if let eventRepository { try? TransactionEventRecorder.remove(transactionId: transaction.id, in: eventRepository) }
            try await refreshDuplicates()
            offerUndo(Removal(id: transaction.id, message: "Deleted “\(transaction.title)”"))
        }
    }

    /// Drag-and-drop: `dragged` disappears into `target`.
    func merge(_ draggedId: String, into target: RemoteTransaction) async {
        guard draggedId != target.id, let dragged = transaction(id: draggedId) else { return }
        await run {
            let result = try await api.merge(id: draggedId, into: target.id)
            transactions.removeAll { $0.id == draggedId }
            if let eventRepository { try? TransactionEventRecorder.remove(transactionId: draggedId, in: eventRepository) }
            replace(result.kept)
            try await refreshDuplicates()
            offerUndo(Removal(id: draggedId, message: "Merged “\(dragged.title)” into “\(target.title)”"))
        }
    }

    func undoLastRemoval() async {
        guard let removal = lastRemoval else { return }
        lastRemoval = nil
        await run {
            _ = try await api.restoreTransaction(id: removal.id)
            await load()
        }
    }

    private func offerUndo(_ removal: Removal) {
        lastRemoval = removal
        Task {
            try? await Task.sleep(for: .seconds(6))
            if lastRemoval == removal { lastRemoval = nil }
        }
    }

    // MARK: Duplicates

    func refreshDuplicates() async throws {
        duplicateGroups = try await api.duplicates()
    }

    /// Looks for possible duplicates among stored transactions. Returns how many groups there are.
    func scanDuplicates() async -> Int? {
        var groups: Int?
        await run {
            groups = try await api.scanDuplicates()
            await load()
        }
        return groups
    }

    /// Keep one of the group (others removed) or `nil` for "not duplicates".
    func resolve(_ group: DuplicateGroup, keep: RemoteTransaction?) async {
        await run {
            _ = try await api.resolveDuplicates(group: group.group, keepId: keep?.id)
            await load()
        }
    }

    func duplicateGroup(for transaction: RemoteTransaction) -> DuplicateGroup? {
        guard let group = transaction.dupGroup else { return nil }
        return duplicateGroups.first { $0.group == group }
    }

    // MARK: Periods

    var budgetCalendar: BudgetCalendar { BudgetCalendar(settings: settings, calendar: calendar) }

    var currentPeriod: BudgetPeriod { budgetCalendar.period(containing: Date()) }

    @discardableResult
    func saveSettings(_ new: MoneySettings) async -> Bool {
        let previous = settings
        settings = new  // update right away; the timeline editor drags live
        let ok = await run { settings = try await api.saveMoneySettings(new) }
        if !ok { settings = previous }
        return ok
    }

    // MARK: Fixed expenses

    struct FixedStatus: Identifiable {
        let expense: FixedExpense
        let payments: [RemoteTransaction]
        var id: String { expense.id }
        var isPaid: Bool { !payments.isEmpty }
        var paidAmount: Decimal { payments.reduce(0) { $0 + ($1.amount ?? 0) } }
    }

    /// Each active fixed expense with the transactions that paid it in `period`.
    func fixedStatus(in period: BudgetPeriod) -> [FixedStatus] {
        fixedExpenses.filter(\.active).map { expense in
            FixedStatus(expense: expense, payments: transactions.filter {
                $0.fixedExpenseId == expense.id && $0.date >= period.start && $0.date < period.end
            })
        }
        .sorted { ($0.isPaid ? 1 : 0, $0.expense.dueDay ?? 32) < ($1.isPaid ? 1 : 0, $1.expense.dueDay ?? 32) }
    }

    func fixedExpense(id: String?) -> FixedExpense? {
        guard let id else { return nil }
        return fixedExpenses.first { $0.id == id }
    }

    func saveFixedExpense(id: String?, _ draft: FixedExpenseDraft) async -> Bool {
        await run {
            let saved = try await api.saveFixedExpense(id: id, draft)
            fixedExpenses.removeAll { $0.id == saved.id }
            fixedExpenses.append(saved)
            fixedExpenses.sort { ($0.dueDay ?? 32, $0.name) < ($1.dueDay ?? 32, $1.name) }
        }
    }

    func deleteFixedExpense(_ expense: FixedExpense) async {
        await run {
            try await api.deleteFixedExpense(id: expense.id)
            await load()  // rules and transactions were unlinked on the server
        }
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
            (transactions, categories, rules) = (try await api.transactions(from: loadedFrom, limit: 5000),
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
                transactions = try await api.transactions(from: loadedFrom, limit: 5000)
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
