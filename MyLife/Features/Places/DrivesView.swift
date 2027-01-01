//
//  DrivesView.swift
//  MyLife
//

import Charts
import CoreLocation
import MapKit
import SwiftUI

extension TimeInterval {
    /// "1h 25m", "12m"
    var durationText: String {
        let minutes = Int((self / 60).rounded())
        return minutes >= 60 ? "\(minutes / 60)h \(minutes % 60)m" : "\(minutes)m"
    }
}

extension Double {
    /// Meters as "12.4 km" or "850 m".
    var distanceText: String {
        self >= 1000 ? "\((self / 1000).formatted(.number.precision(.fractionLength(1)))) km" : "\(Int(self)) m"
    }
}

/// Explains and asks for location + motion permission when something is missing.
struct LocationSetupCard: View {
    @Environment(LocationTracker.self) private var tracker

    var body: some View {
        if !tracker.isEnabled || tracker.authorization == .notDetermined {
            AppCard {
                Label("Drives & places", systemImage: "location.circle.fill").font(AppTypography.headline).foregroundStyle(.blue)
                Text("Dawn can notice when you drive and the places where you spend time, and link your spending to them. GPS is only on while you drive and for a moment when you arrive. Your visits and routes stay on your iPhone; Apple Maps is only asked for the name of each place.")
                    .font(AppTypography.subheadline)
                    .foregroundStyle(AppColors.secondaryText)
                Button("Turn On") { tracker.enable() }
                    .buttonStyle(.borderedProminent)
            }
        } else if !tracker.hasAlways {
            AppCard {
                Label("Allow location “Always”", systemImage: "location.slash.fill").font(AppTypography.headline).foregroundStyle(AppColors.warning)
                Text("Drives and places only work in the background with location set to **Always**. Open Settings → Dawn → Location → Always.")
                    .font(AppTypography.subheadline)
                    .foregroundStyle(AppColors.secondaryText)
                Button("Open Settings") {
                    if let url = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(url) }
                }
                .buttonStyle(.bordered)
            }
        } else if tracker.motionAvailable && !tracker.motionAuthorized {
            AppCard {
                Label("Allow Motion & Fitness", systemImage: "figure.walk.motion").font(AppTypography.headline).foregroundStyle(AppColors.warning)
                Text("Drives are detected from motion activity. Turn on Settings → Dawn → Motion & Fitness.")
                    .font(AppTypography.subheadline)
                    .foregroundStyle(AppColors.secondaryText)
                Button("Open Settings") {
                    if let url = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(url) }
                }
                .buttonStyle(.bordered)
            }
        }
    }
}

struct DrivesView: View {
    @Environment(MobilityStore.self) private var store
    @Environment(LocationTracker.self) private var tracker

    var body: some View {
        @Bindable var store = store
        ScrollView {
            VStack(alignment: .leading, spacing: AppSpacing.lg) {
                LocationSetupCard()

                if tracker.isRecordingDrive {
                    Label("Recording a drive…", systemImage: "record.circle")
                        .font(AppTypography.subheadline.weight(.semibold))
                        .foregroundStyle(.red)
                }

                Picker("Period", selection: $store.period) {
                    ForEach(MobilityStore.Period.allCases) { Text($0.label).tag($0) }
                }
                .pickerStyle(.segmented)

                AppCard {
                    Label("Time driving", systemImage: "car.fill").font(AppTypography.headline).foregroundStyle(.blue)
                    HStack {
                        stat(store.totalDriving.durationText, tr("Total"))
                        stat(store.averagePerDay.durationText, tr("Per day"))
                        stat("\(store.drives.count)", tr("Drives"))
                        stat(store.totalDistance.distanceText, "Distance")
                    }
                    if !store.drives.isEmpty {
                        Chart(store.minutesPerDay, id: \.day) { item in
                            BarMark(x: .value("Day", item.day, unit: .day), y: .value("Minutes", item.minutes))
                                .foregroundStyle(.blue.gradient)
                        }
                        .chartYAxisLabel("min")
                        .frame(height: 140)
                    }
                }

                if store.drives.isEmpty {
                    AppCard {
                        Text(tracker.isEnabled
                             ? "No drives yet. They appear after you drive for at least 3 minutes (motion history covers the last 7 days)."
                             : "Turn on drives & places to start.")
                            .font(AppTypography.subheadline)
                            .foregroundStyle(AppColors.secondaryText)
                    }
                } else {
                    // One group per day (newest day first), drives in time order inside it.
                    ForEach(driveDays, id: \.day) { group in
                        DriveDaySection(day: group.day, drives: group.drives)
                    }
                }
            }
            .padding()
        }
        .background(AppColors.groupedBackground)
        .refreshable {
            await tracker.refreshDrives()
            store.reload()
        }
    }

