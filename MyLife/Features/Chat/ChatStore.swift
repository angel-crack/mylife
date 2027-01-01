//
//  ChatStore.swift
//  MyLife
//
//  The conversation about your money. The server keeps it and answers in the
//  background: leaving the screen doesn't lose an answer.
//

import Foundation
import Observation

/// A question and its answer.
struct ChatMessage: Codable, Identifiable, Hashable {
    enum Status: String, Codable { case working, done, failed }

    let id: String
    let at: Date
    let question: String
    let answer: String
    let status: Status
    let step: String?
    let error: String?
    /// Changes Claude proposes, to apply or not.
    var actions: [ChatAction]?

    var problem: String? {
        guard status == .failed else { return nil }
        return switch error {
        case "busy": tr("Claude is busy right now. Try again in a moment.")
        case "setup": tr("Claude didn't accept the server's key, or the account has no credit.")
        case "refused": tr("Claude can't help with that one.")
        default: tr("Something went wrong. Try again.")
        }
    }
}

struct ChatHistory: Codable {
    let enabled: Bool
    let messages: [ChatMessage]
    let monthUsd: Double
    let monthLimitUsd: Double
}

@Observable
final class ChatStore {
    private(set) var messages: [ChatMessage] = []
    /// nil until the server has answered.
    private(set) var enabled: Bool?
    private(set) var monthUsd = 0.0
    private(set) var monthLimitUsd = 0.0
    private(set) var isSending = false
    var errorMessage: String?

    private let api: MyLifeAPI

    init(api: MyLifeAPI = .shared) { self.api = api }

    var isWorking: Bool { isSending || messages.last?.status == .working }

    func load() async {
        do {
            let history = try await api.chat()
            (messages, enabled) = (history.messages, history.enabled)
            (monthUsd, monthLimitUsd) = (history.monthUsd, history.monthLimitUsd)
            errorMessage = nil
        } catch is CancellationError {
        } catch {
            if (error as? URLError)?.code != .cancelled { errorMessage = error.localizedDescription }
        }
    }

    /// False when it couldn't be sent: the text goes back to the field.
    func ask(_ text: String, figures: [String: Any]) async -> Bool {
        isSending = true
        defer { isSending = false }
        do {
            messages.append(try await api.askChat(text, figures: figures))
            errorMessage = nil
            return true
        } catch {
            errorMessage = error.localizedDescription
            return false
        }
    }

    /// Follows the answer being written. Ends with it, or when the screen closes.
    func follow() async {
        var misses = 0
        while let last = messages.last, last.status == .working, !Task.isCancelled {
            try? await Task.sleep(for: .milliseconds(700))
            guard !Task.isCancelled else { return }
            do {
                let now = try await api.chatMessage(id: last.id)
                misses = 0
                replace(now)
            } catch {
                guard !Task.isCancelled else { return }
                misses += 1
                if misses >= 8 { errorMessage = error.localizedDescription; return }
            }
        }
    }

    /// The change being saved, as "message/index".
    private(set) var applying: String?
    private(set) var actionErrors: [String: String] = [:]

    static func key(_ messageId: String, _ index: Int) -> String { "\(messageId)/\(index)" }

    /// Noted on the server before and after, so a change is never saved twice by surprise.
    func apply(_ index: Int, of message: ChatMessage, in money: MoneyStore) async {
        let key = Self.key(message.id, index)
        guard applying == nil, let action = message.actions?[index], action.isOpen else { return }
        applying = key
        actionErrors[key] = nil
        defer { applying = nil }
        do {
            replace(try await api.setChatAction(messageId: message.id, index: index, status: .applying))
        } catch {
            actionErrors[key] = error.localizedDescription
            return
        }
        let saved = await money.apply(action)
        if !saved { actionErrors[key] = money.errorMessage ?? tr("It couldn't be applied: what it changes is no longer there.") }
        do {
            replace(try await api.setChatAction(messageId: message.id, index: index, status: saved ? .applied : .proposed))
        } catch {
            // Saved, but the server doesn't know yet: here it shows as applied.
            if saved, let i = messages.firstIndex(where: { $0.id == message.id }) { messages[i].actions?[index].status = .applied }
        }
    }

    func dismiss(_ index: Int, of message: ChatMessage) async {
        let key = Self.key(message.id, index)
        do {
            replace(try await api.setChatAction(messageId: message.id, index: index, status: .dismissed))
            actionErrors[key] = nil
        } catch { actionErrors[key] = error.localizedDescription }
    }

    private func replace(_ message: ChatMessage) {
        if let i = messages.firstIndex(where: { $0.id == message.id }) { messages[i] = message }
    }

    func clear() async {
        do {
            try await api.clearChat()
            messages = []
        } catch { errorMessage = error.localizedDescription }
    }
}
