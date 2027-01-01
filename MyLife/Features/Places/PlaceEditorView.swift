//
//  PlaceEditorView.swift
//  MyLife
//
//  Create, name or refine a place. The pin stays in the middle and you drag
//  the map under it (or search an address / use your location); the circle
//  is the area where a visit counts as being "here".
//

import CoreLocation
import MapKit
import SwiftUI

struct PlaceEditorView: View {
    @Environment(MobilityStore.self) private var store
    @Environment(\.dismiss) private var dismiss

    let place: PersistedPlace?
    /// Visits that were here, whatever their coordinates say.
    var visitIds: [UUID] = []

    @State private var center: CLLocationCoordinate2D
    @State private var camera: MapCameraPosition
    @State private var address: String?
    @State private var name: String
    @State private var icon: String
    @State private var color: CategoryColor
    @State private var radius: Double
    @State private var confirmDelete = false
    @State private var search = PlaceSearch()
    @State private var nearby: [NearbyPlace] = []
    @FocusState private var searching: Bool

    /// - Parameters:
    ///   - center: where to start (a suggestion's center, the place's center, or nil for your location).
    init(place: PersistedPlace?, center: GeoPoint?, suggestedName: String?, visitIds: [UUID] = []) {
        self.place = place
        self.visitIds = visitIds
        let start = center?.coordinate
            ?? LocationTracker.shared.lastKnownLocation?.coordinate
            ?? CLLocationCoordinate2D(latitude: 4.711, longitude: -74.072)  // Bogotá, if nothing is known
        let radius = place?.radius ?? 150
        _center = State(initialValue: start)
        _camera = State(initialValue: .region(MKCoordinateRegion(center: start, latitudinalMeters: radius * 6, longitudinalMeters: radius * 6)))
        _address = State(initialValue: suggestedName)
        _name = State(initialValue: place?.name ?? "")
        _icon = State(initialValue: place?.icon ?? "mappin")
        _color = State(initialValue: CategoryColor(rawValue: place?.colorToken ?? "") ?? .blue)
        _radius = State(initialValue: radius)
    }

    var body: some View {
        Form {
            Section {
                searchField
                if searching && !search.results.isEmpty {
                    ForEach(search.results, id: \.self) { result in
                        Button {
                            Task { await choose(result) }
                        } label: {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(result.title).foregroundStyle(AppColors.primaryText)
                                if !result.subtitle.isEmpty {
                                    Text(result.subtitle).font(AppTypography.caption).foregroundStyle(AppColors.secondaryText)
                                }
                            }
                        }
                    }
                } else {
                    map
                        .frame(height: 260)
                        .listRowInsets(EdgeInsets())
                    HStack {
                        Image(systemName: "mappin.and.ellipse").foregroundStyle(color.color)
                        Text(address ?? tr("Drag the map to place the pin"))
                            .font(AppTypography.caption)
                            .foregroundStyle(AppColors.secondaryText)
                            .lineLimit(2)
                        Spacer()
                        Button {
                            useMyLocation()
                        } label: {
                            Image(systemName: "location.fill")
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                        .accessibilityLabel("Use my location")
                    }
                    VStack(alignment: .leading) {
                        Text("Area: \(Int(radius)) m around the pin").font(AppTypography.subheadline)
                        Slider(value: $radius, in: 50...500, step: 25)
                    }
                }
            } footer: {
                Text("Visits inside the circle count as being here, including ones already recorded.")
            }

            Section {
                HStack(spacing: AppSpacing.md) {
                    CategoryBadge(icon: icon, tint: color.color, size: 40)
                    TextField("Name (Home, Work, Gym…)", text: $name).font(AppTypography.headline)
                }
                if !nearby.isEmpty {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: AppSpacing.sm) {
                            ForEach(nearby) { spot in
                                Button { choose(spot) } label: {
                                    Label("\(spot.name) · \(spot.meters.distanceText)", systemImage: spot.icon).font(AppTypography.subheadline)
                                }
                                .buttonStyle(.bordered)
                            }
                        }
                    }
                }
            } footer: {
                if !nearby.isEmpty { Text("Near the pin. Choosing one moves the pin there.") }
            }

            Section("Color") {
                LazyVGrid(columns: Array(repeating: GridItem(.flexible()), count: 6), spacing: AppSpacing.md) {
                    ForEach(CategoryColor.allCases) { token in
                        Circle().fill(token.color.gradient).frame(width: 32, height: 32)
                            .overlay { if token == color { Image(systemName: "checkmark").font(.caption.bold()).foregroundStyle(.white) } }
                            .onTapGesture { color = token }
                    }
                }
                .padding(.vertical, AppSpacing.xs)
            }

            Section("Icon") {
                LazyVGrid(columns: Array(repeating: GridItem(.flexible()), count: 6), spacing: AppSpacing.md) {
                    ForEach(PlaceIcons.all, id: \.self) { symbol in
                        Image(systemName: symbol)
                            .font(.title3)
                            .frame(width: 40, height: 40)
                            .foregroundStyle(symbol == icon ? .white : AppColors.primaryText)
                            .background(symbol == icon ? AnyShapeStyle(color.color.gradient) : AnyShapeStyle(AppColors.surface), in: RoundedRectangle(cornerRadius: 10))
                            .onTapGesture { icon = symbol }
                    }
                }
                .padding(.vertical, AppSpacing.xs)
            }

