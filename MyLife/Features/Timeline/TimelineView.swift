//
//  TimelineView.swift
//  MyLife
//

import SwiftUI
import SwiftData

struct TimelineView: View {
    @State private var viewModel: TimelineViewModel
    @State private var section: Section = .timeline
    @State private var timelineFilter = TimelineFilter()
    @Environment(\.scenePhase) private var scenePhase
    private let tracker = LocationTracker.shared

    enum Section: Hashable { case timeline, drives, places }

    init(repository: EventRepository) {
        _viewModel = State(initialValue: TimelineViewModel(repository: repository))
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                Picker("Section", selection: $section) {
                    Text("Timeline").tag(Section.timeline)
                    Text("Drives").tag(Section.drives)
                    Text("Places").tag(Section.places)
                }
                .pickerStyle(.segmented)
                .padding(.horizontal, AppSpacing.lg)
                .padding(.vertical, AppSpacing.xs)

                switch section {
                case .timeline: timeline
                case .drives: DrivesView()
                case .places: PlacesView()
                }
            }
            .navigationTitle(section == .timeline ? "Timeline" : (section == .drives ? "Drives" : "Places"))
            .background(AppColors.groupedBackground)
        }
        .task { await tracker.refreshDrives() }
        .onChange(of: tracker.revision) { _, _ in
            viewModel.refresh()
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { Task { await tracker.refreshDrives() } }
        }
    }

    private var timeline: some View {
        TimelineEventsView(events: viewModel.events, errorMessage: viewModel.errorMessage, filter: $timelineFilter) {
            viewModel.refresh()
        }
    }
}

#Preview {
    TimelineView(repository: EventRepository(modelContext: try! ModelContainer(for: PersistedEvent.self).mainContext))
}
