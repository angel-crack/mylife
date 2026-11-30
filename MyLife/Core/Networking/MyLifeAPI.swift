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
    let category: String?
    let note: String?
    let excluded: Bool
    let createdAt: Date

    var amount: Decimal? { amountMinor.map { Decimal($0) / 100 } }
    var date: Date { occurredAt ?? receivedAt }
    var isOutgoing: Bool { direction != "in" }

    var title: String {
        if let merchantAlias { return merchantAlias }
        if let merchant { return merchant }
        switch kind {
        case "transfer_out": return counterpartyAccount.map { "Transfer to *\($0.suffix(4))" } ?? "Transfer"
        case "transfer_in": return "Transfer received"
        default: return parsed ? "Transaction" : "Needs review"
        }
    }

    var amountText: String? {
        guard let amount else { return nil }
        let text = amount.formatted(.currency(code: currency ?? "COP").precision(.fractionLength(0...2)))
        return isOutgoing ? "−\(text)" : "+\(text)"
    }

    var summary: String {
        guard let amountText else { return "Saved for review: no amount recognized." }
        return "\(amountText) · \(title)"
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
        return try await send("POST", "v1/transactions/ingest", body: data)
    }

    func transactions(from: Date? = nil, limit: Int = 500) async throws -> [RemoteTransaction] {
        var query = [URLQueryItem(name: "limit", value: String(limit))]
        if let from { query.append(URLQueryItem(name: "from", value: from.ISO8601Format())) }
        return try await send("GET", "v1/transactions", query: query)
    }

    func setExcluded(_ excluded: Bool, id: String) async throws -> RemoteTransaction {
        try await send("PATCH", "v1/transactions/\(id)", body: try JSONSerialization.data(withJSONObject: ["excluded": excluded]))
    }

    // MARK: Plumbing

    private func send<T: Decodable>(_ method: String, _ path: String, query: [URLQueryItem] = [], body: Data? = nil, retried: Bool = false) async throws -> T {
        var url = AppConfig.apiBase.appending(path: path)
        if !query.isEmpty { url.append(queryItems: query) }
        var req = URLRequest(url: url)
        req.httpMethod = method
        req.timeoutInterval = 20
        req.setValue("Bearer \(try await auth.validAccessToken())", forHTTPHeaderField: "Authorization")
        if let body {
            req.httpBody = body
            req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        }
        let (data, resp) = try await session.data(for: req)
        let status = (resp as? HTTPURLResponse)?.statusCode ?? 0
        if status == 401, !retried {
            auth.invalidateAccessToken()
            return try await send(method, path, query: query, body: body, retried: true)
        }
        guard (200..<300).contains(status) else {
            let detail = (try? JSONSerialization.jsonObject(with: data) as? [String: Any])?["detail"] as? String
            throw APIError.status(status, detail)
        }
        return try Self.decoder.decode(T.self, from: data)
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