            if let place {
                Section {
                    Button("Delete Place", role: .destructive) { confirmDelete = true }
                } footer: {
                    Text("Your visits stay in the Timeline. Dawn won't register this spot again by itself; you can add it by hand.")
                }
                .confirmationDialog("Delete “\(place.name)”?", isPresented: $confirmDelete, titleVisibility: .visible) {
                    Button("Delete", role: .destructive) {
                        store.deletePlace(place)
                        dismiss()
                    }
                }
            }
        }
        .navigationTitle(place == nil ? "New Place" : "Edit Place")
        .navigationBarTitleDisplayMode(.inline)
        .task {
            if address == nil { await lookUpAddress() }
            nearby = Array(await PlaceNamer.nearby(GeoPoint(latitude: center.latitude, longitude: center.longitude), radius: 150).prefix(8))
        }
        .toolbar {
            ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
            ToolbarItem(placement: .confirmationAction) {
                Button("Save") {
                    store.savePlace(place, name: name.trimmingCharacters(in: .whitespaces), icon: icon, color: color.rawValue,
                                    center: GeoPoint(latitude: center.latitude, longitude: center.longitude), radius: radius, visitIds: visitIds)
                    dismiss()
                }
                .disabled(name.trimmingCharacters(in: .whitespaces).isEmpty)
            }
        }
    }

    // MARK: Map with a fixed center pin

    private var map: some View {
        Map(position: $camera) {
            MapCircle(center: center, radius: radius)
                .foregroundStyle(color.color.opacity(0.2))
                .stroke(color.color, lineWidth: 2)
        }
        .mapControls { MapCompass() }
        .onMapCameraChange(frequency: .continuous) { context in
            center = context.region.center
        }
        .onMapCameraChange(frequency: .onEnd) { _ in
            Task { await lookUpAddress() }
        }
        .overlay {
            // The pin points at the map's center; drag the map to move it.
            Image(systemName: "mappin")
                .font(.system(size: 34, weight: .bold))
                .foregroundStyle(color.color)
                .shadow(radius: 2)
                .offset(y: -17)
                .allowsHitTesting(false)
        }
    }

    // MARK: Search

    private var searchField: some View {
        HStack {
            Image(systemName: "magnifyingglass").foregroundStyle(AppColors.secondaryText)
            TextField("Search an address or place", text: $search.query)
                .focused($searching)
                .autocorrectionDisabled()
                .submitLabel(.search)
            if searching {
                Button("Cancel") {
                    search.query = ""
                    searching = false
                }
                .font(AppTypography.subheadline)
            }
        }
    }

    private func choose(_ completion: MKLocalSearchCompletion) async {
        searching = false
        guard let item = try? await MKLocalSearch(request: MKLocalSearch.Request(completion: completion)).start().mapItems.first else { return }
        let coordinate = item.location.coordinate
        move(to: coordinate)
        address = [completion.title, completion.subtitle].filter { !$0.isEmpty }.joined(separator: ", ")
        if name.isEmpty, item.pointOfInterestCategory != nil { name = item.name ?? "" }
        search.query = ""
    }

    private func choose(_ spot: NearbyPlace) {
        name = spot.name
        if spot.icon != "mappin" { icon = spot.icon }
        move(to: spot.point.coordinate)
        Task { await lookUpAddress() }
    }

    private func useMyLocation() {
        guard let location = LocationTracker.shared.lastKnownLocation else { return }
        move(to: location.coordinate)
        Task { await lookUpAddress() }
    }

    private func move(to coordinate: CLLocationCoordinate2D) {
        center = coordinate
        withAnimation {
            camera = .region(MKCoordinateRegion(center: coordinate, latitudinalMeters: radius * 6, longitudinalMeters: radius * 6))
        }
    }

    private func lookUpAddress() async {
        let location = CLLocation(latitude: center.latitude, longitude: center.longitude)
        if let found = await PlaceNamer.address(GeoPoint(latitude: location.coordinate.latitude, longitude: location.coordinate.longitude)) { address = found }
    }
}

/// Address suggestions while typing (MapKit's search completer).
@Observable
final class PlaceSearch: NSObject, MKLocalSearchCompleterDelegate {
    var query = "" { didSet { completer.queryFragment = query } }
    private(set) var results: [MKLocalSearchCompletion] = []
    @ObservationIgnored private let completer = MKLocalSearchCompleter()

    override init() {
        super.init()
        completer.delegate = self
        completer.resultTypes = [.address, .pointOfInterest]
    }

    nonisolated func completerDidUpdateResults(_ completer: MKLocalSearchCompleter) {
        let results = completer.results
        Task { @MainActor in self.results = Array(results.prefix(8)) }
    }

    nonisolated func completer(_ completer: MKLocalSearchCompleter, didFailWithError error: Error) {
        Task { @MainActor in self.results = [] }
    }
}
