//
//  ChatView.swift
//  MyLife
//
//  Ask about your money. Claude answers with Dawn's figures and can propose
//  changes; only you apply them.
//

import SwiftUI

struct ChatView: View {
    @Environment(MoneyStore.self) private var money
    @Environment(\.dismiss) private var dismiss
    @State private var chat = ChatStore()
    @State private var text = ""
    @State private var clearing = false
    @FocusState private var typing: Bool

    private var suggestions: [String] {
        [tr("Will this month's money last after paying the card?"), tr("What am I spending more on than before?"), tr("What could I cut back on?"), tr("Suggest budgets for this month and set them up")]
    }

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: AppSpacing.lg) {
                if chat.enabled == nil, chat.errorMessage == nil {
                    ProgressView().frame(maxWidth: .infinity).padding(.top, 80)
                } else if chat.enabled == false {
                    off
                } else if chat.messages.isEmpty, chat.enabled == true {
                    welcome
                }
                ForEach(chat.messages) { ChatTurn(message: $0, chat: chat) }
                if let error = chat.errorMessage {
                    Label(error, systemImage: "exclamationmark.triangle.fill").font(AppTypography.subheadline).foregroundStyle(AppColors.negative)
                }
            }
            .padding(AppSpacing.lg)
        }
        .defaultScrollAnchor(chat.messages.isEmpty ? .top : .bottom)
        .scrollDismissesKeyboard(.interactively)
        .background(AppColors.groupedBackground)
        .safeAreaInset(edge: .bottom) { if chat.enabled == true { composer } }
        .navigationTitle("Ask Dawn")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) { Button("Close") { dismiss() } }
            if !chat.messages.isEmpty {
                ToolbarItem(placement: .topBarTrailing) {
                    Menu {
                        Section(tr("This month: US$ \(usd(chat.monthUsd)) of \(usd(chat.monthLimitUsd))")) {
                            Button("Clear conversation", systemImage: "trash", role: .destructive) { clearing = true }.disabled(chat.isWorking || chat.applying != nil)
                        }
                    } label: { Image(systemName: "ellipsis") }
                        .accessibilityLabel("More")
                }
            }
        }
        .confirmationDialog("Clear the conversation?", isPresented: $clearing, titleVisibility: .visible) {
            Button("Clear conversation", role: .destructive) { Task { await chat.clear() } }
        }
        .task {
            async let figures: Void = { if money.plan == nil { await money.load() } }()
            await chat.load()
            await figures
        }
        .task(id: following) {
            guard following != nil else { return }
            await chat.follow()
            if chat.messages.last?.status != .working { await chat.load() }  // brings what it cost
        }
    }

    /// The answer being written, if any.
    private var following: String? { chat.messages.last.flatMap { $0.status == .working ? $0.id : nil } }

    private func usd(_ value: Double) -> String { value.formatted(.number.precision(.fractionLength(2))) }

    // MARK: Empty

    private var welcome: some View {
        VStack(alignment: .leading, spacing: AppSpacing.md) {
            Text("What do you want to know about your money?").font(AppTypography.title)
            ForEach(suggestions, id: \.self) { question in
                Button { send(question) } label: {
                    Text(question).multilineTextAlignment(.leading)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(AppSpacing.lg)
                        .background(AppColors.surfaceGrouped, in: RoundedRectangle(cornerRadius: 16))
                }
                .buttonStyle(.plain)
            }
            Text("Your question and the figures it needs are sent to Claude, from Anthropic: amounts, dates, names of shops and people, and your notes. Never account numbers or the bank's messages. It can be wrong. It can propose changes, but nothing changes until you tap Apply.")
                .font(.footnote).foregroundStyle(.secondary)
        }
        .padding(.top, AppSpacing.lg)
    }

    private var off: some View {
        EmptyStateView(symbolName: "sparkles", title: tr("The chat isn't ready yet"),
                       message: tr("The server needs a Claude key. Once it has one, come back here."), actionTitle: nil, action: {})
    }

    // MARK: Writing

    private var composer: some View {
        HStack(alignment: .bottom, spacing: AppSpacing.sm) {
            TextField("Ask about your money", text: $text, axis: .vertical)
                .lineLimit(1...5)
                .focused($typing)
                .padding(.horizontal, AppSpacing.lg).padding(.vertical, 10)
                .background(AppColors.surfaceGrouped, in: RoundedRectangle(cornerRadius: 22))
            Button { send(text) } label: {
                Image(systemName: "arrow.up").fontWeight(.bold).frame(width: 30, height: 30)
            }
            .buttonStyle(.borderedProminent).buttonBorderShape(.circle)
            .disabled(chat.isWorking || text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            .accessibilityLabel("Send")
        }
        .padding(.horizontal, AppSpacing.lg).padding(.vertical, AppSpacing.sm)
        .background(.bar)
    }

    private func send(_ question: String) {
        let question = String(question.trimmingCharacters(in: .whitespacesAndNewlines).prefix(1000))
        guard !question.isEmpty, !chat.isWorking else { return }
        text = ""
        typing = false
        Task {
            if money.transactions.isEmpty || money.plan == nil { await money.load() }
            if await !chat.ask(question, figures: money.chatFigures()), text.isEmpty { text = question }
        }
    }
}

private struct ChatTurn: View {
    @Environment(MoneyStore.self) private var money
    let message: ChatMessage
    let chat: ChatStore

    private var actions: [ChatAction] { message.actions ?? [] }

    var body: some View {
        VStack(alignment: .leading, spacing: AppSpacing.md) {
            Text(message.question)
                .padding(.horizontal, AppSpacing.lg).padding(.vertical, 10)
                .background(AppColors.accent.opacity(0.18), in: RoundedRectangle(cornerRadius: 18))
                .frame(maxWidth: .infinity, alignment: .trailing)
                .padding(.leading, 48)
            if let problem = message.problem {
                Label(problem, systemImage: "exclamationmark.triangle.fill").font(AppTypography.subheadline).foregroundStyle(AppColors.warning)
            } else if message.answer.isEmpty, actions.isEmpty {
                HStack(spacing: AppSpacing.sm) {
                    ProgressView()
                    Text(message.step == "looking" ? "Looking at your movements…" : "Thinking…").foregroundStyle(.secondary)
                }
            } else if !message.answer.isEmpty {
                Text(formatted).textSelection(.enabled).frame(maxWidth: .infinity, alignment: .leading)
            }
            ForEach(Array(actions.enumerated()), id: \.offset) { index, action in
                let key = ChatStore.key(message.id, index)
                ChatActionCard(action: action, isBusy: chat.applying != nil, error: chat.actionErrors[key]) {
                    Task { await chat.apply(index, of: message, in: money) }
                } dismiss: {
                    Task { await chat.dismiss(index, of: message) }
                }
            }
            if actions.filter({ $0.status == .proposed }).count > 1 {
                Button("Apply all") { applyAll() }.buttonStyle(.borderedProminent).disabled(chat.applying != nil)
            }
        }
    }

    /// One after another, and no further if one fails.
    private func applyAll() {
        Task {
            for index in actions.indices where actions[index].status == .proposed {
                await chat.apply(index, of: message, in: money)
                if chat.actionErrors[ChatStore.key(message.id, index)] != nil { return }
            }
        }
    }

    /// Bold works; line breaks and "- " lists stay as they come.
    private var formatted: AttributedString {
        (try? AttributedString(markdown: message.answer, options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace))) ?? AttributedString(message.answer)
    }
}
