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
    static let description = IntentDescription("Sends a bank notification to MyLife, which reads the amount, merchant and card and records the transaction.")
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
        let result = try await MyLifeAPI.shared.ingest(body: text, source: source, sender: sender)
        _ = try? TransactionEventRecorder.record([result.transaction], in: eventRepository)
        let summary = result.duplicate ? "Already recorded: \(result.transaction.summary)" : result.transaction.summary
        return .result(value: summary, dialog: IntentDialog(stringLiteral: summary))
    }

    enum ReportError: LocalizedError {
        case empty
        var errorDescription: String? { "The message was empty." }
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
