//
//  MoneyView.swift
//  MyLife
//

import SwiftUI

struct MoneyView: View {
    @Environment(AuthService.self) private var auth
    @State private var store: MoneyStore
    @State private var tab: Tab = .movements
    @State private var addingCash = false
    @State private var movementsFilter = MoneyFilter()
    @State private var categoryFilter = MoneyFilter(newestFirst: false)  // chronological inside each category

    enum Tab: Hashable { case movements, byCategory }

    init(eventRepository: EventRepository?) {
        _store = State(initialValue: MoneyStore(eventRepository: eventRepository))
    }

    var body: some View {
        NavigationStack {
            Group {
                if auth.state == .signedIn {
                    VStack(spacing: 0) {
                        Picker("View", selection: $tab) {
                            Text("Movements").tag(Tab.movements)
                            Text("By Category").tag(Tab.byCategory)
                        }
                        .pickerStyle(.segmented)
                        .padding(.horizontal, AppSpacing.lg)
                        .padding(.top, AppSpacing.xs)
                        switch tab {
                        case .movements: MovementsView(filter: $movementsFilter)
                        case .byCategory: ByCategoryView(filter: $categoryFilter)
                        }
                    }
                    .searchable(text: tab == .movements ? $movementsFilter.text : $categoryFilter.text, prompt: "Search merchant, message, note")
                } else {
                    EmptyStateView(
                        symbolName: "person.crop.circle.badge.checkmark",
                        title: "Sign in to see your money",
                        message: auth.lastError ?? "Transactions reported from your bank notifications appear here.",
                        actionTitle: auth.state == .signingIn ? nil : "Sign In",
                        action: { Task { await auth.signIn() } }
                    )
                }
            }
            .navigationTitle("Money")
            .background(AppColors.groupedBackground)
            .toolbar {
                if auth.state == .signedIn {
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
        .environment(store)
        .task(id: auth.state) {
            if auth.state == .signedIn { await store.load() }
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
