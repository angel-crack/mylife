//
//  MoneySettingsView.swift
//  MyLife
//
//  Money Settings: how budget periods are cut, and fixed expenses.
//

import SwiftUI

struct MoneySettingsView: View {
    @Environment(MoneyStore.self) private var store

    var body: some View {
        List {
            Section {
                Stepper(value: Binding(
                    get: { store.settings.startDay },
                    set: { day in
                        var s = store.settings
                        s.startDay = day
                        Task { await store.saveSettings(s) }
                    }
                ), in: 1...28) {
                    LabeledContent("Periods start on day", value: "\(store.settings.startDay)")
                }
                NavigationLink {
                    PeriodTimelineEditor()
                } label: {
                    Label("Adjust period cuts", systemImage: "timeline.selection")
                }
                LabeledContent("Current period", value: "\(store.currentPeriod.title()) · \(store.currentPeriod.rangeText())")
                    .font(AppTypography.subheadline)
            } header: {
                Text("Periods")
            } footer: {
                Text("By default a period is a calendar month. Pick another start day (e.g. your payday), or move single cuts on the timeline: the period before gets shorter and the next one longer.")
            }

            Section {
                Toggle("Spending alerts", isOn: Binding(
                    get: { MoneyAlerts.shared.isOn && !MoneyAlerts.shared.isBlocked },
                    set: { on in
                        if on { Task { await MoneyAlerts.shared.turnOn(); MoneyAlerts.shared.markSeen(store) } } else { MoneyAlerts.shared.turnOff() }
                    }
                ))
                if MoneyAlerts.shared.isBlocked, let url = URL(string: UIApplication.openNotificationSettingsURLString) {
                    Link("Allow notifications in Settings", destination: url)
                }
            } header: {
                Text("Alerts")
            } footer: {
                Text("When a bank message arrives, Dawn tells you if a budget reached 80%, went over, or if the money won't last at your pace. Each one is said once.")
            }
            .task { await MoneyAlerts.shared.refreshPermission() }

            Section {
                NavigationLink {
                    FixedExpensesView(period: store.currentPeriod)
                } label: {
                    LabeledContent("Fixed expenses", value: "\(store.fixedExpenses.filter(\.active).count)")
                }
            } footer: {
                Text("Things you pay every period. Link a rule to one and it's marked paid whenever that rule catches the payment.")
            }

            if let error = store.errorMessage {
                Section { Text(error).foregroundStyle(AppColors.negative).font(AppTypography.caption) }
            }
        }
        .navigationTitle("Money Settings")
        .navigationBarTitleDisplayMode(.inline)
    }
}

/// The year as a bar cut into periods; drag a cut (like trimming a video) to move it.
struct PeriodTimelineEditor: View {
    @Environment(MoneyStore.self) private var store
    @State private var year = Calendar.current.component(.year, from: Date())
    /// While dragging: the cut being moved and where it would land.
    @State private var dragging: (key: String, date: Date)?

    private let colors: [Color] = [.blue, .teal]

    private var calendar: BudgetCalendar {
        var c = store.budgetCalendar
        if let dragging { c.move(dragging.key, to: dragging.date) }
        return c
    }

    var body: some View {
        let periods = calendar.periods(in: year)
        List {
            Section {
                Stepper(value: $year, in: 2020...2100) {
                    Text(String(year)).font(AppTypography.headline)
                }
                timeline(periods)
                    .frame(height: 74)
                    .listRowInsets(EdgeInsets(top: AppSpacing.md, leading: AppSpacing.lg, bottom: AppSpacing.md, trailing: AppSpacing.lg))
            } footer: {
                Text("Drag a handle left or right. Each period keeps at least \(BudgetCalendar.minimumDays) days.")
            }

            Section("Periods") {
                ForEach(periods) { p in
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(p.title()).font(AppTypography.subheadline.weight(.semibold))
                            Text("\(p.rangeText()) · \(p.days) days").font(AppTypography.caption).foregroundStyle(AppColors.secondaryText)
                        }
                        Spacer()
                        DatePicker("Starts", selection: Binding(
                            get: { p.start },
                            set: { date in
                                var c = store.budgetCalendar
                                c.move(p.key, to: date)
                                Task { await store.saveSettings(c.settings) }
                            }
                        ), in: store.budgetCalendar.allowedStarts(for: p.key), displayedComponents: .date)
                        .labelsHidden()
                        if store.settings.overrides[p.key] != nil {
                            Image(systemName: "pencil.circle.fill").foregroundStyle(.orange).accessibilityLabel("Moved by hand")
                        }
                    }
                }
            }

