//
//  SpendCheckView.swift
//  MyLife
//
//  "Can I spend this?": type an amount and see what it does to the rest of
//  the period. Nothing is saved.
//

import SwiftUI

struct SpendCheckView: View {
    @Environment(MoneyStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State private var text = ""
    @State private var categoryId: String?
    @State private var saving = false
    @FocusState private var typing: Bool

    var body: some View {
        let period = store.currentPeriod
        let summary = store.planMath.summary(period, now: Date())
        let check = AmountInput.minorUnits(text).flatMap { SpendCheck(summary, minor: $0, categoryId: categoryId) }
        ScrollView {
            VStack(spacing: AppSpacing.xl) {
                VStack(spacing: AppSpacing.sm) {
                    CurrencyTextField("$ 0", text: $text)
                        .font(.system(size: 48, weight: .bold))
                        .multilineTextAlignment(.center)
                        .minimumScaleFactor(0.5)
                        .focused($typing)
                        .accessibilityLabel("Amount")
                    NavigationLink {
                        CategoryPickerView(selectedId: categoryId) { categoryId = $0?.id }
                    } label: {
                        Text(store.category(id: categoryId)?.name ?? tr("Choose a category"))
                            .fontWeight(.medium)
                            .padding(.horizontal, AppSpacing.lg).padding(.vertical, 10)
                            .background(AppColors.surfaceGrouped, in: Capsule())
                    }
                }
                .padding(.top, AppSpacing.xl)

                if let check {
                    answer(check, period: period, days: summary.daysLeft)
                    changes(check, projects: summary.projects > 0)
                    if check.verdict != .yes {
                        if store.projects != nil {
                            Button { saving = true } label: { Text("Save for it as a project").fontWeight(.semibold).frame(maxWidth: .infinity).padding(.vertical, 8) }
                                .buttonStyle(.bordered).buttonBorderShape(.capsule)
                        }
                        Text("Or wait for the new period, \(period.end.formatted(.dateTime.day().month(.wide))).")
                            .font(AppTypography.subheadline).foregroundStyle(.secondary)
                    }
                } else {
                    Text("Type what it costs. Nothing is saved.").foregroundStyle(.secondary)
                }
            }
            .padding(AppSpacing.lg)
            .frame(maxWidth: .infinity)
        }
        .sheet(isPresented: $saving) { NavigationStack { ProjectEditor(project: nil, period: period, targetMinor: AmountInput.minorUnits(text)) } }
        .scrollDismissesKeyboard(.interactively)
        .background(AppColors.groupedBackground)
        .navigationTitle("Can I spend this?")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Close") { dismiss() } } }
        .onAppear {
            #if DEBUG
            if text.isEmpty, let amount = UserDefaults.standard.string(forKey: "ask") { text = amount; return }
            #endif
            if text.isEmpty { typing = true }
        }
    }

    private func answer(_ c: SpendCheck, period: BudgetPeriod, days: Int) -> some View {
        let last = Calendar.current.date(byAdding: .day, value: -1, to: period.end) ?? period.end
        let title = switch c.verdict {
        case .yes: tr("Yes, you can")
        case .tight: tr("Yes, but it gets tight")
        case .no: c.leftBefore < 0 ? tr("You are already over") : tr("Not in this period")
        }
        let detail = c.leftAfter < 0
            ? tr("You would end \(PlanText.money(-c.leftAfter)) over.")
            : days == 1 ? tr("You would have \(PlanText.money(c.leftAfter)) left for today.")
            : tr("You would have \(PlanText.money(c.perDayAfter)) a day until \(last.formatted(.dateTime.day().month(.wide))).")
        return VStack(spacing: AppSpacing.xs) {
            Text(title).font(.title2.bold())
            Text(detail).opacity(0.9)
        }
        .multilineTextAlignment(.center)
        .foregroundStyle(c.verdict == .no ? .white : Color.primary)
        .frame(maxWidth: .infinity)
        .padding(AppSpacing.xl)
        .background(c.verdict == .no ? AppColors.daySky : AppColors.surfaceGrouped, in: RoundedRectangle(cornerRadius: 28, style: .continuous))
        .accessibilityElement(children: .combine)
    }

    private func changes(_ c: SpendCheck, projects: Bool) -> some View {
        VStack(alignment: .leading, spacing: AppSpacing.sm) {
            Text("What changes").font(AppTypography.subheadline.weight(.semibold)).foregroundStyle(.secondary).padding(.horizontal, AppSpacing.xs)
            VStack(spacing: 0) {
                if c.leftAfter < 0 {
                    PlanLine(title: tr("This period"), detail: tr("Now \(side(c.leftBefore))"), value: side(c.leftAfter))
                } else {
                    PlanLine(title: tr("Per day"), detail: tr("Now \(PlanText.money(c.perDayBefore))"), value: PlanText.money(c.perDayAfter))
                }
                if let before = c.budgetBefore, let after = c.budgetAfter {
                    Divider()
                    PlanLine(title: store.category(id: categoryId)?.name ?? tr("Category"), detail: tr("Now \(side(before))"), value: side(after))
                } else if categoryId != nil {
                    Divider()
                    PlanLine(title: store.category(id: categoryId)?.name ?? tr("Category"), detail: tr("This category has no budget"), value: "")
                }
                if projects {
                    Divider()
                    PlanLine(title: tr("Your projects"), detail: tr("Nothing is taken from them"), value: tr("No change"))
                }
            }
            .padding(.horizontal, AppSpacing.lg)
            .background(AppColors.surfaceGrouped, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
        }
    }

    private func side(_ minor: Int) -> String { minor < 0 ? tr("\(PlanText.money(-minor)) over") : tr("\(PlanText.money(minor)) left") }
}
