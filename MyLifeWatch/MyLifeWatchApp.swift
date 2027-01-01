//
//  MyLifeWatchApp.swift
//  MyLifeWatch
//
//  MyLife on the wrist: today's habits (tap to log) and the day at a glance.
//  Complications open the page they show (mylife://habits, mylife://today).
//

import SwiftUI

@main
struct MyLifeWatchApp: App {
    @State private var store = WatchStore.shared
    @State private var page = WatchPage.habits
    @Environment(\.scenePhase) private var scenePhase

    init() {
        WatchStore.shared.activate()
    }

    var body: some Scene {
        WindowGroup {
            // No NavigationStack: on watchOS 27 the vertical pages get their own
            // navigation bar, and wrapping them (or each page) in a NavigationStack
            // nests two of them, which throws "Layout requested for visible
            // navigation bar ... nest wrapped navigation controllers" and kills the
            // app. Each page draws its title as the first row of its content.
            TabView(selection: $page) {
                HabitsPage().tag(WatchPage.habits)
                TodayPage().tag(WatchPage.today)
            }
            .tabViewStyle(.verticalPage)
            .environment(store)
            .onOpenURL { url in
                if let p = WatchPage(rawValue: url.host() ?? "") { page = p }
            }
            .onChange(of: scenePhase) { _, phase in
                if phase == .active { store.requestUpdate() }
            }
        }
    }
}

enum WatchPage: String, Hashable {
    case habits, today
}

// MARK: Habits

struct HabitsPage: View {
    @Environment(WatchStore.self) private var store

    var body: some View {
        let habits = store.habits
        let done = habits.filter(\.isDone).count
        ScrollView {
            PageTitle("Habits")
            if habits.isEmpty {
                Text(store.snapshot.updatedAt == .distantPast
                     ? "Open Dawn on your iPhone to bring your habits here."
                     : "No habits yet.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .padding(.top)
            } else {
                // The day's progress, under the title.
                HStack(spacing: 6) {
                    Ring(progress: Double(done) / Double(habits.count), tint: .teal, lineWidth: 2.5)
                        .frame(width: 14, height: 14)
                    Text("\(done) of \(habits.count) done")
                        .font(.footnote.monospacedDigit())
                        .foregroundStyle(.secondary)
                    Spacer(minLength: 0)
                }
                .padding(.horizontal, 4)
                .padding(.bottom, 2)
                LazyVGrid(columns: [GridItem(.flexible(), spacing: 6), GridItem(.flexible(), spacing: 6)], spacing: 6) {
                    // Not done first, so the next one to do is at the top.
                    ForEach(habits.filter { !$0.isDone } + habits.filter(\.isDone)) { habit in
                        WatchHabitTile(habit: habit) { store.tap(habit) }
                    }
                }
            }
        }
    }
}

struct WatchHabitTile: View {
    let habit: WidgetSnapshot.HabitItem
    let onTap: () -> Void

    var body: some View {
        Button(action: onTap) {
            VStack(spacing: 3) {
                FillIcon(habit: habit)
                    .font(.system(size: 22, weight: .semibold))
                    .frame(height: 28)
                Text(habit.name)
                    .font(.system(size: 11, weight: .medium))
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                Text(habit.caption)
                    .font(.system(size: 11, weight: .semibold).monospacedDigit())
                    .foregroundStyle(habit.isDone ? habit.tint : .secondary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
            }
            .padding(.vertical, 8)
            .frame(maxWidth: .infinity)
            .background(habit.tint.opacity(habit.isDone ? 0.28 : 0.14), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            .overlay(alignment: .topTrailing) {
                if habit.syncing == true {
                    Image(systemName: "arrow.up.circle").font(.system(size: 10)).foregroundStyle(.secondary).padding(5)
                } else if habit.isDone {
                    Image(systemName: "checkmark.circle.fill").font(.system(size: 11)).foregroundStyle(habit.tint).padding(5)
                } else if habit.isAutomatic {
                    Image(systemName: "sparkles").font(.system(size: 9, weight: .bold)).foregroundStyle(habit.tint).padding(6)
                }
            }
        }
        .buttonStyle(.plain)
        .disabled(habit.isAutomatic)
        .sensoryFeedback(trigger: habit.value) { _, new in new >= habit.target ? .success : .increase }
        .accessibilityLabel("\(habit.name), \(habit.caption)")
    }
}

/// A page's title, drawn in the content (there is no navigation bar).
struct PageTitle: View {
    let text: LocalizedStringKey
    init(_ text: LocalizedStringKey) { self.text = text }

    var body: some View {
        Text(text)
            .font(.title3.weight(.semibold))
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 4)
            .accessibilityAddTraits(.isHeader)
    }
}

// MARK: Today

struct TodayPage: View {
    @Environment(WatchStore.self) private var store

    var body: some View {
        let s = store.snapshot
        let fresh = Calendar.current.isDateInToday(s.day)
        List {
            PageTitle("Today")
                .listRowBackground(Color.clear)
                .listRowInsets(EdgeInsets())
            row("moon.zzz.fill", .indigo, tr("Sleep"),
                s.sleep.map { "\($0.asleepMinutes / 60)h \($0.asleepMinutes % 60)m" } ?? "—",
                s.sleep.map { tr("Score \($0.score) · \($0.label)") })
            row("figure.walk", .green, tr("Steps"),
                (fresh ? s.activity : nil).map { $0.steps.formatted() } ?? "—",
                (fresh ? s.activity : nil).map { tr("\($0.activeKcal) kcal active") })
            row("dollarsign.circle.fill", .orange, tr("Spent today"),
                s.spending.map { money(fresh ? $0.todayMinor : 0, $0.currency) } ?? "—",
                s.spending.map { tr("Month \(money($0.monthMinor, $0.currency))") })
            if s.updatedAt != .distantPast {
                Text("Updated \(s.updatedAt.formatted(.relative(presentation: .named)))")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .listRowBackground(Color.clear)
            }
        }
    }

    private func row(_ symbol: String, _ tint: Color, _ title: String, _ value: String, _ detail: String?) -> some View {
        HStack(spacing: 10) {
            Image(systemName: symbol).font(.title3).foregroundStyle(tint).frame(width: 26)
            VStack(alignment: .leading, spacing: 1) {
                Text(title).font(.caption2).foregroundStyle(.secondary)
                Text(value).font(.headline.monospacedDigit()).lineLimit(1).minimumScaleFactor(0.7)
                if let detail { Text(detail).font(.caption2).foregroundStyle(.secondary).lineLimit(1) }
            }
        }
    }

    private func money(_ minor: Int, _ currency: String) -> String {
        (Double(minor) / 100).formatted(.currency(code: currency).precision(.fractionLength(0)))
    }
}
