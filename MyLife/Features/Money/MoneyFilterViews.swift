//
//  MoneyFilterViews.swift
//  MyLife
//
//  The bar above each Money tab (period, Filters, active filter chips) and
//  the sheet that edits the filters.
//

import SwiftUI

struct MoneyFilterBar: View {
    @Environment(MoneyStore.self) private var store
    @Binding var filter: MoneyFilter
    /// By Category picks the direction with its own switch, so it's not offered here.
    var showsDirection = true

    @State private var editing = false
    @State private var customRange = false

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: AppSpacing.sm) {
                Menu {
                    ForEach(MoneyPeriod.presets, id: \.self) { period in
                        Button {
                            filter.period = period
                        } label: {
                            if filter.period == period { Label(period.label, systemImage: "checkmark") } else { Text(period.label) }
                        }
                    }
                    Divider()
                    Button("Custom Dates…") { customRange = true }
                } label: {
                    chip(filter.period.label, systemImage: "calendar", active: true)
                }

                Button { editing = true } label: {
                    chip(filter.activeCount > 0 ? "Filters · \(filter.activeCount)" : "Filters",
                         systemImage: "line.3.horizontal.decrease.circle", active: filter.activeCount > 0)
                }

                ForEach(activeChips, id: \.label) { item in
                    Button(action: item.clear) { chip(item.label, systemImage: "xmark", active: true, trailingIcon: true) }
                }
            }
            .padding(.horizontal, AppSpacing.lg)
            .padding(.vertical, AppSpacing.xs)
        }
        .sheet(isPresented: $editing) {
            NavigationStack { MoneyFilterSheet(filter: $filter, showsDirection: showsDirection) }
                .environment(store)
        }
        .sheet(isPresented: $customRange) {
            NavigationStack { CustomRangeSheet(period: $filter.period) }
                .presentationDetents([.medium])
        }
    }

    private struct ActiveChip { let label: String; let clear: () -> Void }

    private var activeChips: [ActiveChip] {
        var out: [ActiveChip] = []
        if showsDirection, filter.direction != .all {
            out.append(.init(label: filter.direction == .out ? "Money out" : "Money in") { filter.direction = .all })
        }
        if !filter.categoryIds.isEmpty {
            let names = filter.categoryIds.map { $0 == MoneyFilter.uncategorized ? "Uncategorized" : (store.category(id: $0)?.name ?? "?") }.sorted()
            out.append(.init(label: names.count == 1 ? names[0] : "\(names.count) categories") { filter.categoryIds = [] })
        }
        if !filter.institutions.isEmpty {
            let names = filter.institutions.sorted()
            out.append(.init(label: names.count == 1 ? names[0] : "\(names.count) banks") { filter.institutions = [] })
        }
        if filter.minAmount != nil || filter.maxAmount != nil {
            out.append(.init(label: amountLabel) { filter.minAmount = nil; filter.maxAmount = nil })
        }
        if filter.onlyNeedsReview { out.append(.init(label: "Needs review") { filter.onlyNeedsReview = false }) }
        if filter.onlyDuplicates { out.append(.init(label: "Possible duplicates") { filter.onlyDuplicates = false }) }
        if filter.hideExcluded { out.append(.init(label: "Hiding excluded") { filter.hideExcluded = false }) }
        return out
    }

    private var amountLabel: String {
        func f(_ v: Int) -> String { MoneyStore.format(Decimal(v) / 100, currency: "COP") }
        switch (filter.minAmount, filter.maxAmount) {
        case let (min?, max?): return "\(f(min)) – \(f(max))"
        case let (min?, nil): return "≥ \(f(min))"
        case let (nil, max?): return "≤ \(f(max))"
        default: return ""
        }
    }

    private func chip(_ text: String, systemImage: String, active: Bool, trailingIcon: Bool = false) -> some View {
        HStack(spacing: 4) {
            if !trailingIcon { Image(systemName: systemImage) }
            Text(text).lineLimit(1)
            if trailingIcon { Image(systemName: systemImage).font(.caption2.weight(.bold)) }
        }
        .font(AppTypography.subheadline.weight(.medium))
        .padding(.horizontal, AppSpacing.md)
        .padding(.vertical, 7)
        .foregroundStyle(active ? AppColors.accent : AppColors.primaryText)
        .background(active ? AppColors.accent.opacity(0.14) : AppColors.surfaceGrouped, in: Capsule())
    }
}

