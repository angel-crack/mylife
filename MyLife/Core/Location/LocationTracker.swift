//
//  LocationTracker.swift
//  MyLife
//
//  Listens to iOS for visits (arrive/leave a place) and significant location
//  changes, both of which wake the app even when it's closed. When the motion
//  coprocessor says you're in a vehicle it records GPS precisely until you
//  stop, so routes are detailed without keeping GPS on all day. Drives are
//  rebuilt from CoreMotion's "automotive" history (7 days kept by iOS).
//

import CoreLocation
import CoreMotion
import Foundation
import Observation
import SwiftData

@Observable
final class LocationTracker: NSObject {
    static let shared = LocationTracker()

    private(set) var authorization: CLAuthorizationStatus = .notDetermined
    private(set) var motionAvailable = CMMotionActivityManager.isActivityAvailable()
    private(set) var motionAuthorized = CMMotionActivityManager.authorizationStatus() == .authorized
    private(set) var isRecordingDrive = false
    /// Bumps whenever visits, drives or points change, so screens reload.
    private(set) var revision = 0

    @ObservationIgnored private let manager = CLLocationManager()
    @ObservationIgnored private let motion = CMMotionActivityManager()
    @ObservationIgnored private var context: ModelContext?
    @ObservationIgnored private var eventRepository: EventRepository?
    @ObservationIgnored private var lastMovingAt = Date()
    @ObservationIgnored private var wantsAlways = false
    /// The visit waiting for a more precise position.
    @ObservationIgnored private var refining: PersistedVisit?

    static let enabledKey = "locationTrackingEnabled"
    var isEnabled: Bool { UserDefaults.standard.bool(forKey: Self.enabledKey) }
    /// Last location iOS knows (no new GPS fix is requested).
    var lastKnownLocation: CLLocation? { manager.location }
    var hasAlways: Bool { authorization == .authorizedAlways }

    override private init() {
        super.init()
        manager.delegate = self
        manager.activityType = .automotiveNavigation
        manager.pausesLocationUpdatesAutomatically = true
        authorization = manager.authorizationStatus
    }

    /// Called at launch (also when iOS relaunches the app for a location event).
    func configure(container: ModelContainer, eventRepository: EventRepository) {
        context = container.mainContext
        self.eventRepository = eventRepository
        if isEnabled { startMonitoring() }
    }

    // MARK: Permissions

    /// Asks for location (When In Use, then Always) and motion, then starts.
    func enable() {
        UserDefaults.standard.set(true, forKey: Self.enabledKey)
        wantsAlways = true
        switch manager.authorizationStatus {
        case .notDetermined: manager.requestWhenInUseAuthorization()
        case .authorizedWhenInUse: manager.requestAlwaysAuthorization()
        default: break
        }
        // Any motion query shows the Motion & Fitness prompt the first time.
        motion.queryActivityStarting(from: Date().addingTimeInterval(-60), to: Date(), to: .main) { [weak self] _, _ in
            self?.motionAuthorized = CMMotionActivityManager.authorizationStatus() == .authorized
            Task { @MainActor in await self?.refreshDrives() }
        }
        startMonitoring()
    }

    func disable() {
        UserDefaults.standard.set(false, forKey: Self.enabledKey)
        manager.stopMonitoringVisits()
        manager.stopMonitoringSignificantLocationChanges()
        stopDriveRecording()
    }

    private func startMonitoring() {
        guard manager.authorizationStatus == .authorizedAlways || manager.authorizationStatus == .authorizedWhenInUse else { return }
        manager.startMonitoringVisits()
        manager.startMonitoringSignificantLocationChanges()
    }

    // MARK: Drive recording (precise GPS only while in a vehicle)

    private func checkForDriving() {
        guard motionAvailable, !isRecordingDrive else { return }
        motion.queryActivityStarting(from: Date().addingTimeInterval(-180), to: Date(), to: .main) { [weak self] activities, _ in
            guard let self, let last = activities?.last else { return }
            if last.automotive && last.confidence != .low { self.startDriveRecording() }
        }
    }

    private func startDriveRecording() {
        guard manager.authorizationStatus == .authorizedAlways else { return }
        isRecordingDrive = true
        lastMovingAt = Date()
        manager.desiredAccuracy = kCLLocationAccuracyNearestTenMeters
        manager.distanceFilter = 30
        manager.allowsBackgroundLocationUpdates = true
        manager.showsBackgroundLocationIndicator = true
        manager.startUpdatingLocation()
    }

