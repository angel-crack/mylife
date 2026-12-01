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
            case .week: "7 days"
            case .month: "30 days"
            case .quarter: "90 days"
            }
        }
    }

    var period: Period = .month { didSet { reload() } }
    private(set) var drives: [PersistedDrive] = []
    private(set) var places: [PersistedPlace] = []
    private(set) var visits: [VisitRecord] = []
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
        reload()
    }

    private var from: Date {
        calendar.date(byAdding: .day, value: -(period.rawValue - 1), to: calendar.startOfDay(for: Date()))!
    }

    // MARK: Loading

    func reload() {
        let from = self.from
        drives = (try? context.fetch(FetchDescriptor<PersistedDrive>(predicate: #Predicate { $0.start >= from }, sortBy: [SortDescriptor(\.start, order: .reverse)]))) ?? []
        places = (try? context.fetch(FetchDescriptor<PersistedPlace>(sortBy: [SortDescriptor(\.name)]))) ?? []
        let stored = (try? context.fetch(FetchDescriptor<PersistedVisit>(sortBy: [SortDescriptor(\.arrival)]))) ?? []
        visits = stored.map { $0.record() }.filter { $0.departure >= from }
        suggestions = Array(MobilityAnalysis.suggestions(visits, excluding: places.map(\.area)).prefix(8))
        Task { await geocodeSuggestions() }
    }

    /// Spending comes from the server, so it's loaded separately (and may be unavailable).
    func loadSpending() async {
        guard AuthService.shared.state == .signedIn else {
            spendingUnavailable = "Sign in under Money to link your spending to places."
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

    func placeName(at point: TrackPoint?) -> String? {
        guard let point else { return nil }
        return places.first { $0.area.contains(point.point) }?.name
    }

    // MARK: Places

    func stats(for place: PersistedPlace) -> PlaceStats {
        let areas = places.map(\.area)
        let mine = visits.filter { MobilityAnalysis.place(for: $0, in: areas)?.id == place.id }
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

    func savePlace(_ place: PersistedPlace?, name: String, icon: String, color: String, center: GeoPoint, radius: Double) {
        if let place {
            place.name = name
            place.icon = icon
            place.colorToken = color
            place.latitude = center.latitude
            place.longitude = center.longitude
            place.radius = radius
        } else {
            context.insert(PersistedPlace(name: name, icon: icon, colorToken: color, latitude: center.latitude, longitude: center.longitude, radius: radius))
        }
        try? context.save()
        reload()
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

    func deletePlace(_ place: PersistedPlace) {
        context.delete(place)
        try? context.save()
        reload()
    }
}
