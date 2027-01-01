//
//  PlanView.swift
//  MyLife
//
//  What you can still spend: the sun marks how far the period is, the white
//  line how much of the money is gone. Line ahead of the sun = going too fast.
//

import SwiftUI

struct PlanView: View {
    @Environment(MoneyStore.self) private var store
    let period: BudgetPeriod
    @State private var editing = false
    @State private var asking = false
    @State private var addingProject = false

    var body: some View {
        let math = store.planMath
        let summary = math.summary(period, now: Date())
        ScrollView {
            VStack(alignment: .leading, spacing: AppSpacing.xl) {
                if let error = store.errorMessage {
                    Label(error, systemImage: "exclamationmark.triangle.fill").font(AppTypography.subheadline).foregroundStyle(AppColors.negative)
                }
                if store.plan == nil {
                    // Still loading, or the server couldn't be reached.
                    if store.isLoading { ProgressView().frame(maxWidth: .infinity).padding(.top, 80) } else { unavailable }
                } else if let left = summary.left {
                    hero(summary, left: left)
                    if period.key == store.currentPeriod.key, summary.daysLeft > 0 {
                        Button { asking = true } label: { Text("Can I spend this?").fontWeight(.semibold).frame(maxWidth: .infinity).padding(.vertical, 8) }
                            .buttonStyle(.borderedProminent).buttonBorderShape(.capsule)
                    }
                    if !MoneyAlerts.shared.isOn, !MoneyAlerts.shared.wasOffered { offer }
                    if let cash = store.cash(in: period) { CashCard(cash: cash) }
                    budgets(summary)
                    projects(math)
                    origin(summary)
                } else {
                    noIncome
                }
            }
            .padding(AppSpacing.lg)
        }
        .refreshable { await store.load() }
        .task(id: period) { await store.ensureLoaded(.budget(period)) }
        .sheet(isPresented: $addingProject) { NavigationStack { ProjectEditor(project: nil, period: store.currentPeriod) } }
        .sheet(isPresented: $asking) { NavigationStack { SpendCheckView() } }
        #if DEBUG
        .task(id: store.plan) { if store.plan != nil, UserDefaults.standard.string(forKey: "ask") != nil { asking = true } }
        #endif
        .sheet(isPresented: $editing) {
            if let plan = store.plan { NavigationStack { PlanEditor(plan: plan, period: period) } }
        }
    }

    // MARK: Hero

    private func hero(_ s: PlanMath.Summary, left: Int) -> some View {
        let open = s.daysLeft > 0
        let last = Calendar.current.date(byAdding: .day, value: -1, to: period.end) ?? period.end
        let day = Date.FormatStyle.dateTime.day().month(.abbreviated)
        let value = if left < 0 { "\(money(-left)) over" } else if open { money(s.perDay ?? 0) } else { "\(money(left)) left" }
        let caption = if left < 0 { open ? tr("with \(days(s.daysLeft)) to go") : tr("at the end") } else { open ? tr("a day until \(last.formatted(day))") : tr("at the end") }
        return VStack(alignment: .leading, spacing: AppSpacing.md) {
            ArcCard(sun: open ? s.timeShare : nil, line: s.moneyShare, value: value, caption: caption,
                    start: period.start.formatted(day), end: last.formatted(day))
                .accessibilityValue("\(percent(s.moneyShare)) of the money spent, \(percent(s.timeShare)) of the period gone")
            VStack(alignment: .leading, spacing: AppSpacing.xs) {
                Text(sentence(s, left: left))
                ForEach(notes, id: \.self) { Text($0).font(.footnote) }
            }
            .foregroundStyle(.secondary)
            .padding(.horizontal, AppSpacing.xs)
        }
    }

    private func sentence(_ s: PlanMath.Summary, left: Int) -> String {
        guard s.daysLeft > 0 else { return tr("You spent \(money(s.spent)) of \(money(s.toSpend ?? 0)).") }
        if left < 0 { return tr("You have spent \(money(s.spent)) of \(money(s.toSpend ?? 0)).") }
        let start = tr("\(money(left)) left, \(days(s.daysLeft)) to go.")
        guard let end = s.projectedLeft else { return start }
        return end < 0 ? tr("\(start) At this pace you would close \(money(-end)) over.") : tr("\(start) At this pace you would have \(money(end)) to spare.")
    }

