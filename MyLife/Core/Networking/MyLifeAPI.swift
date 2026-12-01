//
//  MyLifeAPI.swift
//  MyLife
//
//  Client for https://life.negentropix.app (see backend/).
//

import Foundation

/// A transaction as the backend stores it. Unparsed ones (a bank message no
/// parser recognized yet) only carry the original text.
struct RemoteTransaction: Codable, Identifiable, Hashable {
    let id: String
    let source: String
    let sender: String?
    let body: String
    let receivedAt: Date
    let parsed: Bool
    let parser: String?
    let institution: String?
    let kind: String?
    let direction: String?
    let amountMinor: Int?
    let currency: String?
    let merchant: String?
    let merchantAlias: String?
    let instrumentType: String?
    let instrumentLast4: String?
    let counterpartyAccount: String?
    let occurredAt: Date?
    let needsAmount: Bool?
    let categoryId: String?
    let ruleId: String?
    let categorySource: String?
    let dupGroup: String?
    let dupStatus: String?
    let fixedExpenseId: String?
    let walletId: String?
    let note: String?
    let excluded: Bool
    let createdAt: Date

    var amount: Decimal? { amountMinor.map { Decimal($0) / 100 } }
    /// No amount yet: an unrecognized message, or one where the bank doesn't say (international transfer).
    var isMissingAmount: Bool { amountMinor == nil }
    var counts: Bool { amountMinor != nil && !excluded }
    var isSuspectedDuplicate: Bool { dupStatus == "suspected" && dupGroup != nil }
    var isManual: Bool { source == "manual" }
    var date: Date { occurredAt ?? receivedAt }
    var isOutgoing: Bool { direction != "in" }

    var title: String {
        if let merchantAlias { return merchantAlias }
        if let merchant { return merchant }
        switch kind {
        case "transfer_out": return counterpartyAccount.map { "Transfer to *\($0.suffix(4))" } ?? "Transfer"
        case "transfer_in": return parser == "bancolombia.international_in" ? "International transfer" : "Transfer received"
        case "income": return "Payment received"
        default: return parsed ? "Transaction" : "Needs review"
        }
    }

    var amountText: String? {
        guard let amount else { return nil }
        let text = amount.formatted(.currency(code: currency ?? "COP").precision(.fractionLength(0...2)))
        return isOutgoing ? "−\(text)" : "+\(text)"
    }

    var summary: String {
        guard let amountText else { return "\(title): open MyLife to add the amount." }
        return "\(amountText) · \(title)"
    }
}

struct RemoteCategory: Codable, Identifiable, Hashable {
    let id: String
    let name: String
    let icon: String
    let color: String
    let kind: String  // "expense" or "income"
}

struct CategoryDraft: Encodable {
    var name: String
    var icon: String
    var color: String
    var kind: String
}

struct RuleCondition: Codable, Hashable, Identifiable {
    enum Field: String, Codable, CaseIterable {
        case text, merchant, amount, body, sender, institution, kind, direction, counterpartyAccount, instrumentLast4

        var label: String {
            switch self {
            case .text: "Any text"
            case .amount: "Amount"
            case .merchant: "Merchant"
            case .body: "Message text"
            case .sender: "Sender"
            case .institution: "Bank"
            case .kind: "Type"
            case .direction: "Direction"
            case .counterpartyAccount: "Account / key"
            case .instrumentLast4: "Card / account ending"
            }
        }
    }

    enum Op: String, Codable, CaseIterable {
        case equals, contains, notContains, startsWith, greaterThan, lessThan

        var label: String {
            switch self {
            case .equals: "is"
            case .contains: "contains"
            case .notContains: "doesn't contain"
            case .startsWith: "starts with"
            case .greaterThan: "more than"
            case .lessThan: "less than"
            }
        }
    }

    /// Operations that make sense for a field (the server rejects the rest).
    static func ops(for field: Field) -> [Op] {
        field == .amount ? [.equals, .greaterThan, .lessThan] : [.contains, .equals, .startsWith, .notContains]
    }

