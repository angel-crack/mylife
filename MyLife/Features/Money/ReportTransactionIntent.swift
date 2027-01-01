//
//  ReportTransactionIntent.swift
//  MyLife
//
//  Called from a Shortcuts personal automation ("When I get a message from
//  Bancolombia → Report Transaction"). Runs in the background: the app's own
//  Auth0 session sends the text to the backend, which parses and stores it.
//

import AppIntents
import Foundation

enum NotificationChannel: String, AppEnum {
    case sms
    case email

    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Channel"
    static let caseDisplayRepresentations: [NotificationChannel: DisplayRepresentation] = [
        .sms: "SMS",
        .email: "Email",
    ]
}

struct ReportTransactionIntent: AppIntent {
    static let title: LocalizedStringResource = "Report Transaction"
    static let description = IntentDescription("Sends a bank notification to Dawn, which reads the amount, merchant and card and records the transaction.")
    static let openAppWhenRun = false

    @Parameter(title: "Message", description: "The SMS or email text from the bank.", inputOptions: .init(multiline: true))
    var message: String

    @Parameter(title: "Channel", default: .sms)
    var channel: NotificationChannel

    @Parameter(title: "Sender", description: "Optional: who sent it (number or address).")
    var sender: String?

    @Dependency private var eventRepository: EventRepository

    static var parameterSummary: some ParameterSummary {
        Summary("Report \(\.$message) received by \(\.$channel)") {
            \.$sender
        }
    }

    @MainActor
    func perform() async throws -> some IntentResult & ReturnsValue<String> & ProvidesDialog {
        let text = message.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { throw ReportError.empty }
        let source: TransactionSource = channel == .email ? .email : .sms
        let receivedAt = Date()
        let pending = PendingReports.shared
        // Anything kept from an earlier outage goes first (oldest first).
        await pending.flush(eventRepository: eventRepository)
        do {
            let result = try await MyLifeAPI.shared.ingest(body: text, source: source, sender: sender, receivedAt: receivedAt)
            if let transaction = result.transaction {
                _ = try? TransactionEventRecorder.record([transaction], in: eventRepository)
                WidgetSync.shared.refresh()  // "Spent today" on the widgets
                if !result.duplicate { await MoneyAlerts.shared.check(after: transaction) }
            }
            let summary = result.summary
            return .result(value: summary, dialog: IntentDialog(stringLiteral: summary))
        } catch let error where PendingReports.isRetryable(error) || error is AuthError {
            // Server unreachable or signed out: keep it on the phone, send it later.
            pending.enqueue(body: text, source: source, sender: sender, receivedAt: receivedAt, error: error)
            let note = error is AuthError
                ? tr("Saved on this iPhone. Open Dawn and sign in to send it.")
                : tr("Dawn's server didn't answer. Saved on this iPhone; it will be sent automatically.")
            return .result(value: note, dialog: IntentDialog(stringLiteral: note))
        }
    }

    enum ReportError: LocalizedError {
        case empty
        var errorDescription: String? { tr("The message was empty.") }
    }
}

struct MyLifeShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(
            intent: ReportTransactionIntent(),
            phrases: ["Report a transaction in \(.applicationName)"],
            shortTitle: "Report Transaction",
            systemImageName: "creditcard.fill"
        )
    }
}