    /// The number is only as good as what's recorded: say what's missing and how fresh it is.
    private var notes: [String] {
        var out: [String] = []
        let missing = store.leftOut(of: period)
        if missing > 0 { out.append(tr("\(missing) movement\(missing == 1 ? "" : "s") not counted: no amount yet, or not in pesos.")) }
        if store.projectsFailed { out.append(tr("Your projects couldn't be read, so nothing is set aside for them here.")) }
        if let last = store.transactions.map(\.date).max() { out.append(tr("Last movement \(last.formatted(.relative(presentation: .named))).")) }
        return out
    }

    private var offer: some View {
        card {
            VStack(alignment: .leading, spacing: AppSpacing.sm) {
                Text("Want a warning before you go over?").fontWeight(.medium)
                Text("Dawn can notify you when a budget reaches 80% or runs out.").font(.footnote).foregroundStyle(.secondary)
                HStack(spacing: AppSpacing.xl) {
                    Button("Turn on") { Task { await MoneyAlerts.shared.turnOn(); MoneyAlerts.shared.markSeen(store) } }.fontWeight(.semibold).foregroundStyle(AppColors.accent)
                    Button("Not now") { MoneyAlerts.shared.dismissOffer() }.foregroundStyle(Color.secondary)
                }
                .padding(.top, 2)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.vertical, AppSpacing.md)
        }
    }

    // MARK: Budgets

