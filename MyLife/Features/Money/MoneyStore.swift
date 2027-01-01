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
    /// nil until it has been read from the server (never save over a plan that wasn't).
    private(set) var plan: MoneyPlan?
    /// nil until read, like the plan.
    private(set) var projects: [Project]?
    /// Projects exist but couldn't be read: the plan's figures leave them out.
    private(set) var projectsFailed = false
    /// Everything paid from projects, also what's older than the loaded movements.
    private var projectHistory: [RemoteTransaction] = []
    /// Older movements, only for the plan's estimates (not in any list).
    private var planHistory: [RemoteTransaction]?
    private(set) var wallets: [Wallet] = []
    /// Balance updates of every wallet, newest first.
    private(set) var adjustments: [WalletAdjustment] = []
    private(set) var people: [Person] = []
    private(set) var debts: [Debt] = []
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
        let items = transactions.filter {
            filter.matches($0, calendar: calendar)
                && (filter.walletIds.isEmpty || filter.walletIds.contains(walletId(for: $0) ?? MoneyFilter.noWallet))
        }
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
    var needsReview: [RemoteTransaction] { transactions.filter { $0.isMissingAmount || !$0.parsed } }
    var needsReviewCount: Int { needsReview.count }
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
        // Messages kept on the phone during an outage go in before reloading.
        await PendingReports.shared.flush(eventRepository: eventRepository)
        do {
            async let txs = api.transactions(from: loadedFrom, limit: 5000)
            async let cats = api.categories()
            async let rls = api.rules()
            async let dups = api.duplicates()
            async let sets = api.moneySettings()
            async let fixed = api.fixedExpenses()
            async let wals = api.wallets()
            (transactions, categories, rules, duplicateGroups) = try await (txs, cats, rls, dups)
            (settings, fixedExpenses, wallets) = try await (sets, fixed, wals)
            errorMessage = nil
            // Balances count every movement since each wallet's last check-in: load that far back.
            if let current = loadedFrom, let oldest = wallets.compactMap(\.balance?.at).min(), oldest < current {
                loadedFrom = calendar.date(byAdding: .day, value: -1, to: calendar.startOfDay(for: oldest))
                transactions = try await api.transactions(from: loadedFrom, limit: 5000)
            }
            await loadLedgerExtras()
            await loadPlan()
            MoneyAlerts.shared.markSeen(self)
            if let eventRepository {
                _ = try? TransactionEventRecorder.record(transactions, in: eventRepository)
                try? TransactionEventRecorder.prune(keeping: transactions, since: loadedFrom, in: eventRepository)
            }
            // Spending changed: the daily-budget habit and the widgets may change too.
            Task { await AutoHabitEngine.shared.sync() }
            WidgetSync.shared.refreshSoon()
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
            offerUndo(Removal(id: transaction.id, message: tr("Deleted “\(transaction.title)”")))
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
            offerUndo(Removal(id: draggedId, message: tr("Merged “\(dragged.title)” into “\(target.title)”")))
        }
    }

    func recentlyDeleted() async -> [RemoteTransaction] {
        (try? await api.recentlyDeleted()) ?? []
    }

    func restore(_ transaction: RemoteTransaction) async {
        await run {
            _ = try await api.restoreTransaction(id: transaction.id)
            await load()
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

    // MARK: Plan

    /// Apart from the rest: Money still opens if the plan can't be read.
    private func loadPlan() async {
        try? await loadProjects()
        if let saved = try? await api.moneyPlan() { plan = saved }
        guard planHistory == nil else { return }
        let from = budgetCalendar.period(after: currentPeriod, by: -7).start
        guard let loadedFrom, from < loadedFrom else { return }
        planHistory = try? await api.transactions(from: from, limit: 5000)
    }

    private func loadProjects() async throws {
        do {
            async let all = api.projects()
            async let paid = api.projectTransactions()
            (projects, projectHistory) = try await (all, paid)
            projectsFailed = false
        } catch APIError.status(404, _) {
            projects = nil  // a server without projects yet
            projectsFailed = false
        } catch {
            projectsFailed = projects == nil
            throw error
        }
    }

    func project(id: String?) -> Project? {
        guard let id else { return nil }
        return projects?.first { $0.id == id }
    }

    /// What a project paid (and got back), newest first.
    func movements(of project: Project) -> [RemoteTransaction] {
        projectMovements.filter { $0.projectId == project.id }.sorted { $0.date > $1.date }
    }

    private var projectMovements: [RemoteTransaction] {
        let older = projectHistory.filter { t in loadedFrom.map { t.date < $0 } ?? false }
        return older + transactions.filter { $0.projectId != nil }
    }

    func saveProject(_ project: Project) async -> Bool {
        await run {
            let saved = try await api.saveProject(project)
            var all = projects ?? []
            if let i = all.firstIndex(where: { $0.id == saved.id }) { all[i] = saved } else { all.append(saved) }
            projects = all
            MoneyAlerts.shared.markSeen(self)
        }
    }

    func deleteProject(_ project: Project) async -> Bool {
        await run {
            try await api.deleteProject(id: project.id)
            projects?.removeAll { $0.id == project.id }
            await load()  // its movements were unlinked on the server
        }
    }

    @discardableResult
    func savePlan(_ new: MoneyPlan) async -> Bool {
        await run {
            plan = try await api.saveMoneyPlan(new)
            MoneyAlerts.shared.markSeen(self)
        }
    }

    /// Only what the plan needs, for an alert while the app is in the background.
    func loadForPlan() async -> Bool {
        await run {
            // Seven periods of at most two months, however the cuts were moved.
            let from = calendar.date(byAdding: .month, value: -8, to: Date())
            async let txs = api.transactions(from: from, limit: 5000)
            async let cats = api.categories()
            async let sets = api.moneySettings()
            async let fixed = api.fixedExpenses()
            async let saved = api.moneyPlan()
            (transactions, categories, settings) = try await (txs, cats, sets)
            (fixedExpenses, plan) = try await (fixed, saved)
            // Without them the money left would look bigger than it is: no alert is better.
            try await loadProjects()
            loadedFrom = from
        }
    }

    func alertCheck() -> PlanAlertCheck? {
        guard plan != nil else { return nil }
        let period = currentPeriod
        return PlanAlertCheck(summary: planMath.summary(period, now: Date()), period: period.key,
                              categoryName: { self.category(id: $0)?.name ?? tr("a category") }, money: PlanText.money, muted: AppSettings.mutedAlerts)
    }

    /// Earnings: anything in an income category, or a bank pay notice not sorted yet.
    func isPay(_ t: RemoteTransaction) -> Bool {
        guard !t.isOutgoing, t.counts, t.transferWalletId == nil, t.projectId == nil, Self.isPesos(t) else { return false }
        if let category = category(id: t.categoryId) { return category.kind == "income" }
        return t.kind == "income" || t.parser == "bancolombia.international_in"
    }

    /// Money received that nobody has said what it is: it could be pay, a refund or a friend.
    func unsortedIncome(in period: BudgetPeriod) -> [RemoteTransaction] {
        transactions.filter { !$0.isOutgoing && $0.counts && $0.categoryId == nil && $0.transferWalletId == nil && $0.projectId == nil && Self.isPesos($0) && !isPay($0)
            && $0.date >= period.start && $0.date < period.end }
    }

    static func isPesos(_ t: RemoteTransaction) -> Bool { (t.currency ?? "COP") == "COP" }

    /// Moves between your own wallets (like paying the card) are neither spending nor income.
    var planMath: PlanMath {
        let older = (planHistory ?? []).filter { t in loadedFrom.map { t.date < $0 } ?? false }
        let cards = Set(wallets.filter(\.isCredit).map(\.id))
        func movement(_ t: RemoteTransaction) -> PlanMovement? {
            guard t.counts, t.transferWalletId == nil, Self.isPesos(t), let minor = t.amountMinor else { return nil }
            return PlanMovement(date: t.date, minor: minor, isOut: t.isOutgoing, categoryId: t.categoryId, isPay: isPay(t),
                                fixedId: t.projectId == nil ? t.fixedExpenseId : nil, projectId: t.projectId,
                                onCard: walletId(for: t).map(cards.contains) ?? false)
        }
        return PlanMath(calendar: budgetCalendar, movements: (older + transactions).compactMap(movement), incomeMinor: plan?.incomeMinor, earlyDays: plan?.earlyDays ?? 4,
                        budgets: Dictionary((plan?.budgets ?? []).map { ($0.categoryId, $0.amountMinor) }, uniquingKeysWith: { a, _ in a }),
                        fixed: Dictionary(fixedExpenses.filter(\.active).map { ($0.id, $0.amountMinor) }, uniquingKeysWith: { a, _ in a }),
                        projects: projects ?? [], projectMovements: projectMovements.compactMap(movement))
    }

    /// Movements of `period` the plan can't count: no amount yet, or in another currency.
    func leftOut(of period: BudgetPeriod) -> Int {
        transactions.filter { $0.date >= period.start && $0.date < period.end && !$0.excluded && ($0.isMissingAmount || !Self.isPesos($0)) }.count
    }

    // MARK: Wallets

    /// The wallet a transaction belongs to: chosen by hand, else cash for entries made
    /// by hand, else the wallet whose sources match it (a card or SMS sender beats a
    /// whole bank, so "Occidente credit card" wins over "Occidente").
    func walletId(for t: RemoteTransaction) -> String? {
        if let id = t.walletId, wallets.contains(where: { $0.id == id }) { return id }
        if t.isManual { return wallets.first(where: \.isCash)?.id }
        var best: (score: Int, id: String)?
        for wallet in wallets where !wallet.isCash {
            for source in wallet.sources {
                let score: Int
                switch source.field {
                case .instrumentLast4: score = t.instrumentLast4.map { $0.hasSuffix(source.value.suffix(4)) } == true ? 2 : 0
                case .sender: score = t.sender == source.value ? 2 : 0
                case .institution: score = t.institution?.caseInsensitiveCompare(source.value) == .orderedSame ? 1 : 0
                }
                if score > (best?.score ?? 0) { best = (score, wallet.id) }
            }
        }
        return best?.id
    }

    func wallet(id: String?) -> Wallet? {
        guard let id else { return nil }
        return wallets.first { $0.id == id }
    }

    struct DetectedSource: Identifiable, Hashable {
        let source: Wallet.Source
        let institution: String?
        let count: Int
        let lastSeen: Date
        var id: String { "\(source.field.rawValue):\(source.value)" }
    }

    /// Banks, cards/accounts and SMS senders seen in the loaded bank messages,
    /// with how many messages and when the last one arrived.
    var detectedSources: [DetectedSource] {
        var acc: [Wallet.Source: (inst: String?, count: Int, last: Date)] = [:]
        func add(_ s: Wallet.Source, _ inst: String?, _ date: Date) {
            let cur = acc[s] ?? (inst, 0, .distantPast)
            acc[s] = (cur.inst ?? inst, cur.count + 1, max(cur.last, date))
        }
        for t in transactions where !t.isManual {
            if let inst = t.institution { add(.init(field: .institution, value: inst), inst, t.receivedAt) }
            if let last4 = t.instrumentLast4 { add(.init(field: .instrumentLast4, value: String(last4.suffix(4))), t.institution, t.receivedAt) }
            if let sender = t.sender { add(.init(field: .sender, value: sender), t.institution, t.receivedAt) }
        }
        return acc.map { DetectedSource(source: $0.key, institution: $0.value.inst, count: $0.value.count, lastSeen: $0.value.last) }
            .sorted { ($0.source.field.rawValue, -$0.count) < ($1.source.field.rawValue, -$1.count) }
    }

    func saveWallet(id: String?, _ draft: WalletDraft) async -> Bool {
        await run {
            let saved = try await api.saveWallet(id: id, draft)
            replaceWallet(saved)
        }
    }

    func deleteWallet(_ wallet: Wallet) async {
        await run {
            try await api.deleteWallet(id: wallet.id)
            await load()
        }
    }

    /// Balance updates, people and debts: a failure here shouldn't hide the movements.
    private func loadLedgerExtras() async {
        do {
            async let adj = api.walletAdjustments()
            async let ppl = api.people()
            async let dbt = api.debts()
            (adjustments, people, debts) = try await (adj, ppl, dbt)
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    // MARK: Balances

    func ledgerItem(_ t: RemoteTransaction) -> WalletLedger.Item? {
        guard let minor = t.amountMinor else { return nil }
        return WalletLedger.Item(id: t.id, date: t.date, amountMinor: minor, isOutgoing: t.isOutgoing,
                                 walletId: walletId(for: t), transferWalletId: t.transferWalletId)
    }

    /// Balance now (credit available, for a card), or nil before the first check-in.
    func ledger(for wallet: Wallet) -> WalletLedger.State? {
        guard let b = wallet.balance else { return nil }
        return WalletLedger.state(walletId: wallet.id, anchorMinor: b.amountMinor, anchorAt: b.at, items: transactions.compactMap(ledgerItem))
    }

    func cycle(for wallet: Wallet, now: Date = Date()) -> WalletLedger.Cycle? {
        guard wallet.isCredit, let cutoff = wallet.cutoffDay else { return nil }
        return WalletLedger.cycle(cutoffDay: cutoff, dueDay: wallet.dueDay, now: now, calendar: calendar)
    }

    /// Card purchases (minus refunds) between two dates; transfers like paying the card don't count.
    func cardSpending(_ wallet: Wallet, from: Date, to: Date) -> Decimal {
        transactions.filter { $0.date >= from && $0.date < to && walletId(for: $0) == wallet.id && $0.transferWalletId == nil }
            .reduce(Decimal(0)) { $0 + ($1.isOutgoing ? 1 : -1) * ($1.amount ?? 0) }
    }

    /// "yyyy-MM-dd" ↔ the start of that day here.
    func statementDay(_ text: String) -> Date? {
        let p = text.split(separator: "-").compactMap { Int($0) }
        return p.count == 3 ? calendar.date(from: DateComponents(year: p[0], month: p[1], day: p[2])) : nil
    }

    func statementText(_ day: Date) -> String {
        let c = calendar.dateComponents([.year, .month, .day], from: day)
        return String(format: "%04d-%02d-%02d", c.year ?? 0, c.month ?? 0, c.day ?? 0)
    }

    /// Cutoffs since the card's saved statement: 0 while it's the latest one.
    private func cyclesSinceStatement(_ statement: Wallet.Statement, _ cycle: WalletLedger.Cycle) -> Int {
        guard let cutoff = statementDay(statement.cutoff), let closed = calendar.date(byAdding: .day, value: 1, to: cutoff) else { return 0 }
        return max(calendar.dateComponents([.month], from: closed, to: cycle.lastCutoff).month ?? 0, 0)
    }

    /// The statement to pay now, when the last one is saved: what it asks for and what was paid since it closed.
    struct CardDue {
        let amountMinor: Int
        let paidMinor: Int
        let by: Date?
        var leftMinor: Int { max(amountMinor - paidMinor, 0) }
    }

    func cardDue(for wallet: Wallet, now: Date = Date()) -> CardDue? {
        guard let cycle = cycle(for: wallet, now: now), let s = wallet.statement, cyclesSinceStatement(s, cycle) == 0 else { return nil }
        let paid = transactions.filter { $0.transferWalletId == wallet.id && $0.isOutgoing && $0.date >= cycle.lastCutoff }.reduce(0) { $0 + ($1.amountMinor ?? 0) }
        return CardDue(amountMinor: s.paymentMinor, paidMinor: paid, by: s.due.flatMap(statementDay) ?? cycle.due)
    }

    /// The payment the next statement will probably ask for.
    func cardEstimate(for wallet: Wallet, now: Date = Date()) -> CardEstimate? {
        guard let cycle = cycle(for: wallet, now: now), let previous = calendar.date(byAdding: .month, value: -1, to: cycle.lastCutoff) else { return nil }
        func minor(_ from: Date, _ to: Date) -> Int { NSDecimalNumber(decimal: cardSpending(wallet, from: from, to: to) * 100).intValue }
        var input = CardEstimate.Input(cycleStart: cycle.lastCutoff, cycleEnd: cycle.nextCutoff, now: now,
                                       spentThisCycle: minor(cycle.lastCutoff, cycle.nextCutoff), spentLastCycle: minor(previous, cycle.lastCutoff),
                                       interestRate: wallet.interestRate ?? 0, fees: wallet.monthlyFeesMinor ?? 0)
        if let s = wallet.statement {
            input.deferred = s.deferredMinor
            input.installments = s.installmentsMinor
            input.cyclesSinceStatement = cyclesSinceStatement(s, cycle)
        }
        return CardEstimate(input)
    }

    /// When the next statement will have to be paid.
    func nextCardDue(for wallet: Wallet, now: Date = Date()) -> Date? {
        cycle(for: wallet, now: now).flatMap { cycle(for: wallet, now: $0.nextCutoff)?.due }
    }

    /// What's left of the period's income after paying the cards (nil without cards or income).
    func cash(in period: BudgetPeriod, now: Date = Date()) -> PlanMath.Cash? {
        let credit = wallets.filter(\.isCredit)
        guard !credit.isEmpty, plan != nil else { return nil }
        func inside(_ date: Date?) -> Bool { date.map { $0 >= period.start && $0 < period.end } ?? false }
        var payments: [CardPayment] = [], missing: [String] = []
        for card in credit {
            let paid = transactions.filter { $0.transferWalletId == card.id && $0.isOutgoing && $0.counts && inside($0.date) }.reduce(0) { $0 + ($1.amountMinor ?? 0) }
            let statementDue = card.statement?.due.flatMap(statementDay)
            if let statement = card.statement, inside(statementDue) {
                payments.append(CardPayment(name: card.name, minor: max(statement.paymentMinor, paid), by: statementDue))
            } else if let next = nextCardDue(for: card, now: now), inside(next), let estimate = cardEstimate(for: card, now: now) {
                // The higher figure: better to have some left over than to fall short.
                payments.append(CardPayment(name: card.name, minor: max(estimate.high, paid), by: next, isEstimate: true))
            } else if paid > 0 {
                payments.append(CardPayment(name: card.name, minor: paid, by: nil))
            } else if inside(cycle(for: card, now: now)?.due) {
                missing.append(card.name)
            }
        }
        return planMath.cash(period, now: now, cards: payments, missing: missing)
    }

    func adjustments(for wallet: Wallet) -> [WalletAdjustment] {
        adjustments.filter { $0.walletId == wallet.id }
    }

    /// Interest and fees: how much less credit there was than expected at each update.
    struct InterestMonth: Identifiable {
        let month: Date
        let amount: Decimal
        var id: Date { month }
    }

    func interestByMonth(_ wallet: Wallet? = nil) -> [InterestMonth] {
        let creditIds = Set(wallets.filter(\.isCredit).map(\.id))
        let charges = adjustments.filter { creditIds.contains($0.walletId) && (wallet == nil || $0.walletId == wallet?.id) && ($0.differenceMinor ?? 0) < 0 }
        let byMonth = Dictionary(grouping: charges) { calendar.dateInterval(of: .month, for: $0.at)!.start }
        return byMonth.map { InterestMonth(month: $0.key, amount: -$0.value.reduce(Decimal(0)) { $0 + ($1.difference ?? 0) }) }
            .sorted { $0.month < $1.month }
    }

    /// "There's this much now": records how far it was from what the app expected.
    @discardableResult
    func checkIn(_ wallet: Wallet, amountMinor: Int) async -> Bool {
        let expected = ledger(for: wallet)?.currentMinor
        return await run {
            let saved = try await api.checkIn(walletId: wallet.id, amountMinor: amountMinor, expectedMinor: expected)
            replaceWallet(saved)
            adjustments = try await api.walletAdjustments()
        }
    }

    func undoCheckIn(_ adjustment: WalletAdjustment) async {
        await run {
            let saved = try await api.undoCheckIn(walletId: adjustment.walletId, adjustmentId: adjustment.id)
            replaceWallet(saved)
            adjustments = try await api.walletAdjustments()
        }
    }

    private func replaceWallet(_ saved: Wallet) {
        if let i = wallets.firstIndex(where: { $0.id == saved.id }) { wallets[i] = saved } else { wallets.append(saved) }
    }

    /// Money out that looks like paying a credit card: paid from another wallet,
    /// mentions a card, or its amount matches what the card owes.
    func looksLikeCardPayment(_ t: RemoteTransaction) -> Wallet? {
        guard t.isOutgoing, t.transferWalletId == nil, t.amountMinor != nil else { return nil }
        let cards = wallets.filter { $0.isCredit && $0.id != walletId(for: t) }
        guard !cards.isEmpty else { return nil }
        let text = [t.merchant, t.body, t.counterpartyAccount].compactMap { $0 }.joined(separator: " ").lowercased()
        let mentionsCard = ["tarjeta", "tc ", "t.cred", "credito", "crédito", "pago tc", "visa", "mastercard"].contains { text.contains($0) }
        for card in cards {
            let lastFours = card.sources.filter { $0.field == .instrumentLast4 }.map { String($0.value.suffix(4)) }
            if lastFours.contains(where: { text.contains($0) }) { return card }
        }
        return mentionsCard && t.kind != "purchase" ? cards.first : nil
    }

    // MARK: Fixed expenses

    /// A fixed expense in one period: every linked movement adds up against its
    /// budget (one rent payment, or several fill-ups toward a fuel budget).
    struct FixedStatus: Identifiable {
        let expense: FixedExpense
        let payments: [RemoteTransaction]
        var id: String { expense.id }
        var spent: Decimal { payments.filter { !$0.excluded }.reduce(0) { $0 + ($1.amount ?? 0) } }
        var remaining: Decimal { max(expense.amount - spent, 0) }
        var progress: Double { expense.amount > 0 ? NSDecimalNumber(decimal: spent / expense.amount).doubleValue : 0 }
        /// Reached its budget (rent paid, fuel budget used up).
        var isComplete: Bool { spent >= expense.amount }
        var isOver: Bool { spent > expense.amount }
        var overBy: Decimal { max(spent - expense.amount, 0) }
    }

    /// Each active fixed expense with the transactions that paid it in `period`.
    func fixedStatus(in period: BudgetPeriod) -> [FixedStatus] {
        fixedExpenses.filter(\.active).map { expense in
            FixedStatus(expense: expense, payments: transactions.filter {
                $0.fixedExpenseId == expense.id && $0.date >= period.start && $0.date < period.end
            })
        }
        .sorted { ($0.isComplete ? 1 : 0, $0.expense.dueDay ?? 32) < ($1.isComplete ? 1 : 0, $1.expense.dueDay ?? 32) }
    }

    /// Rules that send their movements to this fixed expense.
    func rules(paying expense: FixedExpense) -> [RemoteRule] {
        rules.filter { $0.fixedExpenseId == expense.id }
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

    // MARK: People & debts

    func person(id: String?) -> Person? {
        guard let id else { return nil }
        return people.first { $0.id == id }
    }

    func debts(of person: Person) -> [Debt] {
        debts.filter { $0.personId == person.id }
    }

    /// What a person owes you minus what you owe them (open debts only).
    func net(for person: Person) -> Decimal {
        debts(of: person).reduce(Decimal(0)) { $0 + ($1.direction == .owedToMe ? $1.remaining : -$1.remaining) }
    }

    var totalOwedToMe: Decimal { debts.filter { $0.direction == .owedToMe }.reduce(0) { $0 + $1.remaining } }
    var totalIOwe: Decimal { debts.filter { $0.direction == .iOwe }.reduce(0) { $0 + $1.remaining } }

    /// Debts that came from this transaction, and payments it carried.
    func debts(for t: RemoteTransaction) -> (shares: [Debt], payments: [(debt: Debt, payment: DebtPayment)]) {
        let shares = debts.filter { $0.transactionId == t.id }
        let payments = debts.flatMap { d in d.payments.filter { $0.transactionId == t.id }.map { (d, $0) } }
        return (shares, payments)
    }

    /// Money in from someone who owes you (or out to someone you owe) whose
    /// amount matches a debt or everything they owe, not linked yet.
    func suggestedPayer(for t: RemoteTransaction) -> Person? {
        guard let minor = t.amountMinor, debts(for: t).payments.isEmpty, debts(for: t).shares.isEmpty else { return nil }
        let direction: Debt.Direction = t.isOutgoing ? .iOwe : .owedToMe
        return people.first { p in
            let open = debts(of: p).filter { $0.direction == direction && !$0.settled }
            return open.contains { $0.remainingMinor == minor } || (!open.isEmpty && open.reduce(0) { $0 + $1.remainingMinor } == minor)
        }
    }

    @discardableResult
    func savePerson(id: String?, name: String, emoji: String?, color: String) async -> Person? {
        var saved: Person?
        await run {
            let p = try await api.savePerson(id: id, name: name, emoji: emoji, color: color)
            people.removeAll { $0.id == p.id }
            people.append(p)
            people.sort { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
            saved = p
        }
        return saved
    }

    func deletePerson(_ person: Person) async {
        await run {
            try await api.deletePerson(id: person.id)
            people.removeAll { $0.id == person.id }
            debts.removeAll { $0.personId == person.id }
        }
    }

    @discardableResult
    func createDebt(_ draft: DebtDraft) async -> Bool {
        await run { debts.insert(try await api.createDebt(draft), at: 0) }
    }

    @discardableResult
    func split(_ t: RemoteTransaction, direction: Debt.Direction, description: String, shares: [(personId: String, amountMinor: Int)]) async -> Bool {
        await run { debts.insert(contentsOf: try await api.split(transactionId: t.id, direction: direction, description: description, shares: shares), at: 0) }
    }

    @discardableResult
    func updateDebt(_ debt: Debt, description: String, amountMinor: Int, note: String?) async -> Bool {
        await run { replaceDebt(try await api.updateDebt(id: debt.id, description: description, amountMinor: amountMinor, note: note)) }
    }

    func deleteDebt(_ debt: Debt) async {
        await run {
            try await api.deleteDebt(id: debt.id)
            debts.removeAll { $0.id == debt.id }
        }
    }

    @discardableResult
    func addPayment(to debt: Debt, amountMinor: Int, transaction: RemoteTransaction?, at: Date, note: String?) async -> Bool {
        await run {
            replaceDebt(try await api.addDebtPayment(debtId: debt.id, amountMinor: amountMinor, transactionId: transaction?.id, at: at, note: note))
            if transaction != nil { try await refreshTransaction(transaction) }
        }
    }

    func removePayment(_ payment: DebtPayment, from debt: Debt) async {
        await run { replaceDebt(try await api.removeDebtPayment(debtId: debt.id, paymentId: payment.id)) }
    }

    /// Spreads one payment over a person's open debts. Returns what was left over (paid more than owed).
    func settle(_ person: Person, direction: Debt.Direction, amountMinor: Int, transaction: RemoteTransaction?, at: Date) async -> Int? {
        var leftover: Int?
        await run {
            let result = try await api.settle(personId: person.id, direction: direction, amountMinor: amountMinor, transactionId: transaction?.id, at: at)
            result.debts.forEach(replaceDebt)
            leftover = result.leftoverMinor
            if transaction != nil { try await refreshTransaction(transaction) }
        }
        return leftover
    }

    private func replaceDebt(_ d: Debt) {
        if let i = debts.firstIndex(where: { $0.id == d.id }) { debts[i] = d } else { debts.insert(d, at: 0) }
    }

    /// A repayment linked to a transaction leaves it out of income on the server: pick that up.
    private func refreshTransaction(_ t: RemoteTransaction?) async throws {
        guard let t, !t.isOutgoing else { return }
        let fresh = try await api.update(id: t.id, TransactionEdit(excluded: true))
        replace(fresh)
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
            plan = try await api.moneyPlan()  // its budget went with it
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