    /// Example values for fields with a fixed vocabulary.
    var placeholder: String {
        switch field {
        case .amount: "50000"
        case .kind: "purchase, payment, transfer_out, transfer_in, income"
        case .direction: "out or in"
        case .institution: "Bancolombia"
        default: "Value"
        }
    }

    var id = UUID()
    var field: Field
    var op: Op
    var value: String

    enum CodingKeys: String, CodingKey { case field, op, value }
}

struct RemoteRule: Codable, Identifiable, Hashable {
    let id: String
    let name: String?
    let categoryId: String
    let conditions: [RuleCondition]
    let merchantAlias: String?
    let excluded: Bool?
    let fixedExpenseId: String?
    let priority: Int
    let applied: Int?

    var summary: String {
        conditions.map { "\($0.field.label) \($0.op.label) “\($0.value)”" }.joined(separator: " and ")
    }
}

struct RuleDraft: Encodable {
    var name: String?
    var categoryId: String
    var conditions: [RuleCondition]
    var merchantAlias: String?
    var excluded: Bool?
    var fixedExpenseId: String?
    var applyToExisting: Bool
}

/// How budget periods are cut: `startDay` of each month, plus single cuts moved
/// by hand (`overrides["2026-12"] = "2026-11-28"`).
struct MoneySettings: Codable, Equatable {
    var startDay: Int = 1
    var overrides: [String: String] = [:]
}

/// Where money lives: a bank (matched by its sources) or cash.
struct Wallet: Codable, Identifiable, Hashable {
    struct Source: Codable, Hashable {
        enum Field: String, Codable, CaseIterable { case institution, instrumentLast4, sender }
        var field: Field
        var value: String

        var label: String {
            switch field {
            case .institution: value
            case .instrumentLast4: "•••\(value.suffix(4))"
            case .sender: "SMS from \(value)"
            }
        }
    }

    let id: String
    var name: String
    var kind: String  // "bank" or "cash"
    var icon: String
    var color: String
    var sources: [Source]

    var isCash: Bool { kind == "cash" }
}

struct WalletDraft: Encodable {
    var name: String
    var kind: String
    var icon: String
    var color: String
    var sources: [Wallet.Source]
}

/// Something paid every period (rent, internet…).
struct FixedExpense: Codable, Identifiable, Hashable {
    let id: String
    var name: String
    var amountMinor: Int
    var categoryId: String?
    var dueDay: Int?
    var active: Bool

    var amount: Decimal { Decimal(amountMinor) / 100 }
}

struct FixedExpenseDraft: Encodable {
    var name: String
    var amountMinor: Int
    var categoryId: String?
    var dueDay: Int?
    var active: Bool

    enum CodingKeys: String, CodingKey { case name, amountMinor, categoryId, dueDay, active }

    /// Always sends categoryId/dueDay (null clears them when editing).
    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(name, forKey: .name)
        try c.encode(amountMinor, forKey: .amountMinor)
        try c.encode(categoryId, forKey: .categoryId)
        try c.encode(dueDay, forKey: .dueDay)
        try c.encode(active, forKey: .active)
    }
}

struct DuplicateGroup: Codable, Identifiable, Hashable {
    let group: String
    let transactions: [RemoteTransaction]
    var id: String { group }
}

struct MergeResult: Codable {
    let kept: RemoteTransaction
    let removed: RemoteTransaction
}

/// A movement entered by hand (cash).
struct ManualDraft: Encodable {
    var amountMinor: Int
    var direction: String
    var description: String
    var occurredAt: Date
    var categoryId: String?
    var note: String?
    var walletId: String?
}

struct SearchResult: Codable {
    let total: Int
    let transactions: [RemoteTransaction]
}

struct RulePreview: Codable {
    let matching: Int
    let changeable: Int
}

/// Fields a transaction edit can change. Only the ones set are sent.
struct TransactionEdit {
    enum Category { case set(String), clear }

    var category: Category?
    var merchantAlias: String??
    var note: String??
    var excluded: Bool?
    var amountMinor: Int?
    var direction: String?
    var occurredAt: Date?
    /// Only for entries made by hand.
    var description: String?
    /// Link to a fixed expense (.set) or unlink (.clear).
    var fixedExpense: Category?
    /// Put in a wallet by hand (.set) or back to matching by sources (.clear).
    var wallet: Category?

