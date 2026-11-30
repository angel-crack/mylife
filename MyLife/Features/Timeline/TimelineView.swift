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
    @Environment(\.modelContext) private var modelContext
    @Environment(\.scenePhase) private var scenePhase
    @State private var mobility: MobilityStore?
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
                case .drives: if mobility != nil { DrivesView() }
                case .places: if mobility != nil { PlacesView() }
                }
            }
            .navigationTitle(section == .timeline ? "Timeline" : (section == .drives ? "Drives" : "Places"))
            .background(AppColors.groupedBackground)
        }
        // On the stack itself: screens pushed from Drives/Places (drive and place
        // detail) read the environment of the NavigationStack, not of the list.
        .environment(mobility)
        .environment(tracker)
        .onAppear { if mobility == nil { mobility = MobilityStore(context: modelContext) } }
        .task { await tracker.refreshDrives() }
        .onChange(of: tracker.revision) { _, _ in
            mobility?.reload()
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