            if !store.settings.overrides.isEmpty {
                Section {
                    Button("Reset All Cuts", role: .destructive) {
                        var s = store.settings
                        s.overrides = [:]
                        Task { await store.saveSettings(s) }
                    }
                }
            }
        }
        .navigationTitle("Period Cuts")
        .navigationBarTitleDisplayMode(.inline)
    }

    private func timeline(_ periods: [BudgetPeriod]) -> some View {
        PeriodTimelineBar(periods: periods, colors: colors, draggingKey: dragging?.key) { key, date in
            if dragging == nil { Haptics.light() }
            dragging = (key, date)
        } onEnd: {
            guard let d = dragging else { return }
            var c = store.budgetCalendar
            c.move(d.key, to: d.date)
            dragging = nil
            Haptics.medium()
            Task { await store.saveSettings(c.settings) }
        }
    }
}

/// The bar itself: periods as segments, a handle at every cut.
private struct PeriodTimelineBar: View {
    let periods: [BudgetPeriod]
    let colors: [Color]
    let draggingKey: String?
    let onDrag: (String, Date) -> Void
    let onEnd: () -> Void

    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .topLeading) {
                ForEach(Array(periods.enumerated()), id: \.element.key) { i, p in
                    RoundedRectangle(cornerRadius: 4)
                        .fill(colors[i % 2].opacity(0.75))
                        .frame(width: max(x(p.end, geo.size.width) - x(p.start, geo.size.width) - 1, 1), height: 34)
                        .overlay {
                            Text(p.start.formatted(.dateTime.month(.narrow))).font(.caption2.weight(.bold)).foregroundStyle(.white)
                        }
                        .offset(x: x(p.start, geo.size.width), y: 8)
                }
                // A handle at every cut except the year's first start.
                ForEach(periods.dropFirst()) { p in
                    handle(p, width: geo.size.width)
                }
            }
            .coordinateSpace(name: "timeline")
        }
    }

    private var yearStart: Date { periods.first!.start }
    private var span: TimeInterval { periods.last!.end.timeIntervalSince(yearStart) }

    private func x(_ d: Date, _ width: CGFloat) -> CGFloat { width * d.timeIntervalSince(yearStart) / span }

    private func date(at x: CGFloat, _ width: CGFloat) -> Date {
        yearStart.addingTimeInterval(span * Double(min(max(x, 0), width) / width))
    }

    private func handle(_ p: BudgetPeriod, width: CGFloat) -> some View {
        let active = draggingKey == p.key
        return Capsule()
            .fill(active ? Color.orange : Color.white)
            .frame(width: active ? 8 : 6, height: 50)
            .shadow(radius: 2)
            .overlay(alignment: .bottom) {
                if active {
                    Text(p.start.formatted(.dateTime.day().month(.abbreviated)))
                        .font(.caption2.weight(.bold))
                        .padding(3)
                        .background(.orange, in: RoundedRectangle(cornerRadius: 4))
                        .foregroundStyle(.white)
                        .fixedSize()
                        .offset(y: 22)
                }
            }
            .frame(width: 28, height: 50)  // easier to grab than the thin line
            .contentShape(Rectangle())
            .offset(x: x(p.start, width) - 14, y: 0)
            .gesture(
                DragGesture(minimumDistance: 0, coordinateSpace: .named("timeline"))
                    .onChanged { value in onDrag(p.key, date(at: value.location.x, width)) }
                    .onEnded { _ in onEnd() }
            )
            .accessibilityLabel("Start of \(p.title()), \(p.start.formatted(date: .abbreviated, time: .omitted))")
    }
}
