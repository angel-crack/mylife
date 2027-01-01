//
//  PlaceRegistrar.swift
//  MyLife
//
//  Turns visits into places on its own: a stop of ten minutes or more somewhere
//  new becomes a place with a first guess at its name. You correct it later;
//  whatever you edit, remove or merge is never touched again.
//
//  Names come from Apple Maps, so the coordinates of the place go to Apple for
//  that lookup. Visits, routes and the places themselves stay on the iPhone.
//

import CoreLocation
import Foundation
import MapKit
import SwiftData

/// A business Apple Maps knows near a point.
struct NearbyPlace: Identifiable, Hashable {
    let name: String
    let icon: String
    let meters: Double
    let point: GeoPoint
    var id: String { "\(name)|\(point.latitude)|\(point.longitude)" }
}

enum PlaceNamer {
    static func nearby(_ center: GeoPoint, radius: Double) async -> [NearbyPlace] {
        let request = MKLocalPointsOfInterestRequest(center: center.coordinate, radius: max(radius, 60))
        guard let items = try? await MKLocalSearch(request: request).start().mapItems else { return [] }
        return items.compactMap { item in
            guard let name = item.name, !name.isEmpty else { return nil }
            let point = GeoPoint(latitude: item.location.coordinate.latitude, longitude: item.location.coordinate.longitude)
            return NearbyPlace(name: name, icon: icon(item.pointOfInterestCategory), meters: center.distance(to: point), point: point)
        }
        .sorted { $0.meters < $1.meters }
    }

    static func address(_ center: GeoPoint) async -> String? {
        let location = CLLocation(latitude: center.latitude, longitude: center.longitude)
        guard let request = MKReverseGeocodingRequest(location: location),
              let item = try? await request.mapItems.first else { return nil }
        return item.address?.shortAddress ?? item.name
    }

    static func icon(_ category: MKPointOfInterestCategory?) -> String {
        switch category {
        case .some(.restaurant), .some(.bakery): "fork.knife"
        case .some(.cafe): "cup.and.saucer.fill"
        case .some(.foodMarket): "cart.fill"
        case .some(.store): "bag.fill"
        case .some(.fitnessCenter), .some(.stadium): "dumbbell.fill"
        case .some(.school), .some(.university): "graduationcap.fill"
        case .some(.hospital), .some(.pharmacy): "cross.case.fill"
        case .some(.gasStation), .some(.evCharger): "fuelpump.fill"
        case .some(.parking), .some(.carRental): "car.fill"
        case .some(.airport): "airplane"
        case .some(.hotel): "bed.double.fill"
        case .some(.park), .some(.nationalPark), .some(.campground): "tree.fill"
        case .some(.beach): "beach.umbrella.fill"
        case .some(.library): "book.fill"
        case .some(.nightlife), .some(.theater), .some(.movieTheater): "music.note"
        case .some(.bank), .some(.atm): "building.columns.fill"
        default: "mappin"
        }
    }
}

final class PlaceRegistrar {
    static let shared = PlaceRegistrar()
    static let placeholder = tr("New place")

    private var isRunning = false
    private init() {}

    /// Creates the missing places and names them. Returns whether anything changed.
    func run(_ context: ModelContext) async -> Bool {
        guard !isRunning, AppSettings.isOn(AppSettings.Key.autoPlaces) else { return false }
        isRunning = true
        defer { isRunning = false }

        let stored = (try? context.fetch(FetchDescriptor<PersistedVisit>(sortBy: [SortDescriptor(\.arrival)]))) ?? []
        var places = (try? context.fetch(FetchDescriptor<PersistedPlace>())) ?? []
        let records = PersistedVisit.records(stored)
        let accuracy = Dictionary(uniqueKeysWithValues: stored.map { ($0.id, $0.accuracy) })
        var changed = false

        // Removed and merged places count too: they must not come back.
        for group in MobilityAnalysis.suggestions(records, excluding: places.map(\.area), minDuration: AppSettings.minimumStay) {
            let samples = group.visits.map { ($0.point, accuracy[$0.id] ?? 100) }
            guard let center = MobilityAnalysis.refinedCenter(samples) else { continue }
            let error = samples.map(\.1).min() ?? 100
            // Could still be a place you have: it's left for you to decide.
            guard !MobilityAnalysis.isAmbiguous(center, accuracy: error, places: places.map(\.area)) else { continue }
            let place = PersistedPlace(name: Self.placeholder, icon: "mappin", colorToken: CategoryColor.blue.rawValue,
                                       latitude: center.latitude, longitude: center.longitude, radius: 150)
            place.isAutomatic = true
            place.needsName = true
            context.insert(place)
            places.append(place)
            changed = true
        }

        let areas = places.map(\.area)
        let visitsByPlace = Dictionary(grouping: records, by: { MobilityAnalysis.place(for: $0, in: areas)?.id })

        // More visits, better center (only while you haven't corrected it).
        for place in places where place.isUnconfirmed {
            let samples = (visitsByPlace[place.id] ?? []).map { ($0.point, accuracy[$0.id] ?? 100) }
            guard let center = MobilityAnalysis.refinedCenter(samples), center.distance(to: place.area.center) > 3 else { continue }
            place.latitude = center.latitude
            place.longitude = center.longitude
            changed = true
        }

        // Where you sleep is home, unless you already have one.
        let homeNames: Set<String> = ["home", "casa", "hogar"]
        if !places.contains(where: { $0.isVisible && ($0.icon == "house.fill" || homeNames.contains($0.name.lowercased())) }) {
            let nights = places.filter(\.isUnconfirmed).map { ($0, MobilityAnalysis.nights(visitsByPlace[$0.id] ?? [])) }
            if let (home, count) = nights.max(by: { $0.1 < $1.1 }), count >= 3 {
                home.name = tr("Home")
                home.icon = "house.fill"
                home.needsName = false
                changed = true
            }
        }
        if changed { try? context.save() }

        // Apple limits how many lookups an app makes, so the most visited go first.
        let unnamed = places.filter { $0.isUnconfirmed && $0.needsName == true }
            .sorted { (visitsByPlace[$0.id]?.count ?? 0) > (visitsByPlace[$1.id]?.count ?? 0) }
        for place in unnamed.prefix(15) {
            let center = place.area.center
            let error = (visitsByPlace[place.id] ?? []).compactMap { accuracy[$0.id] }.min() ?? 100
            let nearby = await PlaceNamer.nearby(center, radius: 100)
            let match = MobilityAnalysis.clearlyNearest(nearby.map { ($0.name, $0.meters) }, accuracy: error)
            var name = match
            if name == nil { name = await PlaceNamer.address(center) }
            // You may have edited or removed it while Apple answered. No answer: next time.
            guard let name, place.isUnconfirmed, place.needsName == true else { continue }
            place.name = name
            place.icon = nearby.first { $0.name == match }?.icon ?? "mappin"
            place.needsName = false
            changed = true
        }
        if changed { try? context.save() }
        return changed
    }
}
