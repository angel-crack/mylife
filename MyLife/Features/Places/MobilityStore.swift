//
//  MobilityStore.swift
//  MyLife
//
//  What the Drives and Places screens show: drives and time driving, named
//  places with time spent there, suggestions for places to name, and the
//  spending that happened while you were at each place.
//

import CoreLocation
import Foundation
import MapKit
import Observation
import SwiftData

struct PlaceStats {
    var visits: [VisitRecord] = []
    var totalTime: TimeInterval = 0
    var spendItems: [SpendItem] = []
    /// Purchases during visits that you marked as not belonging to this place.
    var unlinkedItems: [SpendItem] = []
    /// Visits during which at least one purchase happened.
    var visitsWithSpending = 0
    /// Hours per weekday (1 = Sunday … 7 = Saturday).
    var hoursByWeekday: [Int: Double] = [:]

    var averageStay: TimeInterval { visits.isEmpty ? 0 : totalTime / Double(visits.count) }
    var totalSpent: Decimal { spendItems.reduce(0) { $0 + $1.amount } }
    var averagePerVisit: Decimal { visits.isEmpty ? 0 : totalSpent / Decimal(visits.count) }
    var averageWhenSpending: Decimal { visitsWithSpending == 0 ? 0 : totalSpent / Decimal(visitsWithSpending) }
    var lastVisit: Date? { visits.map(\.arrival).max() }
}

@Observable
final class MobilityStore {
    enum Period: Int, CaseIterable, Identifiable {
        case week = 7, month = 30, quarter = 90
        var id: Int { rawValue }
        var label: String {
            switch self {
            case .week: tr("7 days")
            case .month: tr("30 days")
            case .quarter: tr("90 days")
            }
        }
    }

    var period: Period = .month { didSet { reload() } }
    private(set) var drives: [PersistedDrive] = []
    /// The places you see (not removed, not merged into another).
    private(set) var places: [PersistedPlace] = []
    /// The place of every visit ever recorded, by visit id.
    private(set) var placeByVisit: [UUID: PersistedPlace] = [:]
    private var allVisits: [VisitRecord] = []
    private var accuracy: [UUID: Double] = [:]
    /// The stay that hasn't ended yet, if any.
    private var ongoingVisit: UUID?
    private var allPlaces: [PersistedPlace] = []
    private(set) var visits: [VisitRecord] = []
    private var driveEnds: [UUID: MobilityAnalysis.TripEnds] = [:]
    private(set) var suggestions: [PlaceSuggestion] = []
    private(set) var addresses: [String: String] = [:]
    /// Outgoing transactions in the period, from the MyLife API (when signed in).
    private(set) var transactions: [String: RemoteTransaction] = [:]
    private(set) var spendingUnavailable: String?

    private let context: ModelContext
    private let calendar: Calendar

    init(context: ModelContext, calendar: Calendar = .current) {
        self.context = context
        self.calendar = calendar
    }

    private var from: Date {
        calendar.date(byAdding: .day, value: -(period.rawValue - 1), to: calendar.startOfDay(for: Date()))!
    }

    // MARK: Loading