    var json: [String: Any] {
        var out: [String: Any] = [:]
        switch category {
        case .set(let id): out["categoryId"] = id
        case .clear: out["categoryId"] = NSNull()
        case nil: break
        }
        if let merchantAlias { out["merchantAlias"] = merchantAlias ?? NSNull() }
        if let note { out["note"] = note ?? NSNull() }
        if let excluded { out["excluded"] = excluded }
        if let amountMinor { out["amountMinor"] = amountMinor }
        if let direction { out["direction"] = direction }
        if let occurredAt { out["occurredAt"] = occurredAt.ISO8601Format() }
        if let description { out["description"] = description }
        switch fixedExpense {
        case .set(let id): out["fixedExpenseId"] = id
        case .clear: out["fixedExpenseId"] = NSNull()
        case nil: break
        }
        switch wallet {
        case .set(let id): out["walletId"] = id
        case .clear: out["walletId"] = NSNull()
        case nil: break
        }
        return out
    }
}

struct IngestResult: Codable {
    let duplicate: Bool
    /// Set when the message wasn't stored ("verification code", "not a transaction").
    let ignored: String?
    let transaction: RemoteTransaction?

    var summary: String {
        if let ignored { return "Ignored: \(ignored)." }
        guard let transaction else { return "Nothing recorded." }
        return duplicate ? "Already recorded: \(transaction.summary)" : transaction.summary
    }
}

enum TransactionSource: String, Codable {
    case sms, email, manual
}

enum APIError: LocalizedError {
    case status(Int, String?)

    var errorDescription: String? {
        switch self {
        case .status(_, let detail?): detail
        case .status(let code, nil): "The server answered \(code)."
        }
    }
}

final class MyLifeAPI {
    static let shared = MyLifeAPI(auth: .shared)

    private let auth: AuthService
    private let session: URLSession

    init(auth: AuthService, session: URLSession = .shared) {
        self.auth = auth
        self.session = session
    }

    func ingest(body: String, source: TransactionSource, sender: String?, receivedAt: Date = Date()) async throws -> IngestResult {
        struct Payload: Encodable {
            let source: TransactionSource
            let body: String
            let sender: String?
            let receivedAt: Date
        }
        let data = try Self.encoder.encode(Payload(source: source, body: body, sender: sender, receivedAt: receivedAt))
        // Short timeout: Shortcuts gives an automation little time, and a slow or
        // down server should leave room to keep the message on the phone instead.
        return try await send("POST", "v1/transactions/ingest", body: data, timeout: 10)
    }

    func transactions(from: Date? = nil, limit: Int = 500) async throws -> [RemoteTransaction] {
        var query = [URLQueryItem(name: "limit", value: String(limit))]
        if let from { query.append(URLQueryItem(name: "from", value: from.ISO8601Format())) }
        return try await send("GET", "v1/transactions", query: query)
    }

    func setExcluded(_ excluded: Bool, id: String) async throws -> RemoteTransaction {
        try await update(id: id, TransactionEdit(excluded: excluded))
    }

    func update(id: String, _ edit: TransactionEdit) async throws -> RemoteTransaction {
        try await send("PATCH", "v1/transactions/\(id)", body: try JSONSerialization.data(withJSONObject: edit.json))
    }

    func search(_ conditions: [RuleCondition], matchAll: Bool, uncategorizedOnly: Bool) async throws -> SearchResult {
        struct Body: Encodable { let conditions: [RuleCondition]; let match: String; let uncategorizedOnly: Bool; let limit: Int }
        let body = Body(conditions: conditions, match: matchAll ? "all" : "any", uncategorizedOnly: uncategorizedOnly, limit: 1000)
        return try await send("POST", "v1/transactions/search", body: try Self.encoder.encode(body))
    }

