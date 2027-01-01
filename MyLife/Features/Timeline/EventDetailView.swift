//
//  EventDetailView.swift
//  MyLife
//
//  What an event of the Timeline was: the place and how long you stayed, the
//  route of a drive, the whole transaction, the night's sleep… and what else
//  happened around it.
//

import MapKit
import SwiftUI

struct EventDetailView: View {
    let event: Event

    @Environment(MobilityStore.self) private var mobility
    @Environment(MoneyStore.self) private var money
    @Environment(HealthStore.self) private var health
    @Environment(AuthService.self) private var auth

    var body: some View {
        if let visit = mobility.visit(for: event) {
            VisitDetailView(visit: visit)
        } else if let drive = mobility.drive(for: event) {
            DriveDetailView(drive: drive)
        } else if let id = event.payload(as: ExpensePayload.self)?.transactionId, money.transaction(id: id) != nil {
            TransactionDetailView(transactionId: id)
        } else {
            general
        }
    }

    private var general: some View {
        List {
            Section { EventHeader(event: event, title: EventRow(event: event, placeName: mobility.place(for: event)?.name).title) }

            if let night {
                Section("That night") {
                    SleepNightSummary(night: night)
                    NavigationLink("All your sleep") { SleepDetailView() }
                }
            }
            if let p = event.payload(as: ExpensePayload.self) {
                Section {
                    LabeledContent("Amount", value: MoneyStore.format(Decimal(p.amountMinor) / 100, currency: p.currency))
                    if let bank = p.institution { LabeledContent("Bank", value: bank) }
                    if let last4 = p.instrumentLast4 { LabeledContent("Card or account", value: "•••\(last4.suffix(4))") }
                    if money.isLoading {
                        HStack { Text("Loading the transaction…"); Spacer(); ProgressView() }.foregroundStyle(AppColors.secondaryText)
                    }
                } footer: {
                    if auth.state != .signedIn { Text("Sign in under Money to open the whole transaction.") }
                    else if let error = money.errorMessage { Text(error) }
                }
            }
            if let p = event.payload(as: WorkoutPayload.self) {
                Section("Workout") {
                    LabeledContent("Activity", value: trKnown(p.activity.capitalized))
                    LabeledContent("Duration", value: p.duration.durationText)
                    LabeledContent("Calories", value: "\(Int(p.calories)) kcal")
                }
            }
            if let p = event.payload(as: MessagePayload.self) {
                Section(p.sender) { Text(p.message) }
            }

            if event.type.kind != .places { WhereaboutsSection(date: event.timestamp, title: EventRow(event: event).title, header: tr("Where you were")) }
            AroundThenSection(from: event.timestamp, to: event.timestamp, excluding: [event.id])

            Section {
                LabeledContent("Comes from", value: event.isSample ? tr("Example data") : event.source.displayName)
            }
        }
        .navigationTitle(event.type.kind.label)
        .navigationBarTitleDisplayMode(.inline)
        .task {
            guard event.type == .expenseDetected, auth.state == .signedIn, !event.isSample else { return }
            // Money loads the last months; an older expense needs its own month too.
            if money.transactions.isEmpty { await money.load() }
            if let id = event.payload(as: ExpensePayload.self)?.transactionId, money.transaction(id: id) == nil {
                await money.ensureLoaded(.custom(from: event.timestamp, to: Date()))
            }
        }
        .task { if event.type.kind == .sleep { await health.loadIfConnected() } }
    }

    private var night: SleepNight? {
        guard event.type.kind == .sleep, !event.isSample else { return nil }
        return health.nights.first {
            abs((event.type == .sleepStarted ? $0.sleepOnset : $0.wakeUp).timeIntervalSince(event.timestamp)) < 1800
        }
    }
}

private struct EventHeader: View {
    let event: Event
    let title: String

    var body: some View {
        VStack(spacing: AppSpacing.sm) {
            Image(systemName: event.type.symbolName)
                .font(.system(size: 22, weight: .semibold))
                .foregroundStyle(.white)
                .frame(width: 52, height: 52)
                .background(event.type.kind.color.gradient, in: Circle())
            Text(title).font(AppTypography.headline).multilineTextAlignment(.center)
            Text(event.timestamp.formatted(date: .complete, time: .shortened))
                .font(AppTypography.caption)
                .foregroundStyle(AppColors.secondaryText)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, AppSpacing.sm)
    }
}

