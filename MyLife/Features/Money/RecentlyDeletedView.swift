//
//  RecentlyDeletedView.swift
//  MyLife
//
//  Movements you deleted in the last 30 days, to bring back. (A deleted bank
//  message that arrives again is also restored on its own.)
//

import SwiftUI

struct RecentlyDeletedView: View {
    @Environment(MoneyStore.self) private var store
    @State private var items: [RemoteTransaction] = []
    @State private var loaded = false

    var body: some View {
        List {
            Section {
                if loaded && items.isEmpty {
                    Text("Nothing deleted in the last 30 days.").foregroundStyle(AppColors.secondaryText)
                }
                ForEach(items) { t in
                    TransactionRow(transaction: t, category: store.category(id: t.categoryId))
                        .swipeActions {
                            Button("Restore") { Task { await restore(t) } }.tint(.green)
                        }
                        .contextMenu {
                            Button { Task { await restore(t) } } label: { Label("Restore", systemImage: "arrow.uturn.backward") }
                        }
                }
            } footer: {
                Text("Swipe to restore. If the bank sends a deleted message again, it comes back by itself with your current rules. Duplicates you merged stay out.")
            }
        }
        .navigationTitle("Recently Deleted")
        .navigationBarTitleDisplayMode(.inline)
        .task { await reload() }
        .refreshable { await reload() }
    }

    private func reload() async {
        items = await store.recentlyDeleted()
        loaded = true
    }

    private func restore(_ t: RemoteTransaction) async {
        await store.restore(t)
        await reload()
    }
}