    /// Same category (or exclusion) for many transactions at once. Returns how many changed.
    func bulkUpdate(ids: [String], category: TransactionEdit.Category?, excluded: Bool?) async throws -> Int {
        var body: [String: Any] = ["ids": ids]
        switch category {
        case .set(let id): body["categoryId"] = id
        case .clear: body["categoryId"] = NSNull()
        case nil: break
        }
        if let excluded { body["excluded"] = excluded }
        struct Out: Decodable { let updated: Int }
        let out: Out = try await send("POST", "v1/transactions/bulk", body: try JSONSerialization.data(withJSONObject: body))
        return out.updated
    }

    // MARK: Hand entries, delete, merge, duplicates

    func createManual(_ draft: ManualDraft) async throws -> RemoteTransaction {
        try await send("POST", "v1/transactions", body: try Self.encoder.encode(draft))
    }

    func deleteTransaction(id: String) async throws {
        try await sendNoContent("DELETE", "v1/transactions/\(id)")
    }

    /// Deleted by you in the last 30 days (not merged duplicates or hidden ads).
    func recentlyDeleted() async throws -> [RemoteTransaction] {
        try await send("GET", "v1/transactions/deleted")
    }

    func restoreTransaction(id: String) async throws -> RemoteTransaction {
        try await send("POST", "v1/transactions/\(id)/restore")
    }

    /// `id` disappears into `intoId` (undo with restore).
    func merge(id: String, into intoId: String) async throws -> MergeResult {
        try await send("POST", "v1/transactions/\(id)/merge", body: try JSONSerialization.data(withJSONObject: ["intoId": intoId]))
    }

    func duplicates() async throws -> [DuplicateGroup] {
        try await send("GET", "v1/transactions/duplicates")
    }

    func scanDuplicates() async throws -> Int {
        struct Out: Decodable { let groups: Int }
        let out: Out = try await send("POST", "v1/transactions/duplicates/scan")
        return out.groups
    }

    /// Keep one (the rest are removed) or `nil` for "not duplicates". Returns how many were removed.
    func resolveDuplicates(group: String, keepId: String?) async throws -> Int {
        struct Out: Decodable { let removed: Int }
        let body: [String: Any] = ["keepId": keepId ?? NSNull()]
        let out: Out = try await send("POST", "v1/transactions/duplicates/\(group)/resolve", body: try JSONSerialization.data(withJSONObject: body))
        return out.removed
    }

    // MARK: Wallets

    func wallets() async throws -> [Wallet] {
        try await send("GET", "v1/wallets")
    }

    func saveWallet(id: String?, _ draft: WalletDraft) async throws -> Wallet {
        let body = try Self.encoder.encode(draft)
        if let id { return try await send("PATCH", "v1/wallets/\(id)", body: body) }
        return try await send("POST", "v1/wallets", body: body)
    }

    func deleteWallet(id: String) async throws {
        try await sendNoContent("DELETE", "v1/wallets/\(id)")
    }

    // MARK: Money settings & fixed expenses

    func moneySettings() async throws -> MoneySettings {
        try await send("GET", "v1/money/settings")
    }

    func saveMoneySettings(_ settings: MoneySettings) async throws -> MoneySettings {
        try await send("PUT", "v1/money/settings", body: try Self.encoder.encode(settings))
    }

    func fixedExpenses() async throws -> [FixedExpense] {
        try await send("GET", "v1/fixed-expenses")
    }

    func saveFixedExpense(id: String?, _ draft: FixedExpenseDraft) async throws -> FixedExpense {
        let body = try Self.encoder.encode(draft)
        if let id { return try await send("PATCH", "v1/fixed-expenses/\(id)", body: body) }
        return try await send("POST", "v1/fixed-expenses", body: body)
    }

    func deleteFixedExpense(id: String) async throws {
        try await sendNoContent("DELETE", "v1/fixed-expenses/\(id)")
    }

    // MARK: Categories

    func categories() async throws -> [RemoteCategory] {
        try await send("GET", "v1/categories")
    }

    func addSuggestedCategories() async throws -> [RemoteCategory] {
        try await send("POST", "v1/categories/suggested")
    }

    func createCategory(_ draft: CategoryDraft) async throws -> RemoteCategory {
        try await send("POST", "v1/categories", body: try Self.encoder.encode(draft))
    }

