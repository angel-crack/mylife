//
//  SettingsPages.swift
//  MyLife
//
//  The screens behind each row of Settings.
//

import CoreLocation
import SwiftData
import SwiftUI

/// Dawn's page in the iPhone's Settings, for permissions.
private struct SystemSettingsLink: View {
    var title = tr("Open iPhone Settings")
    var body: some View {
        if let url = URL(string: UIApplication.openSettingsURLString) { Link(title, destination: url) }
    }
}

private struct ErrorText: View {
    let text: String?
    var body: some View {
        if let text { Text(text).font(AppTypography.caption).foregroundStyle(AppColors.negative) }
    }
}

/// A plain HStack: a Label inside LabeledContent makes list rows several times too tall.
private struct StatusRow: View {
    let title: String
    let value: String
    let ok: Bool

    var body: some View {
        HStack(spacing: AppSpacing.sm) {
            Text(title)
            Spacer(minLength: AppSpacing.md)
            Group {
                Image(systemName: ok ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
                Text(value)
            }
            .foregroundStyle(ok ? AppColors.positive : AppColors.warning)
        }
    }
}

// MARK: Account

struct AccountSettings: View {
    @Environment(AuthService.self) private var auth
    @State private var confirmSignOut = false
    private let pending = PendingReports.shared

    var body: some View {
        List {
            Section {
                switch auth.state {
                case .signedIn: Label("Signed in", systemImage: "checkmark.seal.fill").foregroundStyle(AppColors.positive)
                case .signingIn: HStack { ProgressView(); Text("Signing in…") }
                case .signedOut: Button("Sign In") { Task { await auth.signIn() } }
                }
                ErrorText(text: auth.lastError)
            } footer: {
                Text("Uses your Negentropix sign-in. Bank notifications sent with the Report Transaction shortcut need you to be signed in here.")
            }
            Section {
                LabeledContent("Bank messages waiting", value: "\(pending.items.count)")
            } footer: {
                Text("Messages that couldn't reach the server are kept here and sent by themselves when there's a connection.")
            }
            if auth.state == .signedIn {
                Section { Button("Sign Out", role: .destructive) { confirmSignOut = true } }
            }
        }
        .navigationTitle("Account")
        .navigationBarTitleDisplayMode(.inline)
        .confirmationDialog("Sign out of Dawn?", isPresented: $confirmSignOut, titleVisibility: .visible) {
            Button("Sign Out", role: .destructive) { Task { await auth.signOut() } }
        } message: {
            Text("Money stops updating and new bank messages won't be recorded until you sign in again.")
        }
    }
}

// MARK: Lock & privacy

struct PrivacySettings: View {
    @AppStorage(AppSettings.Key.appLockDelay) private var delay = 0
    @AppStorage(AppSettings.Key.todaySpending) private var todaySpending = true
    @AppStorage(AppSettings.Key.widgetSpending) private var widgetSpending = true
    private let lock = AppLock.shared

    var body: some View {
        List {
            Section {
                Toggle("Require Face ID", isOn: Binding(get: { lock.isOn }, set: { on in Task { await lock.set(on) } }))
                if lock.isOn {
                    Picker("Lock", selection: $delay) {
                        Text("Right away").tag(0)
                        Text("After 1 minute").tag(60)
                        Text("After 5 minutes").tag(300)
                        Text("After 15 minutes").tag(900)
                    }
                }
                ErrorText(text: lock.error)
            } footer: {
                Text("If Face ID fails you can use the iPhone's code. Widgets, shortcuts and bank messages keep working while Dawn is locked.")
            }
            Section {
                Toggle("Spending on Today", isOn: $todaySpending)
                Toggle("Spending on widgets and Watch", isOn: $widgetSpending)
            } header: {
                Text("Show amounts")
            } footer: {
                Text("Turn these off so nobody sees what you spend over your shoulder. Money itself doesn't change.")
            }
        }
        .navigationTitle("Lock & Privacy")
        .navigationBarTitleDisplayMode(.inline)
        .onChange(of: widgetSpending) { _, _ in WidgetSync.shared.refresh() }
    }
}

// MARK: The app

struct GeneralSettings: View {
    @AppStorage(AppSettings.Key.appearance) private var appearance = AppearanceMode.system.rawValue
    @AppStorage(AppSettings.Key.opensOn) private var opensOn = AppTab.today.rawValue

