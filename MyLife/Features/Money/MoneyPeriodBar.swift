//
//  MoneyPeriodBar.swift
//  MyLife
//
//  The master period above Money's tabs: the budget period you're looking at,
//  ‹ › or a swipe to go to the previous/next one, and a menu for free ranges.
//

import SwiftUI

struct MoneyPeriodBar: View {
    @Environment(MoneyStore.self) private var store
    @Binding var period: MoneyPeriod
    @State private var customRange = false
    @State private var dragOffset: CGFloat = 0

    var body: some View {
        HStack(spacing: AppSpacing.sm) {
            arrow("chevron.left", offset: -1)

            Menu {
                Button {
                    period = .budget(store.currentPeriod)
                } label: {
                    Label("Current period", systemImage: "calendar.badge.clock")
                }
                Divider()
                ForEach(MoneyPeriod.presets, id: \.self) { preset in
                    Button {
                        period = preset
                    } label: {
                        if period == preset { Label(preset.label, systemImage: "checkmark") } else { Text(preset.label) }
                    }
                }
                Button("Custom Dates…") { customRange = true }
            } label: {
                VStack(spacing: 1) {
                    HStack(spacing: 4) {
                        Text(period.label).font(AppTypography.headline)
                        Image(systemName: "chevron.down").font(.caption2.weight(.bold)).foregroundStyle(AppColors.secondaryText)
                    }
                    .foregroundStyle(AppColors.primaryText)
                    Text(subtitle)
                        .font(AppTypography.caption)
                        .foregroundStyle(AppColors.secondaryText)
                }
                .frame(maxWidth: .infinity)
                .contentShape(Rectangle())
            }

            arrow("chevron.right", offset: 1)
        }
        .padding(.horizontal, AppSpacing.lg)
        .padding(.vertical, AppSpacing.xs)
        .offset(x: dragOffset / 4)
        .gesture(
            // Swipe the bar left/right to change period.
            DragGesture(minimumDistance: 20)
                .onChanged { dragOffset = $0.translation.width }
                .onEnded { value in
                    if value.translation.width < -60 { step(1) } else if value.translation.width > 60 { step(-1) }
                    withAnimation(.snappy) { dragOffset = 0 }
                }
        )
        .sheet(isPresented: $customRange) {
            NavigationStack { CustomRangeSheet(period: $period) }
                .presentationDetents([.medium])
        }
    }

    private var subtitle: String {
        guard let p = period.budgetPeriod else {
            let (from, to) = period.bounds()
            let last = Calendar.current.date(byAdding: .day, value: -1, to: to)!
            return from.map { "\($0.formatted(.dateTime.day().month(.abbreviated))) – \(last.formatted(.dateTime.day().month(.abbreviated)))" } ?? tr("Everything")
        }
        let now = Date()
        if now >= p.start && now < p.end {
            let left = Calendar.current.dateComponents([.day], from: Calendar.current.startOfDay(for: now), to: p.end).day ?? 0
            return tr("\(p.rangeText()) · \(left) day\(left == 1 ? "" : "s") left")
        }
        return p.rangeText()
    }

    @ViewBuilder
    private func arrow(_ symbol: String, offset: Int) -> some View {
        Button { step(offset) } label: {
            Image(systemName: symbol)
                .font(.body.weight(.semibold))
                .frame(width: 36, height: 36)
                .background(AppColors.surfaceGrouped, in: Circle())
        }
        .buttonStyle(.plain)
        .opacity(period.budgetPeriod == nil ? 0.3 : 1)
        .disabled(period.budgetPeriod == nil)
        .accessibilityLabel(offset < 0 ? "Previous period" : "Next period")
    }

    private func step(_ offset: Int) {
        guard let p = period.budgetPeriod else { return }
        Haptics.light()
        withAnimation(.snappy) { period = .budget(store.budgetCalendar.period(after: p, by: offset)) }
    }
}
