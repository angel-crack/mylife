//
//  PlacesView.swift
//  MyLife
//

import Charts
import MapKit
import SwiftUI

enum PlaceIcons {
    static let all = [
        "house.fill", "building.2.fill", "briefcase.fill", "dumbbell.fill", "cup.and.saucer.fill", "fork.knife",
        "cart.fill", "bag.fill", "graduationcap.fill", "cross.case.fill", "heart.fill", "person.2.fill",
        "car.fill", "fuelpump.fill", "airplane", "bed.double.fill", "tree.fill", "beach.umbrella.fill",
        "book.fill", "music.note", "gamecontroller.fill", "pawprint.fill", "building.columns.fill", "mappin",
    ]
}

extension PersistedPlace {
    var tint: Color { (CategoryColor(rawValue: colorToken) ?? .blue).color }
}

struct PlacesView: View {
    @Environment(MobilityStore.self) private var store
    @Environment(LocationTracker.self) private var tracker
    @State private var naming: PlaceSuggestion?
    @State private var addingPlace = false

    var body: some View {
        @Bindable var store = store
        ScrollView {
            VStack(alignment: .leading, spacing: AppSpacing.lg) {
                LocationSetupCard()

                Picker("Period", selection: $store.period) {
                    ForEach(MobilityStore.Period.allCases) { Text($0.label).tag($0) }
                }
                .pickerStyle(.segmented)

                VStack(alignment: .leading, spacing: AppSpacing.sm) {
                    SectionHeader(title: "Your places", actionTitle: "Add Place") { addingPlace = true }
                    if store.places.isEmpty {
                        AppCard {
                            Text("Name the places where you spend time from the suggestions below, or tap **Add Place** to set one yourself, to see how long you stay and how much you spend there.")
                                .font(AppTypography.subheadline)
                                .foregroundStyle(AppColors.secondaryText)
                        }
                    }
                    let ranked = store.places.map { ($0, store.stats(for: $0)) }.sorted { $0.1.totalTime > $1.1.totalTime }
                    ForEach(ranked, id: \.0.id) { place, stats in
                        NavigationLink { PlaceDetailView(place: place) } label: { PlaceRow(place: place, stats: stats) }
                            .buttonStyle(.plain)
                    }
                }

                if !store.suggestions.isEmpty {
                    VStack(alignment: .leading, spacing: AppSpacing.sm) {
                        SectionHeader(title: "Where you spend time")
                        ForEach(store.suggestions) { suggestion in
                            AppCard {
                                HStack {
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(store.addresses[suggestion.id] ?? "Unnamed place")
                                            .font(AppTypography.headline)
                                            .lineLimit(1)
                                        Text("\(suggestion.totalTime.durationText) · \(suggestion.visits.count) visit\(suggestion.visits.count == 1 ? "" : "s")")
                                            .font(AppTypography.caption)
                                            .foregroundStyle(AppColors.secondaryText)
                                    }
                                    Spacer()
                                    Button("Name It") { naming = suggestion }
                                        .buttonStyle(.bordered)
                                        .controlSize(.small)
                                }
                            }
                        }
                    }
                } else if tracker.isEnabled && store.places.isEmpty {
                    AppCard {
                        Text("No frequent places yet. iOS reports visits after you stay somewhere for a while; suggestions show up within a day or two.")
                            .font(AppTypography.subheadline)
                            .foregroundStyle(AppColors.secondaryText)
                    }
                }

                if let note = store.spendingUnavailable {
                    Text(note).font(AppTypography.caption).foregroundStyle(AppColors.secondaryText)
                }
            }
            .padding()
        }
        .background(AppColors.groupedBackground)
        .task { await store.loadSpending() }
        .refreshable {
            store.reload()
            await store.loadSpending()
        }
        .sheet(isPresented: $addingPlace) {
            NavigationStack { PlaceEditorView(place: nil, center: nil, suggestedName: nil) }
        }
        .sheet(item: $naming) { suggestion in
            NavigationStack {
                PlaceEditorView(place: nil, center: suggestion.center, suggestedName: store.addresses[suggestion.id])
            }
        }
    }
}

private struct PlaceRow: View {
    let place: PersistedPlace
    let stats: PlaceStats

    var body: some View {
        AppCard {
            HStack(spacing: AppSpacing.md) {
                CategoryBadge(icon: place.icon, tint: place.tint, size: 38)
                VStack(alignment: .leading, spacing: 2) {
                    Text(place.name).font(AppTypography.headline)
                    Text("\(stats.visits.count) visit\(stats.visits.count == 1 ? "" : "s") · avg \(stats.averageStay.durationText)")
                        .font(AppTypography.caption)
                        .foregroundStyle(AppColors.secondaryText)
                }
                Spacer()
                VStack(alignment: .trailing, spacing: 2) {
                    Text(stats.totalTime.durationText).font(AppTypography.headline.monospacedDigit())
                    if stats.totalSpent > 0 {
                        Text(MoneyStore.format(stats.totalSpent, currency: "COP"))
                            .font(AppTypography.caption.monospacedDigit())
                            .foregroundStyle(.orange)
                    }
                }
                Image(systemName: "chevron.right").font(.caption.weight(.semibold)).foregroundStyle(.tertiary)
            }
        }
    }
}