    var body: some View {
        List {
            Section {
                Picker("Appearance", selection: $appearance) {
                    ForEach(AppearanceMode.allCases) { Text($0.label).tag($0.rawValue) }
                }
                .pickerStyle(.segmented)
                .listRowBackground(Color.clear)
                .listRowInsets(EdgeInsets())
            } header: {
                Text("Appearance")
            }
            Section {
                // iOS keeps the language of each app: this opens Dawn's page there.
                if let url = URL(string: UIApplication.openSettingsURLString) {
                    Link(destination: url) {
                        HStack {
                            Text("Language").foregroundStyle(AppColors.primaryText)
                            Spacer()
                            Text(verbatim: AppLanguage.current == "es" ? "Español" : "English").foregroundStyle(AppColors.secondaryText)
                            Image(systemName: "arrow.up.forward").font(.footnote).foregroundStyle(AppColors.secondaryText).accessibilityHidden(true)
                        }
                    }
                }
            } footer: {
                Text("Opens Dawn in the iPhone's Settings: tap Language and choose. Widgets and the Apple Watch follow it.")
            }
            Section {
                Picker("Opens on", selection: $opensOn) {
                    ForEach(AppTab.allCases, id: \.rawValue) { Text($0.label).tag($0.rawValue) }
                }
            } footer: {
                Text("The first tab when Dawn starts from scratch.")
            }
        }
        .navigationTitle("Language & Appearance")
        .navigationBarTitleDisplayMode(.inline)
    }
}

struct TodaySettings: View {
    @AppStorage(AppSettings.Key.todaySentence) private var sentence = true
    @AppStorage(AppSettings.Key.todayHabits) private var habits = true
    @AppStorage(AppSettings.Key.todayDay) private var day = true
    @AppStorage(AppSettings.Key.todayLatest) private var latest = true
    @AppStorage(AppSettings.Key.todaySpending) private var spending = true

    var body: some View {
        List {
            Section {
                Toggle("Summary sentence", isOn: $sentence)
                Toggle("Habits", isOn: $habits)
                Toggle("Your day", isOn: $day)
                Toggle("Spending", isOn: $spending)
                Toggle("Latest events", isOn: $latest)
            } header: {
                Text("Show")
            } footer: {
                Text("The sun's arc is always there, and last night's sleep in the morning.")
            }
        }
        .navigationTitle("Today")
        .navigationBarTitleDisplayMode(.inline)
    }
}

struct NotificationSettings: View {
    @Environment(MoneyStore.self) private var store
    @State private var muted = AppSettings.mutedAlerts
    private let alerts = MoneyAlerts.shared

    var body: some View {
        let on = alerts.isOn && !alerts.isBlocked
        List {
            Section {
                Toggle("Spending alerts", isOn: Binding(
                    get: { on },
                    set: { on in
                        if on { Task { await alerts.turnOn(); alerts.markSeen(store) } } else { alerts.turnOff() }
                    }
                ))
                if alerts.isBlocked { SystemSettingsLink(title: tr("Allow notifications in iPhone Settings")) }
            } footer: {
                Text("When a bank message arrives, Dawn checks your plan and tells you if something changed. Each thing is said once.")
            }
            if on {
                Section("Tell me when") {
                    ForEach(PlanAlertCheck.Kind.allCases) { kind in
                        Toggle(isOn: Binding(
                            get: { !muted.contains(kind.rawValue) },
                            set: { on in
                                if on { muted.remove(kind.rawValue) } else { muted.insert(kind.rawValue) }
                                UserDefaults.standard.set(muted.sorted(), forKey: AppSettings.Key.mutedAlerts)
                            }
                        )) {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(kind.title)
                                Text(kind.detail).font(AppTypography.caption).foregroundStyle(AppColors.secondaryText)
                            }
                        }
                    }
                }
            }
        }
        .navigationTitle("Notifications")
        .navigationBarTitleDisplayMode(.inline)
        .task { await alerts.refreshPermission() }
    }
}

