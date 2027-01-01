//
//  ProjectPieces.swift
//  MyLife
//
//  What the project screens are drawn with. No store here.
//

import SwiftUI

extension Project {
    var isOpen: Bool { endedIn == nil }

    var due: Date? { dueDate.flatMap { try? Date($0, strategy: Self.dayFormat) } }

    static func dayText(_ date: Date) -> String { date.formatted(dayFormat) }

    private static var dayFormat: Date.ISO8601FormatStyle { Date.ISO8601FormatStyle(timeZone: .current).year().month().day() }

    /// What to say first about it.
    func verdict(_ status: ProjectStatus, math: PlanMath, period: BudgetPeriod) -> (title: String, detail: String) {
        guard isOpen else { return (tr("Finished"), status.spent > 0 ? tr("You spent \(PlanText.money(status.spent)) on it.") : tr("Nothing was spent on it.")) }
        if status.saved >= targetMinor { return (tr("You have it all"), tr("Nothing more is set aside. Finish it when you're done paying for it.")) }
        let usual = amount(in: math.calendar.period(after: period, by: 1).key)
        guard let outlook = math.outlook(saved: status.saved, target: targetMinor, perPeriod: usual, from: period) else {
            return (tr("Nothing is being set aside"), tr("Choose an amount for each period to see when you would have it."))
        }
        let day = Self.long(outlook.date)
        let pace = tr("\(outlook.periods) more period\(outlook.periods == 1 ? "" : "s"), setting aside \(PlanText.money(usual)) in each one.")
        guard let due else { return (tr("Ready on \(day)"), pace) }
        if outlook.date <= due { return (tr("On track for \(day)"), pace) }
        if let needed = math.needed(saved: status.saved, target: targetMinor, by: due, from: period) {
            return (tr("You would have it on \(day)"), tr("To make it by \(Self.long(due)), set aside \(PlanText.money(needed)) in each period."))
        }
        return (tr("You would have it on \(day)"), tr("\(PlanText.money(targetMinor - status.saved)) still missing for \(Self.long(due))."))
    }

    static func long(_ date: Date) -> String {
        let thisYear = Calendar.current.isDate(date, equalTo: Date(), toGranularity: .year)
        return date.formatted(thisYear ? .dateTime.day().month(.wide) : .dateTime.day().month(.wide).year())
    }

    /// The usual amount between a smaller and a bigger one, in steps of $ 10.000.
    static func options(around usual: Int) -> [Int] {
        let step = 1_000_000
        func round(_ share: Double) -> Int { max(Int((Double(usual) * share / Double(step)).rounded()) * step, step) }
        return Array(Set([round(2.0 / 3), usual, round(1.5)])).sorted()
    }
}

/// One project on the Plan.
struct ProjectRow: View {
    let project: Project
    let status: ProjectStatus

    private var share: Double { min(max(Double(status.saved) / Double(project.targetMinor), 0), 1) }

    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            HStack {
                Text(project.name).fontWeight(.medium).lineLimit(1)
                Spacer()
                Text(status.saved >= project.targetMinor ? tr("All saved") : share.formatted(.percent.precision(.fractionLength(0)).rounded(rule: .down)))
                    .foregroundStyle(.secondary).monospacedDigit()
            }
            BudgetBar(share: share, isOver: false)
        }
        .padding(.vertical, AppSpacing.md)
        .contentShape(Rectangle())
    }
}

/// How much is saved, in ten blocks, and whether it will be ready in time.
struct ProjectHero: View {
    let project: Project
    let status: ProjectStatus
    let title: String
    let detail: String

    var body: some View {
        VStack(alignment: .leading, spacing: AppSpacing.lg) {
            VStack(alignment: .leading, spacing: 2) {
                Text(PlanText.money(status.saved)).font(.largeTitle.bold()).lineLimit(1).minimumScaleFactor(0.6)
                Text(project.isOpen ? "saved of \(PlanText.money(project.targetMinor))" : "saved in total").foregroundStyle(.secondary)
                if status.spent > 0, project.isOpen {
                    Text("\(PlanText.money(status.spent)) already spent, \(PlanText.money(status.left)) left to use").font(.footnote).foregroundStyle(.secondary)
                }
            }
            .accessibilityElement(children: .combine)
            HStack(spacing: 4) {
                ForEach(0..<10, id: \.self) { i in
                    let fill = min(max(Double(status.saved) / Double(project.targetMinor) * 10 - Double(i), 0), 1)
                    GeometryReader { geo in
                        ZStack(alignment: .leading) {
                            Rectangle().fill(Color.primary.opacity(0.12))
                            Rectangle().fill(Color.primary).frame(width: geo.size.width * fill)
                        }
                        .clipShape(Capsule())
                    }
                }
            }
            .frame(height: 10)
            .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 4) {
                Text(title).font(.title3.bold())
                Text(detail).font(AppTypography.subheadline).opacity(0.92)
            }
            .fixedSize(horizontal: false, vertical: true)
            .foregroundStyle(.white)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(AppSpacing.xl)
            .background(AppColors.daySky, in: RoundedRectangle(cornerRadius: 28, style: .continuous))
            .accessibilityElement(children: .combine)
        }
    }
}

/// When it would be ready with more or less in each period.
struct ProjectOptions: View {
    let project: Project
    let saved: Int
    let usual: Int
    let math: PlanMath
    let period: BudgetPeriod

    var body: some View {
        PlanCard(title: tr("If you set aside")) {
            let options = Project.options(around: usual)
            ForEach(options, id: \.self) { minor in
                if let outlook = math.outlook(saved: saved, target: project.targetMinor, perPeriod: minor, from: period) {
                    if minor != options.first { Divider() }
                    PlanLine(title: PlanText.money(minor), detail: tr("\(outlook.periods) period\(outlook.periods == 1 ? "" : "s")\(minor == usual ? tr(", your plan") : "")"),
                             value: outlook.date.formatted(.dateTime.day().month(.abbreviated).year()))
                }
            }
        }
    }
}

struct ProjectCosts: View {
    let costs: [Project.Cost]

    var body: some View {
        PlanCard(title: tr("What it will cost")) {
            ForEach(Array(costs.enumerated()), id: \.offset) { i, cost in
                if i > 0 { Divider() }
                HStack {
                    Text(cost.name).fontWeight(.medium)
                    Spacer()
                    Text(PlanText.money(cost.amountMinor)).fontWeight(.semibold).monospacedDigit()
                }
                .padding(.vertical, AppSpacing.md)
            }
        }
    }
}

struct PlanCard<Content: View>: View {
    let title: String
    @ViewBuilder let content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: AppSpacing.sm) {
            Text(title).font(AppTypography.subheadline.weight(.semibold)).foregroundStyle(.secondary)
                .padding(.horizontal, AppSpacing.xs).accessibilityAddTraits(.isHeader)
            VStack(spacing: 0) { content }
                .buttonStyle(.plain)
                .padding(.horizontal, AppSpacing.lg)
                .background(AppColors.surfaceGrouped, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
        }
    }
}