struct PlaceDetailView: View {
    @Environment(MobilityStore.self) private var store
    let place: PersistedPlace
    @State private var editing = false

    private let weekdays = Calendar.current.shortWeekdaySymbols

    var body: some View {
        let stats = store.stats(for: place)
        List {
            Section {
                Map(initialPosition: .region(MKCoordinateRegion(center: place.area.center.coordinate, latitudinalMeters: place.radius * 5, longitudinalMeters: place.radius * 5))) {
                    MapCircle(center: place.area.center.coordinate, radius: place.radius)
                        .foregroundStyle(place.tint.opacity(0.25))
                        .stroke(place.tint, lineWidth: 2)
                    Marker(place.name, systemImage: place.icon, coordinate: place.area.center.coordinate).tint(place.tint)
                }
                .frame(height: 200)
                .listRowInsets(EdgeInsets())
            }

            Section("Time here · \(store.period.label)") {
                LabeledContent("Total", value: stats.totalTime.durationText)
                LabeledContent("Visits", value: "\(stats.visits.count)")
                LabeledContent("Average stay", value: stats.averageStay.durationText)
                if let last = stats.lastVisit { LabeledContent("Last visit", value: last.formatted(.relative(presentation: .named))) }
                if !stats.hoursByWeekday.isEmpty {
                    Chart((1...7).map { ($0, stats.hoursByWeekday[$0] ?? 0) }, id: \.0) { day, hours in
                        BarMark(x: .value("Day", weekdays[day - 1]), y: .value("Hours", hours))
                            .foregroundStyle(place.tint.gradient)
                    }
                    .chartYAxisLabel("h")
                    .frame(height: 130)
                }
            }

            Section {
                if stats.spendItems.isEmpty {
                    Text(store.spendingUnavailable ?? "No spending recorded while you were here.")
                        .foregroundStyle(AppColors.secondaryText)
                } else {
                    LabeledContent("Spent here", value: MoneyStore.format(stats.totalSpent, currency: "COP"))
                    LabeledContent("Per visit (all visits)", value: MoneyStore.format(stats.averagePerVisit, currency: "COP"))
                    LabeledContent("When you spend", value: MoneyStore.format(stats.averageWhenSpending, currency: "COP"))
                    LabeledContent("Visits with spending", value: "\(stats.visitsWithSpending) of \(stats.visits.count)")
                    ForEach(stats.spendItems, id: \.id) { item in
                        spendRow(item)
                            .swipeActions {
                                Button("Not here") { store.setLinked(false, transactionId: item.id, place: place) }
                                    .tint(.orange)
                            }
                            .contextMenu {
                                Button { store.setLinked(false, transactionId: item.id, place: place) } label: {
                                    Label("Not here", systemImage: "mappin.slash")
                                }
                            }
                    }
                }
            } header: {
                Text("Spending")
            } footer: {
                Text("A purchase counts here when it happened between arriving and leaving (±5 minutes). Swipe one and tap **Not here** if it wasn't yours or wasn't here.")
            }

            if !stats.unlinkedItems.isEmpty {
                Section {
                    ForEach(stats.unlinkedItems, id: \.id) { item in
                        spendRow(item)
                            .opacity(0.6)
                            .swipeActions {
                                Button("Count here") { store.setLinked(true, transactionId: item.id, place: place) }
                                    .tint(.green)
                            }
                    }
                } header: {
                    Text("Not counted here")
                } footer: {
                    Text("Fixed expenses (rent, bills, gas budget…) aren't counted at places by default. Swipe one to count it here.")
                }
            }

            Section("Recent visits") {
                ForEach(stats.visits.prefix(15), id: \.id) { v in
                    HStack {
                        Text(v.arrival.formatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated).hour().minute()))
                        Spacer()
                        Text(v.duration.durationText).monospacedDigit().foregroundStyle(AppColors.secondaryText)
                    }
                    .font(AppTypography.subheadline)
                }
            }
        }
        .navigationTitle(place.name)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar { ToolbarItem(placement: .primaryAction) { Button("Edit") { editing = true } } }
        .sheet(isPresented: $editing) {
            NavigationStack { PlaceEditorView(place: place, center: place.area.center, suggestedName: nil) }
        }
    }
}

extension PlaceDetailView {
    fileprivate func spendRow(_ item: SpendItem) -> some View {
        let t = store.transactions[item.id]
        return HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text(t?.title ?? "Purchase").font(AppTypography.subheadline).lineLimit(1)
                Text("\(item.date.formatted(date: .abbreviated, time: .shortened))\(t?.fixedExpenseId != nil ? " · Fixed expense" : "")")
                    .font(.caption2)
                    .foregroundStyle(AppColors.secondaryText)
            }
            Spacer()
            Text(MoneyStore.format(item.amount, currency: "COP")).font(AppTypography.subheadline.monospacedDigit())
        }
    }
}

extension GeoPoint {
    var coordinate: CLLocationCoordinate2D { CLLocationCoordinate2D(latitude: latitude, longitude: longitude) }
}
