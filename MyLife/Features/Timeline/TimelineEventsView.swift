//
//  TimelineEventsView.swift
//  MyLife
//
//  Events grouped by day, colored by kind, with a period and kind filter.
//

import SwiftData
import SwiftUI

struct TimelineEventsView: View {
    let events: [Event]
    let errorMessage: String?
    @Binding var filter: TimelineFilter
    let onRefresh: () -> Void

    @Query private var places: [PersistedPlace]
    @State private var editing = false
    @State private var customRange = false

    private var days: [(day: Date, events: [Event])] {
        let cal = Calendar.current
        return Dictionary(grouping: events.filter(filter.matches), by: { cal.startOfDay(for: $0.timestamp) })
            .map { ($0.key, $0.value.sorted { $0.timestamp < $1.timestamp }) }
            .sorted { filter.newestDayFirst ? $0.day > $1.day : $0.day < $1.day }
    }

    var body: some View {
        let days = days
        List {
            Section {
                filterBar
                    .listRowInsets(EdgeInsets())
                    .listRowBackground(Color.clear)
                    .listRowSeparator(.hidden)
            }

            if let errorMessage {
                Section { Label(errorMessage, systemImage: "exclamationmark.triangle.fill").foregroundStyle(AppColors.negative) }
            } else if days.isEmpty {
                Section {
                    Text(events.isEmpty
                         ? "No activity yet. Events appear as Health, Money, drives and places collect them."
                         : "Nothing in \(filter.period.label.lowercased()) with these filters.")
                        .font(AppTypography.subheadline)
                        .foregroundStyle(AppColors.secondaryText)
                }
            }

            ForEach(days, id: \.day) { day in
                Section {
                    ForEach(day.events) { event in
                        EventRow(event: event, placeName: placeName(for: event))
                    }
                } header: {
                    HStack {
                        Text(dayTitle(day.day))
                        Spacer()
                        // A dot per kind present that day.
                        HStack(spacing: 3) {
                            ForEach(EventKind.allCases.filter { k in day.events.contains { $0.type.kind == k } }) { kind in
                                Circle().fill(kind.color).frame(width: 7, height: 7)
                            }
                        }
                    }
                }
            }
        }
        .listStyle(.insetGrouped)
        .refreshable { onRefresh() }
        .sheet(isPresented: $editing) {
            NavigationStack { TimelineFilterSheet(filter: $filter) }
                .presentationDetents([.medium, .large])
        }
        .sheet(isPresented: $customRange) {
            NavigationStack { TimelineRangeSheet(period: $filter.period) }
                .presentationDetents([.medium])
        }
    }

    // MARK: Filter bar

    private var filterBar: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: AppSpacing.sm) {
                Menu {
                    ForEach(TimelinePeriod.presets, id: \.self) { period in
                        Button {
                            filter.period = period
                        } label: {
                            if filter.period == period { Label(period.label, systemImage: "checkmark") } else { Text(period.label) }
                        }
                    }
                    Divider()
                    Button("Custom Dates…") { customRange = true }
                } label: {
                    chip(filter.period.label, icon: "calendar", tint: AppColors.accent, on: true)
                }

                Button { editing = true } label: {
                    chip("Filters", icon: "line.3.horizontal.decrease.circle", tint: AppColors.accent, on: filter.showSampleData || !filter.newestDayFirst)
                }

                // One chip per kind: tap to show only the selected kinds.
                ForEach(EventKind.allCases) { kind in
                    Button {
                        if filter.kinds.contains(kind) { filter.kinds.remove(kind) } else { filter.kinds.insert(kind) }
                    } label: {
                        chip(kind.label, icon: kind.symbol, tint: kind.color, on: filter.kinds.contains(kind))
                    }
                }
            }
            .padding(.vertical, AppSpacing.xs)
        }
        .scrollClipDisabled()
    }

    private func chip(_ text: String, icon: String, tint: Color, on: Bool) -> some View {
        HStack(spacing: 4) {
            Image(systemName: icon)
            Text(text).lineLimit(1)
        }
        .font(AppTypography.subheadline.weight(.medium))
        .padding(.horizontal, AppSpacing.md)
        .padding(.vertical, 7)
        .foregroundStyle(on ? .white : tint)
        .background(on ? AnyShapeStyle(tint.gradient) : AnyShapeStyle(tint.opacity(0.14)), in: Capsule())
    }

    // MARK: Helpers

    private func dayTitle(_ day: Date) -> String {
        let cal = Calendar.current
        if cal.isDateInToday(day) { return "Today" }
        if cal.isDateInYesterday(day) { return "Yesterday" }
        return day.formatted(.dateTime.weekday(.wide).day().month(.abbreviated))
    }

    private func placeName(for event: Event) -> String? {
        guard event.type == .arrivedAtPlace || event.type == .leftPlace,
              let p = event.payload(as: LocationPayload.self) else { return nil }
        let point = GeoPoint(latitude: p.latitude, longitude: p.longitude)
        return places.filter { $0.area.contains(point) }.min { $0.area.center.distance(to: point) < $1.area.center.distance(to: point) }?.name
    }
}

private struct TimelineFilterSheet: View {
    @Binding var filter: TimelineFilter
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        Form {
            Section {
                Picker("Days", selection: $filter.newestDayFirst) {
                    Text("Newest day first").tag(true)
                    Text("Oldest day first").tag(false)
                }
                Toggle("Show sample data", isOn: $filter.showSampleData)
            } footer: {
                Text("Sample data is the example activity added on first launch.")
            }
            Section {
                ForEach(EventKind.allCases) { kind in
                    Button {
                        if filter.kinds.contains(kind) { filter.kinds.remove(kind) } else { filter.kinds.insert(kind) }
                    } label: {
                        HStack(spacing: AppSpacing.md) {
                            CategoryBadge(icon: kind.symbol, tint: kind.color, size: 26)
                            Text(kind.label).foregroundStyle(AppColors.primaryText)
                            Spacer()
                            if filter.kinds.contains(kind) { Image(systemName: "checkmark").foregroundStyle(AppColors.accent).fontWeight(.semibold) }
                        }
                    }
                }
            } header: {
                Text("Show")
            } footer: {
                Text("None selected shows everything.")
            }
        }
        .navigationTitle("Filters")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) {
                Button("Reset") {
                    let period = filter.period
                    filter = TimelineFilter()
                    filter.period = period
                }
            }
            ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
        }
    }
}

private struct TimelineRangeSheet: View {
    @Binding var period: TimelinePeriod
    @Environment(\.dismiss) private var dismiss
    @State private var from = Calendar.current.date(byAdding: .day, value: -7, to: Date())!
    @State private var to = Date()

    var body: some View {
        Form {
            DatePicker("From", selection: $from, in: ...to, displayedComponents: .date)
            DatePicker("To", selection: $to, in: from...Date(), displayedComponents: .date)
        }
        .navigationTitle("Custom Dates")
        .navigationBarTitleDisplayMode(.inline)
        .onAppear { if case .custom(let f, let t) = period { from = f; to = t } }
        .toolbar {
            ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
            ToolbarItem(placement: .confirmationAction) {
                Button("Apply") {
                    period = .custom(from: from, to: to)
                    dismiss()
                }
            }
        }
    }
}