    @ViewBuilder
    private func budgets(_ s: PlanMath.Summary) -> some View {
        VStack(alignment: .leading, spacing: AppSpacing.sm) {
            header(tr("Budgets"), action: s.budgets.isEmpty ? nil : tr("Edit"))
            card {
                if s.budgets.isEmpty {
                    Button { editing = true } label: {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Split it into budgets").fontWeight(.medium)
                            Text("Dawn can suggest them from what you usually spend.").font(.footnote).foregroundStyle(.secondary)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.vertical, AppSpacing.md)
                    }
                } else {
                    ForEach(s.budgets) { item in
                        NavigationLink { BudgetDetailView(categoryId: item.id, period: period) } label: { row(item) }
                        Divider()
                    }
                    LabeledContent("Everything else", value: tr("\(money(s.spentElsewhere)) spent")).padding(.vertical, AppSpacing.md)
                }
            }
        }
    }

    private func row(_ item: PlanMath.BudgetStatus) -> some View {
        VStack(alignment: .leading, spacing: 7) {
            HStack {
                Text(store.category(id: item.id)?.name ?? tr("Category")).fontWeight(.medium)
                Spacer()
                Text(item.isOver ? "\(money(-item.left)) over" : "\(money(item.left)) left")
                    .fontWeight(item.isOver ? .bold : .regular)
                    .foregroundStyle(item.isOver ? AppColors.accent : Color.secondary)
                    .monospacedDigit()
            }
            BudgetBar(share: item.share, isOver: item.isOver)
        }
        .padding(.vertical, AppSpacing.md)
        .contentShape(Rectangle())
    }

    // MARK: Projects

    @ViewBuilder
    private func projects(_ math: PlanMath) -> some View {
        if let all = store.projects {
            let open = all.filter(\.isOpen)
            VStack(alignment: .leading, spacing: AppSpacing.sm) {
                HStack {
                    Text("Projects").fontWeight(.semibold).foregroundStyle(.secondary).accessibilityAddTraits(.isHeader)
                    Spacer()
                    if !open.isEmpty { Button("New") { addingProject = true } }
                }
                .font(AppTypography.subheadline)
                .padding(.horizontal, AppSpacing.xs)
                card {
                    if open.isEmpty {
                        Button { addingProject = true } label: {
                            VStack(alignment: .leading, spacing: 2) {
                                Text("Save for something").fontWeight(.medium)
                                Text("A trip, a laptop, an emergency fund. Dawn sets the money aside in each period.").font(.footnote).foregroundStyle(.secondary)
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.vertical, AppSpacing.md)
                            .contentShape(Rectangle())
                        }
                    }
                    ForEach(open) { project in
                        if project.id != open.first?.id { Divider() }
                        NavigationLink { ProjectDetailView(projectId: project.id) } label: {
                            ProjectRow(project: project, status: math.status(of: project, through: store.currentPeriod))
                        }
                    }
                    if open.count < all.count {
                        Divider()
                        NavigationLink { FinishedProjectsView() } label: {
                            Text("Finished (\(all.count - open.count))").foregroundStyle(.secondary)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .padding(.vertical, AppSpacing.md).contentShape(Rectangle())
                        }
                    }
                }
            }
        }
    }

    // MARK: Where it comes from

    private func origin(_ s: PlanMath.Summary) -> some View {
        VStack(alignment: .leading, spacing: AppSpacing.sm) {
            header(tr("Where it comes from"), action: s.budgets.isEmpty ? tr("Edit") : nil)
            card {
                NavigationLink { PayView(period: period) } label: {
                    PlanLine(title: tr("Income"), detail: incomeDetail(s.income), value: money(s.income.used ?? 0))
                }
                Divider()
                let unsorted = store.unsortedIncome(in: period)
                if !unsorted.isEmpty {
                    NavigationLink { PayView(period: period) } label: {
                        PlanLine(title: tr("Received, no category"), detail: tr("Not counted until you sort it"),
                                 value: money(unsorted.reduce(0) { $0 + ($1.amountMinor ?? 0) }))
                    }
                    Divider()
                }
                NavigationLink { FixedExpensesView(period: period) } label: {
                    PlanLine(title: tr("Fixed expenses"), detail: tr("Kept aside, paid or not"), value: "− \(money(s.fixed))")
                }
                Divider()
                if s.projects != 0 {
                    PlanLine(title: tr("Projects"), detail: s.projects > 0 ? tr("Set aside in this period") : tr("Left over from a finished one"),
                             value: "\(s.projects > 0 ? "−" : "+") \(money(abs(s.projects)))")
                    Divider()
                }
                PlanLine(title: tr("To spend"), detail: tr("\(money(s.spent)) spent so far"), value: money(s.toSpend ?? 0))
            }
        }
    }

    private func incomeDetail(_ income: PlanMath.Income) -> String {
        guard let expected = income.expected else { return tr("What has arrived") }
        if income.received == 0 { return store.plan?.incomeMinor == nil ? tr("Careful estimate, not paid yet") : tr("Your figure, not paid yet") }
        guard income.isComplete else { return tr("\(money(income.received)) arrived so far") }
        let extra = income.received - expected
        if extra == 0 { return tr("Arrived as expected") }
        return extra > 0 ? tr("\(money(abs(extra))) more than expected") : tr("\(money(abs(extra))) less than expected")
    }

    // MARK: Without data

    private var noIncome: some View {
        VStack(alignment: .leading, spacing: AppSpacing.md) {
            Text("How much can you count on?").font(AppTypography.title)
            Text("Dawn hasn't seen any pay yet. Enter what you usually earn in a period, or put your pay in an income category like Salary, and it works out the rest.")
                .foregroundStyle(.secondary)
            Button { editing = true } label: { Text("Set up your plan").fontWeight(.semibold).frame(maxWidth: .infinity).padding(.vertical, 6) }
                .buttonStyle(.borderedProminent).buttonBorderShape(.capsule)
        }
        .padding(.top, AppSpacing.xl)
    }

    private var unavailable: some View {
        VStack(alignment: .leading, spacing: AppSpacing.sm) {
            Text("Your plan isn't available").font(AppTypography.headline)
            Text("It couldn't be read from the server. Pull down to try again.").foregroundStyle(.secondary)
        }
        .padding(.top, AppSpacing.xl)
    }

    // MARK: Pieces

    private func header(_ title: String, action: String?) -> some View {
        HStack {
            Text(title).fontWeight(.semibold).foregroundStyle(.secondary).accessibilityAddTraits(.isHeader)
            Spacer()
            if let action { Button(action) { editing = true } }
        }
        .font(AppTypography.subheadline)
        .padding(.horizontal, AppSpacing.xs)
    }

    private func card<Content: View>(@ViewBuilder _ content: () -> Content) -> some View {
        VStack(spacing: 0) { content() }
            .buttonStyle(.plain)
            .padding(.horizontal, AppSpacing.lg)
            .background(AppColors.surfaceGrouped, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
    }

    private func money(_ minor: Int) -> String { PlanText.money(minor) }
    private func days(_ n: Int) -> String { tr("\(n) day\(n == 1 ? "" : "s")") }
    private func percent(_ share: Double) -> String { share.formatted(.percent.precision(.fractionLength(0))) }
}

enum PlanText {
    /// Whole pesos: cents only add noise to a plan. The sign and the number stay on one line.
    static func money(_ minor: Int) -> String { CurrencyFormatting.text(minor: minor / 100 * 100).replacingOccurrences(of: " ", with: "\u{00A0}") }
}

struct PlanLine: View {
    let title: String
    let detail: String
    let value: String

    var body: some View {
        HStack(spacing: AppSpacing.md) {
            VStack(alignment: .leading, spacing: 1) {
                Text(title).fontWeight(.medium)
                Text(detail).font(.footnote).foregroundStyle(.secondary)
            }
            Spacer(minLength: 0)
            Text(value).fontWeight(.semibold).monospacedDigit().lineLimit(1).minimumScaleFactor(0.8)
        }
        .padding(.vertical, 10)
        .contentShape(Rectangle())
    }
}