struct WidgetSettings: View {
    @AppStorage(AppSettings.Key.widgetSpending) private var spending = true
    @State private var updated = false

    var body: some View {
        List {
            Section {
                Toggle("Show spending", isOn: $spending)
            } footer: {
                Text("On the Today widget, the Lock Screen and the Apple Watch.")
            }
            Section {
                Button(updated ? "Updated" : "Update Now") {
                    WidgetSync.shared.refresh(force: true)
                    updated = true
                }
                .disabled(updated)
            } footer: {
                Text("They update by themselves when something changes. Use this if one looks out of date.")
            }
            Section("Add a widget") {
                Text("Touch and hold the Home Screen, tap Edit, then Add Widget and search for Dawn. There are widgets for habits, for the whole day and for the Lock Screen.")
                    .font(AppTypography.subheadline)
            }
        }
        .navigationTitle("Widgets & Apple Watch")
        .navigationBarTitleDisplayMode(.inline)
        .onChange(of: spending) { _, _ in WidgetSync.shared.refresh() }
    }
}

// MARK: What Dawn records

extension TimelineFilter {
    static func label(days: Int) -> String {
        switch days {
        case 1: tr("Today")
        case 0: tr("All time")
        default: tr("Last \(days) days")
        }
    }
}

struct TimelineSettings: View {
    @AppStorage(AppSettings.Key.timelineDays) private var days = 3
    @AppStorage(AppSettings.Key.timelineNewestFirst) private var newestFirst = true
    @AppStorage(AppSettings.Key.timelineSample) private var sample = false

    var body: some View {
        List {
            Section {
                Picker("Starts with", selection: $days) {
                    ForEach([1, 3, 7, 30, 0], id: \.self) { Text(TimelineFilter.label(days: $0)).tag($0) }
                }
                Picker("Order", selection: $newestFirst) {
                    Text("Newest day first").tag(true)
                    Text("Oldest day first").tag(false)
                }
                Toggle("Show example data", isOn: $sample)
            } footer: {
                Text("What the Timeline shows when you open it. You can still change it there for a moment.")
            }
        }
        .navigationTitle("Timeline")
        .navigationBarTitleDisplayMode(.inline)
    }
}

struct PlacesSettings: View {
    @Environment(MobilityStore.self) private var store
    @AppStorage(AppSettings.Key.autoPlaces) private var automatic = true
    @AppStorage(AppSettings.Key.minimumStay) private var minimumStay = 10
    @AppStorage(AppSettings.Key.preciseArrival) private var precise = true
    @State private var isOn = LocationTracker.shared.isEnabled
    private let tracker = LocationTracker.shared