struct MoneyFilterSheet: View {
    @Environment(MoneyStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @Binding var filter: MoneyFilter
    var showsDirection = true

    @State private var minText = ""
    @State private var maxText = ""

    var body: some View {
        Form {
            if showsDirection {
                Section {
                    Picker("Direction", selection: $filter.direction) {
                        Text("All").tag(MoneyFilter.Direction.all)
                        Text("Money out").tag(MoneyFilter.Direction.out)
                        Text("Money in").tag(MoneyFilter.Direction.in)
                    }
                    .pickerStyle(.segmented)
                }
            }

            Section {
                Toggle("Only needing review", isOn: $filter.onlyNeedsReview)
                Toggle("Only possible duplicates", isOn: $filter.onlyDuplicates)
                Toggle("Hide excluded", isOn: $filter.hideExcluded)
                Picker("Order", selection: $filter.newestFirst) {
                    Text("Newest first").tag(true)
                    Text("Oldest first").tag(false)
                }
            }

            Section("Amount") {
                HStack {
                    TextField("Min", text: $minText).keyboardType(.decimalPad)
                    Text("–").foregroundStyle(AppColors.secondaryText)
                    TextField("Max", text: $maxText).keyboardType(.decimalPad)
                }
                .font(AppTypography.body.monospacedDigit())
            }

            Section {
                ForEach(store.institutions, id: \.self) { name in
                    toggleRow(name, icon: name == "Cash" ? "banknote" : "building.columns", tint: .gray,
                              isOn: filter.institutions.contains(name)) { toggle(&filter.institutions, name) }
                }
            } header: {
                Text("Banks")
            } footer: {
                Text("None selected shows all.")
            }

            Section {
                toggleRow("Uncategorized", icon: "circle.dashed", tint: .gray,
                          isOn: filter.categoryIds.contains(MoneyFilter.uncategorized)) { toggle(&filter.categoryIds, MoneyFilter.uncategorized) }
                ForEach(store.categories) { category in
                    toggleRow(category.name, icon: category.icon, tint: category.tint,
                              isOn: filter.categoryIds.contains(category.id)) { toggle(&filter.categoryIds, category.id) }
                }
            } header: {
                Text("Categories")
            } footer: {
                Text("None selected shows all.")
            }
        }
        .navigationTitle("Filters")
        .navigationBarTitleDisplayMode(.inline)
        .onAppear {
            minText = filter.minAmount.map { "\($0 / 100)" } ?? ""
            maxText = filter.maxAmount.map { "\($0 / 100)" } ?? ""
        }
        .onChange(of: minText) { _, v in filter.minAmount = AmountInput.minorUnits(v) }
        .onChange(of: maxText) { _, v in filter.maxAmount = AmountInput.minorUnits(v) }
        .toolbar {
            ToolbarItem(placement: .cancellationAction) {
                Button("Reset") {
                    let keep = (filter.period, filter.text, filter.newestFirst)
                    filter = MoneyFilter()
                    (filter.period, filter.text, filter.newestFirst) = keep
                    minText = ""; maxText = ""
                }
            }
            ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
        }
    }

    private func toggle(_ set: inout Set<String>, _ value: String) {
        if set.contains(value) { set.remove(value) } else { set.insert(value) }
    }

    private func toggleRow(_ title: String, icon: String, tint: Color, isOn: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: AppSpacing.md) {
                CategoryBadge(icon: icon, tint: tint, size: 26)
                Text(title).foregroundStyle(AppColors.primaryText)
                Spacer()
                if isOn { Image(systemName: "checkmark").foregroundStyle(AppColors.accent).fontWeight(.semibold) }
            }
        }
    }
}

private struct CustomRangeSheet: View {
    @Binding var period: MoneyPeriod
    @Environment(\.dismiss) private var dismiss
    @State private var from = Calendar.current.date(byAdding: .month, value: -1, to: Date())!
    @State private var to = Date()

    var body: some View {
        Form {
            DatePicker("From", selection: $from, in: ...to, displayedComponents: .date)
            DatePicker("To", selection: $to, in: from...Date(), displayedComponents: .date)
        }
        .navigationTitle("Custom Dates")
        .navigationBarTitleDisplayMode(.inline)
        .onAppear {
            if case .custom(let f, let t) = period { from = f; to = t }
        }
        .toolbar {
            ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
            ToolbarItem(placement: .confirmationAction) {
                Button("Apply") {
                    period = .custom(from: from, to: to)
                    dismiss()
                }
            }
        }
    }
}