    func reload() {
        let from = self.from
        drives = (try? context.fetch(FetchDescriptor<PersistedDrive>(predicate: #Predicate { $0.start >= from }, sortBy: [SortDescriptor(\.start, order: .reverse)]))) ?? []
        allPlaces = (try? context.fetch(FetchDescriptor<PersistedPlace>(sortBy: [SortDescriptor(\.name)]))) ?? []
        places = allPlaces.filter(\.isVisible)
        let stored = (try? context.fetch(FetchDescriptor<PersistedVisit>(sortBy: [SortDescriptor(\.arrival)]))) ?? []
        allVisits = PersistedVisit.records(stored)
        ongoingVisit = stored.last.flatMap { $0.departure == nil ? $0.id : nil }
        accuracy = Dictionary(uniqueKeysWithValues: stored.map { ($0.id, $0.accuracy) })
        let areas = allPlaces.filter { $0.isRemoved != true }.map(\.area)
        placeByVisit = [:]
        for v in allVisits {
            if let area = MobilityAnalysis.place(for: v, in: areas) { placeByVisit[v.id] = resolved(area.id) }
        }
        visits = allVisits.filter { $0.departure >= from }
        driveEnds = ends(from: from, to: .distantFuture)
        // What the app couldn't place by itself: too close to a place you have to be sure.
        suggestions = Array(MobilityAnalysis.suggestions(visits, excluding: allPlaces.map(\.area), minDuration: AppSettings.minimumStay).prefix(8))
        Task { await geocodeSuggestions() }
    }

    /// Spending comes from the server, so it's loaded separately (and may be unavailable).
    func loadSpending() async {
        guard AuthService.shared.state == .signedIn else {
            spendingUnavailable = tr("Sign in under Money to link your spending to places.")
            return
        }
        do {
            let txs = try await MyLifeAPI.shared.transactions(from: from, limit: 5000)
            transactions = Dictionary(uniqueKeysWithValues: txs.filter { $0.counts && $0.isOutgoing }.map { ($0.id, $0) })
            spendingUnavailable = nil
        } catch {
            spendingUnavailable = error.localizedDescription
        }
    }

    private func geocodeSuggestions() async {
        for s in suggestions where addresses[s.id] == nil {
            let location = CLLocation(latitude: s.center.latitude, longitude: s.center.longitude)
            guard let request = MKReverseGeocodingRequest(location: location),
                  let item = try? await request.mapItems.first else { continue }
            addresses[s.id] = item.address?.shortAddress ?? item.name
        }
    }

    // MARK: Drives

    var totalDriving: TimeInterval { drives.reduce(0) { $0 + $1.duration } }
    var totalDistance: Double { drives.reduce(0) { $0 + $1.distance } }
    var averagePerDay: TimeInterval { totalDriving / Double(period.rawValue) }

    /// Minutes driving per day, oldest first, every day of the period present.
    var minutesPerDay: [(day: Date, minutes: Double)] {
        let byDay = Dictionary(grouping: drives, by: { calendar.startOfDay(for: $0.start) }).mapValues { $0.reduce(0) { $0 + $1.duration / 60 } }
        return (0..<period.rawValue).reversed().map { offset in
            let day = calendar.date(byAdding: .day, value: -offset, to: calendar.startOfDay(for: Date()))!
            return (day, byDay[day] ?? 0)
        }
    }

    /// The places a drive joins, when they're known.
    func placesJoined(by drive: PersistedDrive) -> (from: PersistedPlace?, to: PersistedPlace?) {
        // One from the Timeline may be older than what this screen loaded.
        let found = driveEnds[drive.id] ?? ends(from: drive.start, to: drive.end)[drive.id]
        let place = { (id: UUID?) in id.flatMap { id in self.places.first { $0.id == id } } }
        return (place(found?.from), place(found?.to))
    }

    /// Two days earlier too: the first drive needs to know where the one before it ended.
    private func ends(from: Date, to: Date) -> [UUID: MobilityAnalysis.TripEnds] {
        let earlier = from.addingTimeInterval(-2 * 86_400), later = to == .distantFuture ? to : to.addingTimeInterval(86_400)
        let near = (try? context.fetch(FetchDescriptor<PersistedDrive>(predicate: #Predicate { $0.start >= earlier && $0.start <= later }))) ?? []
        let trips = near.map { d in
            let points = d.points
            return MobilityAnalysis.Trip(id: d.id, start: d.start, end: d.end, first: points.first, last: points.last)
        }
        return MobilityAnalysis.tripEnds(trips, visits: allVisits.filter { $0.departure >= earlier.addingTimeInterval(-86_400) && $0.arrival <= later },
                                         placeByVisit: placeByVisit.mapValues(\.id),
                                         centers: Dictionary(places.map { ($0.id, $0.area.center) }, uniquingKeysWith: { a, _ in a }),
                                         placeAt: { self.place(at: $0)?.id })
    }

    // MARK: Places

    func stats(for place: PersistedPlace) -> PlaceStats {
        let mine = visits.filter { placeByVisit[$0.id]?.id == place.id }
        var stats = PlaceStats(visits: mine.sorted { $0.arrival > $1.arrival })
        stats.totalTime = mine.reduce(0) { $0 + $1.duration }
        for v in mine {
            stats.hoursByWeekday[calendar.component(.weekday, from: v.arrival), default: 0] += v.duration / 3600
        }
        // Spending is linked against all visits at once so a purchase isn't counted at two places.
        let items = transactions.values.compactMap { t in t.amount.map { SpendItem(id: t.id, date: t.date, amount: $0) } }
        let linked = MobilityAnalysis.spending(during: visits, items: items)
        // Fixed-expense payments don't count at a place unless you said so.
        let forced = Set(place.linkedTransactionIds ?? [])
        let fixed = Set(transactions.values.filter { $0.fixedExpenseId != nil }.map(\.id)).subtracting(forced)
        let unlinked = Set(place.unlinkedTransactionIds ?? []).union(fixed)
        for v in mine {
            let spent = (linked[v.id] ?? []).filter { !unlinked.contains($0.id) }
            stats.unlinkedItems += (linked[v.id] ?? []).filter { unlinked.contains($0.id) }
            if !spent.isEmpty {
                stats.spendItems += spent
                stats.visitsWithSpending += 1
            }
        }
        stats.unlinkedItems.sort { $0.date > $1.date }
        stats.spendItems.sort { $0.date > $1.date }
        return stats
    }

    func savePlace(_ place: PersistedPlace?, name: String, icon: String, color: String, center: GeoPoint, radius: Double, visitIds: [UUID] = []) {
        if let place {
            place.name = name
            place.icon = icon
            place.colorToken = color
            place.latitude = center.latitude
            place.longitude = center.longitude
            place.radius = radius
            place.isAutomatic = false
            place.needsName = false
        } else {
            let new = PersistedPlace(name: name, icon: icon, colorToken: color, latitude: center.latitude, longitude: center.longitude, radius: radius)
            context.insert(new)
            if !visitIds.isEmpty { return assign(visitIds, to: new) }
        }
        save()
    }

    /// "Not here": a purchase during a visit that shouldn't count for this place (or undo it).
    func setLinked(_ linked: Bool, transactionId: String, place: PersistedPlace) {
        var ids = Set(place.unlinkedTransactionIds ?? [])
        var forced = Set(place.linkedTransactionIds ?? [])
        if linked { ids.remove(transactionId) } else { ids.insert(transactionId) }
        // A fixed expense only counts here when you explicitly said so.
        if transactions[transactionId]?.fixedExpenseId != nil {
            if linked { forced.insert(transactionId) } else { forced.remove(transactionId) }
        }
        place.unlinkedTransactionIds = ids.sorted()
        place.linkedTransactionIds = forced.isEmpty ? nil : forced.sorted()
        try? context.save()
        reload()
    }

    /// Kept as removed, so the same spot isn't registered again by itself.
    func deletePlace(_ place: PersistedPlace) {
        place.isRemoved = true
        save()
    }

    /// Removed or merged: they can come back.
    var hiddenPlaces: [PersistedPlace] { allPlaces.filter { !$0.isVisible } }

    func restore(_ place: PersistedPlace) {
        if place.isRemoved == true { place.isRemoved = false } else { place.mergedInto = nil }
        save()
    }

    /// The guess was right.
    func confirm(_ place: PersistedPlace, name: String? = nil, icon: String? = nil) {
        if let name { place.name = name }
        if let icon, icon != "mappin" { place.icon = icon }
        place.isAutomatic = false
        place.needsName = false
        save()
    }

    /// `place` was really `target`: its visits, past and future, count there.
    func merge(_ place: PersistedPlace, into target: PersistedPlace) {
        guard place.id != target.id else { return }
        place.mergedInto = target.id
        target.unlinkedTransactionIds = Set((target.unlinkedTransactionIds ?? []) + (place.unlinkedTransactionIds ?? [])).sorted()
        target.linkedTransactionIds = Set((target.linkedTransactionIds ?? []) + (place.linkedTransactionIds ?? [])).sorted()
        save()
    }

    /// Says where visits were, whatever their coordinates say.
    func assign(_ visitIds: [UUID], to place: PersistedPlace) {
        let stored = (try? context.fetch(FetchDescriptor<PersistedVisit>())) ?? []
        for v in stored where visitIds.contains(v.id) { v.placeId = place.id }
        save()
    }

    private func save() {
        try? context.save()
        reload()
    }

    /// Follows merges to the place you see now.
    private func resolved(_ id: UUID) -> PersistedPlace? {
        var next: UUID? = id
        for _ in 0..<8 {
            guard let place = allPlaces.first(where: { $0.id == next }), place.isRemoved != true else { return nil }
            guard let target = place.mergedInto else { return place }
            next = target
        }
        return nil
    }

    private func place(at point: GeoPoint) -> PersistedPlace? {
        let here = VisitRecord(id: UUID(), arrival: .distantPast, departure: .distantPast, point: point)
        return MobilityAnalysis.place(for: here, in: allPlaces.filter { $0.isRemoved != true }.map(\.area)).flatMap { resolved($0.id) }
    }

    func nearestPlace(to point: GeoPoint, within meters: Double = 400) -> PersistedPlace? {
        places.map { ($0, $0.area.center.distance(to: point)) }.filter { $0.1 <= meters }.min { $0.1 < $1.1 }?.0
    }

    // MARK: From the Timeline

    /// How far off the visit's position may be, in meters.
    func accuracy(of visit: VisitRecord) -> Double? { accuracy[visit.id].flatMap { $0 > 0 ? $0 : nil } }

    func isOngoing(_ visit: VisitRecord) -> Bool { visit.id == ongoingVisit }

    func visit(for event: Event) -> VisitRecord? {
        switch event.type {
        case .arrivedAtPlace: allVisits.last { abs($0.arrival.timeIntervalSince(event.timestamp)) < 120 }
        case .leftPlace: allVisits.last { abs($0.departure.timeIntervalSince(event.timestamp)) < 120 }
        default: nil
        }
    }

    func place(for event: Event) -> PersistedPlace? {
        if let visit = visit(for: event) { return placeByVisit[visit.id] }
        guard event.type.kind == .places, let p = event.payload(as: LocationPayload.self) else { return nil }
        return place(at: GeoPoint(latitude: p.latitude, longitude: p.longitude))
    }

    func drive(for event: Event) -> PersistedDrive? {
        guard event.type.kind == .drives else { return nil }
        let from = event.timestamp.addingTimeInterval(-300), to = event.timestamp.addingTimeInterval(300)
        let near = (try? context.fetch(FetchDescriptor<PersistedDrive>(predicate: #Predicate { $0.start <= to && $0.end >= from }))) ?? []
        let gap = { (d: PersistedDrive) in abs((event.type == .tripStarted ? d.start : d.end).timeIntervalSince(event.timestamp)) }
        return near.min { gap($0) < gap($1) }
    }

    /// Where you were at a moment, in words.
    struct Moment {
        var title: String
        var detail: String
        var visit: VisitRecord?
        var drive: PersistedDrive?
        var isKnown = true
    }

    func moment(at date: Date) -> Moment {
        let from = date.addingTimeInterval(-86_400)
        let near = (try? context.fetch(FetchDescriptor<PersistedDrive>(predicate: #Predicate { $0.start <= date && $0.end >= from }))) ?? []
        let where_ = MobilityAnalysis.whereabouts(at: date, visits: allVisits, drives: near.map { ($0.id, $0.start, $0.end) })
        let visit = { (id: UUID?) in id.flatMap { id in self.allVisits.first { $0.id == id } } }
        let name = { (v: VisitRecord) in self.placeByVisit[v.id]?.name ?? tr("a place without a name") }
        let time = { (d: Date) in d.formatted(date: .omitted, time: .shortened) }
        switch where_ {
        case .at(let id):
            guard let v = visit(id) else { break }
            return Moment(title: tr("At \(name(v))"), detail: isOngoing(v) ? tr("Since \(time(v.arrival))") : "\(time(v.arrival)) – \(time(v.departure)) · \(v.duration.durationText)", visit: v)
        case .driving(let id):
            guard let d = near.first(where: { $0.id == id }) else { break }
            return Moment(title: tr("Driving"), detail: "\(time(d.start)) – \(time(d.end))", drive: d)
        case .between(let before, let after):
            let a = visit(before), b = visit(after)
            if let a, let b {
                return Moment(title: tr("Between \(name(a)) and \(name(b))"), detail: tr("Left at \(time(a.departure)), arrived at \(time(b.arrival))"), visit: a)
            }
            if let a { return Moment(title: tr("After leaving \(name(a))"), detail: tr("Left at \(time(a.departure))"), visit: a) }
            if let b { return Moment(title: tr("Before arriving at \(name(b))"), detail: tr("Arrived at \(time(b.arrival))"), visit: b) }
        }
        return Moment(title: tr("No location for that time"), detail: tr("Dawn didn't record a stop or a drive around it."), isKnown: false)
    }
}
