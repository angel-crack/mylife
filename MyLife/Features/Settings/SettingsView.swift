//
//  SettingsView.swift
//  MyLife
//
//  Everything that can be adjusted, in one place. Each row says how it is now,
//  so most questions are answered without going in.
//

import SwiftUI

struct SettingsView: View {
    @Environment(AuthService.self) private var auth
    @Environment(HealthStore.self) private var health
    @Environment(MobilityStore.self) private var mobility
    @Environment(MoneyStore.self) private var money
    @AppStorage(AppSettings.Key.appearance) private var appearance = AppearanceMode.system.rawValue
    @AppStorage(LocationTracker.enabledKey) private var recordsPlaces = false
    @AppStorage(AppSettings.Key.timelineDays) private var timelineDays = 3
    private let tracker = LocationTracker.shared

    var body: some View {
        List {
            Section {
                NavigationLink { AccountSettings() } label: {
                    row("Account", "person.fill", .blue, auth.state == .signedIn ? "Signed in" : "Signed out")
                }
                NavigationLink { PrivacySettings() } label: {
                    row("Lock & privacy", "lock.fill", .gray, AppLock.shared.isOn ? "Locked" : "")
                }
            }

            Section("The app") {
                NavigationLink { GeneralSettings() } label: {
                    row("Appearance & start", "circle.lefthalf.filled", .indigo, AppearanceMode(rawValue: appearance)?.label ?? "")
                }
                NavigationLink { TodaySettings() } label: { row("Today", "sun.horizon.fill", AppColors.daySky) }
                NavigationLink { NotificationSettings() } label: {
                    row("Notifications", "bell.badge.fill", .red, MoneyAlerts.shared.isOn && !MoneyAlerts.shared.isBlocked ? "On" : "Off")
                }
                NavigationLink { WidgetSettings() } label: { row("Widgets & Apple Watch", "square.grid.2x2.fill", .purple) }
            }

            Section("What Dawn records") {
                NavigationLink { TimelineSettings() } label: {
                    row("Timeline", "clock.fill", .orange, TimelineFilter.label(days: timelineDays))
                }
                NavigationLink { PlacesSettings() } label: {
                    row("Drives & places", "location.fill", .teal, !recordsPlaces ? "Off" : tracker.hasAlways ? "On" : "Needs permission")
                }
                NavigationLink { HealthSettings() } label: {
                    row("Apple Health", "heart.fill", .pink, health.isConnected ? "Connected" : "Off")
                }
            }

            if auth.state == .signedIn {
                Section("Money") {
                    NavigationLink { MoneySettingsView() } label: {
                        row("Periods & fixed expenses", "calendar", .green, "From day \(money.settings.startDay)")
                    }
                    NavigationLink { CategoriesView() } label: { row("Categories", "square.grid.2x2", .green, count(money.categories.count)) }
                    NavigationLink { RulesView() } label: { row("Rules", "wand.and.stars", .green, count(money.rules.count)) }
                    NavigationLink { WalletsView(period: .budget(money.currentPeriod)) } label: { row("Wallets", "wallet.bifold.fill", .green, count(money.wallets.count)) }
                }
            }

            Section {
                NavigationLink { DataSettings() } label: { row("Your data", "externaldrive.fill", .brown) }
                NavigationLink { AboutSettings() } label: { row("About Dawn", "info.circle.fill", .gray, AboutSettings.version) }
            }
        }
        .navigationTitle("Settings")
        .task {
            await MoneyAlerts.shared.refreshPermission()
            if auth.state == .signedIn, money.categories.isEmpty { await money.load() }
        }
    }

    private func count(_ n: Int) -> String { n == 0 ? "" : "\(n)" }

    private func row(_ title: String, _ symbol: String, _ tint: Color, _ value: String = "") -> some View {
        HStack(spacing: AppSpacing.md) {
            Image(systemName: symbol)
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(.white)
                .frame(width: 29, height: 29)
                .background(tint, in: RoundedRectangle(cornerRadius: 7, style: .continuous))
            Text(title)
            Spacer(minLength: AppSpacing.sm)
            Text(value).foregroundStyle(AppColors.secondaryText).lineLimit(1)
        }
    }
}

#Preview {
    NavigationStack { SettingsView() }
        .environment(AuthService.shared)
        .environment(HealthStore.shared)
        .environment(MoneyStore(eventRepository: nil))
}