    private var driveDays: [(day: Date, drives: [PersistedDrive])] {
        let cal = Calendar.current
        return Dictionary(grouping: store.drives, by: { cal.startOfDay(for: $0.start) })
            .map { ($0.key, $0.value.sorted { $0.start < $1.start }) }
            .sorted { $0.day > $1.day }
    }

    private func stat(_ value: String, _ title: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(value).font(AppTypography.headline.monospacedDigit()).lineLimit(1).minimumScaleFactor(0.7)
            Text(title).font(AppTypography.caption).foregroundStyle(AppColors.secondaryText)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// A day's drives: header with the day's totals, drives joined by a timeline line.
private struct DriveDaySection: View {
    let day: Date
    let drives: [PersistedDrive]

    var body: some View {
        let total = drives.reduce(0) { $0 + $1.duration }
        let distance = drives.reduce(0) { $0 + $1.distance }
        VStack(alignment: .leading, spacing: AppSpacing.sm) {
            HStack(alignment: .firstTextBaseline) {
                Text(title).font(AppTypography.headline)
                Spacer()
                Text("\(total.durationText) · \(drives.count) drive\(drives.count == 1 ? "" : "s")\(distance > 0 ? " · \(distance.distanceText)" : "")")
                    .font(AppTypography.caption.monospacedDigit())
                    .foregroundStyle(AppColors.secondaryText)
            }
            .padding(.horizontal, AppSpacing.xs)

            AppCard {
                VStack(spacing: 0) {
                    ForEach(Array(drives.enumerated()), id: \.element.id) { index, drive in
                        NavigationLink { DriveDetailView(drive: drive) } label: {
                            DriveRow(drive: drive, isFirst: index == 0, isLast: index == drives.count - 1)
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
    }

    private var title: String {
        let cal = Calendar.current
        if cal.isDateInToday(day) { return tr("Today") }
        if cal.isDateInYesterday(day) { return tr("Yesterday") }
        return day.formatted(.dateTime.weekday(.wide).day().month(.abbreviated))
    }
}

private struct DriveRow: View {
    @Environment(MobilityStore.self) private var store
    let drive: PersistedDrive
    let isFirst: Bool
    let isLast: Bool

    var body: some View {
        let points = drive.points
        HStack(alignment: .center, spacing: AppSpacing.md) {
            // Timeline: a line through the day's drives, a dot per drive.
            ZStack {
                VStack(spacing: 0) {
                    Rectangle().fill(isFirst ? Color.clear : Color.blue.opacity(0.35)).frame(width: 2)
                    Rectangle().fill(isLast ? Color.clear : Color.blue.opacity(0.35)).frame(width: 2)
                }
                Image(systemName: "car.fill")
                    .font(.system(size: 11, weight: .bold))
                    .foregroundStyle(.white)
                    .frame(width: 26, height: 26)
                    .background(Color.blue.gradient, in: Circle())
            }
            .frame(width: 26)

            VStack(alignment: .leading, spacing: 2) {
                Text("\(drive.start.formatted(date: .omitted, time: .shortened)) – \(drive.end.formatted(date: .omitted, time: .shortened))")
                    .font(AppTypography.headline)
                if let route {
                    Text(route)
                        .font(AppTypography.caption)
                        .foregroundStyle(AppColors.secondaryText)
                }
            }
            Spacer()
            VStack(alignment: .trailing, spacing: 2) {
                Text(drive.duration.durationText).font(AppTypography.headline.monospacedDigit())
                Text(points.count > 1 ? drive.distance.distanceText : tr("no route"))
                    .font(AppTypography.caption)
                    .foregroundStyle(AppColors.secondaryText)
            }
            Image(systemName: "chevron.right").font(.caption.weight(.semibold)).foregroundStyle(.tertiary)
        }
        .padding(.vertical, AppSpacing.sm)
        .contentShape(Rectangle())
    }

    /// Only what's known.
    private var route: String? {
        let ends = store.placesJoined(by: drive)
        return switch (ends.from?.name, ends.to?.name) {
        case (let from?, let to?): "\(from) → \(to)"
        case (nil, let to?): tr("To \(to)")
        case (let from?, nil): tr("From \(from)")
        case (nil, nil): nil
        }
    }
}

struct DriveDetailView: View {
    @Environment(MobilityStore.self) private var store
    let drive: PersistedDrive

    var body: some View {
        let points = drive.points, ends = store.placesJoined(by: drive)
        let coords = points.map { CLLocationCoordinate2D(latitude: $0.point.latitude, longitude: $0.point.longitude) }
        List {
            Section {
                if coords.count > 1 {
                    Map(initialPosition: .automatic) {
                        MapPolyline(coordinates: coords).stroke(.blue, lineWidth: 5)
                        if let first = coords.first { Marker(startLabel(ends.from?.name, points.first), systemImage: "flag", coordinate: first).tint(.green) }
                        if let last = coords.last { Marker(ends.to?.name ?? tr("End"), systemImage: "flag.checkered", coordinate: last).tint(.red) }
                    }
                    .frame(height: 300)
                    .listRowInsets(EdgeInsets())
                } else {
                    Text("No route for this drive: it happened before location was on, or iOS didn't wake the app in time. Time and duration come from motion history.")
                        .font(AppTypography.subheadline)
                        .foregroundStyle(AppColors.secondaryText)
                }
            }
            Section {
                LabeledContent("Start", value: drive.start.formatted(date: .abbreviated, time: .shortened))
                LabeledContent("End", value: drive.end.formatted(date: .omitted, time: .shortened))
                LabeledContent("Duration", value: drive.duration.durationText)
                if coords.count > 1 {
                    LabeledContent("Distance", value: drive.distance.distanceText)
                    if drive.duration > 0 {
                        LabeledContent("Average speed", value: "\(Int(drive.distance / drive.duration * 3.6)) km/h")
                    }
                }
                if let from = ends.from { placeLink(tr("From"), from) }
                if let to = ends.to { placeLink(tr("To"), to) }
            }
            AroundThenSection(from: drive.start, to: drive.end, margin: 1800)
        }
        .navigationTitle("Drive")
        .navigationBarTitleDisplayMode(.inline)
    }

    private func placeLink(_ title: String, _ place: PersistedPlace) -> some View {
        NavigationLink { PlaceDetailView(place: place) } label: {
            // Not a Label inside LabeledContent: in a list row it grows to several times its height.
            HStack(spacing: AppSpacing.sm) {
                Text(title)
                Spacer(minLength: AppSpacing.md)
                Image(systemName: place.icon).font(AppTypography.subheadline).foregroundStyle(place.tint)
                Text(place.name).foregroundStyle(AppColors.secondaryText).lineLimit(1)
            }
        }
    }

    /// The route may begin a few streets after the place you left: don't put its name there.
    private func startLabel(_ name: String?, _ point: TrackPoint?) -> String {
        guard let name else { return tr("Start") }
        guard let point, abs(point.time.timeIntervalSince(drive.start)) > 180 else { return name }
        return tr("Route starts here")
    }
}