    var body: some View {
        List {
            Section {
                Toggle("Record drives and places", isOn: $isOn)
                if isOn {
                    permission(tr("Location"), tracker.hasAlways ? tr("Always") : tr("Not always"), ok: tracker.hasAlways)
                    if tracker.motionAvailable { permission(tr("Motion & Fitness"), tracker.motionAuthorized ? tr("Allowed") : tr("Not allowed"), ok: tracker.motionAuthorized) }
                    if !tracker.hasAlways || (tracker.motionAvailable && !tracker.motionAuthorized) { SystemSettingsLink() }
                }
            } footer: {
                Text("Turning it off stops recording; what you already have stays.")
            }

            Section {
                Toggle("Register places by themselves", isOn: $automatic)
                Picker("After staying", selection: $minimumStay) {
                    ForEach([10, 15, 20, 30, 60], id: \.self) { Text($0 == 60 ? "1 hour" : "\($0) minutes").tag($0) }
                }
                Toggle("Use GPS when I arrive", isOn: $precise)
            } header: {
                Text("Places")
            } footer: {
                Text("One GPS reading on arrival tells one building from the next. Off, places can be about a hundred meters away. Places are named with Apple Maps, which gets their coordinates.")
            }

            if !store.hiddenPlaces.isEmpty {
                Section {
                    ForEach(store.hiddenPlaces) { p in
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(p.name)
                                Text(p.isRemoved == true ? "Removed" : "Merged into \(store.places.first { $0.id == p.mergedInto }?.name ?? tr("another place"))")
                                    .font(AppTypography.caption)
                                    .foregroundStyle(AppColors.secondaryText)
                            }
                            Spacer()
                            Button(p.isRemoved == true ? "Restore" : "Separate") { store.restore(p) }.buttonStyle(.bordered).controlSize(.small)
                        }
                    }
                } header: {
                    Text("Removed and merged")
                }
            }
        }
        .navigationTitle("Drives & Places")
        .navigationBarTitleDisplayMode(.inline)
        .onAppear { store.reload() }
        .onChange(of: isOn) { _, on in on ? tracker.enable() : tracker.disable() }
        .onChange(of: [automatic ? 1 : 0, minimumStay]) { _, _ in
            store.reload()
            Task { await tracker.registerPlaces() }
        }
    }

    private func permission(_ title: String, _ value: String, ok: Bool) -> some View {
        StatusRow(title: title, value: value, ok: ok)
    }
}

struct HealthSettings: View {
    @Environment(HealthStore.self) private var health

    var body: some View {
        List {
            Section {
                switch health.state {
                case .unavailable: Text("Health isn't available on this device.")
                case .notConnected: Button("Connect Apple Health") { Task { await health.connect() } }
                default:
                    Label("Connected", systemImage: "checkmark.seal.fill").foregroundStyle(AppColors.positive)
                    LabeledContent("Nights with sleep, last 30 days", value: "\(health.nights.count)")
                    if let updated = health.lastUpdated { LabeledContent("Last read", value: updated.formatted(date: .omitted, time: .shortened)) }
                    Button("Read Again") { Task { await health.load() } }
                }
                if case .failed(let message) = health.state { ErrorText(text: message) }
            } footer: {
                Text("Dawn only reads. To choose what it can see, open the Health app: your picture → Apps → Dawn.")
            }
        }
        .navigationTitle("Apple Health")
        .navigationBarTitleDisplayMode(.inline)
        .task { await health.loadIfConnected() }
    }
}

// MARK: Your data

struct DataSettings: View {
    @Environment(\.modelContext) private var context
    @Environment(MobilityStore.self) private var mobility
    @Environment(\.eventRepository) private var events
    @Environment(\.habitRepository) private var habits
    @State private var counts: [(String, Int)] = []
    @State private var samples = 0
    @State private var file: URL?
    @State private var error: String?
    @State private var confirmLocation = false