    func updateCategory(id: String, _ draft: CategoryDraft) async throws -> RemoteCategory {
        try await send("PATCH", "v1/categories/\(id)", body: try Self.encoder.encode(draft))
    }

    func deleteCategory(id: String) async throws {
        try await sendNoContent("DELETE", "v1/categories/\(id)")
    }

    // MARK: Rules

    func rules() async throws -> [RemoteRule] {
        try await send("GET", "v1/rules")
    }

    func previewRule(_ conditions: [RuleCondition]) async throws -> RulePreview {
        struct Body: Encodable { let conditions: [RuleCondition] }
        return try await send("POST", "v1/rules/preview", body: try Self.encoder.encode(Body(conditions: conditions)))
    }

    func createRule(_ draft: RuleDraft) async throws -> RemoteRule {
        try await send("POST", "v1/rules", body: try Self.encoder.encode(draft))
    }

    func updateRule(id: String, _ draft: RuleDraft) async throws -> RemoteRule {
        try await send("PATCH", "v1/rules/\(id)", body: try Self.encoder.encode(draft))
    }

    func deleteRule(id: String) async throws {
        try await sendNoContent("DELETE", "v1/rules/\(id)")
    }

    // MARK: Plumbing

    private func send<T: Decodable>(_ method: String, _ path: String, query: [URLQueryItem] = [], body: Data? = nil, timeout: TimeInterval = 20) async throws -> T {
        let data = try await perform(method, path, query: query, body: body, timeout: timeout)
        return try Self.decoder.decode(T.self, from: data)
    }

    private func sendNoContent(_ method: String, _ path: String) async throws {
        _ = try await perform(method, path)
    }

    /// Sends an authorized request and returns the body of a 2xx answer (retries once after a 401).
    private func perform(_ method: String, _ path: String, query: [URLQueryItem] = [], body: Data? = nil, timeout: TimeInterval = 20, retried: Bool = false) async throws -> Data {
        var url = AppConfig.apiBase.appending(path: path)
        if !query.isEmpty { url.append(queryItems: query) }
        var req = URLRequest(url: url)
        req.httpMethod = method
        req.timeoutInterval = timeout
        req.setValue("Bearer \(try await auth.validAccessToken())", forHTTPHeaderField: "Authorization")
        if let body {
            req.httpBody = body
            req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        }
        let (data, resp) = try await session.data(for: req)
        let status = (resp as? HTTPURLResponse)?.statusCode ?? 0
        if status == 401, !retried {
            auth.invalidateAccessToken()
            return try await perform(method, path, query: query, body: body, timeout: timeout, retried: true)
        }
        guard (200..<300).contains(status) else {
            let detail = (try? JSONSerialization.jsonObject(with: data) as? [String: Any])?["detail"] as? String
            throw APIError.status(status, detail)
        }
        return data
    }

    private static let encoder: JSONEncoder = {
        let e = JSONEncoder()
        e.dateEncodingStrategy = .iso8601
        return e
    }()

    /// The API sends ISO 8601 with 0, 3 or 6 fractional digits ("…T23:05:00.123456Z").
    static let decoder: JSONDecoder = {
        let d = JSONDecoder()
        d.dateDecodingStrategy = .custom { decoder in
            let raw = try decoder.singleValueContainer().decode(String.self)
            if let date = parseISODate(raw) { return date }
            throw DecodingError.dataCorrupted(.init(codingPath: decoder.codingPath, debugDescription: "Bad date \(raw)"))
        }
        return d
    }()

    nonisolated static func parseISODate(_ raw: String) -> Date? {
        // Keep milliseconds at most; Foundation's ISO 8601 parser rejects longer fractions.
        let trimmed = raw.replacingOccurrences(of: #"(\.\d{3})\d+"#, with: "$1", options: .regularExpression)
        let withFraction = ISO8601DateFormatter()
        withFraction.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        let plain = ISO8601DateFormatter()
        plain.formatOptions = [.withInternetDateTime]
        return withFraction.date(from: trimmed) ?? plain.date(from: trimmed)
    }
}
