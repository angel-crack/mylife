//
//  ProjectViews.swift
//  MyLife
//
//  A project's own screen, its editor and the movements paid from it.
//

import SwiftUI

struct ProjectDetailView: View {
    @Environment(MoneyStore.self) private var store
    let projectId: String
    @State private var editing = false
    @State private var adjusting = false
    @State private var linking = false

    var body: some View {
        if let project = store.project(id: projectId) {
            content(project)
        } else {
            ContentUnavailableView("Project deleted", systemImage: "tray")
        }
    }

    private func content(_ project: Project) -> some View {
        let math = store.planMath
        let period = store.currentPeriod
        let next = math.calendar.period(after: period, by: 1)
        let status = math.status(of: project, through: period)
        let verdict = project.verdict(status, math: math, period: period)
        let usual = project.amount(in: next.key)
        let items = store.movements(of: project)
        return ScrollView {
            VStack(alignment: .leading, spacing: AppSpacing.xl) {
                if let error = store.errorMessage {
                    Text(error).font(AppTypography.subheadline).foregroundStyle(AppColors.negative)
                }
                ProjectHero(project: project, status: status, title: verdict.title, detail: verdict.detail)
                if project.isOpen {
                    if status.saved < project.targetMinor || status.taken > 0 {
                        PlanCard(title: tr("This period")) {
                            Button { adjusting = true } label: {
                                PlanLine(title: tr("Set aside"), detail: project.amount(in: period.key) == usual ? tr("Tap to change it just this time") : tr("Only this time; then \(PlanText.money(usual))"),
                                         value: PlanText.money(status.taken))
                            }
                        }
                    }
                    if status.saved < project.targetMinor, usual > 0 {
                        ProjectOptions(project: project, saved: status.saved, usual: usual, math: math, period: period)
                    }
                }
                if !project.costs.isEmpty { ProjectCosts(costs: project.costs) }
                PlanCard(title: tr("Paid from this project")) {
                    ForEach(items) { t in
                        if store.transaction(id: t.id) != nil {
                            NavigationLink { TransactionDetailView(transactionId: t.id) } label: { row(t) }
                        } else {
                            row(t)  // older than what's loaded
                        }
                        Divider()
                    }
                    Button { linking = true } label: {
                        Text(items.isEmpty ? "Choose what you already paid" : "Add a payment")
                            .fontWeight(.medium).foregroundStyle(AppColors.accent)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.vertical, AppSpacing.md).contentShape(Rectangle())
                    }
                }
                Text("These don't count as spending: the money was already set aside. If you pay more than you saved, the rest comes out of that period.")
                    .font(.footnote).foregroundStyle(.secondary).padding(.horizontal, AppSpacing.xs)
            }
            .padding(AppSpacing.lg)
        }
        .background(AppColors.groupedBackground)
        .navigationTitle(project.name)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar { ToolbarItem(placement: .primaryAction) { Button("Edit") { editing = true } } }
        .sheet(isPresented: $editing) { NavigationStack { ProjectEditor(project: project, period: period) } }
        .sheet(isPresented: $adjusting) { NavigationStack { ProjectAdjustView(project: project, period: period) }.presentationDetents([.medium]) }
        .sheet(isPresented: $linking) { NavigationStack { ProjectPaymentPicker(project: project) } }
    }

    private func row(_ t: RemoteTransaction) -> some View {
        PlanLine(title: t.title, detail: t.date.formatted(date: .abbreviated, time: .shortened) + (t.counts ? "" : tr(", not counted")), value: t.amountText ?? tr("No amount"))
    }
}

/// More, less or nothing, only in this period.
private struct ProjectAdjustView: View {
    @Environment(MoneyStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    let project: Project
    let period: BudgetPeriod
    @State private var text: String
    @State private var saving = false

    init(project: Project, period: BudgetPeriod) {
        self.project = project
        self.period = period
        let minor = project.amount(in: period.key)
        _text = State(initialValue: minor > 0 ? CurrencyFormatting.text(minor: minor) : "")
    }

    var body: some View {
        let next = store.budgetCalendar.period(after: period, by: 1)
        Form {
            Section {
                LabeledContent("Set aside") { CurrencyTextField("$ 0", text: $text).multilineTextAlignment(.trailing) }
                Button("Skip this period") { text = "" }
            } footer: {
                Text("Only until \(Project.long(period.end.addingTimeInterval(-1))). After that it goes back to \(PlanText.money(project.amount(in: next.key))).")
            }
            if let error = store.errorMessage { Section { Text(error).foregroundStyle(AppColors.negative).font(AppTypography.caption) } }
        }
        .navigationTitle("This Period")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
            ToolbarItem(placement: .confirmationAction) {
                Button("Save") {
                    var changed = project
                    changed.setOnce(AmountInput.minorUnits(text) ?? 0, current: period.key, next: next.key)
                    saving = true
                    Task {
                        if await store.saveProject(changed) { dismiss() }
                        saving = false
                    }
                }
                .disabled(saving)
            }
        }
    }
}