    var body: some View {
        List {
            Section {
                ForEach(counts, id: \.0) { LabeledContent($0.0, value: $0.1.formatted()) }
            } header: {
                Text("Only on this iPhone")
            } footer: {
                Text("Money, habits and reading are also on Dawn's server. These are only here, and in the iPhone's own backup.")
            }

            Section {
                if let file {
                    ShareLink(item: file) { Label("Save or Share the Copy", systemImage: "square.and.arrow.up") }
                } else {
                    Button { export() } label: { Label("Make a Copy", systemImage: "doc.badge.arrow.up") }
                }
                ErrorText(text: error)
            } footer: {
                Text("A JSON file with your Timeline, places, visits, routes and habits. It says where you have been: keep it somewhere safe.")
            }

            Section {
                if samples > 0 { Button("Delete Example Data") { deleteSamples() } }
                Button("Delete Location History", role: .destructive) { confirmLocation = true }
            } footer: {
                Text("Deletes visits, drives and their events. The places you have stay.")
            }
        }
        .navigationTitle("Your Data")
        .navigationBarTitleDisplayMode(.inline)
        .onAppear { count() }
        .confirmationDialog("Delete all your visits and drives?", isPresented: $confirmLocation, titleVisibility: .visible) {
            Button("Delete Location History", role: .destructive) {
                do { try LocationTracker.shared.deleteHistory() } catch { self.error = error.localizedDescription }
                // Right now: no screen may keep a drive that no longer exists.
                mobility.reload()
                file = nil
                count()
            }
        } message: {
            Text("This can't be undone. Make a copy first if you may need it.")
        }
    }

    private func count() {
        let all = (try? events?.fetchEvents()) ?? []
        samples = all.filter(\.isSample).count
        counts = [
            (tr("Timeline events"), all.count - samples),
            (tr("Visits"), (try? context.fetchCount(FetchDescriptor<PersistedVisit>())) ?? 0),
            ("Places", ((try? context.fetch(FetchDescriptor<PersistedPlace>())) ?? []).filter(\.isVisible).count),
            (tr("Drives"), (try? context.fetchCount(FetchDescriptor<PersistedDrive>())) ?? 0),
        ]
    }

    private func export() {
        do {
            file = try DataExport.write(context, habits: (try habits?.fetchHabits()) ?? [])
            error = nil
        } catch { self.error = error.localizedDescription }
    }

    private func deleteSamples() {
        do {
            // Otherwise an empty Timeline would get them again at the next launch.
            UserDefaults.standard.set(true, forKey: AppSettings.Key.sampleRemoved)
            if let events { try events.delete(try events.fetchEvents().filter(\.isSample)) }
            LocationTracker.shared.dataChanged()
        } catch { self.error = error.localizedDescription }
        count()
    }
}

// MARK: About

struct AboutSettings: View {
    private enum Server { case checking, up, down }
    @State private var server = Server.checking

    static var version: String {
        let info = Bundle.main.infoDictionary
        return "\(info?["CFBundleShortVersionString"] as? String ?? "") (\(info?["CFBundleVersion"] as? String ?? ""))"
    }

    var body: some View {
        List {
            Section {
                VStack(spacing: AppSpacing.sm) {
                    Image(systemName: "sun.horizon.fill").font(.system(size: 40)).foregroundStyle(AppColors.sun)
                    Text("Dawn").font(.title.bold())
                    Text("By Negentropix Systems").font(AppTypography.subheadline).opacity(0.88)
                }
                .foregroundStyle(.white)
                .frame(maxWidth: .infinity)
                .padding(.vertical, AppSpacing.lg)
                .listRowBackground(AppColors.daySky)
            }
            Section {
                LabeledContent("Version", value: Self.version)
                switch server {
                case .checking: LabeledContent("Server", value: tr("Checking…"))
                case .up: StatusRow(title: tr("Server"), value: tr("Working"), ok: true)
                case .down: StatusRow(title: tr("Server"), value: tr("No answer"), ok: false)
                }
            }
            Section("Where your things are") {
                LabeledContent("Places and drives", value: tr("This iPhone"))
                LabeledContent("Sleep and activity", value: "Apple Health")
                LabeledContent("Money", value: tr("Dawn's server"))
                LabeledContent("Habits", value: tr("iPhone and server"))
            }
        }
        .navigationTitle("About Dawn")
        .navigationBarTitleDisplayMode(.inline)
        .task {
            var request = URLRequest(url: AppConfig.apiBase.appending(path: "health"))
            request.timeoutInterval = 10
            let response = try? await URLSession.shared.data(for: request).1
            server = (response as? HTTPURLResponse)?.statusCode == 200 ? .up : .down
        }
    }
}