/// One stay: where, how long, how sure the position is, and a way to correct it.
struct VisitDetailView: View {
    let visit: VisitRecord

    @Environment(MobilityStore.self) private var store
    @State private var creating = false
    @State private var address: String?

    var body: some View {
        let place = store.placeByVisit[visit.id]
        List {
            Section {
                Map(initialPosition: .region(MKCoordinateRegion(center: visit.point.coordinate, latitudinalMeters: 700, longitudinalMeters: 700))) {
                    if let place {
                        MapCircle(center: place.area.center.coordinate, radius: place.radius)
                            .foregroundStyle(place.tint.opacity(0.2))
                            .stroke(place.tint, lineWidth: 2)
                    }
                    Marker(place?.name ?? tr("You were here"), systemImage: place?.icon ?? "mappin", coordinate: visit.point.coordinate)
                        .tint(place?.tint ?? .teal)
                }
                .frame(height: 220)
                .listRowInsets(EdgeInsets())
            } footer: {
                if let accuracy = store.accuracy(of: visit) {
                    Text("The iPhone says this position may be off by about \(Int(accuracy)) m.")
                }
            }

            Section("The stay") {
                LabeledContent("Arrived", value: visit.arrival.formatted(date: .abbreviated, time: .shortened))
                LabeledContent("Left", value: store.isOngoing(visit) ? tr("Still there") : visit.departure.formatted(date: .abbreviated, time: .shortened))
                LabeledContent("Time there", value: visit.duration.durationText)
                if let address { LabeledContent("Address", value: address) }
            }

            Section {
                if let place {
                    NavigationLink { PlaceDetailView(place: place) } label: {
                        Label { Text("All your visits to \(place.name)") } icon: { Image(systemName: place.icon).foregroundStyle(place.tint) }
                    }
                }
                Menu {
                    ForEach(sortedPlaces) { p in
                        Button { store.assign([visit.id], to: p) } label: { Label(p.name, systemImage: p.id == place?.id ? "checkmark" : p.icon) }
                    }
                    Divider()
                    Button { creating = true } label: { Label("A New Place…", systemImage: "plus") }
                } label: {
                    Label(place == nil ? "Say where this was" : "It was somewhere else", systemImage: "mappin.and.ellipse")
                }
            } footer: {
                Text("This changes only this visit. To fix the place itself, open it and tap Edit.")
            }

            AroundThenSection(from: visit.arrival, to: visit.departure, title: tr("During this stay"), margin: 300, excludesPlaces: true)
        }
        .navigationTitle(place?.name ?? tr("Visit"))
        .navigationBarTitleDisplayMode(.inline)
        .task { address = await PlaceNamer.address(visit.point) }
        .sheet(isPresented: $creating) {
            NavigationStack { PlaceEditorView(place: nil, center: visit.point, suggestedName: address, visitIds: [visit.id]) }
        }
    }

    private var sortedPlaces: [PersistedPlace] {
        let far = { (p: PersistedPlace) in p.area.center.distance(to: visit.point) }
        return Array(store.places.sorted { far($0) < far($1) }.prefix(12))
    }
}

/// Other events near a moment.
struct AroundThenSection: View {
    let from: Date
    let to: Date
    var excluding: Set<UUID> = []
    var title = tr("Around then")
    var margin: TimeInterval = 2 * 3600
    var excludesPlaces = false

    @Environment(MobilityStore.self) private var mobility
    @Environment(\.eventRepository) private var repository

    var body: some View {
        let events = events
        if !events.isEmpty {
            Section(title) {
                ForEach(events) { e in
                    NavigationLink { EventDetailView(event: e) } label: { EventRow(event: e, placeName: mobility.place(for: e)?.name) }
                }
            }
        }
    }

    private var events: [Event] {
        let start = from.addingTimeInterval(-margin), end = to.addingTimeInterval(margin)
        return ((try? repository?.fetchEvents(from: start, to: end)) ?? []).filter {
            !$0.isSample && !excluding.contains($0.id) && !(excludesPlaces && $0.type.kind == .places)
        }
    }
}