/// Money out of the loaded movements that no project or fixed expense has yet.
private struct ProjectPaymentPicker: View {
    @Environment(MoneyStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    let project: Project
    @State private var search = ""

    var body: some View {
        let items = store.transactions
            .filter { $0.isOutgoing && $0.counts && $0.projectId == nil && $0.fixedExpenseId == nil && $0.transferWalletId == nil && MoneyStore.isPesos($0)
                && (search.isEmpty || $0.title.localizedStandardContains(search)) }
            .sorted { $0.date > $1.date }
        List {
            Section {
                if items.isEmpty { Text("No movements found.").foregroundStyle(.secondary) }
                ForEach(items.prefix(100)) { t in
                    Button {
                        Task { if await store.update(t, TransactionEdit(project: .set(project.id))) { dismiss() } }
                    } label: {
                        TransactionRow(transaction: t, category: store.category(id: t.categoryId))
                    }
                }
            } footer: {
                Text("Moving money to your savings isn't a payment. If a movement like that shows up as spending, mark it as a transfer or exclude it, so it isn't counted twice.")
            }
            if let error = store.errorMessage { Section { Text(error).foregroundStyle(AppColors.negative).font(AppTypography.caption) } }
        }
        .searchable(text: $search)
        .navigationTitle("Paid from \(project.name)")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } } }
    }
}

struct FinishedProjectsView: View {
    @Environment(MoneyStore.self) private var store

    var body: some View {
        List((store.projects ?? []).filter { !$0.isOpen }) { project in
            NavigationLink { ProjectDetailView(projectId: project.id) } label: {
                LabeledContent(project.name, value: PlanText.money(store.planMath.status(of: project, through: store.currentPeriod).spent))
            }
        }
        .navigationTitle("Finished Projects")
        .navigationBarTitleDisplayMode(.inline)
    }
}

