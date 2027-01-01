//
//  DuplicatesView.swift
//  MyLife
//
//  Groups of possible duplicates (same amount, same sender, seconds apart).
//  Keep one — the others are removed (undoable) — or say they're different.
//

import SwiftUI

struct DuplicatesView: View {
    @Environment(MoneyStore.self) private var store
    @State private var scanResult: String?
    @State private var isScanning = false

    var body: some View {
        Group {
            if store.duplicateGroups.isEmpty {
                VStack(spacing: AppSpacing.lg) {
                    EmptyStateView(
                        symbolName: "checkmark.seal",
                        title: tr("No possible duplicates"),
                        message: tr("When your bank sends the same purchase twice (same amount, same sender, seconds apart), both show up here for you to confirm.")
                    )
                    scanButton
                }
            } else {
                List {
                    ForEach(store.duplicateGroups) { group in
                        Section {
                            ForEach(group.transactions) { t in
                                DuplicateRow(transaction: t, category: store.category(id: t.categoryId)) {
                                    Task { await store.resolve(group, keep: t) }
                                }
                            }
                            Button {
                                Task { await store.resolve(group, keep: nil) }
                            } label: {
                                Label("Not duplicates — keep all", systemImage: "rectangle.on.rectangle.slash")
                            }
                        } header: {
                            Text(header(for: group))
                        }
                    }
                    Section { scanButton.frame(maxWidth: .infinity) } footer: {
                        Text("Keeping one removes the others; their category and note move to the one you keep. You can also drag one entry onto another in the list.")
                    }
                }
                .listStyle(.insetGrouped)
            }
        }
        .refreshable { await store.load() }
        .navigationTitle("Duplicates")
        .navigationBarTitleDisplayMode(.inline)
    }

    private var scanButton: some View {
        VStack(spacing: AppSpacing.xs) {
            Button {
                Task {
                    isScanning = true
                    if let groups = await store.scanDuplicates() {
                        scanResult = groups == 0 ? tr("Nothing found.") : tr("\(groups) group\(groups == 1 ? "" : "s") to review.")
                    }
                    isScanning = false
                }
            } label: {
                Label(isScanning ? "Scanning…" : "Scan Stored Transactions", systemImage: "magnifyingglass")
            }
            .disabled(isScanning)
            if let scanResult {
                Text(scanResult).font(AppTypography.caption).foregroundStyle(AppColors.secondaryText)
            }
        }
    }

    private func header(for group: DuplicateGroup) -> String {
        guard let first = group.transactions.first else { return "" }
        let seconds = group.transactions.map(\.receivedAt).max().map { Int($0.timeIntervalSince(first.receivedAt)) } ?? 0
        return tr("\(first.amountText ?? "") · \(group.transactions.count) messages \(seconds)s apart")
    }
}

private struct DuplicateRow: View {
    let transaction: RemoteTransaction
    let category: RemoteCategory?
    let onKeep: () -> Void

    var body: some View {
        HStack(alignment: .top, spacing: AppSpacing.md) {
            VStack(alignment: .leading, spacing: AppSpacing.xs) {
                HStack {
                    Text(transaction.title).font(AppTypography.headline).lineLimit(1)
                    Spacer()
                    Text(transaction.amountText ?? "—").font(AppTypography.subheadline.monospacedDigit())
                }
                Text(transaction.body)
                    .font(AppTypography.caption)
                    .foregroundStyle(AppColors.secondaryText)
                    .lineLimit(3)
                HStack(spacing: AppSpacing.sm) {
                    Text(transaction.receivedAt.formatted(.dateTime.day().month(.abbreviated).hour().minute().second()))
                    if let sender = transaction.sender { Text("· \(sender)") }
                    if let category { Text("· \(category.name)") }
                }
                .font(.caption2)
                .foregroundStyle(AppColors.secondaryText)
            }
            Button("Keep", action: onKeep)
                .buttonStyle(.bordered)
                .controlSize(.small)
        }
        .padding(.vertical, AppSpacing.xs)
    }
}
