//
//  MoneyView.swift
//  MyLife
//

import SwiftUI

struct MoneyView: View {
    @Environment(AuthService.self) private var auth
    @Environment(MoneyStore.self) private var store
    @State private var tab: Tab = .plan
    @State private var addingCash = false
    @State private var chatting = false
    @State private var movementsFilter = MoneyFilter()
    @State private var categoryFilter = MoneyFilter(newestFirst: false)  // chronological inside each category
    /// The master period, shared by all tabs (budget period by default).
    @State private var period: MoneyPeriod = .thisMonth
    @State private var periodReady = false

    enum Tab: Hashable { case plan, movements, byCategory }

    var body: some View {
        NavigationStack {
            Group {
                if auth.state == .signedIn {
                    VStack(spacing: 0) {
                        MoneyPeriodBar(period: $period)
                        Picker("View", selection: $tab) {
                            Text("Plan").tag(Tab.plan)
                            Text("Movements").tag(Tab.movements)
                            Text("Categories").tag(Tab.byCategory)
                        }
                        .pickerStyle(.segmented)
                        .padding(.horizontal, AppSpacing.lg)
                        .padding(.top, AppSpacing.xs)
                        switch tab {
                        case .plan: PlanView(period: period.budgetPeriod ?? store.currentPeriod)
                        case .movements:
                            MovementsView(filter: $movementsFilter)
                                .searchable(text: $movementsFilter.text, prompt: "Search merchant, message, note")
                        case .byCategory:
                            ByCategoryView(filter: $categoryFilter)
                                .searchable(text: $categoryFilter.text, prompt: "Search merchant, message, note")
                        }
                    }
                } else {
                    EmptyStateView(
                        symbolName: "person.crop.circle.badge.checkmark",
                        title: tr("Sign in to see your money"),
                        message: auth.lastError ?? tr("Transactions reported from your bank notifications appear here."),
                        actionTitle: auth.state == .signingIn ? nil : tr("Sign In"),
                        action: { Task { await auth.signIn() } }
                    )
                }
            }
            .navigationTitle("Money")
            .background(AppColors.groupedBackground)
            .toolbar {
                if auth.state == .signedIn {
                    ToolbarItem(placement: .topBarTrailing) {
                        Button { chatting = true } label: { Image(systemName: "sparkles") }
                            .accessibilityLabel("Ask about your money")
                    }
                    ToolbarItem(placement: .topBarTrailing) {
                        Button { addingCash = true } label: { Image(systemName: "plus") }
                            .accessibilityLabel("New Cash Entry")
                    }
                    ToolbarItem(placement: .topBarTrailing) {
                        Menu {
                            NavigationLink { CategoriesView() } label: { Label("Categories", systemImage: "square.grid.2x2") }
                            NavigationLink { RulesView() } label: { Label("Rules", systemImage: "wand.and.stars") }
                            NavigationLink { BulkEditView() } label: { Label("Bulk Edit", systemImage: "checklist") }
                            NavigationLink { DuplicatesView() } label: {
                                Label(store.duplicateGroups.isEmpty ? "Duplicates" : "Duplicates (\(store.duplicateGroups.count))", systemImage: "link")
                            }
                            Divider()
                            NavigationLink { RecentlyDeletedView() } label: {
                                Label("Recently Deleted", systemImage: "trash")
                            }
                            NavigationLink { WalletsView(period: period) } label: {
                                Label("Wallets", systemImage: "wallet.bifold")
                            }
                            NavigationLink { DebtsView() } label: {
                                Label("Debts", systemImage: "person.2")
                            }
                            NavigationLink { FixedExpensesView(period: period.budgetPeriod ?? store.currentPeriod) } label: {
                                Label("Fixed Expenses", systemImage: "pin")
                            }
                            NavigationLink { MoneySettingsView() } label: {
                                Label("Money Settings", systemImage: "gearshape")
                            }
                        } label: {
                            Image(systemName: "slider.horizontal.3")
                        }
                        .accessibilityLabel("Categories, rules and tools")
                    }
                }
            }
        }
        .overlay(alignment: .bottom) { undoToast }
        .sheet(isPresented: $addingCash) {
            NavigationStack { ManualEntryView() }.environment(store)
        }
        .sheet(isPresented: $chatting) {
            NavigationStack { ChatView() }.environment(store)
        }
        .task(id: auth.state) {
            if auth.state == .signedIn {
                await store.load()
                if !periodReady {
                    period = .budget(store.currentPeriod)
                    periodReady = true
                }
            }
        }
        .onChange(of: period, initial: true) { _, new in
            movementsFilter.period = new
            categoryFilter.period = new
        }
        .onChange(of: movementsFilter.period) { _, new in
            // The "needs review" hint can jump to another period: the bar on top follows it.
            period = new
        }
        .onChange(of: store.settings) { _, _ in
            // Cuts or start day changed: show the period that now covers the one on screen.
            if let p = period.budgetPeriod {
                period = .budget(store.budgetCalendar.period(containing: p.start.addingTimeInterval(3 * 86_400)))
            }
        }
    }
}

extension MoneyView {
    @ViewBuilder
    fileprivate var undoToast: some View {
        if let removal = store.lastRemoval {
            HStack(spacing: AppSpacing.md) {
                Text(removal.message)
                    .font(AppTypography.subheadline)
                    .lineLimit(2)
                Spacer(minLength: 0)
                Button("Undo") { Task { await store.undoLastRemoval() } }
                    .font(AppTypography.subheadline.weight(.semibold))
            }
            .padding(AppSpacing.md)
            .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 14))
            .padding(.horizontal, AppSpacing.lg)
            .padding(.bottom, AppSpacing.xl)
            .transition(.move(edge: .bottom).combined(with: .opacity))
            .animation(.snappy, value: store.lastRemoval)
        }
    }
}