struct ProjectEditor: View {
    @Environment(MoneyStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    let project: Project?
    let period: BudgetPeriod

    private struct CostRow: Identifiable {
        let id = UUID()
        var name = ""
        var text = ""
    }

    @State private var name: String
    @State private var targetText: String
    @State private var startText: String
    @State private var usualText: String
    @State private var hasDue: Bool
    @State private var due: Date
    @State private var costs: [CostRow]
    @State private var saving = false
    @State private var confirmFinish = false
    @State private var confirmDelete = false

    /// `targetMinor` starts a new one with that amount.
    init(project: Project?, period: BudgetPeriod, targetMinor: Int? = nil) {
        self.project = project
        self.period = period
        func text(_ minor: Int?) -> String { minor.flatMap { $0 > 0 ? CurrencyFormatting.text(minor: $0) : nil } ?? "" }
        _name = State(initialValue: project?.name ?? "")
        _targetText = State(initialValue: text(project?.targetMinor ?? targetMinor))
        _startText = State(initialValue: text(project?.startMinor))
        _hasDue = State(initialValue: project?.dueDate != nil)
        _due = State(initialValue: project?.due ?? Calendar.current.date(byAdding: .month, value: 6, to: Date()) ?? Date())
        _costs = State(initialValue: (project?.costs ?? []).map { CostRow(name: $0.name, text: CurrencyFormatting.text(minor: $0.amountMinor)) })
        let next = BudgetCalendar.key(after: period.key)
        _usualText = State(initialValue: text(project?.amount(in: next)))
    }

    private var plannedCosts: [Project.Cost] {
        costs.compactMap { row in
            let name = row.name.trimmingCharacters(in: .whitespaces)
            guard !name.isEmpty, let minor = AmountInput.minorUnits(row.text) else { return nil }
            return .init(name: name, amountMinor: minor)
        }
    }

    private var target: Int? {
        let sum = plannedCosts.reduce(0) { $0 + $1.amountMinor }
        return sum > 0 ? sum : AmountInput.minorUnits(targetText)
    }

    private var draft: Project? {
        let name = name.trimmingCharacters(in: .whitespaces)
        guard !name.isEmpty, let target else { return nil }
        return makeDraft(name: name, target: target)
    }

    private func makeDraft(name: String, target: Int) -> Project {
        let usual = AmountInput.minorUnits(usualText) ?? 0
        let next = BudgetCalendar.key(after: period.key)
        var out = project ?? Project(name: name, targetMinor: target, setAside: [period.key: usual])
        out.name = name
        out.targetMinor = target
        out.startMinor = AmountInput.minorUnits(startText) ?? 0
        out.dueDate = hasDue ? Project.dayText(due) : nil
        out.costs = plannedCosts
        if usual != out.amount(in: next) { out.setUsual(usual, current: period.key, next: next) }
        return out
    }

    var body: some View {
        let preview = target.map { makeDraft(name: name, target: $0) }
        Form {
            Section {
                TextField("Name (Trip, Laptop, Emergency fund…)", text: $name)
                if plannedCosts.isEmpty {
                    LabeledContent("How much you need") { CurrencyTextField("$ 0", text: $targetText).multilineTextAlignment(.trailing) }
                } else {
                    LabeledContent("How much you need", value: PlanText.money(target ?? 0))
                }
                LabeledContent("Already saved") { CurrencyTextField("$ 0", text: $startText).multilineTextAlignment(.trailing) }
                Toggle("I need it by a date", isOn: $hasDue)
                if hasDue { DatePicker("Date", selection: $due, displayedComponents: .date) }
            }

            if project?.isOpen ?? true {
                Section {
                    LabeledContent("Set aside each period") { CurrencyTextField("$ 0", text: $usualText).multilineTextAlignment(.trailing) }
                    if let preview, let needed = needed(preview), needed > 0, needed != AmountInput.minorUnits(usualText) {
                        Button("Use \(PlanText.money(needed)) to make it by then") { usualText = CurrencyFormatting.text(minor: needed) }
                    }
                } footer: {
                    if let preview { Text(effect(preview)) }
                }
            }

            Section {
                ForEach($costs) { $row in
                    HStack {
                        TextField("Flights, hotel…", text: $row.name)
                        CurrencyTextField("$ 0", text: $row.text).multilineTextAlignment(.trailing)
                    }
                }
                .onDelete { costs.remove(atOffsets: $0) }
                if costs.count < 50 { Button("Add a cost") { costs.append(CostRow()) } }
            } header: {
                Text("What it will cost")
            } footer: {
                Text("Optional. When you list the costs, their total is how much you need.")
            }

            if let project {
                Section {
                    if project.isOpen {
                        Button("Finish Project") { confirmFinish = true }
                    } else {
                        Button("Open It Again") { finish(nil) }
                    }
                    Button("Delete Project", role: .destructive) { confirmDelete = true }
                }
                .confirmationDialog("Finish “\(project.name)”?", isPresented: $confirmFinish, titleVisibility: .visible) {
                    Button("Finish") { finish(period.key) }
                } message: {
                    let left = store.planMath.status(of: project, through: period).left
                    Text(left > 0 ? "The \(PlanText.money(left)) left goes back to what you can spend in this period." : "Nothing more will be set aside.")
                }
                .confirmationDialog("Delete “\(project.name)”?", isPresented: $confirmDelete, titleVisibility: .visible) {
                    Button("Delete", role: .destructive) {
                        saving = true
                        Task {
                            if await store.deleteProject(project) { dismiss() }
                            saving = false
                        }
                    }
                } message: {
                    Text("Its movements stay and count as ordinary spending again. To keep its history, finish it instead.")
                }
            }

            if let error = store.errorMessage {
                Section { Text(error).foregroundStyle(AppColors.negative).font(AppTypography.caption) }
            }
        }
        .navigationTitle(project == nil ? "New Project" : "Edit Project")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
            ToolbarItem(placement: .confirmationAction) {
                Button("Save") { if let draft { save(draft) } }.disabled(saving || draft == nil)
            }
        }
    }

    private func save(_ new: Project) {
        saving = true
        Task {
            if await store.saveProject(new) { dismiss() }
            saving = false
        }
    }

    /// Finishing keeps the project as it was saved, without half-made edits.
    private func finish(_ key: String?) {
        guard var changed = project else { return }
        changed.endedIn = key
        save(changed)
    }

    private func needed(_ draft: Project) -> Int? {
        guard let due = draft.due else { return nil }
        let math = store.planMath
        let before = math.calendar.period(after: period, by: -1)
        // The usual amount starts in this period, unless this one has its own.
        let ownAmount = project.map { $0.amount(in: period.key) != $0.amount(in: BudgetCalendar.key(after: period.key)) } ?? false
        let from = ownAmount ? period : before
        let saved = project == nil ? draft.startMinor : math.status(of: draft, through: from).saved
        return math.needed(saved: max(saved, draft.startMinor), target: draft.targetMinor, by: due, from: from)
    }

    private func effect(_ draft: Project) -> String {
        let math = store.planMath
        var changed = math
        if let i = changed.projects.firstIndex(where: { $0.id == draft.id }), project != nil { changed.projects[i] = draft } else { changed.projects.append(draft) }
        let verdict = draft.verdict(math.status(of: draft, through: period), math: math, period: period)
        let before = math.summary(period, now: Date()), after = changed.summary(period, now: Date())
        var out = "\(verdict.title). \(verdict.detail)"
        if let left = after.left, left < 0 {
            out += tr(" This period you would be \(PlanText.money(-left)) over.")
        } else if let was = before.perDay, let now = after.perDay, was != now {
            out += tr(" In this period you would have \(PlanText.money(now)) a day instead of \(PlanText.money(was)).")
        }
        return out
    }
}