    private func stopDriveRecording() {
        guard isRecordingDrive else { return }
        isRecordingDrive = false
        manager.stopUpdatingLocation()
        manager.allowsBackgroundLocationUpdates = false
        Task { await refreshDrives() }
    }

    // MARK: Drives from motion history

    /// Rebuilds drives from the last 7 days of motion history and stored points.
    func refreshDrives() async {
        guard let context, motionAvailable, CMMotionActivityManager.authorizationStatus() == .authorized else { return }
        motionAuthorized = true
        let from = max(Date().addingTimeInterval(-7 * 86_400), AppSettings.locationClearedAt ?? .distantPast)
        let activities: [CMMotionActivity] = await withCheckedContinuation { cont in
            motion.queryActivityStarting(from: from, to: Date(), to: .main) { result, _ in cont.resume(returning: result ?? []) }
        }
        // Each activity lasts until the next one starts.
        var intervals: [MotionInterval] = []
        for (i, a) in activities.enumerated() where a.automotive && a.confidence != .low {
            let end = i + 1 < activities.count ? activities[i + 1].startDate : Date()
            intervals.append(MotionInterval(start: a.startDate, end: end))
        }
        let pointDescriptor = FetchDescriptor<PersistedLocationPoint>(predicate: #Predicate { $0.timestamp >= from }, sortBy: [SortDescriptor(\.timestamp)])
        let points = ((try? context.fetch(pointDescriptor)) ?? []).map(\.track)
        let segments = MobilityAnalysis.drives(from: intervals, points: points)

        let existing = (try? context.fetch(FetchDescriptor<PersistedDrive>(predicate: #Predicate { $0.end >= from }))) ?? []
        var events: [Event] = []
        for segment in segments {
            if let drive = existing.first(where: { abs($0.start.timeIntervalSince(segment.start)) < 300 || ($0.start <= segment.end && segment.start <= $0.end) }) {
                // Same drive seen again (maybe longer now): keep the richer route.
                if segment.end > drive.end || segment.points.count > drive.points.count { drive.update(from: segment) }
            } else {
                context.insert(PersistedDrive(segment: segment))
                let key = Int(segment.start.timeIntervalSince1970)
                events.append(EventFactory.create(type: .tripStarted, source: .coreLocation, timestamp: segment.start, sourceEventId: "drive-start-\(key)"))
                events.append(EventFactory.create(type: .tripEnded, source: .coreLocation, timestamp: segment.end, sourceEventId: "drive-end-\(key)"))
            }
        }
        // Raw points older than 45 days aren't needed (drives keep their own copy).
        let cutoff = Date().addingTimeInterval(-45 * 86_400)
        try? context.delete(model: PersistedLocationPoint.self, where: #Predicate { $0.timestamp < cutoff })
        try? context.save()
        if !events.isEmpty { try? eventRepository?.save(events) }
        revision += 1
    }

    // MARK: Places

    /// Registers the places of new visits (see `PlaceRegistrar`).
    func registerPlaces() async {
        guard let context, await PlaceRegistrar.shared.run(context) else { return }
        revision += 1
    }

    /// iOS places a visit within a hundred meters or so. While you're still there,
    /// one GPS reading puts it on the right building.
    private func refine(_ visit: PersistedVisit) {
        guard !isRecordingDrive, AppSettings.isOn(AppSettings.Key.preciseArrival) else { return }
        refining = visit
        manager.desiredAccuracy = kCLLocationAccuracyBest
        manager.requestLocation()
    }

    private func applyRefinement(_ locations: [CLLocation]) {
        guard let visit = refining,
              let fix = locations.last(where: { $0.horizontalAccuracy >= 0 && $0.horizontalAccuracy <= 65 && abs($0.timestamp.timeIntervalSinceNow) < 120 }) else { return }
        refining = nil
        let point = GeoPoint(latitude: fix.coordinate.latitude, longitude: fix.coordinate.longitude)
        // Much farther than the visit's own error: you already left.
        let distance = point.distance(to: GeoPoint(latitude: visit.latitude, longitude: visit.longitude))
        guard visit.departure == nil, fix.speed < 2, fix.horizontalAccuracy < visit.accuracy, distance <= max(visit.accuracy, 100) * 1.5 else { return }
        visit.latitude = point.latitude
        visit.longitude = point.longitude
        visit.accuracy = fix.horizontalAccuracy
    }

    // MARK: Your data

    /// Visits, drives, routes and their events. Places stay.
    func deleteHistory() throws {
        guard let context else { return }
        try context.delete(model: PersistedVisit.self)
        try context.delete(model: PersistedDrive.self)
        try context.delete(model: PersistedLocationPoint.self)
        refining = nil
        // iOS remembers 7 days of movement: without this the drives would come back.
        UserDefaults.standard.set(Date(), forKey: AppSettings.Key.locationClearedAt)
        try context.save()
        if let eventRepository {
            try eventRepository.delete(try eventRepository.fetchEvents().filter { $0.source == .coreLocation && !$0.isSample })
        }
        revision += 1
    }

    /// Something was deleted elsewhere: screens reload.
    func dataChanged() { revision += 1 }

    // MARK: Storage

    private func store(_ location: CLLocation) {
        guard let context, location.horizontalAccuracy >= 0, location.horizontalAccuracy <= 150 else { return }
        context.insert(PersistedLocationPoint(timestamp: location.timestamp, latitude: location.coordinate.latitude,
                                              longitude: location.coordinate.longitude, accuracy: location.horizontalAccuracy,
                                              speed: max(location.speed, 0)))
    }

    private func store(_ visit: CLVisit) {
        guard let context else { return }
        let arrival = visit.arrivalDate == .distantPast ? nil : visit.arrivalDate
        let departure = visit.departureDate == .distantFuture ? nil : visit.departureDate
        // iOS can report again a visit you already deleted.
        if let departure, let cleared = AppSettings.locationClearedAt, departure < cleared { return }
        let coord = visit.coordinate
        // iOS reports the arrival and later the same visit with its departure: update it.
        let all = (try? context.fetch(FetchDescriptor<PersistedVisit>(sortBy: [SortDescriptor(\.arrival, order: .reverse)]))) ?? []
        let here = GeoPoint(latitude: coord.latitude, longitude: coord.longitude)
        if let arrival, let open = all.first(where: { abs($0.arrival.timeIntervalSince(arrival)) < 120 }) {
            open.departure = departure ?? open.departure
        } else if arrival == nil, let departure, let open = all.first(where: { $0.departure == nil && GeoPoint(latitude: $0.latitude, longitude: $0.longitude).distance(to: here) < 300 }) {
            open.departure = departure
        } else {
            let new = PersistedVisit(arrival: arrival ?? departure ?? Date(), departure: departure,
                                     latitude: coord.latitude, longitude: coord.longitude, accuracy: visit.horizontalAccuracy)
            context.insert(new)
            if departure == nil { refine(new) }
        }
        try? context.save()
        Task { await registerPlaces() }
        let payload = LocationPayload(latitude: coord.latitude, longitude: coord.longitude)
        var events: [Event] = []
        if let arrival { events.append(EventFactory.create(type: .arrivedAtPlace, source: .coreLocation, timestamp: arrival, sourceEventId: "visit-arrive-\(Int(arrival.timeIntervalSince1970))", payload: payload)) }
        if let departure { events.append(EventFactory.create(type: .leftPlace, source: .coreLocation, timestamp: departure, sourceEventId: "visit-leave-\(Int(departure.timeIntervalSince1970))", payload: payload)) }
        for event in events where (try? eventRepository?.contains(source: .coreLocation, sourceEventId: event.sourceEventId ?? "")) != true {
            try? eventRepository?.save(event)
        }
        revision += 1
    }
}

extension LocationTracker: CLLocationManagerDelegate {
    func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        authorization = manager.authorizationStatus
        if authorization == .authorizedWhenInUse, wantsAlways {
            wantsAlways = false
            manager.requestAlwaysAuthorization()
        }
        if isEnabled { startMonitoring() }
    }

    func locationManager(_ manager: CLLocationManager, didVisit visit: CLVisit) {
        store(visit)
    }

    func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        locations.forEach(store)
        applyRefinement(locations)
        try? context?.save()
        if isRecordingDrive {
            if let last = locations.last, last.speed >= 3 { lastMovingAt = Date() }
            // Stopped for 5 minutes: the drive is over.
            if Date().timeIntervalSince(lastMovingAt) > 300 { stopDriveRecording() }
        } else {
            checkForDriving()
        }
    }

    /// Required by `requestLocation`: the visit keeps the position iOS gave it.
    func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
        refining = nil
    }

    func locationManagerDidPauseLocationUpdates(_ manager: CLLocationManager) {
        stopDriveRecording()
    }
}
