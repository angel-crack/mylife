//
//  PendingReports.swift
//  MyLife
//
//  Bank messages that couldn't reach the server (no connection, timeout,
//  server down) are kept on the iPhone and sent later, with the time they
//  arrived, so nothing is lost while the backend is unreachable.
//

import Foundation
import Observation

struct PendingReport: Codable, Identifiable, Hashable {
    let id: UUID
    let body: String
    let source: String  // "sms" / "email"
    let sender: String?
    let receivedAt: Date
    var attempts: Int
    var lastError: String?
}

@Observable
final class PendingReports {
    static let shared = PendingReports()

    private(set) var items: [PendingReport] = []
    private(set) var isSending = false
    private(set) var lastSentCount = 0

    @ObservationIgnored private let fileURL: URL = {
        let dir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir.appending(path: "pending-reports.json")
    }()

    private init() {
        if let data = try? Data(contentsOf: fileURL), let saved = try? JSONDecoder().decode([PendingReport].self, from: data) {
            items = saved
        }
    }

    /// Errors worth retrying later: no connection, timeouts, the server failing.
    /// Not: the server rejecting the message (4xx) or being signed out.
    static func isRetryable(_ error: Error) -> Bool {
        if error is URLError { return true }
        if case APIError.status(let code, _) = error { return code >= 500 || code == 0 || code == 408 || code == 429 }
        return false
    }

    func enqueue(body: String, source: TransactionSource, sender: String?, receivedAt: Date, error: Error) {
        items.append(PendingReport(id: UUID(), body: body, source: source.rawValue, sender: sender, receivedAt: receivedAt,
                                   attempts: 1, lastError: error.localizedDescription))
        save()
    }

    func remove(_ item: PendingReport) {
        items.removeAll { $0.id == item.id }
        save()
    }

    /// Sends what's waiting, oldest first; stops at the first connection problem.
    /// Returns how many were sent.
    @discardableResult
    func flush(api: MyLifeAPI? = nil, eventRepository: EventRepository? = nil) async -> Int {
        guard !isSending, !items.isEmpty, AuthService.shared.state == .signedIn else { return 0 }
        let api = api ?? .shared
        isSending = true
        defer { isSending = false; save() }
        var sent = 0
        for item in items.sorted(by: { $0.receivedAt < $1.receivedAt }) {
            do {
                let result = try await api.ingest(body: item.body, source: TransactionSource(rawValue: item.source) ?? .sms,
                                                  sender: item.sender, receivedAt: item.receivedAt)
                if let t = result.transaction, let eventRepository { _ = try? TransactionEventRecorder.record([t], in: eventRepository) }
                items.removeAll { $0.id == item.id }
                sent += 1
            } catch where Self.isRetryable(error) {
                if let i = items.firstIndex(where: { $0.id == item.id }) {
                    items[i].attempts += 1
                    items[i].lastError = error.localizedDescription
                }
                break  // still unreachable: try again later
            } catch {
                // Rejected for good (e.g. not a valid message): retrying won't help.
                items.removeAll { $0.id == item.id }
            }
        }
        lastSentCount = sent
        return sent
    }

    private func save() {
        if let data = try? JSONEncoder().encode(items) { try? data.write(to: fileURL, options: .atomic) }
    }
}

import SwiftUI

/// Messages waiting on this iPhone for the server: retry or delete.
struct PendingReportsView: View {
    @Environment(MoneyStore.self) private var store
    private var pending: PendingReports { .shared }

    var body: some View {
        List {
            Section {
                Button {
                    Task {
                        await pending.flush()
                        await store.load()
                    }
                } label: {
                    Label(pending.isSending ? "Sending…" : "Send now", systemImage: "arrow.up.circle")
                }
                .disabled(pending.isSending || pending.items.isEmpty)
                if pending.lastSentCount > 0 {
                    Text("Sent \(pending.lastSentCount) last time.").font(AppTypography.caption).foregroundStyle(AppColors.positive)
                }
            } footer: {
                Text("These bank messages arrived while MyLife's server couldn't be reached. They're sent automatically when you open the app or the next message arrives, with the time they first came in.")
            }
            Section {
                if pending.items.isEmpty {
                    Text("Nothing waiting.").foregroundStyle(AppColors.secondaryText)
                }
                ForEach(pending.items) { item in
                    VStack(alignment: .leading, spacing: 4) {
                        Text(item.body).font(AppTypography.subheadline).lineLimit(3)
                        Text("\(item.receivedAt.formatted(date: .abbreviated, time: .shortened)) · \(item.attempts) attempt\(item.attempts == 1 ? "" : "s")\(item.lastError.map { " · \($0)" } ?? "")")
                            .font(.caption2)
                            .foregroundStyle(AppColors.secondaryText)
                            .lineLimit(2)
                    }
                    .swipeActions {
                        Button("Delete", role: .destructive) { pending.remove(item) }
                    }
                }
            }
        }
        .navigationTitle("Waiting to Send")
        .navigationBarTitleDisplayMode(.inline)
    }
}