struct BudgetBar: View {
    let share: Double
    let isOver: Bool
    var height: CGFloat = 6

    var body: some View {
        GeometryReader { geo in
            Capsule().fill(Color.primary.opacity(0.12))
            Capsule().fill(isOver ? AppColors.accent : Color.primary).frame(width: share > 0 ? max(geo.size.width * share, height) : 0)
        }
        .frame(height: height)
        .accessibilityHidden(true)
    }
}

/// One budget: how it's going and the movements in it.
struct BudgetDetailView: View {
    @Environment(MoneyStore.self) private var store
    let categoryId: String
    let period: BudgetPeriod

    var body: some View {
        let status = store.planMath.summary(period, now: Date()).budgets.first { $0.id == categoryId }
        let fixedIds = Set(store.fixedExpenses.filter(\.active).map(\.id))
        let items = store.transactions
            .filter { $0.categoryId == categoryId && $0.date >= period.start && $0.date < period.end && $0.projectId == nil && !($0.fixedExpenseId.map(fixedIds.contains) ?? false) }
            .sorted { $0.date > $1.date }
        List {
            if let status {
                Section {
                    VStack(alignment: .leading, spacing: AppSpacing.md) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(status.isOver ? "\(PlanText.money(-status.left)) over" : "\(PlanText.money(status.left)) left")
                                .font(.largeTitle.bold()).foregroundStyle(status.isOver ? AppColors.accent : .primary)
                                .lineLimit(1).minimumScaleFactor(0.6)
                            Text("You spent \(PlanText.money(max(status.spent, 0))) of \(PlanText.money(status.budget)).").foregroundStyle(.secondary)
                        }
                        BudgetBar(share: status.share, isOver: status.isOver, height: 10)
                    }
                    .listRowBackground(Color.clear)
                    .listRowInsets(EdgeInsets(top: 0, leading: AppSpacing.xs, bottom: 0, trailing: AppSpacing.xs))
                }
            }
            Section {
                if items.isEmpty { Text("Nothing in this period yet.").foregroundStyle(.secondary) }
                ForEach(items) { t in
                    NavigationLink { TransactionDetailView(transactionId: t.id) } label: {
                        TransactionRow(transaction: t, category: store.category(id: t.categoryId))
                    }
                }
            }
        }
        .navigationTitle(store.category(id: categoryId)?.name ?? tr("Budget"))
        .navigationBarTitleDisplayMode(.inline)
    }
}

/// The payments counted as income, so a wrong one can be found and fixed.
struct PayView: View {
    @Environment(MoneyStore.self) private var store
    let period: BudgetPeriod

    var body: some View {
        let math = store.planMath
        let income = math.income(in: period, now: Date())
        let items = store.transactions.filter { store.isPay($0) && math.payPeriod($0.date).key == period.key }.sorted { $0.date > $1.date }
        List {
            Section {
                if let expected = income.expected { LabeledContent("Counted on", value: PlanText.money(expected)) }
                LabeledContent("Arrived", value: PlanText.money(income.received))
            } footer: {
                Text(store.plan?.incomeMinor == nil
                     ? "Until your pay arrives, Dawn counts on the lowest of your last 6 periods, leaving out unusually low ones."
                     : "Until your pay arrives, Dawn counts on the figure you set in your plan.")
            }
            Section {
                if items.isEmpty { Text("No pay for this period yet.").foregroundStyle(.secondary) }
                ForEach(items) { t in
                    NavigationLink { TransactionDetailView(transactionId: t.id) } label: {
                        TransactionRow(transaction: t, category: store.category(id: t.categoryId))
                    }
                }
            } header: {
                Text("Pay")
            } footer: {
                Text("Money in an income category counts as pay. If something here isn't, or one is missing, change its category.")
            }
            let unsorted = store.unsortedIncome(in: period)
            if !unsorted.isEmpty {
                Section {
                    ForEach(unsorted) { t in
                        NavigationLink { TransactionDetailView(transactionId: t.id) } label: { TransactionRow(transaction: t, category: nil) }
                    }
                } header: {
                    Text("Received, no category")
                } footer: {
                    Text("Choose Salary or another income category if it's pay. If it's money back for something, choose that category and it lowers what you spent there.")
                }
            }
        }
        .navigationTitle("Income")
        .navigationBarTitleDisplayMode(.inline)
    }
}
